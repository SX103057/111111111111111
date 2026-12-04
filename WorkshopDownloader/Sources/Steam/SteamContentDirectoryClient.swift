import Foundation

struct SteamCDNServer: Decodable, Hashable {
    let type: String
    let sourceID: Int
    let cellID: Int
    let host: String
    let vHost: String
    let weightedLoad: Double
    let httpsSupport: String
    let allowedAppIDs: [UInt32]
    let useAsProxy: Bool

    enum CodingKeys: String, CodingKey {
        case type
        case sourceID = "source_id"
        case cellID = "cell_id"
        case host
        case vHost = "vhost"
        case weightedLoad = "weighted_load"
        case httpsSupport = "https_support"
        case allowedAppIDs = "allowed_app_ids"
        case useAsProxy = "use_as_proxy"
    }

    init(
        type: String,
        sourceID: Int = 0,
        cellID: Int = 0,
        host: String,
        vHost: String,
        weightedLoad: Double = 0,
        httpsSupport: String = "",
        allowedAppIDs: [UInt32] = [],
        useAsProxy: Bool = false
    ) {
        self.type = type
        self.sourceID = sourceID
        self.cellID = cellID
        self.host = host
        self.vHost = vHost
        self.weightedLoad = weightedLoad
        self.httpsSupport = httpsSupport
        self.allowedAppIDs = allowedAppIDs
        self.useAsProxy = useAsProxy
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        type = try values.decodeIfPresent(String.self, forKey: .type) ?? ""
        sourceID = try values.decodeIfPresent(Int.self, forKey: .sourceID) ?? 0
        cellID = try values.decodeIfPresent(Int.self, forKey: .cellID) ?? 0
        host = try values.decodeIfPresent(String.self, forKey: .host) ?? ""
        vHost = try values.decodeIfPresent(String.self, forKey: .vHost) ?? host
        weightedLoad = try values.decodeIfPresent(Double.self, forKey: .weightedLoad) ?? 0
        httpsSupport = try values.decodeIfPresent(String.self, forKey: .httpsSupport) ?? ""
        allowedAppIDs = try values.decodeIfPresent([UInt32].self, forKey: .allowedAppIDs) ?? []
        useAsProxy = try values.decodeIfPresent(Bool.self, forKey: .useAsProxy) ?? false
    }

    func supports(appID: UInt32) -> Bool {
        allowedAppIDs.isEmpty || allowedAppIDs.contains(appID)
    }

    var directRequestEndpoints: [(scheme: String, port: Int)] {
        switch httpsSupport.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "mandatory":
            return [("https", 443)]
        case "optional":
            return [("https", 443), ("http", 80)]
        default:
            return [("http", 80)]
        }
    }
}

private struct SteamContentServerDirectoryEnvelope: Decodable {
    let response: SteamContentServerDirectoryResponse
}

private struct SteamContentServerDirectoryResponse: Decodable {
    let servers: [SteamCDNServer]
}

enum SteamContentDirectoryError: LocalizedError {
    case invalidRequest
    case invalidResponse
    case httpStatus(Int)
    case noContentServers
    case manifestAuthorizationRequired
    case chunkAuthorizationRequired
    case directoryResponseTooLarge(Int)
    case responseTooLarge(Int)
    case chunkResponseTooLarge(Int)
    case requestFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidRequest:
            return "无法生成 Steam 内容服务器目录请求。"
        case .invalidResponse:
            return "Steam 内容服务器目录响应格式无效。"
        case .httpStatus(let status):
            return "Steam 内容服务器返回 HTTP 状态码：\(status)。"
        case .noContentServers:
            return "Steam 没有返回适用于该 AppID 的直连 CDN 服务器。"
        case .manifestAuthorizationRequired:
            return "Steam CDN 拒绝了公开 manifest 请求（HTTP 401/403）；需要有效的 Steam 授权信息，当前版本不会绕过此限制。"
        case .chunkAuthorizationRequired:
            return "Steam CDN 拒绝了 chunk 请求（HTTP 401/403）；当前没有可用的官方 CDN 授权信息。"
        case .directoryResponseTooLarge(let size):
            return "Steam 内容服务器目录响应超过大小限制：\(size) bytes。"
        case .responseTooLarge(let size):
            return "Steam manifest 响应超过大小限制：\(size) bytes。"
        case .chunkResponseTooLarge(let size):
            return "Steam chunk 响应超过大小限制：\(size) bytes。"
        case .requestFailed(let detail):
            return "Steam 内容请求失败：\(detail)"
        }
    }
}

/// Queries Steam's public SteamPipe content-server directory and constructs
/// candidate URLs for public manifest retrieval.
///
/// This first-stage client intentionally does not:
/// - establish a Steam CM session;
/// - request a manifest request code or CDN auth token;
/// - rewrite proxy CDN paths;
/// - unzip or parse the returned manifest payload.
///
/// A 401/403 is surfaced as an authorization requirement, not bypassed.
struct SteamContentDirectoryClient {
    private let session: URLSession
    private let directoryURL = URL(string: "https://api.steampowered.com/IContentServerDirectoryService/GetServersForSteamPipe/v1/")!
    private let maximumDirectoryBytes: Int
    private let maximumManifestBytes: Int

    init(
        session: URLSession = .shared,
        maximumDirectoryBytes: Int = 2 * 1024 * 1024,
        maximumManifestBytes: Int = 64 * 1024 * 1024
    ) {
        self.session = session
        self.maximumDirectoryBytes = max(1, maximumDirectoryBytes)
        self.maximumManifestBytes = max(1, maximumManifestBytes)
    }

    func loadServers(
        for appID: UInt32,
        cellID: UInt32 = 0,
        maximumServers: UInt32 = 20
    ) async throws -> [SteamCDNServer] {
        var components = URLComponents(url: directoryURL, resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "cell_id", value: String(cellID)),
            URLQueryItem(name: "max_servers", value: String(maximumServers)),
            URLQueryItem(name: "format", value: "json")
        ]
        guard let url = components?.url else {
            throw SteamContentDirectoryError.invalidRequest
        }

        SteamDiagnosticLog.shared.append("CDN directory: requesting server list for AppID \(appID).")
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await Self.boundedResponse(
            for: request,
            using: session,
            maximumBytes: maximumDirectoryBytes,
            tooLarge: SteamContentDirectoryError.directoryResponseTooLarge
        )
        guard let httpResponse = response as? HTTPURLResponse else {
            throw SteamContentDirectoryError.invalidResponse
        }
        SteamDiagnosticLog.shared.append("CDN directory: HTTP \(httpResponse.statusCode), responseBytes=\(data.count).")
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw SteamContentDirectoryError.httpStatus(httpResponse.statusCode)
        }

        let selectedServers = try Self.decodeServers(
            from: data,
            appID: appID,
            maximumServers: maximumServers
        )
        SteamDiagnosticLog.shared.append("CDN directory: selected \(selectedServers.count) eligible content servers.")
        return selectedServers
    }

    /// Reads a response incrementally and stops as soon as the configured byte cap is crossed.
    /// Content-Length is used for an early rejection when available; the streaming count remains
    /// authoritative for chunked/unknown-length responses.
    static func boundedResponse<LimitError: Error>(
        for request: URLRequest,
        using session: URLSession,
        maximumBytes: Int,
        tooLarge: (Int) -> LimitError
    ) async throws -> (Data, URLResponse) {
        guard maximumBytes > 0 else {
            throw SteamContentDirectoryError.invalidRequest
        }

        let (bytes, response) = try await session.bytes(for: request)
        let expectedLength = response.expectedContentLength
        if expectedLength > Int64(maximumBytes) {
            let reportedSize = expectedLength > Int64(Int.max) ? Int.max : Int(expectedLength)
            bytes.task.cancel()
            throw tooLarge(reportedSize)
        }

        var data = Data()
        if expectedLength > 0 {
            data.reserveCapacity(Int(expectedLength))
        }

        for try await byte in bytes {
            try Task.checkCancellation()
            guard data.count < maximumBytes else {
                bytes.task.cancel()
                throw tooLarge(maximumBytes == Int.max ? Int.max : maximumBytes + 1)
            }
            data.append(byte)
        }
        return (data, response)
    }

    /// Decodes and selects only direct CDN/SteamCache servers eligible for this app.
    /// Kept separate from networking so real response fixtures can exercise the exact selection logic.
    static func decodeServers(
        from data: Data,
        appID: UInt32,
        maximumServers: UInt32 = 20
    ) throws -> [SteamCDNServer] {
        let decoded: SteamContentServerDirectoryEnvelope
        do {
            decoded = try JSONDecoder().decode(SteamContentServerDirectoryEnvelope.self, from: data)
        } catch {
            throw SteamContentDirectoryError.invalidResponse
        }

        let filtered = decoded.response.servers
            .filter { server in
                let supportedType = server.type == "CDN" || server.type == "SteamCache"
                let normalizedHost = server.vHost.trimmingCharacters(in: .whitespacesAndNewlines)
                return supportedType
                    && !server.useAsProxy
                    && !normalizedHost.isEmpty
                    && normalizedHost == server.vHost
                    && server.supports(appID: appID)
            }
            .sorted { left, right in
                if left.weightedLoad == right.weightedLoad {
                    return left.vHost < right.vHost
                }
                return left.weightedLoad < right.weightedLoad
            }

        var seenHosts = Set<String>()
        let unique = filtered.filter { seenHosts.insert($0.vHost.lowercased()).inserted }
        guard !unique.isEmpty else {
            throw SteamContentDirectoryError.noContentServers
        }
        return Array(unique.prefix(Int(maximumServers)))
    }

    func downloadAndParseManifest(
        appID: UInt32,
        depotID: UInt32,
        manifestID: UInt64,
        requestCode: UInt64? = nil,
        cdnAuthTokenProvider: ((String) async throws -> String)? = nil,
        maximumUncompressedManifestBytes: Int = 64 * 1024 * 1024
    ) async throws -> SteamDepotManifest {
        try Task.checkCancellation()
        let archive = try await downloadManifestPayload(
            appID: appID,
            depotID: depotID,
            manifestID: manifestID,
            requestCode: requestCode,
            cdnAuthTokenProvider: cdnAuthTokenProvider
        )
        try Task.checkCancellation()
        let payload = try SteamDepotManifestArchive.extractSinglePayload(
            archive,
            maximumUncompressedBytes: maximumUncompressedManifestBytes
        )
        let manifest = try SteamDepotManifestParser.parse(payload)
        guard manifest.depotID == depotID && manifest.manifestID == manifestID else {
            throw SteamContentDirectoryError.invalidResponse
        }
        return manifest
    }

    func downloadManifestPayload(
        appID: UInt32,
        depotID: UInt32,
        manifestID: UInt64,
        requestCode: UInt64? = nil,
        cdnAuthTokenProvider: ((String) async throws -> String)? = nil
    ) async throws -> Data {
        SteamDiagnosticLog.shared.append("Manifest: starting retrieval appID=\(appID), depotID=\(depotID), manifestID=\(manifestID).")
        let servers = try await loadServers(for: appID)
        SteamDiagnosticLog.shared.append("Manifest: probing \(servers.count) CDN servers.")
        var sawAuthorizationFailure = false
        var lastHTTPStatus: Int?
        var lastTransportError: Error?
        var lastAuthProviderError: Error?

        for server in servers {
            try Task.checkCancellation()
            let urls = Self.manifestCandidateURLs(
                server: server,
                depotID: depotID,
                manifestID: manifestID,
                requestCode: requestCode
            )
            var authTokenRequested = false

            for url in urls {
                try Task.checkCancellation()
                do {
                    let (data, response) = try await Self.boundedResponse(
                        for: Self.manifestRequest(url),
                        using: session,
                        maximumBytes: maximumManifestBytes,
                        tooLarge: SteamContentDirectoryError.responseTooLarge
                    )
                    guard let httpResponse = response as? HTTPURLResponse else {
                        throw SteamContentDirectoryError.invalidResponse
                    }

                    SteamDiagnosticLog.shared.append("Manifest: CDN \(server.host) returned HTTP \(httpResponse.statusCode), bytes=\(data.count).")
                    if (200..<300).contains(httpResponse.statusCode) {
                        guard data.count <= maximumManifestBytes else {
                            throw SteamContentDirectoryError.responseTooLarge(data.count)
                        }
                        return data
                    }

                    guard httpResponse.statusCode == 401 || httpResponse.statusCode == 403 else {
                        lastHTTPStatus = httpResponse.statusCode
                        continue
                    }

                    sawAuthorizationFailure = true
                    // A CDN token is only requested after Steam has granted a
                    // positive manifest request code. Never synthesize credentials.
                    guard !authTokenRequested,
                          let requestCode, requestCode > 0,
                          let cdnAuthTokenProvider else {
                        continue
                    }
                    authTokenRequested = true

                    do {
                        let query = try await cdnAuthTokenProvider(server.host)
                        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                            throw SteamContentDirectoryError.invalidRequest
                        }
                        let authenticatedURLs = Self.manifestCandidateURLs(
                            server: server,
                            depotID: depotID,
                            manifestID: manifestID,
                            requestCode: requestCode,
                            authQuery: query
                        )
                        guard authenticatedURLs.contains(where: { $0.query != nil }) else {
                            throw SteamContentDirectoryError.invalidRequest
                        }

                        for authenticatedURL in authenticatedURLs {
                            try Task.checkCancellation()
                            do {
                                let (authenticatedData, authenticatedResponse) = try await Self.boundedResponse(
                                    for: Self.manifestRequest(authenticatedURL),
                                    using: session,
                                    maximumBytes: maximumManifestBytes,
                                    tooLarge: SteamContentDirectoryError.responseTooLarge
                                )
                                guard let authenticatedHTTP = authenticatedResponse as? HTTPURLResponse else {
                                    throw SteamContentDirectoryError.invalidResponse
                                }
                                if (200..<300).contains(authenticatedHTTP.statusCode) {
                                    guard authenticatedData.count <= maximumManifestBytes else {
                                        throw SteamContentDirectoryError.responseTooLarge(authenticatedData.count)
                                    }
                                    return authenticatedData
                                }
                                if authenticatedHTTP.statusCode == 401 || authenticatedHTTP.statusCode == 403 {
                                    sawAuthorizationFailure = true
                                } else {
                                    lastHTTPStatus = authenticatedHTTP.statusCode
                                }
                            } catch let error as SteamContentDirectoryError {
                                throw error
                            } catch {
                                if Task.isCancelled { throw CancellationError() }
                                lastTransportError = error
                            }
                        }
                    } catch {
                        if Task.isCancelled { throw CancellationError() }
                        // Do not log or retain the token. Only retain the provider error.
                        lastAuthProviderError = error
                    }
                } catch let error as SteamContentDirectoryError {
                    throw error
                } catch {
                    if Task.isCancelled { throw CancellationError() }
                    lastTransportError = error
                    SteamDiagnosticLog.shared.append("Manifest: CDN \(server.host) transport failed: \(SteamDiagnosticLog.describe(error)).")
                }
            }
        }

        if let lastAuthProviderError {
            throw SteamContentDirectoryError.requestFailed(
                "CDN auth token could not be obtained: \(lastAuthProviderError.localizedDescription)"
            )
        }
        if sawAuthorizationFailure {
            throw SteamContentDirectoryError.manifestAuthorizationRequired
        }
        if let lastHTTPStatus {
            throw SteamContentDirectoryError.httpStatus(lastHTTPStatus)
        }
        throw SteamContentDirectoryError.requestFailed(
            lastTransportError?.localizedDescription ?? "所有 CDN 候选服务器均未响应。"
        )
    }

    /// Downloads one SteamPipe chunk. A CDN auth token is requested only after
    /// the server returns 401/403 and only through the supplied official CM provider.
    func downloadChunkPayload(
        appID: UInt32,
        depotID: UInt32,
        chunkIDHex: String,
        cdnAuthTokenProvider: ((String) async throws -> String)? = nil,
        maximumChunkBytes: Int = 64 * 1024 * 1024
    ) async throws -> Data {
        guard maximumChunkBytes > 0,
              chunkIDHex.count == 40,
              chunkIDHex.allSatisfy({ $0.isHexDigit }) else {
            throw SteamContentDirectoryError.invalidRequest
        }

        try Task.checkCancellation()
        SteamDiagnosticLog.shared.append("Chunk: starting retrieval appID=\(appID), depotID=\(depotID), chunk=\(chunkIDHex).")
        let servers = try await loadServers(for: appID)
        var sawAuthorizationFailure = false
        var lastHTTPStatus: Int?
        var lastTransportError: Error?
        var lastAuthProviderError: Error?

        for server in servers {
            try Task.checkCancellation()
            var authTokenRequested = false
            for url in Self.chunkCandidateURLs(
                server: server,
                depotID: depotID,
                chunkIDHex: chunkIDHex
            ) {
                try Task.checkCancellation()
                do {
                    let (data, response) = try await Self.boundedResponse(
                        for: Self.resourceRequest(url),
                        using: session,
                        maximumBytes: maximumChunkBytes,
                        tooLarge: SteamContentDirectoryError.chunkResponseTooLarge
                    )
                    guard let http = response as? HTTPURLResponse else {
                        throw SteamContentDirectoryError.invalidResponse
                    }
                    SteamDiagnosticLog.shared.append("Chunk: CDN \(server.host) returned HTTP \(http.statusCode), bytes=\(data.count).")
                    if (200..<300).contains(http.statusCode) {
                        guard data.count <= maximumChunkBytes else {
                            throw SteamContentDirectoryError.chunkResponseTooLarge(data.count)
                        }
                        return data
                    }
                    guard http.statusCode == 401 || http.statusCode == 403 else {
                        lastHTTPStatus = http.statusCode
                        continue
                    }

                    sawAuthorizationFailure = true
                    guard !authTokenRequested, let cdnAuthTokenProvider else {
                        continue
                    }
                    authTokenRequested = true

                    do {
                        let query = try await cdnAuthTokenProvider(server.host)
                        let authenticatedURLs = Self.chunkCandidateURLs(
                            server: server,
                            depotID: depotID,
                            chunkIDHex: chunkIDHex,
                            authQuery: query
                        )
                        guard authenticatedURLs.contains(where: { $0.query != nil }) else {
                            throw SteamContentDirectoryError.invalidRequest
                        }

                        for authenticatedURL in authenticatedURLs {
                            try Task.checkCancellation()
                            do {
                                let (authenticatedData, authenticatedResponse) = try await Self.boundedResponse(
                                    for: Self.resourceRequest(authenticatedURL),
                                    using: session,
                                    maximumBytes: maximumChunkBytes,
                                    tooLarge: SteamContentDirectoryError.chunkResponseTooLarge
                                )
                                guard let authenticatedHTTP = authenticatedResponse as? HTTPURLResponse else {
                                    throw SteamContentDirectoryError.invalidResponse
                                }
                                if (200..<300).contains(authenticatedHTTP.statusCode) {
                                    guard authenticatedData.count <= maximumChunkBytes else {
                                        throw SteamContentDirectoryError.chunkResponseTooLarge(authenticatedData.count)
                                    }
                                    return authenticatedData
                                }
                                if authenticatedHTTP.statusCode == 401 || authenticatedHTTP.statusCode == 403 {
                                    sawAuthorizationFailure = true
                                } else {
                                    lastHTTPStatus = authenticatedHTTP.statusCode
                                }
                            } catch let error as SteamContentDirectoryError {
                                throw error
                            } catch {
                                if Task.isCancelled { throw CancellationError() }
                                lastTransportError = error
                            }
                        }
                    } catch {
                        if Task.isCancelled { throw CancellationError() }
                        lastAuthProviderError = error
                    }
                } catch let error as SteamContentDirectoryError {
                    throw error
                } catch {
                    if Task.isCancelled { throw CancellationError() }
                    lastTransportError = error
                    SteamDiagnosticLog.shared.append("Chunk: CDN \(server.host) transport failed: \(SteamDiagnosticLog.describe(error)).")
                }
            }
        }

        if let lastAuthProviderError {
            throw SteamContentDirectoryError.requestFailed(
                "CDN auth token could not be obtained: \(lastAuthProviderError.localizedDescription)"
            )
        }
        if sawAuthorizationFailure {
            throw SteamContentDirectoryError.chunkAuthorizationRequired
        }
        if let lastHTTPStatus {
            throw SteamContentDirectoryError.httpStatus(lastHTTPStatus)
        }
        throw SteamContentDirectoryError.requestFailed(
            lastTransportError?.localizedDescription ?? "所有 CDN 候选服务器均未响应。"
        )
    }

    private static func resourceRequest(_ url: URL) -> URLRequest {
        var request = URLRequest(
            url: url,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 30
        )
        request.httpMethod = "GET"
        request.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
        return request
    }

    private static func manifestRequest(_ url: URL) -> URLRequest {
        var request = URLRequest(
            url: url,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 25
        )
        request.httpMethod = "GET"
        request.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
        return request
    }

    static func chunkCandidateURLs(
        server: SteamCDNServer,
        depotID: UInt32,
        chunkIDHex: String,
        authQuery: String? = nil
    ) -> [URL] {
        guard chunkIDHex.count == 40, chunkIDHex.allSatisfy({ $0.isHexDigit }) else {
            return []
        }
        let path = "/depot/\(depotID)/chunk/\(chunkIDHex.uppercased())"
        let query: String?
        if let authQuery {
            let trimmed = authQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            let rawQuery = String(trimmed.drop(while: { $0 == "?" }))
            if rawQuery.isEmpty {
                query = nil
            } else if let validated = URLComponents(string: "https://auth-query.invalid/?\(rawQuery)") {
                query = validated.percentEncodedQuery
            } else {
                query = nil
            }
        } else {
            query = nil
        }

        return server.directRequestEndpoints.compactMap { endpoint in
            var components = URLComponents()
            components.scheme = endpoint.scheme
            components.host = server.vHost
            let defaultPort = endpoint.scheme == "https" ? 443 : 80
            components.port = endpoint.port == defaultPort ? nil : endpoint.port
            components.path = path
            components.percentEncodedQuery = query
            return components.url
        }
    }

    static func manifestCandidateURLs(
        server: SteamCDNServer,
        depotID: UInt32,
        manifestID: UInt64,
        requestCode: UInt64? = nil,
        authQuery: String? = nil
    ) -> [URL] {
        let suffix: String
        if let requestCode, requestCode > 0 {
            suffix = "/\(requestCode)"
        } else {
            suffix = ""
        }

        let path = "/depot/\(depotID)/manifest/\(manifestID)/5\(suffix)"
        let query: String?
        if let authQuery {
            let trimmed = authQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            let rawQuery = String(trimmed.drop(while: { $0 == "?" }))
            if rawQuery.isEmpty {
                query = nil
            } else if let validated = URLComponents(string: "https://auth-query.invalid/?\(rawQuery)") {
                query = validated.percentEncodedQuery
            } else {
                query = nil
            }
        } else {
            query = nil
        }

        return server.directRequestEndpoints.compactMap { endpoint in
            var components = URLComponents()
            components.scheme = endpoint.scheme
            components.host = server.vHost
            let defaultPort = endpoint.scheme == "https" ? 443 : 80
            components.port = endpoint.port == defaultPort ? nil : endpoint.port
            components.path = path
            components.percentEncodedQuery = query
            return components.url
        }
    }
}


/// Executes the verified, single-depot SteamPipe download path.
/// The caller must supply the depot and manifest identifiers obtained from
/// an authorized/validated source; hcontent_file alone is not treated as either.
extension SteamContentDirectoryClient {
    func downloadAndSaveDepot(
        appID: UInt32,
        depotID: UInt32,
        manifestID: UInt64,
        to outputDirectory: URL,
        cmClient: SteamCMAnonymousClient = SteamCMAnonymousClient(),
        maximumTotalDecodedBytes: UInt64 = 512 * 1024 * 1024,
        maximumTotalOutputBytes: UInt64 = 512 * 1024 * 1024,
        maximumChunkBytes: Int = 64 * 1024 * 1024,
        progress: (@MainActor @Sendable (WorkshopDownloadProgress) -> Void)? = nil
    ) async throws -> [URL] {
        guard maximumTotalDecodedBytes > 0, maximumChunkBytes > 0 else {
            throw SteamContentDirectoryError.invalidRequest
        }

        try Task.checkCancellation()
        SteamDiagnosticLog.shared.append("SteamPipe: starting depot download appID=\(appID), depotID=\(depotID), manifestID=\(manifestID).")
        await progress?(.init(phase: .requestingManifestAuthorization, completedUnits: 0, totalUnits: 0))
        let requestCode: UInt64?
        do {
            let grantedCode = try await cmClient.requestManifestRequestCode(
                appID: appID,
                depotID: depotID,
                manifestID: manifestID
            )
            requestCode = grantedCode > 0 ? grantedCode : nil
            if requestCode != nil {
                SteamDiagnosticLog.shared.append("SteamPipe: Steam CM granted manifest request code (value withheld).")
            } else {
                SteamDiagnosticLog.shared.append("SteamPipe: CM returned no manifest request code; trying the public CDN manifest path without a code.")
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as SteamCMProtocolError {
            try Task.checkCancellation()
            guard !error.blocksUnauthenticatedManifestFallback else {
                SteamDiagnosticLog.shared.append(
                    "SteamPipe: CM explicitly refused manifest authorization; stopping without an unauthenticated CDN fallback: \(SteamDiagnosticLog.describe(error))."
                )
                throw error
            }
            requestCode = nil
            SteamDiagnosticLog.shared.append(
                "SteamPipe: CM authorization could not be checked because of a transport/protocol availability failure; trying the public CDN path without a code."
            )
        } catch {
            try Task.checkCancellation()
            // Raw transport failures cannot establish that Steam granted or denied
            // access. The CDN remains authoritative and any HTTP 401/403 is fatal.
            requestCode = nil
            SteamDiagnosticLog.shared.append(
                "SteamPipe: CM authorization endpoint unavailable; trying the public CDN path without a code."
            )
        }

        try Task.checkCancellation()
        await progress?(.init(phase: .downloadingManifest, completedUnits: 0, totalUnits: 0))
        SteamDiagnosticLog.shared.append("SteamPipe: downloading and parsing manifest.")
        let downloadedManifest = try await downloadAndParseManifest(
            appID: appID,
            depotID: depotID,
            manifestID: manifestID,
            requestCode: requestCode,
            cdnAuthTokenProvider: { host in
                try Task.checkCancellation()
                let token = try await cmClient.requestCDNAuthToken(
                    appID: appID,
                    depotID: depotID,
                    hostName: host
                )
                return token.query
            }
        )

        try Task.checkCancellation()
        await progress?(.init(phase: .requestingDepotKey, completedUnits: 0, totalUnits: 0))
        let depotKey: Data?
        do {
            let key = try await cmClient.requestDepotDecryptionKey(appID: appID, depotID: depotID)
            depotKey = key
            SteamDiagnosticLog.shared.append("SteamPipe: received depot key (value withheld).")
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            try Task.checkCancellation()
            depotKey = nil
            SteamDiagnosticLog.shared.append("SteamPipe: depot key unavailable; continuing only where manifest filenames and chunk formats are not encrypted.")
        }

        try Task.checkCancellation()
        await progress?(.init(phase: .decryptingManifest, completedUnits: 0, totalUnits: 0))
        let manifest = try downloadedManifest.preparingForDownload(depotKey: depotKey)
        SteamDiagnosticLog.shared.append("SteamPipe: manifest prepared; filenamesEncrypted=\(manifest.filenamesEncrypted), files=\(manifest.files.count), uniqueChunks=\(manifest.uniqueChunks.count).")

        // Apply per-file and aggregate output limits before downloading chunks or
        // consuming temporary storage. The aggregate budget prevents a manifest
        // containing many individually valid files from exhausting device storage.
        let maximumFileBytes = maximumChunkBytes > (256 * 1024 * 1024) / 4
            ? 256 * 1024 * 1024
            : maximumChunkBytes * 4
        _ = try SteamDepotFileWriter.validateOutputBudget(
            files: manifest.files,
            maximumTotalOutputBytes: maximumTotalOutputBytes,
            maximumFileBytes: maximumFileBytes
        )

        var totalDecodedBytes: UInt64 = 0
        for chunk in manifest.uniqueChunks {
            try Task.checkCancellation()
            let (next, overflow) = totalDecodedBytes.addingReportingOverflow(UInt64(chunk.uncompressedLength))
            guard !overflow, next <= maximumTotalDecodedBytes else {
                throw SteamDepotManifestError.sectionTooLarge(
                    next > UInt64(Int.max) ? Int.max : Int(next)
                )
            }
            totalDecodedBytes = next
        }

        let chunkStoreDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("WorkshopChunks-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: chunkStoreDirectory,
            withIntermediateDirectories: false
        )
        defer { try? FileManager.default.removeItem(at: chunkStoreDirectory) }

        await progress?(.init(
            phase: .downloadingChunks,
            completedUnits: 0,
            totalUnits: manifest.uniqueChunks.count
        ))

        for (index, chunk) in manifest.uniqueChunks.enumerated() {
            try Task.checkCancellation()
            SteamDiagnosticLog.shared.append("SteamPipe: downloading chunk \(index + 1)/\(manifest.uniqueChunks.count).")
            let encrypted = try await downloadChunkPayload(
                appID: appID,
                depotID: depotID,
                chunkIDHex: chunk.idHex,
                cdnAuthTokenProvider: { host in
                    try Task.checkCancellation()
                    let token = try await cmClient.requestCDNAuthToken(
                        appID: appID,
                        depotID: depotID,
                        hostName: host
                    )
                    return token.query
                },
                maximumChunkBytes: maximumChunkBytes
            )

            try Task.checkCancellation()
            let decoded = try SteamDepotChunkProcessor.decode(
                encrypted,
                depotKey: depotKey,
                chunk: chunk,
                maximumOutputBytes: maximumChunkBytes
            )
            SteamDiagnosticLog.shared.append("SteamPipe: chunk \(index + 1) decoded and integrity-checked; bytes=\(decoded.data.count).")
            guard chunk.id.count == 20 else {
                throw SteamDepotManifestError.invalidFile("invalid chunk identifier")
            }
            let chunkFileURL = chunkStoreDirectory.appendingPathComponent(chunk.idHex, isDirectory: false)
            try decoded.data.write(to: chunkFileURL, options: .atomic)
            await progress?(.init(
                phase: .downloadingChunks,
                completedUnits: index + 1,
                totalUnits: manifest.uniqueChunks.count
            ))
        }

        // Check cancellation before entering the synchronous staging/publish operation.
        try Task.checkCancellation()
        await progress?(.init(
            phase: .assemblingFiles,
            completedUnits: 0,
            totalUnits: manifest.files.count
        ))
        SteamDiagnosticLog.shared.append("SteamPipe: assembling \(manifest.files.count) output files.")
        let savedURLs = try SteamDepotFileWriter.writeAll(
            files: manifest.files,
            chunkDirectoryURL: chunkStoreDirectory,
            to: outputDirectory,
            maximumFileBytes: maximumFileBytes,
            cancellationCheck: { try Task.checkCancellation() }
        )
        await progress?(.init(
            phase: .completed,
            completedUnits: savedURLs.count,
            totalUnits: savedURLs.count
        ))
        SteamDiagnosticLog.shared.append("SteamPipe: completed successfully; savedFiles=\(savedURLs.count).")
        // The key is intentionally scoped to this operation and never persisted or logged.
        return savedURLs
    }
}
