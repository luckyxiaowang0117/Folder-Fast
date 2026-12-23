import AppKit
import Combine

@MainActor
package final class BrowserViewModel: ObservableObject {
    package let store: FolderStore
    @Published package private(set) var navigationStack: [URL] = []
    package let search = SearchViewModel()
    @Published package private(set) var locatedURL: URL?
    @Published private var directoryItems: [FileItem] = []
    package var searching: Bool { query.contains { !$0.isWhitespace } }
    package var items: [FileItem] {
        searching ? search.displayed.flatMap { $0.results.map(\.item) } : directoryItems
    }
    @Published package private(set) var loading = false
    @Published package private(set) var unavailable = false
    @Published package private(set) var importing = 0
    @Published package var message: String?
    @Published package var query = "" {
        didSet { if oldValue != query { startSearch() } }
    }

    private var access: FolderAccess?
    private var sortedItems: [FileItem] = []
    private var readTask: Task<Void, Never>?
    private var sortTask: Task<Void, Never>?
    private var panel: NSOpenPanel?
    package var directory: URL? { navigationStack.last }
    package var canGoBack: Bool { navigationStack.count > 1 }
    package var canUseDirectory: Bool { access != nil && !unavailable && directory != nil }

    package init(store: FolderStore) {
        self.store = store
    }

    package func chooseFolder() {
        if let panel { panel.makeKeyAndOrderFront(nil); return }
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true
        picker.canChooseFiles = false
        picker.allowsMultipleSelection = false
        picker.prompt = "添加文件夹"
        picker.title = "选择常用文件夹"
        panel = picker
        NSApp.activate(ignoringOtherApps: true)
        picker.begin { [weak self] response in
            guard let self else { return }
            self.panel = nil
            guard response == .OK, let url = picker.url else { return }
            Task { await self.pin(url) }
        }
    }

    package func pin(_ url: URL) async {
        do {
            let data = try await BookmarkService.create(for: url)
            store.add(name: url.lastPathComponent, data: data)
            reset()
        } catch {
            message = "无法保存文件夹授权。\(error.localizedDescription)"
        }
    }

    package func select(_ id: UUID) {
        store.select(id)
        reset()
    }

    package func remove(_ id: UUID) {
        let selected = store.selectedID == id
        store.remove(id)
        if selected { reset() }
    }

    private func reset() {
        navigationStack = []
        reload(navigating: true)
    }

    package func close() {
        readTask?.cancel()
        readTask = nil
        sortTask?.cancel()
        search.reset()
        access = nil
    }

    package func goBack() {
        guard canGoBack else { return }
        navigationStack.removeLast()
        reload(navigating: true)
    }

    package func open(_ item: FileItem) {
        guard canUseDirectory else { return }
        if item.isDirectory {
            if searching { enter(item, parentOnly: false) }
            else {
                navigationStack.append(item.url)
                reload(navigating: true)
            }
        } else if !NSWorkspace.shared.open(item.url) {
            message = "无法打开“\(item.name)”。"
        }
    }

    package func locate(_ item: FileItem) {
        enter(item, parentOnly: true)
    }

    private func enter(_ item: FileItem, parentOnly: Bool) {
        guard let directory, canUseDirectory else { return }
        let prefix = directory.standardizedFileURL.pathComponents
        let target = item.url.standardizedFileURL.pathComponents
        guard target.starts(with: prefix), target.count > prefix.count else { return }
        var current = directory
        for name in target.dropFirst(prefix.count).dropLast(parentOnly ? 1 : 0) {
            current.appendPathComponent(name, isDirectory: true)
            navigationStack.append(current)
        }
        reload(navigating: true)
        if parentOnly { locatedURL = item.url }
    }

    package func openInFinder() {
        if let directory, canUseDirectory, !NSWorkspace.shared.open(directory) {
            message = "无法在访达中打开当前目录。"
        }
    }

    package func reveal(_ item: FileItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    package func copy(_ item: FileItem, pathOnly: Bool, to board: NSPasteboard = .general) {
        board.clearContents()
        let ok = pathOnly ? board.setString(item.url.path, forType: .string)
                          : board.writeObjects([item.url as NSURL])
        if !ok { message = "未能写入剪贴板。" }
    }

    package func showBookmark(_ bookmark: FolderBookmark) {
        Task {
            do {
                let lease = try await BookmarkService.resolve(bookmark.bookmarkData)
                if let data = lease.renewedData { store.updateBookmark(bookmark.id, data: data) }
                NSWorkspace.shared.activateFileViewerSelecting([lease.url])
            } catch {
                message = "目录不存在或无权访问"
            }
        }
    }

    package func setSort(_ mode: SortMode) {
        configure { $0.sort = mode }
    }

    package func configure(_ update: (inout BrowserPreferences) -> Void) {
        let old = store.preferences
        var options = old
        update(&options)
        guard old != options, store.selected != nil else { return }
        store.update(options)
        if old.sort == options.sort && old.foldersFirst == options.foldersFirst && old.reversed == options.reversed {
            return
        }
        if searching { search.reorder(options) }
        // A pending disk read will sort using the latest options when it completes.
        if readTask == nil { sortInMemory(sortedItems) }
    }

    private func sortInMemory(_ files: [FileItem]) {
        sortTask?.cancel()
        let options = store.preferences
        loading = true
        sortedItems = files
        sortTask = Task {
            let result = await FileService.sorted(files, by: options)
            guard !Task.isCancelled else { return }
            sortedItems = result
            directoryItems = result
            loading = false
        }
    }

    package func reload(navigating: Bool = false) {
        readTask?.cancel()
        readTask = nil
        sortTask?.cancel()
        search.reset()
        if navigating || store.selected == nil {
            locatedURL = nil
            sortedItems = []
            directoryItems = []
            query = ""
            message = nil
            access = nil
        }
        unavailable = false
        guard let bookmark = store.selected else { loading = false; return }
        loading = true
        let components = navigationStack.dropFirst().map(\.lastPathComponent)
        readTask = Task {
            do {
                let lease = try await BookmarkService.resolve(bookmark.bookmarkData)
                try Task.checkCancellation()
                if let data = lease.renewedData { store.updateBookmark(bookmark.id, data: data) }
                var stack = [lease.url]
                var current = lease.url
                for component in components {
                    current.appendPathComponent(component, isDirectory: true)
                    stack.append(current)
                }
                navigationStack = stack
                let files = try await FileService.read(current)
                try Task.checkCancellation()
                access = lease
                readTask = nil
                sortInMemory(files)
                if searching { startSearch() }
            } catch {
                guard !Task.isCancelled else { return }
                search.reset()
                access = nil
                sortedItems = []
                directoryItems = []
                unavailable = true
                readTask = nil
                loading = false
            }
        }
    }

    package func setSearchScope(_ value: SearchScope) {
        guard store.searchScope != value else { return }
        store.searchScope = value
        startSearch()
    }

    private func startSearch() {
        locatedURL = nil
        guard searching, let directory, let access, readTask == nil else {
            search.reset()
            return
        }
        search.begin(query, scope: store.searchScope, root: directory, lease: access, options: store.preferences)
    }

    package func trash(_ item: FileItem) {
        guard let lease = access, let target = directory else { return }
        Task {
            defer { withExtendedLifetime(lease) {} }
            do {
                try await FileService.trash(item.url)
                if directory == target { reload() }
            } catch {
                message = "无法将“\(item.name)”移到废纸篓。\(error.localizedDescription)"
            }
        }
    }

    @discardableResult
    package func receive(_ providers: [NSItemProvider]) -> Bool {
        guard let lease = access, let target = directory, !providers.isEmpty else { return false }
        importing += providers.count
        // Request each URL immediately while the drag session is still valid.
        let requests = providers.map { provider in Task { try await FileTransfer.url(from: provider) } }
        Task {
            defer { withExtendedLifetime(lease) {} }
            var failures: [String] = []
            for request in requests {
                do {
                    let source = try await request.value
                    try await FileService.copy(source, to: target)
                } catch {
                    failures.append(error.localizedDescription)
                }
                importing -= 1
            }
            if directory == target { reload() }
            if let first = failures.first { message = "\(failures.count) 项未能复制。\(first)" }
        }
        return true
    }
}
