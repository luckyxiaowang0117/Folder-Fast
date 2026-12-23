import FinderSync
import AppKit
import OSLog

@objc(QuickFolderBarFinder)
final class FinderExtension: FIFinderSync {
    private let log = Logger(subsystem: "local.quickfolderbar.QuickFolderBar", category: "FinderMenu")
    // Finder sends a reconstructed NSMenuItem. Its representedObject and instance identity
    // don't survive that trip. Tags are unique across recent menus, including all submenus.
    private var nextTag = 1
    private var recentMenus = [[Int: ActionRequest]]()
    private var settings = MenuSettings()
    private var disks = [DiskInfo]()
    private var watcher: DispatchSourceFileSystemObject?
    private var refreshTask: DispatchWorkItem?

    override init() {
        super.init()
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification,
                     NSWorkspace.didRenameVolumeNotification, NSWorkspace.didWakeNotification] {
            workspace.addObserver(self, selector: #selector(schedule), name: name, object: nil)
        }
        if let bridge = MenuBridge.shared {
            try? FileManager.default.createDirectory(at: bridge.root, withIntermediateDirectories: true)
            let fd = Darwin.open(bridge.root.path, O_EVTONLY)
            if fd >= 0 {
                let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
                source.setEventHandler { [weak self] in self?.schedule() }
                source.setCancelHandler { close(fd) }
                source.resume()
                watcher = source
            }
        }
        update()
    }

    deinit { watcher?.cancel() }

    @objc private func schedule() {
        refreshTask?.cancel()
        let task = DispatchWorkItem { [weak self] in self?.update() }
        refreshTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: task)
    }

    private func update() {
        settings = MenuBridge.shared?.read() ?? MenuSettings()
        disks = DiskInfo.mounted()
        let roots = DiskInfo.monitored(settings, disks: disks)
        #if !MENU_PROBE
        let controller = FIFinderSyncController.default()
        if controller.directoryURLs != roots { controller.directoryURLs = roots }
        #endif
        if settings.automatic { settings.disks = disks.map { MenuEntry($0.id, $0.title, $0.url, volumeID:$0.id) } }
    }

    override func menu(for kind: FIMenuKind) -> NSMenu? {
        guard settings.finder, kind == .contextualMenuForItems || kind == .contextualMenuForContainer else { return nil }
        let finder = FIFinderSyncController.default()
        let files = kind == .contextualMenuForItems ? finder.selectedItemURLs() ?? [] : []
        guard let dir = files.first?.deletingLastPathComponent() ?? finder.targetedURL(),
              kind != .contextualMenuForItems || !files.isEmpty else { return nil }
        guard settings.covers(dir) else { return nil }
        return makeMenu(dir, files)
    }

    func makeMenu(_ dir: URL, _ files: [URL]) -> NSMenu {
        var actions: [Int: ActionRequest] = [:]
        func bind(_ item: NSMenuItem, _ request: ActionRequest) {
            item.target = self
            item.tag = nextTag
            actions[nextTag] = request
            nextTag = nextTag == Int(Int32.max) ? 1 : nextTag + 1
        }
        let menu = NSMenu()
        menu.autoenablesItems = false
        let volume = disks.filter { dir.pathComponents.starts(with: $0.url.pathComponents) }
            .max { $0.url.pathComponents.count < $1.url.pathComponents.count }
        let hidden = files.first.flatMap { try? $0.resourceValues(forKeys: [.isHiddenKey]).isHidden } == true
        for action in settings.order where !settings.disabled.contains(action) {
            let enabled = settings.available(action, selection: files, readOnly: volume?.readOnly == true, hidden: hidden)
            if !enabled && !settings.showDisabled { continue }
            let title = action.rawValue + (files.count > 1 && [.path,.name,.move,.copy,.hide].contains(action) ? "（\(files.count) 项）" : "")
            let row = NSMenuItem(title: title, action: #selector(performAction(_:)), keyEquivalent: "")
            if settings.icons { row.image = NSImage(systemSymbolName: action.symbol, accessibilityDescription: nil) }
            let choices = settings.choices(action, selection: files)
            if !choices.isEmpty {
                let submenu = NSMenu()
                submenu.autoenablesItems = false
                for entry in choices {
                    let child = NSMenuItem(title: entry.title + (entry.online ? "" : " · 未连接"),
                                           action: #selector(performAction(_:)), keyEquivalent: "")
                    child.isEnabled = entry.online
                    if action.usesFolder, entry.online, entry.url != nil {
                        let nested = NSMenu()
                        nested.autoenablesItems = false
                        for destination in [entry,entry.browse] {
                            let current = action == .favorite ? "打开此目录" : action.rawValue + "此处"
                            let button = NSMenuItem(title: destination.id == "browse" ? destination.title : current,
                                                    action: #selector(performAction(_:)), keyEquivalent: "")
                            if enabled { bind(button, ActionRequest(action, dir, files, destination)) }
                            nested.addItem(button)
                        }
                        child.submenu = nested
                    } else if enabled && entry.online {
                        bind(child, ActionRequest(action, dir, files, entry))
                    }
                    submenu.addItem(child)
                }
                row.submenu = submenu
            } else if enabled {
                bind(row, ActionRequest(action, dir, files))
            }
            row.isEnabled = enabled
            menu.addItem(row)
        }
        recentMenus.append(actions)
        if recentMenus.count > 4 { recentMenus.removeFirst() }
        return menu
    }

    func resolve(_ sender: NSMenuItem) -> ActionRequest? {
        guard sender.tag > 0 else { return nil }
        for actions in recentMenus.reversed() {
            if let request = actions[sender.tag], settings.covers(request.directory),
               !settings.disabled.contains(request.action) { return request }
        }
        return nil
    }

    @objc private func performAction(_ sender: NSMenuItem) {
        guard let request = resolve(sender) else {
            log.error("Unrecognized or expired menu tag: \(sender.tag, privacy: .public)")
            NSSound.beep()
            return
        }
        log.info("Received action \(request.action.rawValue, privacy: .public), tag \(sender.tag, privacy: .public)")
        if request.action == .name || request.action == .path {
            let urls = request.items.isEmpty ? [request.directory] : request.items
            let board = NSPasteboard.general
            board.clearContents()
            if !board.setString(settings.clipboard(urls, names: request.action == .name), forType: .string) {
                log.error("Pasteboard refused the menu operation")
                NSSound.beep()
            }
            return
        }
        guard let bridge = MenuBridge.shared, let token = try? bridge.send(request) else {
            log.error("Could not submit the menu request")
            NSSound.beep()
            return
        }
        let host = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        NSWorkspace.shared.open([token], withApplicationAt: host, configuration: .init()) { [log] _, error in
            if let error {
                log.error("Host launch failed: \((error as NSError).code, privacy: .public)")
                _ = bridge.take(token)
                NSSound.beep()
            }
        }
    }
}
