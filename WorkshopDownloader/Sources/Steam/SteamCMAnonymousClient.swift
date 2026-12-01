import Foundation

private struct SteamCMDirectoryEnvelope: Decodable {
    let response: SteamCMDirectoryResponse
}

private struct SteamCMDirectoryResponse: Decodable {
    let serverlist: [SteamCMServerDTO]
}

private struct SteamCMServerDTO: Decodable {
    let endpoint: String
    let type: String
}

struct SteamCMCDNAuthToken {
    let query: String
    let expirationEpochSeconds: UInt64
}

struct SteamCMAnonymousClient {
    private let maximumCMServers = 3
    private let serviceRequestTimeout = 15.0

    func requestManifestRequestCode(
        appID: UInt32,
        depotID: UInt32,
        manifestID: UInt64
    ) async throws -> UInt64 {
        let body = SteamCMMessageBuilder.manifestRequestCodeBody(
            appID: appID,
            depotID: depotID,
            manifestID: manifestID
        )
        let response = try await performServiceMethod(
            methodName: "ContentServerDirectory.GetManifestRequestCode#1",
            requestBody: body
        )
        let fields = try SteamProtobufMessage.decode(response)
        let requestCode = SteamProtobufMessage.firstVarint(1, in: fields) ?? 0
        guard requestCode > 0 else {
            throw SteamCMProtocolError.manifestRequestCodeUnavailable
        }
        return requestCode
    }

    func requestCDNAuthToken(
        appID: UInt32,
        depotID: UInt32,
        hostName: String
    ) async throws -> SteamCMCDNAuthToken {
        let body = SteamCMMessageBuilder.cdnAuthTokenBody(
            appID: appID,
            depotID: depotID,
            hostName: hostName
        )
        let response = try await performServiceMethod(
            methodName: "ContentServerDirectory.GetCDNAuthToken#1",
            requestBody: body
        )
        let fields = try SteamProtobufMessage.decode(response)
        guard
            let rawToken = SteamProtobufMessage.firstString(1, in: fields),
            !rawToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            throw SteamCMProtocolError.invalidAuthToken
        }
        let query = rawToken.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "?", with: "", options: [.anchored])
        guard query.count <= 4096 else {
            throw SteamCMProtocolError.invalidAuthToken
        }
        let expiration = SteamProtobufMessage.firstVarint(2, in: fields) ?? 0
        return SteamCMCDNAuthToken(query: query, expirationEpochSeconds: expiration)
    }

    private func performServiceMethod(
        methodName: String,
        requestBody: Data
    ) async throws -> Data {
        let servers = try await loadCMServers()
        guard !servers.isEmpty else {
            throw SteamCMProtocolError.noCMServers
        }

        var lastTransportError: Error?
        for endpoint in servers.prefix(maximumCMServers) {
            do {
                return try await performServiceMethod(
                    methodName: methodName,
                    requestBody: requestBody,
                    endpoint: endpoint
                )
            } catch let error as SteamCMProtocolError {
                switch error {
                case .anonymousLogonRejected, .serviceMethodRejected,
                     .manifestRequestCodeUnavailable, .invalidAuthToken:
                    throw error
                default:
                    lastTransportError = error
                }
            } catch {
                lastTransportError = error
            }
        }

        if let lastTransportError {
            throw lastTransportError
        }
        throw SteamCMProtocolError.noCMServers
    }

    private func loadCMServers() async throws -> [String] {
        guard let endpoint = URL(string: "https://api.steampowered.com/ISteamDirectory/GetCMListForConnect/v1/") else {
            throw SteamCMProtocolError.noCMServers
        }
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "cellid", value: "0"),
            URLQueryItem(name: "maxcount", value: "50"),
            URLQueryItem(name: "format", value: "json")
        ]
        guard let url = components?.url else {
            throw SteamCMProtocolError.noCMServers
        }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw SteamCMProtocolError.noCMServers
        }

        let decoded: SteamCMDirectoryEnvelope
        do {
            decoded = try JSONDecoder().decode(SteamCMDirectoryEnvelope.self, from: data)
        } catch {
            throw SteamCMProtocolError.noCMServers
        }

        var seen = Set<String>()
        return decoded.response.serverlist
            .filter { $0.type.lowercased() == "websockets" }
            .compactMap { server -> String? in
                let value = server.endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !value.isEmpty,
                      URL(string: "wss://\(value)/cmsocket/") != nil,
                      seen.insert(value.lowercased()).inserted else {
                    return nil
                }
                return value
            }
    }

    private func performServiceMethod(
        methodName: String,
        requestBody: Data,
        endpoint: String
    ) async throws -> Data {
        guard let webSocketURL = URL(string: "wss://\(endpoint)/cmsocket/") else {
            throw SteamCMProtocolError.noCMServers
        }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = serviceRequestTimeout
        configuration.timeoutIntervalForResource = serviceRequestTimeout + 10
        let session = URLSession(configuration: configuration)
        var request = URLRequest(url: webSocketURL, timeoutInterval: serviceRequestTimeout)
        request.setValue("WorkshopDownloader-iOS/0.1", forHTTPHeaderField: "User-Agent")
        let socket = session.webSocketTask(with: request)
        socket.maximumMessageSize = SteamCMPacketCodec.maximumPacketBytes
        socket.resume()

        defer {
            socket.cancel(with: .goingAway, reason: nil)
            session.invalidateAndCancel()
        }

        do {
            try await socket.send(.data(SteamCMMessageBuilder.clientHelloPacket()))
            try await socket.send(.data(SteamCMMessageBuilder.anonymousLogonPacket()))

            let sessionContext = try await receiveAnonymousLogon(socket)
            let jobID: UInt64 = 1
            let servicePacket = try SteamCMMessageBuilder.serviceMethodPacket(
                methodName: methodName,
                jobID: jobID,
                steamID: sessionContext.steamID,
                sessionID: sessionContext.sessionID,
                body: requestBody
            )
            try await socket.send(.data(servicePacket))

            return try await receiveServiceResponse(
                socket,
                methodName: methodName,
                jobID: jobID,
                sessionContext: sessionContext
            )
        } catch let error as SteamCMProtocolError {
            throw error
        } catch {
            throw error
        }
    }

    private func receiveAnonymousLogon(_ socket: URLSessionWebSocketTask) async throws -> SteamCMSessionContext {
        for _ in 0..<24 {
            let packet = try await receivePacket(socket)
            if packet.messageID == SteamCMMessageBuilder.messageClientLogOnResponse {
                let fields = try SteamProtobufMessage.decode(packet.body)
                let resultCode = Int32(truncatingIfNeeded: SteamProtobufMessage.firstVarint(1, in: fields) ?? 2)
                guard resultCode == 1 else {
                    throw SteamCMProtocolError.anonymousLogonRejected(
                        resultCode,
                        packet.header.errorMessage
                    )
                }
                return SteamCMSessionContext(
                    steamID: packet.header.steamID ?? SteamCMMessageBuilder.anonymousSteamID,
                    sessionID: packet.header.clientSessionID ?? 0,
                    cellID: UInt32(truncatingIfNeeded: SteamProtobufMessage.firstVarint(7, in: fields) ?? 0)
                )
            }
            if packet.messageID == SteamCMMessageBuilder.messageClientLoggedOff {
                throw SteamCMProtocolError.anonymousLogonRejected(
                    Int32(truncatingIfNeeded: SteamProtobufMessage.firstVarint(
                        1,
                        in: try SteamProtobufMessage.decode(packet.body)
                    ) ?? 0),
                    packet.header.errorMessage
                )
            }
        }
        throw SteamCMProtocolError.requestTimedOut
    }

    private func receiveServiceResponse(
        _ socket: URLSessionWebSocketTask,
        methodName: String,
        jobID: UInt64,
        sessionContext: SteamCMSessionContext
    ) async throws -> Data {
        for _ in 0..<32 {
            let packet = try await receivePacket(socket)
            if packet.messageID == SteamCMMessageBuilder.messageClientHeartBeat {
                let heartbeatFields = try SteamProtobufMessage.decode(packet.body)
                let shouldReply = SteamProtobufMessage.firstVarint(1, in: heartbeatFields) == 1
                if shouldReply {
                    let reply = try SteamCMMessageBuilder.heartbeatReplyPacket(
                        steamID: sessionContext.steamID,
                        sessionID: sessionContext.sessionID
                    )
                    try await socket.send(.data(reply))
                }
                continue
            }
            if packet.messageID == SteamCMMessageBuilder.messageServiceMethodResponse,
               packet.header.jobIDTarget == jobID {
                if let resultCode = packet.header.resultCode, resultCode != 1 {
                    throw SteamCMProtocolError.serviceMethodRejected(
                        methodName,
                        resultCode,
                        packet.header.errorMessage
                    )
                }
                return packet.body
            }
            if packet.messageID == SteamCMMessageBuilder.messageClientLoggedOff {
                throw SteamCMProtocolError.serviceMethodRejected(
                    methodName,
                    Int32(truncatingIfNeeded: SteamProtobufMessage.firstVarint(
                        1,
                        in: try SteamProtobufMessage.decode(packet.body)
                    ) ?? 0),
                    packet.header.errorMessage
                )
            }
        }
        throw SteamCMProtocolError.requestTimedOut
    }

    private func receivePacket(_ socket: URLSessionWebSocketTask) async throws -> SteamCMPacket {
        let message = try await receiveMessageWithTimeout(socket)
        switch message {
        case .data(let data):
            return try SteamCMPacketCodec.decode(data)
        case .string:
            throw SteamCMProtocolError.invalidWebSocketMessage
        @unknown default:
            throw SteamCMProtocolError.invalidWebSocketMessage
        }
    }

    private func receiveMessageWithTimeout(
        _ socket: URLSessionWebSocketTask
    ) async throws -> URLSessionWebSocketTask.Message {
        let timeoutFlag = SteamCMTimeoutFlag()
        let timeoutNanoseconds = UInt64(serviceRequestTimeout * 1_000_000_000)
        let timeoutTask = Task {
            do {
                try await Task.sleep(nanoseconds: timeoutNanoseconds)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            timeoutFlag.markFired()
            socket.cancel(with: .goingAway, reason: nil)
        }
        defer { timeoutTask.cancel() }

        do {
            let message = try await socket.receive()
            timeoutTask.cancel()
            if timeoutFlag.didFire {
                throw SteamCMProtocolError.requestTimedOut
            }
            return message
        } catch {
            timeoutTask.cancel()
            if timeoutFlag.didFire {
                throw SteamCMProtocolError.requestTimedOut
            }
            throw error
        }
    }
}

private final class SteamCMTimeoutFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var fired = false

    var didFire: Bool {
        lock.lock()
        defer { lock.unlock() }
        return fired
    }

    func markFired() {
        lock.lock()
        fired = true
        lock.unlock()
    }
}

private struct SteamCMSessionContext {
    let steamID: UInt64
    let sessionID: UInt32
    let cellID: UInt32
}
