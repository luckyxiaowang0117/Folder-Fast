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
        search.visibilityChanged = { [weak self] in self?.clearSelection() }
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
        clearSelection()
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
            if let locatedURL, result.contains(where: { $0.url == locatedURL }) {
                selectFile(locatedURL)
                self.locatedURL = locatedURL
            }
            loading = false
        }
    }

    package func reload(navigating: Bool = false) {
        clearSelection()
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
        clearSelection()
        locatedURL = nil
        guard searching, let directory, let access, readTask == nil else {
            search.reset()
            return
        }
        search.begin(query, scope: store.searchScope, root: directory, lease: access, options: store.preferences)
    }

    @Published package private(set) var selectedURLs: Set<URL> = []
    @Published package private(set) var keyboardTarget: URL?
    private var anchor: URL?
    private var lead: URL?
    package var draggingFiles = false

    package var visibleFiles: [FileItem] {
        searching ? search.visible.map(\.item) : directoryItems
    }

    package var selectedFiles: [FileItem] {
        selectedURLs.isEmpty ? [] : visibleFiles.filter { selectedURLs.contains($0.url) }
    }

    package func batch(for item: FileItem) -> [FileItem] {
        selectedURLs.count > 1 && selectedURLs.contains(item.url) ? selectedFiles : [item]
    }

    package func setSelection(_ urls: Set<URL>, focus: URL? = nil) {
        if locatedURL != nil { locatedURL = nil }
        if keyboardTarget != nil { keyboardTarget = nil }
        if selectedURLs != urls { selectedURLs = urls }
        lead = focus ?? urls.first
        anchor = lead
        if searching { search.focus(lead) }
    }

    package func clearSelection() { setSelection([]) }

    package func selectFile(_ url: URL, command: Bool = false, shift: Bool = false) {
        if shift, let origin = anchor {
            let files = visibleFiles
            if let a = files.firstIndex(where: { $0.url == origin }),
               let b = files.firstIndex(where: { $0.url == url }) {
                let range = Set(files[min(a,b)...max(a,b)].map(\.url))
                setSelection(command ? selectedURLs.union(range) : range, focus: url)
                anchor = origin
                return
            }
        }
        if command {
            let next = selectedURLs.symmetricDifference([url])
            setSelection(next, focus: next.contains(url) ? url : nil)
        } else {
            setSelection([url])
        }
    }

    package func moveSelection(_ delta: Int, extending: Bool) {
        let files = visibleFiles
        guard !files.isEmpty else { return }
        let index = files.firstIndex { $0.url == lead }
        let target = index.map { min(files.count - 1, max(0, $0 + delta)) } ?? (delta > 0 ? 0 : files.count - 1)
        selectFile(files[target].url, shift: extending)
        keyboardTarget = files[target].url
    }

    package func openFiles(_ files: [FileItem]) {
        guard canUseDirectory else { return }
        if files.count == 1 { open(files[0]); return }
        let failed = files.filter { !NSWorkspace.shared.open($0.url) }
        if !failed.isEmpty { message = "\(failed.count) 项无法打开。" }
    }

    package func copyFiles(_ files: [FileItem], paths: Bool = false) {
        guard !files.isEmpty else { return }
        let board = NSPasteboard.general
        board.clearContents()
        let ok = paths ? board.setString(files.map(\.url.path).joined(separator: "\n"), forType: .string)
                       : board.writeObjects(files.map { $0.url as NSURL })
        if !ok { message = "未能写入剪贴板。" }
    }

    package func trash(_ files: [FileItem]) {
        guard let lease = access, let target = directory else { return }
        // A recursive search may include both a folder and its descendants.
        let folders = Set(files.filter(\.isDirectory).map(\.url.path))
        Task {
            defer { withExtendedLifetime(lease) {} }
            var failures: [String] = []
            for file in files {
                var parent = file.url.deletingLastPathComponent()
                while parent.path != "/" && !folders.contains(parent.path) && parent.path != target.path {
                    parent.deleteLastPathComponent()
                }
                if folders.contains(parent.path) { continue }
                do { _ = try await FileService.trash(file.url) }
                catch { failures.append("“\(file.name)”\(error.localizedDescription)") }
            }
            if directory == target { reload() }
            if let first = failures.first { message = "\(failures.count) 项无法移到废纸篓。\(first)" }
        }
    }

    @discardableResult
    package func receive(_ providers: [NSItemProvider]) -> Bool {
        guard !draggingFiles, let lease = access, let target = directory, !providers.isEmpty else { return false }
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
