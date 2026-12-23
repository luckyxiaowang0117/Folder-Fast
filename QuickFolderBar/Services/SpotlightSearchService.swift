import Foundation

enum SpotlightSearchService {
    // NSMetadataQuery needs a running run loop. Fetch URLs only, and later intersect
    // them with the visible document candidates from the filesystem walk.
    @MainActor
    static func documents(in root: URL, terms: SearchTerms) async throws -> Set<String>? {
        let query = NSMetadataQuery()
        query.searchScopes = [root]
        let predicates = terms.words.map {
            NSPredicate(format: "%K CONTAINS[cd] %@", NSMetadataItemTextContentKey, $0)
        }
        // Use a bare predicate for one term and only binary AND nodes for multiple terms.
        guard let first = predicates.first else { return [] }
        query.predicate = predicates.dropFirst().reduce(first) {
            NSCompoundPredicate(andPredicateWithSubpredicates: [$0, $1])
        }
        guard query.start() else { return nil }
        defer { query.stop() }
        let deadline = ContinuousClock.now.advanced(by: .seconds(15))
        while query.isGathering {
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else { return nil }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        query.disableUpdates()
        var paths = Set<String>()
        for index in 0..<query.resultCount {
            if index % 100 == 0 { try Task.checkCancellation(); await Task.yield() }
            // A local metadata query can return nil for query.value even on a valid hit.
            guard let item = query.result(at: index) as? NSMetadataItem else { continue }
            if let url = item.value(forAttribute: NSMetadataItemURLKey) as? URL {
                paths.insert(url.standardizedFileURL.path)
            } else if let path = item.value(forAttribute: NSMetadataItemPathKey) as? String {
                paths.insert(URL(fileURLWithPath: path).standardizedFileURL.path)
            }
        }
        return paths
    }
}
