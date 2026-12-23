import Foundation

enum SearchService {
    typealias Receiver = @MainActor @Sendable (SearchBatch) async -> Void

    static func run(root: URL, terms: SearchTerms, scope: SearchScope, receive: Receiver) async throws {
        guard !terms.words.isEmpty else { return }
        var batch = SearchBatch()
        var lastUpdate = ContinuousClock.now
        var pending = [(FileItem, FileContentSearchService.Reader)]()
        var indexed = [(FileItem, FileContentSearchService.Reader)]()
        var directories = [root]
        let manager = FileManager.default

        // Walk each directory exactly once. Never descend through symlinks or packages.
        while let directory = directories.popLast() {
            try Task.checkCancellation()
            let children: [URL]
            do {
                children = try manager.contentsOfDirectory(at: directory,
                    includingPropertiesForKeys: Array(FileService.keys), options: .skipsHiddenFiles)
            } catch {
                batch.skipped += 1
                continue
            }
            for url in children {
                try Task.checkCancellation()
                batch.scanned += 1
                let info: URLResourceValues
                do { info = try url.resourceValues(forKeys: FileService.keys) }
                catch { batch.skipped += 1; continue }
                guard info.isSymbolicLink != true else { continue }
                let item = FileService.item(url, info: info)
                if item.isDirectory { directories.append(url) }
                if scope != .contents && terms.matches(item.name) {
                    batch.hits.append(SearchResult(item, root: root))
                } else if scope != .names && !item.isDirectory,
                          let reader = FileContentSearchService.reader(for: item, info: info) {
                    if reader == .indexed || reader == .word { indexed.append((item, reader)) }
                    else if item.size != 0 { pending.append((item, reader)) }
                }
                if batch.scanned % 32 == 0 && lastUpdate.duration(to: .now) > .milliseconds(110) {
                    await receive(batch)
                    batch.hits = []
                    lastUpdate = .now
                }
            }
        }
        await receive(batch)
        batch.hits = []
        try Task.checkCancellation()
        // Run Spotlight alongside local parsing. A cancelled parent also stops the query.
        let needsIndex = !indexed.isEmpty
        async let indexedPaths: Set<String>? = !needsIndex ? [] :
            SpotlightSearchService.documents(in: root, terms: terms)
        try await checkContents(pending, root: root, terms: terms, batch: &batch, receive: receive)
        pending.removeAll()
        if !batch.hits.isEmpty { await receive(batch); batch.hits = [] }
        let paths = try await indexedPaths
        batch.indexUnavailable = paths == nil
        var fallback = [(FileItem, FileContentSearchService.Reader)]()
        for (item, reader) in indexed {
            try Task.checkCancellation()
            if paths?.contains(item.url.standardizedFileURL.path) == true {
                batch.hits.append(SearchResult(item, root: root, fromIndex: true))
            } else if reader == .word && item.size != 0 {
                fallback.append((item, reader))
                continue
            }
            if paths != nil { batch.checked += 1 }
        }
        if !fallback.isEmpty {
            await receive(batch)
            batch.hits = []
            try await checkContents(fallback, root: root, terms: terms, batch: &batch, receive: receive)
        }
        await receive(batch)
    }

    private static func checkContents(_ pending: [(FileItem, FileContentSearchService.Reader)],
                                      root: URL, terms: SearchTerms, batch: inout SearchBatch,
                                      receive: Receiver) async throws {
        var lastUpdate = ContinuousClock.now
        for (item, reader) in pending {
            try Task.checkCancellation()
            batch.checked += 1
            do {
                if let snippet = try FileContentSearchService.snippet(at: item.url, reader: reader, terms: terms) {
                    batch.hits.append(SearchResult(item, root: root, snippet: snippet))
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                batch.skipped += 1
            }
            if lastUpdate.duration(to: .now) > .milliseconds(110) {
                await receive(batch)
                batch.hits = []
                lastUpdate = .now
            }
        }
    }

    static func groups(_ results: [SearchResult], options: BrowserPreferences) async -> [SearchGroup] {
        let grouped = Dictionary(grouping: results, by: \.category)
        var groups: [SearchGroup] = []
        for category in FileCategory.allCases {
            guard var hits = grouped[category] else { continue }
            if Task.isCancelled { return [] }
            if options.sort == .lastOpened {
                for i in hits.indices where !hits[i].item.hasUsageMetadata {
                    if Task.isCancelled { return [] }
                    hits[i].item.loadUsageMetadata()
                }
            }
            hits.sort { a, b in
                if a.matchesName != b.matchesName { return a.matchesName }
                if a.item.name == b.item.name {
                    let aFirst = options.precedes(a.item, b.item)
                    if aFirst || options.precedes(b.item, a.item) { return aFirst }
                    return a.parentPath.localizedStandardCompare(b.parentPath) == .orderedAscending
                }
                return options.precedes(a.item, b.item)
            }
            groups.append(SearchGroup(id: category, results: hits))
        }
        return groups
    }
}
