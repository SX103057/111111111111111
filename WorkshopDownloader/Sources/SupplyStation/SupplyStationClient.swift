import Foundation

/// Adapter boundary for the Supply Station service.
///
/// The API contract has intentionally not been guessed. Configure this adapter only
/// after the service's permitted public endpoints, request parameters, response schema,
/// and access limits have been verified.
struct SupplyStationClient: WorkshopSource {
    let sourceKind: WorkshopSourceKind = .supplyStation

    init() {}

    func search(query: String) async throws -> [WorkshopItem] {
        throw WorkshopSourceError.notConfigured
    }

    func resolveDownloadURL(for item: WorkshopItem) async throws -> URL {
        guard item.source == .supplyStation else {
            throw WorkshopSourceError.unsupportedItem
        }
        throw WorkshopSourceError.notConfigured
    }
}
