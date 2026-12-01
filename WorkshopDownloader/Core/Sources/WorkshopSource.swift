import Foundation

protocol WorkshopSource {
    var sourceKind: WorkshopSourceKind { get }

    func search(query: String) async throws -> [WorkshopItem]
    func resolveDownloadURL(for item: WorkshopItem) async throws -> URL
}

enum WorkshopSourceError: LocalizedError {
    case notConfigured
    case unsupportedItem
    case invalidResponse
    case httpStatus(Int)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "该数据源尚未配置。"
        case .unsupportedItem:
            return "此条目不属于当前数据源。"
        case .invalidResponse:
            return "服务器返回的数据格式不符合预期。"
        case .httpStatus(let code):
            return "服务器返回 HTTP 状态码：\(code)。"
        }
    }
}
