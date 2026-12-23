import AppKit
import UniformTypeIdentifiers

package enum MenuAction: String, Codable, CaseIterable, Identifiable, Sendable {
    case create = "新建文件", open = "其他应用打开", favorite = "常用目录", share = "隔空投送"
    case path = "拷贝路径", name = "拷贝名称", hide = "隐藏选中文件", restore = "取消隐藏"
    case copy = "拷贝到", move = "移动到"
    package var id: String { rawValue }
    package var usesFolder: Bool { self == .favorite || self == .copy || self == .move }
    package var symbol: String {
        switch self {
        case .create: "doc.badge.plus"
        case .open: "app.dashed"
        case .favorite: "folder.badge.heart"
        case .share: "airplayaudio"
        case .path: "link"
        case .name: "character.cursor.ibeam"
        case .hide: "eye.slash"
        case .restore: "eye"
        case .copy: "doc.on.doc"
        case .move: "arrow.right.square"
        }
    }
}

package struct MenuEntry: Identifiable, Codable, Equatable, Sendable {
    package var id: String
    package var title: String
    package var url: URL?
    package var enabled: Bool
    package var online: Bool
    package var volumeID: String?
    package var browse: Self {
        var entry = self
        entry.id = "browse"
        entry.title = "选择子目录…"
        return entry
    }
    package init(_ id: String, _ title: String, _ url: URL? = nil, enabled: Bool = true, online: Bool = true, volumeID: String? = nil) {
        self.volumeID = volumeID
        self.id = id; self.title = title; self.url = url; self.enabled = enabled; self.online = online
    }
}

package enum Appearance: String, Codable, CaseIterable, Sendable {
    case light = "浅色", dark = "深色", auto = "跟随系统"
}

package enum PathStyle: String, Codable, CaseIterable, Sendable {
    case plain = "完整路径", shell = "终端转义路径", file = "文件 URL"
}

package struct MenuSettings: Codable, Equatable, Sendable {
    package var finder = true, panel = true, icons = true, automatic = true, reconnect = true
    package var showDisabled = false, includeExtension = true, openNew = false
    package var appearance = Appearance.auto
    package var pathStyle = PathStyle.plain
    package var order = MenuAction.allCases
    package var disabled: Set<MenuAction> = []
    package var templates = [
        MenuEntry("txt","TXT 文本"), MenuEntry("md","Markdown"), MenuEntry("docx","Word 文档"),
        MenuEntry("xlsx","Excel 表格"), MenuEntry("pptx","PowerPoint 演示文稿"), MenuEntry("rtf","RTF 文本"),
        MenuEntry("html","HTML"), MenuEntry("css","CSS"), MenuEntry("js","JavaScript"),
        MenuEntry("py","Python"), MenuEntry("swift","Swift"), MenuEntry("json","JSON"), MenuEntry("xml","XML")
    ]
    package var favorites: [MenuEntry] = []
    package var apps: [MenuEntry] = []
    package var recent: [MenuEntry] = []
    package var roots: [URL] = []
    package var disks: [MenuEntry] = []
    package var home: URL?
    package init() {}

    package func clipboard(_ urls: [URL], names: Bool) -> String {
        urls.map { url in
            if names {
                return includeExtension || url.hasDirectoryPath ? url.lastPathComponent :
                    url.deletingPathExtension().lastPathComponent
            }
            switch pathStyle {
            case .file: return url.absoluteString
            case .plain: return url.path
            case .shell: return "'" + url.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
            }
        }.joined(separator: "\n")
    }

    package func covers(_ directory: URL) -> Bool {
        guard finder else { return false }
        if automatic || !directory.path.hasPrefix("/Volumes/") { return true }
        return roots.contains { $0.path != "/" && directory.pathComponents.starts(with: $0.pathComponents) }
    }

    package func available(_ action: MenuAction, selection: [URL], readOnly: Bool, hidden: Bool) -> Bool {
        switch action {
        case .path, .name, .favorite: return true
        case .create: return !readOnly && selection.count <= 1
        case .restore: return !readOnly && (hidden || selection.isEmpty)
        case .hide: return !readOnly && !selection.isEmpty && !hidden
        case .move: return !readOnly && !selection.isEmpty
        case .open, .copy, .share: return !selection.isEmpty
        }
    }

    package func choices(_ action: MenuAction, selection: [URL]) -> [MenuEntry] {
        switch action {
        case .create: return templates.filter(\.enabled) + [MenuEntry("manage","管理模板…")]
        case .open:
            var entries = apps.filter(\.enabled)
            if let first = selection.first {
                let workspace = NSWorkspace.shared
                func handlers(_ file: URL) -> [URL] {
                    let matches = workspace.urlsForApplications(toOpen: file)
                    if matches.isEmpty, let type = UTType(filenameExtension: file.pathExtension) {
                        return workspace.urlsForApplications(toOpen: type)
                    }
                    return matches
                }
                let preferred = workspace.urlForApplication(toOpen: first) ??
                    UTType(filenameExtension:first.pathExtension).flatMap { workspace.urlForApplication(toOpen:$0) }
                var compatible = handlers(first)
                for ext in Set(selection.dropFirst().map(\.pathExtension)) where ext != first.pathExtension || ext.isEmpty {
                    if let sample = selection.dropFirst().first(where: { $0.pathExtension == ext }) {
                        let others = Set(handlers(sample))
                        compatible.removeAll { !others.contains($0) }
                    }
                }
                if selection.count > 1 {
                    entries.removeAll { entry in !compatible.contains(where: { $0.path == entry.url?.path }) }
                }
                if let index = entries.firstIndex(where: { $0.url?.path == preferred?.path }) {
                    var pinned = entries.remove(at: index)
                    pinned.title += "（默认）"
                    entries.insert(pinned, at: 0)
                }
                for url in compatible where !apps.contains(where: { $0.url == url }) {
                    let label = url.deletingPathExtension().lastPathComponent
                    let entry = MenuEntry(url.path, label + (preferred == url ? "（默认）" : ""), url)
                    if preferred == url { entries.insert(entry, at: 0) } else { entries.append(entry) }
                }
            }
            return entries + [MenuEntry("other","选择其他应用…")]
        case .favorite, .copy, .move:
            var entries = favorites.filter(\.enabled)
            var seen = Set(entries.compactMap { $0.url?.path })
            for entry in disks + (action == .favorite ? [] : recent) {
                if let url = entry.url, seen.insert(url.path).inserted { entries.append(entry) }
            }
            if action == .favorite { entries.append(MenuEntry("manage","管理常用目录…")) }
            entries.append(MenuEntry("other","其他位置…"))
            return entries
        default: return []
        }
    }
}

package struct ActionRequest: Codable, Sendable {
    package let action: MenuAction
    package let directory: URL
    package let items: [URL]
    package let choice: MenuEntry?
    package let date: Date
    package init(_ action: MenuAction, _ directory: URL, _ items: [URL], _ choice: MenuEntry? = nil) {
        self.action = action; self.directory = directory; self.items = items; self.choice = choice
        date = Date()
    }
}

package struct MenuBridge: Sendable {
    package static let shared: MenuBridge? = {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "QFBGroup") as? String,
              let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { return nil }
        return MenuBridge(root: root.appendingPathComponent("Menu", isDirectory: true))
    }()
    package let root: URL
    package init(root: URL) { self.root = root }
    private var config: URL { root.appendingPathComponent("settings.json") }
    package func read() -> MenuSettings? {
        guard let data = try? Data(contentsOf: config) else { return nil }
        return try? JSONDecoder().decode(MenuSettings.self, from: data)
    }
    package func save(_ settings: MenuSettings) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try JSONEncoder().encode(settings).write(to: config, options: .atomic)
    }
    // No file paths or commands in public URLs. Only the two signed processes share the inbox.
    package func send(_ request: ActionRequest) throws -> URL {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let id = UUID().uuidString
        try JSONEncoder().encode(request).write(to: root.appendingPathComponent(id), options: .atomic)
        return URL(string: "quickfolderbar://menu/" + id)!
    }
    package func take(_ token: URL) -> ActionRequest? {
        guard token.scheme == "quickfolderbar", token.host == "menu",
              let id = UUID(uuidString: token.lastPathComponent) else { return nil }
        let file = root.appendingPathComponent(id.uuidString)
        guard let data = try? Data(contentsOf: file), (try? FileManager.default.removeItem(at: file)) != nil,
              let request = try? JSONDecoder().decode(ActionRequest.self, from: data),
              abs(request.date.timeIntervalSinceNow) < 120, request.directory.isFileURL,
              request.items.allSatisfy(\.isFileURL), request.choice?.url?.isFileURL != false else { return nil }
        return request
    }
}

package struct DiskInfo: Sendable, Identifiable, Equatable {
    package let url: URL
    package let id: String
    package let title: String
    package let format: String
    package let external: Bool
    package let readOnly: Bool
    package let local: Bool

    package static func mounted() -> [Self] {
        let keys: Set<URLResourceKey> = [.volumeIsInternalKey, .volumeIsReadOnlyKey, .volumeUUIDStringKey,
            .volumeNameKey, .volumeLocalizedFormatDescriptionKey, .volumeIsLocalKey]
        let visible = Set((FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil,
            options: .skipHiddenVolumes) ?? []).map(\.path))
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys), options: []) ?? []
        return urls.compactMap { url in
            let values = try? url.resourceValues(forKeys: keys)
            // Keep locally connected external media even when mounted with nobrowse.
            // Never advertise hidden internal recovery volumes or the system's autofs mounts.
            let mounted = url.path.hasPrefix("/Volumes/") && !url.lastPathComponent.hasPrefix(".")
            let externalLocal = values?.volumeIsInternal == false && values?.volumeIsLocal == true
            guard url.path == "/" || (mounted && (visible.contains(url.path) || externalLocal)) ||
                (visible.contains(url.path) && values?.volumeIsLocal == false) else { return nil }
            return Self(url: url, id: values?.volumeUUIDString ?? url.path, title: values?.volumeName ?? url.lastPathComponent,
                        format: values?.volumeLocalizedFormatDescription ?? "磁盘",
                        external: values?.volumeIsInternal != true, readOnly: values?.volumeIsReadOnly == true,
                        local: values?.volumeIsLocal != false)
        }
    }

    package static func monitored(_ settings: MenuSettings, disks: [Self]) -> Set<URL> {
        guard settings.finder else { return [] }
        var roots = Set(settings.roots)
        if let home = settings.home { roots.insert(home) }
        for disk in disks where disk.url.path == "/" || settings.automatic || !disk.external {
            roots.insert(disk.url)
        }
        return roots
    }
}
