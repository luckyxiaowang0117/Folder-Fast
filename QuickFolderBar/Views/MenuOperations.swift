import SwiftUI
import FolderCore

extension MenuCenter: NSSharingServiceDelegate {
    func perform(_ request: ActionRequest) {
        Task {
            do { try await execute(request) }
            catch is CancellationError {}
            catch { alert(error.localizedDescription) }
        }
    }

    private func execute(_ request: ActionRequest) async throws {
        let operation = request.action
        let dir = request.directory
        let files = request.items
        let choice = request.choice
        let urls = files.isEmpty ? [dir] : files
        if choice?.id == "manage" {
            selected = operation
            showSettings(1)
            return
        }
        if operation == .path || operation == .name {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(options.clipboard(urls, names: operation == .name), forType: .string)
            return
        }
        activate()
        if operation.usesFolder, let id = choice?.volumeID, let url = choice?.url {
            let actual = await Task.detached { DiskInfo.mounted() }.value
            guard actual.contains(where: { $0.id == id && url.pathComponents.starts(with:$0.url.pathComponents) })
            else { throw MenuFailure("目标磁盘已断开或挂载点已改变，请重新选择。") }
        }
        if operation == .favorite {
            let target = try destination(choice, title: "打开目录")
            if !NSWorkspace.shared.open(target) { throw MenuFailure("目录未连接或不可访问。") }
            return
        }
        var holds: [FolderAccess] = []
        defer { withExtendedLifetime(holds) {} }
        let parents = files.isEmpty || operation == .create ? [dir] : Array(Set(files.map { $0.deletingLastPathComponent() }))
        for path in parents { holds.append(try await access(path)) }
        switch operation {
        case .create:
            guard let entry = options.templates.first(where: { $0.id == choice?.id && $0.enabled }) else { return }
            let alert = NSAlert()
            alert.messageText = "新建\(entry.title)"
            alert.informativeText = "保存到 \(dir.path)"
            alert.addButton(withTitle: "创建")
            alert.addButton(withTitle: "取消")
            let title = entry.url?.deletingPathExtension().lastPathComponent ?? "新建\(entry.title)"
            let field = NSTextField(string: title)
            field.frame.size = NSSize(width: 320, height: 25)
            alert.accessoryView = field
            alert.window.initialFirstResponder = field
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            let name = field.stringValue
            let new = try await Task.detached { try MenuFiles.create(entry, in: dir, name: name) }.value
            browser?.reload()
            if options.openNew {
                if !NSWorkspace.shared.open(new) { NSWorkspace.shared.activateFileViewerSelecting([new]) }
            }
            else { NSWorkspace.shared.activateFileViewerSelecting([new]) }
        case .open:
            guard let app = choice?.url ?? chooseApp() else { return }
            try await NSWorkspace.shared.open(files, withApplicationAt: app, configuration: .init())
        case .share:
            guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: files)
            else { throw MenuFailure("此选择暂时无法使用隔空投送。请检查设备和共享设置。") }
            sharing = service
            shareLeases = holds
            service.delegate = self
            service.perform(withItems: files)
        case .hide, .restore:
            var targets = files
            if files.isEmpty && operation == .restore {
                let hidden = try await Task.detached { try MenuFiles.hidden(in: dir) }.value
                guard !hidden.isEmpty else { throw MenuFailure("此目录没有可恢复的隐藏项目。") }
                targets = chooseHidden(hidden)
            }
            var errors: [String] = []
            for url in targets {
                do {
                    try MenuFiles.setHidden(operation == .hide, at: url)
                    savedHidden.removeAll { $0.path == url.path }
                    if operation == .hide { savedHidden.append(url) }
                } catch { errors.append(url.lastPathComponent + " · " + error.localizedDescription) }
            }
            UserDefaults.standard.set(savedHidden.map(\.path), forKey: "hiddenItems")
            browser?.reload()
            if !errors.isEmpty { alert(errors.joined(separator: "\n")) }
        case .move, .copy:
            guard !transferring else { throw MenuFailure("请等当前传输结束后再试。") }
            let target = try destination(choice, title: operation.rawValue)
            if choice?.url == nil || choice?.id == "browse" {
                let data = try await BookmarkService.create(for: target)
                let lease = try await BookmarkService.resolve(data)
                let grant = Grant(path: lease.url, volume: volume(for: lease.url)?.id, data: data)
                if !grants.contains(where: { $0.path.path == lease.url.path }) {
                    grants.append(grant)
                    leases[grant.id.uuidString] = lease
                    rememberGrants()
                    refresh()
                }
                holds.append(lease)
            } else { holds.append(try await access(target)) }
            try await transfer(files, to: target, moving: operation == .move)
        default: break
        }
    }

    package func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
        shareLeases = []
        sharing = nil
    }
    package func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        shareLeases = []
        sharing = nil
        if (error as NSError).code != NSUserCancelledError { alert(error.localizedDescription) }
    }

    private func destination(_ entry: MenuEntry?, title: String) throws -> URL {
        if let url = entry?.url, entry?.id != "browse" { return url }
        let panel = NSOpenPanel()
        panel.directoryURL = entry?.url
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = title
        panel.message = title == "打开目录" ? "选择常用目录" : "选择目标目录。授权将保存在「磁盘与权限」。"
        guard panel.runModal() == .OK, let target = panel.url else { throw CancellationError() }
        return target
    }

    private func chooseHidden(_ items: [URL]) -> [URL] {
        let choices = items.sorted { a,b in savedHidden.contains(a) && !savedHidden.contains(b) }
        let alert = NSAlert()
        alert.messageText = "取消隐藏"
        alert.informativeText = "仅勾选要恢复的文件。带星号的项目曾由 QuickFolderBar 隐藏。"
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 360, height: min(220, 28 * choices.count)))
        scroll.hasVerticalScroller = true
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        let buttons = choices.map { url in
            let button = NSButton(checkboxWithTitle: (savedHidden.contains(url) ? "★ " : "") + url.lastPathComponent, target: nil, action: nil)
            button.toolTip = url.path
            stack.addArrangedSubview(button)
            return button
        }
        stack.frame.size = stack.fittingSize
        scroll.documentView = stack
        scroll.contentView.scroll(to: NSPoint(x: 0, y: max(0,stack.frame.height-scroll.frame.height)))
        alert.accessoryView = scroll
        alert.addButton(withTitle: "恢复选中项")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return [] }
        return choices.indices.filter { buttons[$0].state == .on }.map { choices[$0] }
    }

    private func conflict(_ file: URL, saved: inout Conflict?) -> Conflict {
        if let saved { return saved }
        let dialog = NSAlert()
        dialog.messageText = "目标位置已有“\(file.lastPathComponent)”"
        dialog.informativeText = "替换将覆盖目标文件。文件夹仅支持保留两者或跳过。"
        for name in ["保留两者", "跳过", "替换", "取消"] { dialog.addButton(withTitle: name) }
        dialog.buttons[2].hasDestructiveAction = true
        dialog.buttons[2].isEnabled = !file.hasDirectoryPath
        dialog.showsSuppressionButton = true
        dialog.suppressionButton?.title = "对后续冲突执行相同操作"
        let index = dialog.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        let value = [Conflict.keep,.skip,.replace,.cancel].enumerated().first(where: { $0.offset == index })?.element ?? .cancel
        if dialog.suppressionButton?.state == .on { saved = value }
        return value
    }

    private func transfer(_ files: [URL], to target: URL, moving: Bool) async throws {
        guard !transferring else { throw MenuFailure("已有传输正在进行。") }
        transferring = true
        let status = TransferStatus()
        let controller = NSHostingController(rootView: TransferView(status: status))
        let window = NSWindow(contentViewController: controller)
        window.styleMask = [.titled]
        window.title = moving ? "正在移动" : "正在拷贝"
        window.center()
        window.makeKeyAndOrderFront(nil)
        progressWindow = window
        defer {
            window.orderOut(nil)
            progressWindow = nil
            transferring = false
            browser?.reload()
        }
        var saved: Conflict?
        var issues = [String]()
        var completed = false
        for (i,file) in files.enumerated() {
            if status.cancelled { break }
            let progress = Progress(totalUnitCount: -1)
            status.progress = progress
            status.title = "\(i+1) / \(files.count)   \(file.lastPathComponent)"
            let duplicate = target.appendingPathComponent(file.lastPathComponent)
            let strategy = MenuFiles.exists(duplicate) ? conflict(file, saved: &saved) : .keep
            do {
                if try await Task.detached(operation: {
                    try SafeTransfer.run(file, to: target, move: moving, conflict: strategy, progress: progress)
                }).value != nil { completed = true }
            } catch is CancellationError { break }
            catch { issues.append(file.lastPathComponent + " · " + error.localizedDescription) }
        }
        if completed {
            var recent = options.recent.filter { $0.url?.path != target.path }
            recent.insert(MenuEntry(UUID().uuidString,"最近 · " + target.lastPathComponent, target,volumeID:volume(for:target)?.id),at:0)
            options.recent = Array(recent.prefix(5))
        }
        if !issues.isEmpty { throw MenuFailure(issues.joined(separator: "\n")) }
    }
}

@MainActor private final class TransferStatus: ObservableObject {
    @Published var title = ""
    @Published var progress = Progress(totalUnitCount: -1)
    @Published var cancelled = false
}

private struct TransferView: View {
    @ObservedObject var status: TransferStatus
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(status.title).lineLimit(1).truncationMode(.middle)
            TimelineView(.periodic(from: .now, by: 0.2)) { _ in
                let value = status.progress.fractionCompleted
                ProgressView(value: status.progress.totalUnitCount <= 0 ? nil : value)
                Text(status.cancelled ? "正在取消…" : status.progress.totalUnitCount <= 0 ? "正在检查项目…" :
                     (value < 0.5 ? "正在传输" : "正在校验") + " · " + value.formatted(.percent))
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("取消") {
                    status.cancelled = true
                    status.progress.cancel()
                }.disabled(status.cancelled)
            }
        }.padding(22).frame(width: 380)
    }
}
