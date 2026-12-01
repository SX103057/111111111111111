import Foundation

enum WorkshopSourceKind: String, Codable, Hashable {
    case supplyStation
    case steamAnonymous
    case importedFile
}

struct WorkshopItem: Identifiable, Codable, Hashable {
    /// Stable ID assigned by the source, kept as a string to avoid integer-width assumptions.
    let id: String
    let title: String
    let summary: String?
    let authorName: String?
    let gameName: String?
    let version: String?
    let source: WorkshopSourceKind
}
