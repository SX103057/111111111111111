import Foundation

struct WorkshopRepository {
    private let sources: [any WorkshopSource]

    init(sources: [any WorkshopSource]) {
        self.sources = sources
    }

    func search(query: String) async -> [WorkshopItem] {
        let normalizedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedQuery.isEmpty else { return [] }

        var combined: [WorkshopItem] = []
        for source in sources {
            do {
                combined.append(contentsOf: try await source.search(query: normalizedQuery))
            } catch {
                // A failed source must not prevent other configured sources from responding.
                continue
            }
        }
        return combined
    }

    func source(for kind: WorkshopSourceKind) -> (any WorkshopSource)? {
        sources.first { $0.sourceKind == kind }
    }
}
