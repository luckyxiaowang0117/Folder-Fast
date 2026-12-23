import Foundation
import Combine

@MainActor
package final class SearchViewModel: ObservableObject {
    @Published package private(set) var groups: [SearchGroup] = []
    @Published package private(set) var filter: FileCategory?
    @Published package private(set) var collapsed = Set<FileCategory>()
    @Published package private(set) var selection: URL?
    @Published package private(set) var running = false
    @Published package private(set) var stopped = false
    @Published package private(set) var elapsed: TimeInterval = 0
    @Published private var progress = SearchBatch()
    package private(set) var terms = SearchTerms("")
    private var options = BrowserPreferences()
    private var work: Task<Void, Never>?
    private var ordering: Task<Void, Never>?
    private var start = Date()
    private var results: [SearchResult] = []
    private var revision = 0

    package var scanned: Int { progress.scanned }
    package var checked: Int { progress.checked }
    package var skipped: Int { progress.skipped }
    package var indexUnavailable: Bool { progress.indexUnavailable }
    package var count: Int { groups.reduce(0) { $0 + $1.results.count } }
    package var displayed: [SearchGroup] { groups.filter { filter == nil || filter == $0.id } }
    package var visible: [SearchResult] { displayed.filter { !collapsed.contains($0.id) }.flatMap(\.results) }
    package var selectedItem: FileItem? {
        guard let selection else { return nil }
        return visible.first { $0.id == selection }?.item
    }

    func reset() {
        work?.cancel()
        work = nil
        ordering?.cancel()
        ordering = nil
        revision += 1
        running = false
        stopped = false
        filter = nil
        selection = nil
        groups = []
        results = []
        collapsed = []
        progress = SearchBatch()
        terms = SearchTerms("")
        elapsed = 0
    }

    func begin(_ input: String, scope: SearchScope, root: URL, lease: FolderAccess, options: BrowserPreferences) {
        reset()
        terms = SearchTerms(input)
        guard !terms.words.isEmpty else { return }
        self.options = options
        running = true
        start = Date()
        let terms = self.terms
        work = Task { [weak self] in
            defer { withExtendedLifetime(lease) {} }
            do {
                try await Task.sleep(nanoseconds: 250_000_000)
                self?.start = Date()
                try await SearchService.run(root: root, terms: terms, scope: scope) { [weak self] batch in
                    guard !Task.isCancelled, let self else { return }
                    self.progress = batch
                    if !batch.hits.isEmpty {
                        self.results.append(contentsOf: batch.hits)
                        await self.refreshGroups()
                    }
                }
                guard !Task.isCancelled, let self else { return }
                self.elapsed = Date().timeIntervalSince(self.start)
                self.running = false
                self.work = nil
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                self?.progress.skipped += 1
                self?.running = false
            }
        }
    }

    package func stop() {
        guard running else { return }
        work?.cancel()
        work = nil
        elapsed = Date().timeIntervalSince(start)
        running = false
        stopped = true
    }

    func reorder(_ value: BrowserPreferences) {
        options = value
        guard !results.isEmpty else { return }
        ordering?.cancel()
        ordering = Task { [weak self] in await self?.refreshGroups() }
    }

    private func refreshGroups() async {
        revision += 1
        let current = revision
        let ordered = await SearchService.groups(results, options: options)
        guard !Task.isCancelled, revision == current else { return }
        groups = ordered
        if options.sort == .lastOpened { results = ordered.flatMap(\.results) }
    }

    var visibilityChanged: (() -> Void)?
    func focus(_ id: URL?) { selection = id }

    package func choose(_ category: FileCategory?) {
        filter = category
        visibilityChanged?()
        selection = nil
        if let category { collapsed.remove(category) }
    }

    package func toggle(_ category: FileCategory) {
        if !collapsed.insert(category).inserted { collapsed.remove(category) }
        visibilityChanged?()
        if selectedItem == nil { selection = nil }
    }

    package func move(_ delta: Int) {
        let choices = visible
        guard !choices.isEmpty else { return }
        if let index = choices.firstIndex(where: { $0.id == selection }) {
            selection = choices[max(0, min(index + delta, choices.count - 1))].id
        } else {
            selection = (delta < 0 ? choices.last : choices.first)?.id
        }
    }

    package func clearSelection() { selection = nil }
}
