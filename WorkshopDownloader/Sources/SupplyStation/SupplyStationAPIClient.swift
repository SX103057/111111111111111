import Foundation

enum SupplyStationAPIError: LocalizedError {
    case invalidRequest
    case invalidResponse
    case httpStatus(Int)
    case responseTooLarge(Int)

    var errorDescription: String? {
        switch self {
        case .invalidRequest:
            return "无法生成有效的尖塔补给站请求。"
        case .invalidResponse:
            return "尖塔补给站返回的数据格式无效。"
        case .httpStatus(let status):
            return "尖塔补给站返回 HTTP 状态码：\(status)。"
        case .responseTooLarge(let size):
            return "尖塔补给站响应超过大小限制：\(size) bytes。"
        }
    }
}

/// Minimal HTTP client for the APK-verified descriptor and CDN-token routes.
/// Authorization values are decoded into in-memory models only and are never logged or persisted.
struct SupplyStationAPIClient {
    static let serviceBaseURL = URL(string: "https://workshop.apricityx.top")!
    private let session: URLSession
    private let baseURL: URL
    private let maximumJSONBytes: Int

    init(
        session: URLSession = .shared,
        baseURL: URL = serviceBaseURL,
        maximumJSONBytes: Int = 2 * 1024 * 1024
    ) {
        self.session = session
        self.baseURL = baseURL
        self.maximumJSONBytes = max(1, maximumJSONBytes)
    }

    static func descriptorURL(
        appID: UInt32,
        publishedFileID: String,
        gameBranch: String?,
        selectedManifestID: UInt64?,
        baseURL: URL = serviceBaseURL
    ) throws -> URL {
        guard appID > 0,
              SupplyStationDescriptor.isPositiveDecimal(publishedFileID),
              isValidBaseURL(baseURL) else {
            throw SupplyStationAPIError.invalidRequest
        }

        var queryItems = [
            URLQueryItem(name: "appId", value: String(appID)),
            URLQueryItem(name: "publishedFileId", value: publishedFileID),
            URLQueryItem(name: "refresh", value: "true")
        ]
        if let gameBranch {
            let normalized = gameBranch.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !normalized.isEmpty,
                  normalized.utf8.count <= 128,
                  !normalized.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
                throw SupplyStationAPIError.invalidRequest
            }
            if normalized != "supply-station-default" {
                queryItems.append(URLQueryItem(name: "gameBranch", value: normalized))
            }
        }
        if let selectedManifestID {
            guard selectedManifestID > 0 else {
                throw SupplyStationAPIError.invalidRequest
            }
            queryItems.append(
                URLQueryItem(name: "versionId", value: "manifest:\(selectedManifestID)")
            )
        }
        return try makeURL(
            baseURL: baseURL,
            path: "/api/downloads/browser/descriptor",
            queryItems: queryItems
        )
    }

    static func cdnTokenURL(
        endpointOrigin: String,
        refresh: Bool = false,
        baseURL: URL = serviceBaseURL
    ) throws -> URL {
        guard isValidBaseURL(baseURL),
              let endpoint = URLComponents(string: endpointOrigin),
              endpoint.scheme?.lowercased() == "https",
              let rawHost = endpoint.host,
              !rawHost.isEmpty,
              endpoint.port == nil || endpoint.port == 443,
              endpoint.user == nil,
              endpoint.password == nil,
              endpoint.percentEncodedPath.isEmpty || endpoint.percentEncodedPath == "/",
              endpoint.query == nil,
              endpoint.fragment == nil else {
            throw SupplyStationAPIError.invalidRequest
        }
        var queryItems = [URLQueryItem(name: "host", value: rawHost.lowercased())]
        if refresh {
            queryItems.append(URLQueryItem(name: "refresh", value: "true"))
        }
        return try makeURL(
            baseURL: baseURL,
            path: "/api/downloads/browser/cdn/token",
            queryItems: queryItems
        )
    }

    func fetchDescriptor(
        appID: UInt32,
        publishedFileID: String,
        gameBranch: String? = nil,
        selectedManifestID: UInt64? = nil,
        now: Date = Date()
    ) async throws -> ValidatedSupplyStationDescriptor {
        let url = try Self.descriptorURL(
            appID: appID,
            publishedFileID: publishedFileID,
            gameBranch: gameBranch,
            selectedManifestID: selectedManifestID,
            baseURL: baseURL
        )
        let data = try await fetchJSON(from: url)
        let descriptor: SupplyStationDescriptor
        do {
            descriptor = try JSONDecoder().decode(SupplyStationDescriptor.self, from: data)
        } catch {
            throw SupplyStationAPIError.invalidResponse
        }
        return try descriptor.validated(
            for: appID,
            publishedFileID: publishedFileID,
            now: now
        )
    }

    func fetchCDNToken(
        for endpoint: ValidatedSupplyStationEndpoint,
        refresh: Bool = false,
        now: Date = Date()
    ) async throws -> ValidatedSupplyStationToken {
        let url = try Self.cdnTokenURL(
            endpointOrigin: endpoint.origin,
            refresh: refresh,
            baseURL: baseURL
        )
        let data = try await fetchJSON(from: url)
        let token: SupplyStationToken
        do {
            token = try JSONDecoder().decode(SupplyStationToken.self, from: data)
        } catch {
            throw SupplyStationAPIError.invalidResponse
        }
        return try token.validated(for: endpoint, now: now)
    }

    private func fetchJSON(from url: URL) async throws -> Data {
        var request = URLRequest(
            url: url,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 20
        )
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await SteamContentDirectoryClient.boundedResponse(
            for: request,
            using: session,
            maximumBytes: maximumJSONBytes,
            tooLarge: SupplyStationAPIError.responseTooLarge
        )
        guard let http = response as? HTTPURLResponse else {
            throw SupplyStationAPIError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw SupplyStationAPIError.httpStatus(http.statusCode)
        }
        return data
    }

    private static func isValidBaseURL(_ url: URL) -> Bool {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return false
        }
        return components.scheme?.lowercased() == "https"
            && components.host?.lowercased() == "workshop.apricityx.top"
            && components.user == nil
            && components.password == nil
            && (components.port == nil || components.port == 443)
            && (components.percentEncodedPath.isEmpty || components.percentEncodedPath == "/")
            && components.query == nil
            && components.fragment == nil
    }

    private static func makeURL(
        baseURL: URL,
        path: String,
        queryItems: [URLQueryItem]
    ) throws -> URL {
        guard isValidBaseURL(baseURL),
              var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw SupplyStationAPIError.invalidRequest
        }
        components.path = path
        components.queryItems = queryItems
        guard let url = components.url else {
            throw SupplyStationAPIError.invalidRequest
        }
        return url
    }
}
