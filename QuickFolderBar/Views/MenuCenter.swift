import SwiftUI
import Combine
import FinderSync
import FolderCore
import UniformTypeIdentifiers

struct Grant: Codable, Identifiable {
    var id = UUID()
    var path: URL
    var volume: String?
    var data: Data
}

@MainActor
package final class MenuCenter: NSObject, ObservableObject {
    package static let shared = MenuCenter()
    let login = LaunchAtLoginService()
    weak var browser: BrowserViewModel?
    @Published var options = MenuSettings() {
        didSet {
            guard active, oldValue != options else { return }
            if oldValue.appearance != options.appearance { applyTheme() }
            if oldValue.automatic != options.automatic || oldValue.reconnect != options.reconnect {
                Task { refresh() }
            }
            persist()
        }
    }
    @Published var finderEnabled = false
    @Published var disks: [DiskInfo] = []
    @Published var grants: [Grant] = []
    @Published var leases: [String: FolderAccess] = [:]
    @Published var savedHidden: [URL] = []
    @Published var bridgeError: String?
    @Published var page = 0
    @Published var selected = MenuAction.create
    @Published var transferring = false
    var progressWindow: NSWindow?
    var settingsWindow: NSWindow?
    var sharing: NSSharingService?
    var shareLeases: [FolderAccess] = []
    private var active = false
    private var change: AnyCancellable?
    private var scan: Task<Void,Never>?
    private var startup = true
    private let defaults = UserDefaults.standard

    package func start(_ browser: BrowserViewModel) {
        guard !active else { return }
        self.browser = browser
        if let data = defaults.data(forKey: "contextMenu.v1"), let saved = try? JSONDecoder().decode(MenuSettings.self, from: data) {
            options = saved
        }
        if let data = defaults.data(forKey: "menuGrants"), let saved = try? JSONDecoder().decode([Grant].self, from: data) {
            grants = saved
        }
        savedHidden = (defaults.stringArray(forKey: "hiddenItems") ?? []).map { URL(fileURLWithPath: $0) }
        if let pw = getpwuid(getuid()) {
            options.home = URL(fileURLWithPath: String(cString: pw.pointee.pw_dir), isDirectory: true)
        }
        active = true
        applyTheme()
        change = browser.store.$folders.dropFirst().debounce(for: .milliseconds(120), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification,
                     NSWorkspace.didRenameVolumeNotification, NSWorkspace.didWakeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(refresh), name: name, object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(refreshStatus),
                                               name: NSApplication.didBecomeActiveNotification, object: nil)
        refresh()
    }

    private func persist() {
        defaults.set(try? JSONEncoder().encode(options), forKey: "contextMenu.v1")
        do {
            guard let bridge = MenuBridge.shared else { throw MenuFailure("共享容器不可用，请检查安装及签名。") }
            try bridge.save(options)
            if bridgeError != nil { bridgeError = nil }
        } catch { bridgeError = error.localizedDescription }
    }

    func applyTheme() {
        switch options.appearance {
        case .auto: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    @objc func refreshStatus() {
        login.refresh()
        finderEnabled = FIFinderSyncController.isExtensionEnabled
    }

    @objc func refresh() {
        refreshStatus()
        scan?.cancel()
        let folders = browser?.store.folders ?? []
        let initial = startup
        scan = Task {
            let volumes = await Task.detached { DiskInfo.mounted() }.value
            guard !Task.isCancelled else { return }
            disks = volumes
            var current = [String: FolderAccess]()
            var updated = grants
            for index in updated.indices {
                let grant = updated[index]
                if let id = grant.volume, !volumes.contains(where: { $0.id == id }) { continue }
                let key = grant.id.uuidString
                if !initial && !options.reconnect && leases[key] == nil { continue }
                guard let lease = try? await BookmarkService.resolve(grant.data) else { continue }
                if let id = grant.volume, volume(for: lease.url)?.id != id { continue }
                current[key] = lease
                updated[index].path = lease.url
                if let data = lease.renewedData { updated[index].data = data }
            }
            var entries: [MenuEntry] = []
            if let home = options.home {
                for (key,title) in [("Desktop","桌面"),("Downloads","下载"),("Documents","文稿")] {
                    entries.append(MenuEntry(key,title,home.appendingPathComponent(key, isDirectory: true)))
                }
            }
            for folder in folders {
                if Task.isCancelled { return }
                let key = folder.id.uuidString
                let lease = try? await BookmarkService.resolve(folder.bookmarkData)
                current[key] = lease
                entries.append(MenuEntry(key, folder.name, lease?.url, online: lease != nil, volumeID: lease.flatMap { volume(for: $0.url)?.id }))
            }
            guard !Task.isCancelled else { return }
            var next = options
            var ordered: [MenuEntry] = []
            for old in next.favorites {
                if let idx = entries.firstIndex(where: { $0.id == old.id }) {
                    var entry = entries.remove(at: idx)
                    entry.enabled = old.enabled
                    ordered.append(entry)
                }
            }
            next.favorites = ordered + entries
            next.roots = current.values.map(\.url).sorted { $0.path < $1.path }
            next.disks = volumes.filter { disk in
                next.automatic || !disk.external || next.roots.contains { volume(for: $0)?.id == disk.id }
            }.map { MenuEntry($0.id,$0.title,$0.url,volumeID:$0.id) }
            for i in next.recent.indices {
                guard let url = next.recent[i].url else { continue }
                let expected = next.recent[i].volumeID
                next.recent[i].online = !url.path.hasPrefix("/Volumes/") || volumes.contains {
                    (expected == nil || $0.id == expected) &&
                    $0.url.path != "/" && url.pathComponents.starts(with: $0.url.pathComponents)
                }
            }
            grants = updated
            rememberGrants()
            leases = current
            startup = false
            if next != options { options = next } else { persist() }
        }
    }

    func volume(for url: URL) -> DiskInfo? {
        disks.filter { url.pathComponents.starts(with: $0.url.pathComponents) }
             .max { $0.url.pathComponents.count < $1.url.pathComponents.count }
    }

    func rememberGrants() {
        defaults.set(try? JSONEncoder().encode(grants), forKey: "menuGrants")
    }

    func forget(_ grant: Grant) {
        grants.removeAll { $0.id == grant.id }
        leases[grant.id.uuidString] = nil
        rememberGrants()
        refresh()
    }

    func authorize(_ root: URL? = nil, required: URL? = nil) async throws -> FolderAccess {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = root
        panel.prompt = "允许访问"
        panel.message = required.map { "请选择“\($0.path)”或它的上级文件夹，以便执行本次操作。授权会保存在「磁盘与权限」。" }
            ?? "选择要允许访问的磁盘或文件夹。授权范围包含其子目录。"
        activate()
        guard panel.runModal() == .OK, let url = panel.url else { throw CancellationError() }
        let data = try await BookmarkService.create(for: url)
        let lease = try await BookmarkService.resolve(data)
        if let required, !contains(lease.url, required) { throw MenuFailure("授权范围没有包含本次操作的目录。") }
        var grant = grants.first(where: { $0.path.path == lease.url.path }) ?? Grant(path: lease.url, data: data)
        grant.data = data
        grant.volume = volume(for: lease.url)?.id
        grants.removeAll { $0.id == grant.id }
        grants.append(grant)
        leases[grant.id.uuidString] = lease
        rememberGrants()
        refresh()
        return lease
    }

    func contains(_ base: URL, _ path: URL) -> Bool {
        path.standardizedFileURL.resolvingSymlinksInPath().pathComponents.starts(with:
            base.standardizedFileURL.resolvingSymlinksInPath().pathComponents)
    }

    func access(_ dir: URL) async throws -> FolderAccess {
        if startup { await scan?.value }
        if dir.path.hasPrefix("/Volumes/"), !disks.contains(where: { $0.url.path != "/" && dir.pathComponents.starts(with:$0.url.pathComponents) }) {
            throw MenuFailure("磁盘已断开，请重新连接并检测。")
        }
        if let existing = leases.values.first(where: { contains($0.url, dir) }) { return existing }
        if let folder = browser?.store.selected, let existing = try? await BookmarkService.resolve(folder.bookmarkData),
           contains(existing.url, dir) { return existing }
        return try await authorize(dir, required: dir)
    }

    func activate() {
        if #available(macOS 14.0, *) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps: true) }
    }

    func alert(_ text: String) {
        activate()
        let alert = NSAlert()
        alert.messageText = "QuickFolderBar"
        alert.informativeText = text
        alert.runModal()
    }

    func showSettings(_ newPage: Int? = nil) {
        if let newPage { page = newPage }
        if settingsWindow == nil {
            let view = SettingsCenterView(center: self)
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.styleMask = [.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView]
            window.title = "QuickFolderBar 设置"
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.setContentSize(NSSize(width: 820, height: 650))
            window.minSize = NSSize(width: 760, height: 570)
            window.setFrameAutosaveName("MenuSettings130")
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        refresh()
        activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func addTemplate() {
        let panel = NSOpenPanel()
        panel.title = "导入文件模板"
        panel.message = "选择空白文档、Pages、Numbers、Keynote、WPS 或其他文件。新建时将生成副本。"
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        let urls = panel.urls
        Task {
            do {
                let imported = try await Task.detached {
                    var result: [MenuEntry] = []
                    let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                              appropriateFor: nil, create: true)
                    for url in urls {
                        let started = url.startAccessingSecurityScopedResource()
                        defer { if started { url.stopAccessingSecurityScopedResource() } }
                        let id = UUID().uuidString
                        let dir = support.appendingPathComponent("FileTemplates/" + id)
                        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                        let copy = dir.appendingPathComponent(url.lastPathComponent)
                        try FileManager.default.copyItem(at: url, to: copy)
                        result.append(MenuEntry(id, url.lastPathComponent, copy))
                    }
                    return result
                }.value
                options.templates.append(contentsOf: imported)
            } catch { alert(error.localizedDescription) }
        }
    }

    func chooseApp() -> URL? {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.allowedContentTypes = [.applicationBundle]
        panel.prompt = "选择应用"
        activate()
        return panel.runModal() == .OK ? panel.url : nil
    }

    func resetMenu() {
        let prompt = NSAlert()
        prompt.messageText = "恢复默认菜单？"
        prompt.informativeText = "重置勾选、排序、固定应用和最近位置，保留书签、授权及导入的模板。"
        prompt.addButton(withTitle:"恢复默认")
        prompt.addButton(withTitle:"取消")
        guard prompt.runModal() == .alertFirstButtonReturn else { return }
        var fresh = MenuSettings()
        fresh.appearance = options.appearance
        fresh.automatic = options.automatic
        fresh.reconnect = options.reconnect
        fresh.home = options.home
        fresh.templates += options.templates.filter { $0.url != nil }
        options = fresh
        refresh()
    }

    package func receive(_ token: URL) {
        guard let request = MenuBridge.shared?.take(token), options.finder,
              !options.disabled.contains(request.action) else { return }
        perform(request)
    }
}
