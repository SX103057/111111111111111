import Foundation

/// Accepts either a numeric PublishedFileID or a canonical Steam Workshop item URL.
enum SteamWorkshopItemInput {
    static func publishedFileID(from input: String) -> String? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }

        if value.range(of: #"^[0-9]+$"#, options: .regularExpression) != nil {
            guard let id = UInt64(value), id > 0 else { return nil }
            return String(id)
        }

        guard let components = URLComponents(string: value),
              let scheme = components.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = components.host?.lowercased(),
              host == "steamcommunity.com" || host == "www.steamcommunity.com" else {
            return nil
        }

        let path = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard path == "sharedfiles/filedetails",
              let rawID = components.queryItems?.first(where: { $0.name == "id" })?.value,
              rawID.range(of: #"^[0-9]+$"#, options: .regularExpression) != nil,
              let id = UInt64(rawID),
              id > 0 else {
            return nil
        }
        return String(id)
    }
}

struct SteamWorkshopItemDetails: Identifiable {
    var id: String { publishedFileID }

    let appID: String
    let publishedFileID: String
    let title: String
    let fileName: String
    let summary: String
    let fileURL: URL?
    let previewURL: URL?
    let fileSize: Int64?
    let hcontentFile: String?
    let consumerAppID: UInt32?

    /// Steam's hcontent_file is the manifest identifier, not the depot identifier.
    var manifestID: UInt64? {
        guard let hcontentFile, let value = UInt64(hcontentFile), value > 0 else { return nil }
        return value
    }
}

struct SteamWorkshopClient {
    private let session: URLSession
    private let maximumResponseBytes: Int
    private let endpoint = URL(string: "https://api.steampowered.com/ISteamRemoteStorage/GetPublishedFileDetails/v1/")!

    init(session: URLSession = .shared, maximumResponseBytes: Int = 2 * 1024 * 1024) {
        self.session = session
        self.maximumResponseBytes = max(1, maximumResponseBytes)
    }

    func fetchDetails(appID: String, publishedFileID: String) async throws -> SteamWorkshopItemDetails {
        let normalizedAppID = appID.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedFileID = publishedFileID.trimmingCharacters(in: .whitespacesAndNewlines)
        SteamDiagnosticLog.shared.append("Steam details API: requesting AppID=\(normalizedAppID), PublishedFileID=\(normalizedFileID).")

        guard UInt32(normalizedAppID) != nil, UInt64(normalizedFileID) != nil else {
            throw SteamWorkshopClientError.invalidIdentifier
        }

        var form = URLComponents()
        form.queryItems = [
            URLQueryItem(name: "itemcount", value: "1"),
            URLQueryItem(name: "publishedfileids[0]", value: normalizedFileID),
            URLQueryItem(name: "includechildren", value: "true"),
            URLQueryItem(name: "appid", value: normalizedAppID)
        ]

        guard let body = form.percentEncodedQuery?.data(using: .utf8) else {
            throw SteamWorkshopClientError.invalidRequest
        }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.httpBody = body
        request.timeoutInterval = 25
        request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("WorkshopDownloader-iOS/0.1", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await SteamContentDirectoryClient.boundedResponse(
            for: request,
            using: session,
            maximumBytes: maximumResponseBytes,
            tooLarge: SteamWorkshopClientError.responseTooLarge
        )

        guard let httpResponse = response as? HTTPURLResponse else {
            throw SteamWorkshopClientError.invalidResponse
        }
        SteamDiagnosticLog.shared.append("Steam details API: HTTP \(httpResponse.statusCode), responseBytes=\(data.count).")
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw SteamWorkshopClientError.httpStatus(httpResponse.statusCode)
        }

        let root = try JSONSerialization.jsonObject(with: data)
        guard
            let rootObject = root as? [String: Any],
            let responseObject = rootObject["response"] as? [String: Any],
            let details = responseObject["publishedfiledetails"] as? [[String: Any]],
            let item = details.first
        else {
            throw SteamWorkshopClientError.invalidResponse
        }

        let resultCode = (item["result"] as? NSNumber)?.intValue
            ?? Int(stringValue(item["result"]) ?? "") ?? 0
        guard resultCode == 1 else {
            throw SteamWorkshopClientError.itemUnavailable(resultCode)
        }
        guard integerValue(item["visibility"]) == 0,
              integerValue(item["banned"]) == 0 else {
            throw SteamWorkshopClientError.itemNotPublic
        }

        let rawFileURL = stringValue(item["file_url"])
        let resolvedFileURL = rawFileURL.flatMap { URL(string: $0) }.flatMap { url -> URL? in
            guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else {
                return nil
            }
            return url
        }

        let rawPreviewURL = stringValue(item["preview_url"])
        let previewURL = rawPreviewURL.flatMap(URL.init(string:))

        let rawFileName = stringValue(item["filename"]) ?? ""
        let lastPathComponent = URL(fileURLWithPath: rawFileName).lastPathComponent
        let fileName = lastPathComponent.isEmpty ? "Workshop-\(normalizedFileID).bin" : lastPathComponent

        return SteamWorkshopItemDetails(
            appID: normalizedAppID,
            publishedFileID: normalizedFileID,
            title: stringValue(item["title"]) ?? "Workshop \(normalizedFileID)",
            fileName: fileName,
            summary: stringValue(item["description"]) ?? "",
            fileURL: resolvedFileURL,
            previewURL: previewURL,
            fileSize: int64Value(item["file_size"]),
            hcontentFile: stringValue(item["hcontent_file"]),
            consumerAppID: uint32Value(item["consumer_app_id"])
        )
    }

    private func stringValue(_ value: Any?) -> String? {
        if let string = value as? String {
            return string
        }
        if let number = value as? NSNumber {
            return number.stringValue
        }
        return nil
    }

    private func integerValue(_ value: Any?) -> Int? {
        guard let rawValue = stringValue(value) else { return nil }
        return Int(rawValue)
    }

    private func uint32Value(_ value: Any?) -> UInt32? {
        guard let rawValue = stringValue(value), let parsed = UInt32(rawValue), parsed > 0 else { return nil }
        return parsed
    }

    private func int64Value(_ value: Any?) -> Int64? {
        guard let rawValue = stringValue(value) else { return nil }
        return Int64(rawValue)
    }
}

enum SteamWorkshopClientError: LocalizedError {
    case invalidIdentifier
    case invalidRequest
    case invalidResponse
    case httpStatus(Int)
    case responseTooLarge(Int)
    case itemUnavailable(Int)
    case itemNotPublic

    var errorDescription: String? {
        switch self {
        case .invalidIdentifier:
            return "AppID 或 PublishedFileID 不是有效的数字。"
        case .invalidRequest:
            return "无法生成 Steam API 请求。"
        case .invalidResponse:
            return "Steam 返回的数据格式不符合预期。"
        case .httpStatus(let code):
            return "Steam API 返回 HTTP 状态码：\(code)。"
        case .responseTooLarge(let size):
            return "Steam 创意工坊详情响应超过大小限制（至少 \(size) 字节）。"
        case .itemUnavailable(let code):
            return "Steam 未返回可用的创意工坊条目（result=\(code)）。条目可能不存在或暂时无法访问。"
        case .itemNotPublic:
            return "该条目不是已确认的公开且未封禁内容，已停止下载。"
        }
    }
}
