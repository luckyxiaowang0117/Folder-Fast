import SwiftUI
import FolderCore
import FinderSync

package struct SettingsCenterView: View {
    @ObservedObject var center: MenuCenter
    private let pages = ["通用", "右键菜单", "磁盘与权限", "关于"]
    private let symbols = ["gearshape.fill","menubar.rectangle","externaldrive.fill","info.circle.fill"]
    private let colors: [Color] = [.gray,.pink,.teal,.indigo]
    package init(center: MenuCenter, page: Int? = nil) {
        self.center = center
        if let page { center.page = page }
    }
    package var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading,spacing: 4) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 54,height: 54)
                    .padding(.leading, 8).padding(.top, 40)
                Text("QuickFolderBar").font(.system(size: 20,weight: .bold))
                    .padding(.leading, 12).padding(.bottom, 22)
                ForEach(pages.indices, id: \.self) { i in
                    Button { center.page = i } label: {
                        HStack(spacing: 9) {
                            Image(systemName: symbols[i]).font(.system(size: 13,weight:.medium))
                                .frame(width: 24,height: 24).foregroundStyle(.white)
                                .background(colors[i].gradient,in: RoundedRectangle(cornerRadius: 6))
                            Text(pages[i]).font(.system(size: 14,weight: .medium))
                            Spacer()
                        }
                        .padding(.horizontal,9).frame(height: 37)
                        .foregroundStyle(i == center.page ? Color.white : Color.primary)
                        .background(i == center.page ? Color.accentColor : .clear,in: RoundedRectangle(cornerRadius: 9))
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                Spacer()
                Text("版本 " + version).font(.caption).foregroundStyle(.secondary).padding(14)
            }
            .padding(.horizontal,12).frame(width:190).background(.thinMaterial)
            Divider()
            VStack(alignment: .leading,spacing:18) {
                Text(pages[center.page]).font(.system(size:22, weight:.bold))
                switch center.page {
                case 1: MenuPreferences(center:center)
                case 2: VolumePreferences(center:center)
                case 3:
                    VStack(spacing: 12) {
                        Spacer()
                        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width:110,height:110)
                        Text("QuickFolderBar").font(.title.bold())
                        Text("版本 " + version).foregroundStyle(.secondary)
                        Text("菜单栏文件夹与访达快捷操作").foregroundStyle(.secondary)
                        Spacer()
                    }.frame(maxWidth:.infinity)
                default: GeneralSettings(center:center, login:center.login)
                }
            }
            .padding(.horizontal,24).padding(.top,35).padding(.bottom,22)
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            .background(Color(nsColor:.windowBackgroundColor))
        }.frame(minWidth:760,minHeight:570).ignoresSafeArea()
    }

    private var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }
}

private extension View {
    func card() -> some View {
        self.padding(15).frame(maxWidth:.infinity,alignment:.leading)
            .background(Color.primary.opacity(0.033),in: RoundedRectangle(cornerRadius:12))
            .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(.primary.opacity(0.09)))
    }
    func settingSwitch() -> some View {
        self.toggleStyle(.switch).controlSize(.small).frame(maxWidth:.infinity,alignment:.leading)
    }
}

private struct GeneralSettings: View {
    @ObservedObject var center: MenuCenter
    @ObservedObject var login: LaunchAtLoginService
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            Text("外观").font(.headline)
            HStack(spacing:18) {
                ForEach(Appearance.allCases,id:\.self) { mode in
                    Button { center.options.appearance = mode } label: {
                        VStack(spacing:10) {
                            HStack(spacing:0) {
                                sample(mode == .dark)
                                sample(mode != .light)
                            }.frame(height:88).clipShape(RoundedRectangle(cornerRadius:10))
                                .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(
                                    center.options.appearance == mode ? Color.accentColor : .primary.opacity(0.12),
                                    lineWidth: center.options.appearance == mode ? 3 : 1))
                            HStack(spacing: 5) {
                                Image(systemName: center.options.appearance == mode ? "largecircle.fill.circle" : "circle")
                                    .foregroundStyle(center.options.appearance == mode ? Color.accentColor : .secondary)
                                Text(mode.rawValue)
                            }
                        }
                    }.buttonStyle(.plain)
                }
            }
            Text("仅改变 QuickFolderBar 的外观。访达菜单跟随 macOS。")
                .font(.callout).foregroundStyle(.secondary).padding(.top,4)
        }.card()
        VStack(alignment:.leading,spacing:9) {
            Toggle(isOn: Binding(get: { login.enabled }, set: { value in
                Task { do { try await login.setEnabled(value) } catch { center.alert(error.localizedDescription) } }
            })) { HStack { Text("登录时自动启动 QuickFolderBar"); Spacer() } }
                .settingSwitch().disabled(login.changing)
            if login.needsApproval {
                HStack {
                    Text("等待系统批准").foregroundStyle(.orange)
                    Button("前往系统设置",action:login.openSettings).buttonStyle(.link)
                }
            } else {
                Text("登录 Mac 后在菜单栏运行，不自动打开文件夹窗口。").font(.callout).foregroundStyle(.secondary)
            }
        }.card()
        Spacer(minLength:0)
    }

    private func sample(_ dark: Bool) -> some View {
        ZStack {
            LinearGradient(colors:dark ? [.indigo,.black] : [.cyan.opacity(0.65),.blue],startPoint:.top,endPoint:.bottomTrailing)
            VStack(spacing:6) {
                Capsule().fill(.blue).frame(height:6)
                ForEach(0..<2,id:\.self) { _ in Capsule().fill(dark ? .white.opacity(0.36) : .black.opacity(0.2)).frame(height:4) }
            }.padding(9).background(dark ? Color.black.opacity(0.65) : Color.white.opacity(0.9),in:RoundedRectangle(cornerRadius:7))
                .padding(.horizontal,6)
        }
    }
}

private struct MenuPreferences: View {
    @ObservedObject var center: MenuCenter
    @ViewState private var chosen: String?
    private var selection: MenuAction { center.selected }
    private var items: Binding<[MenuEntry]>? {
        switch selection {
        case .create: return $center.options.templates
        case .open: return $center.options.apps
        case .favorite: return $center.options.favorites
        default: return nil
        }
    }
    private var removable: Bool {
        guard let entry = items?.wrappedValue.first(where: { $0.id == chosen }) else { return false }
        return selection == .open || (selection == .create && entry.url != nil)
    }

    var body: some View {
        VStack(spacing:9) {
            HStack {
                Toggle("启用访达右键菜单",isOn:$center.options.finder).settingSwitch()
                HStack(spacing:5) {
                    Circle().fill(center.finderEnabled && center.options.finder ? .green : .orange).frame(width:7,height:7)
                    Text(!center.options.finder ? "已关闭" : center.finderEnabled ? "系统已启用" : "等待系统启用")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("管理扩展…") { FIFinderSyncController.showExtensionManagementInterface() }.controlSize(.small)
                }
            }
            Divider()
            HStack {
                Toggle("显示右键菜单图标",isOn:$center.options.icons).settingSwitch()
                Toggle("启用面板增强菜单",isOn:$center.options.panel).settingSwitch()
            }
            HStack {
                Toggle("显示不可用的菜单项",isOn:$center.options.showDisabled).settingSwitch()
                Toggle("新建后自动打开",isOn:$center.options.openNew).settingSwitch()
            }
            if let message = center.bridgeError { Text(message).font(.caption).foregroundStyle(.orange) }
        }.card()
        VStack(spacing:0) {
            VStack(alignment:.leading,spacing:4) {
                Text("自定义菜单项").font(.headline)
                Text("勾选要显示的操作，拖动右侧手柄调整顺序。").font(.callout).foregroundStyle(.secondary)
            }.padding(13).frame(maxWidth:.infinity,alignment:.leading)
            Divider()
            HStack(spacing:0) {
                VStack(spacing:0) {
                    header("菜单项")
                    ScrollView {
                        VStack(spacing:0) {
                            ForEach(center.options.order) { action in
                                HStack(spacing:8) {
                                    Toggle("",isOn:Binding(get: { !center.options.disabled.contains(action) },set: { enabled in
                                        if enabled { center.options.disabled.remove(action) } else { center.options.disabled.insert(action) }
                                    })).labelsHidden().accessibilityLabel(action.rawValue)
                                    Image(systemName:action.symbol).frame(width:18)
                                    Text(action.rawValue).lineLimit(1)
                                    Spacer(minLength:2)
                                    if [.create,.open,.favorite].contains(action) { Image(systemName:"chevron.right").font(.caption) }
                                    Image(systemName:"line.3.horizontal").frame(width:18,height:24).draggable("action:" + action.id)
                                }
                                .padding(.horizontal,12).frame(height:32).contentShape(Rectangle())
                                .foregroundStyle(action == selection ? Color.white : .primary)
                                .background(action == selection ? Color.accentColor : Color.clear)
                                .onTapGesture { center.selected = action; chosen = nil }
                                .dropDestination(for:String.self) { strings,_ in
                                    guard let key = strings.first, let from = center.options.order.firstIndex(where: { "action:" + $0.id == key }),
                                          let to = center.options.order.firstIndex(of:action) else { return false }
                                    center.options.order.move(fromOffsets:IndexSet(integer:from),toOffset:to > from ? to+1 : to)
                                    return true
                                }
                            }
                        }
                    }
                }.frame(maxWidth:.infinity)
                Divider()
                VStack(spacing:0) {
                    header("子菜单项")
                    if let items {
                        ScrollView {
                            VStack(spacing:0) {
                                ForEach(items.wrappedValue) { entry in
                                    HStack(spacing:8) {
                                        Toggle("",isOn:Binding(get: { entry.enabled },set: { value in
                                            var copy = items.wrappedValue
                                            if let i = copy.firstIndex(where: { $0.id == entry.id }) {
                                                copy[i].enabled = value
                                                items.wrappedValue = copy
                                            }
                                        })).labelsHidden().accessibilityLabel(entry.title)
                                        Image(systemName: selection == .create ? "doc" : selection == .favorite ? "folder" : "app")
                                            .foregroundStyle(entry.online ? Color.accentColor : Color.secondary)
                                        Text(entry.title).lineLimit(1).truncationMode(.middle)
                                        Spacer(minLength:2)
                                        Image(systemName:"line.3.horizontal").frame(width:20,height:24).draggable("entry:" + entry.id)
                                    }
                                    .padding(.horizontal,12).frame(height:32).contentShape(Rectangle())
                                    .background(chosen == entry.id ? Color.accentColor.opacity(0.14) : .clear)
                                    .onTapGesture { chosen = entry.id }
                                    .dropDestination(for:String.self) { strings,_ in
                                        var list = items.wrappedValue
                                        guard let key = strings.first, let from = list.firstIndex(where: { "entry:" + $0.id == key }),
                                              let to = list.firstIndex(of:entry) else { return false }
                                        list.move(fromOffsets:IndexSet(integer:from),toOffset:to > from ? to+1 : to)
                                        items.wrappedValue = list
                                        return true
                                    }
                                }
                                if selection == .open { hint("点 ＋ 固定应用。其他兼容应用会根据文件类型自动列出。") }
                                if selection == .create { hint("点 ＋ 导入 iWork、WPS 或个人模板。") }
                                if selection == .favorite { hint("同步面板书签。点 ＋ 添加文件夹，取消勾选可仅在右键菜单中隐藏。") }
                            }
                        }
                    } else {
                        Spacer()
                        detail
                        Spacer()
                    }
                }.frame(maxWidth:.infinity)
            }
            Divider()
            HStack(spacing:14) {
                Button { center.resetMenu() } label: { Image(systemName:"arrow.counterclockwise") }.help("恢复默认菜单，保留导入的模板")
                Spacer()
                Button(action:add) { Image(systemName:"plus") }.disabled(items == nil).help("添加子菜单项")
                Button(action:remove) { Image(systemName:"minus") }.disabled(!removable).help("移除所选模板或固定应用")
            }.padding(.horizontal,15).frame(height:36).buttonStyle(.plain)
        }
        .background(Color.primary.opacity(0.025),in:RoundedRectangle(cornerRadius:12))
        .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(.primary.opacity(0.1)))
    }

    private func header(_ title: String) -> some View {
        VStack(spacing:0) {
            Text(title).font(.headline).frame(maxWidth:.infinity).frame(height:31).background(.primary.opacity(0.045))
            Divider()
        }
    }
    private func hint(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.leading).padding(14)
    }
    @ViewBuilder private var detail: some View {
        switch selection {
        case .path:
            Picker("路径格式", selection:$center.options.pathStyle) {
                ForEach(PathStyle.allCases,id:\.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.radioGroup).padding()
        case .name: Toggle("包含文件扩展名",isOn:$center.options.includeExtension)
        case .copy,.move:
            hint("使用常用目录、已连接磁盘和最近 5 个目标。选「其他位置…」可逐级选择文件夹。")
            Button("清空最近位置") { center.options.recent = [] }.disabled(center.options.recent.isEmpty)
        case .restore: hint("在文件夹空白处选择「取消隐藏」，即可勾选要恢复的文件。")
        default: hint("无子菜单项")
        }
    }
    private func add() {
        switch selection {
        case .create: center.addTemplate()
        case .open:
            if let url = center.chooseApp(), !center.options.apps.contains(where: { $0.url == url }) {
                center.options.apps.append(MenuEntry(UUID().uuidString,url.deletingPathExtension().lastPathComponent,url))
            }
        case .favorite: center.browser?.chooseFolder()
        default: break
        }
    }
    private func remove() {
        guard removable, let chosen else { return }
        if selection == .create, let entry = center.options.templates.first(where: { $0.id == chosen }), let url = entry.url,
           url.deletingLastPathComponent().lastPathComponent == entry.id,
           url.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent == "FileTemplates" {
            do { try FileManager.default.removeItem(at: url) }
            catch { center.alert(error.localizedDescription); return }
        }
        items?.wrappedValue.removeAll { $0.id == chosen }
        self.chosen = nil
    }
}

private struct VolumePreferences: View {
    @ObservedObject var center: MenuCenter
    var body: some View {
        VStack(spacing:9) {
            Toggle(isOn:$center.options.automatic) { HStack { Text("自动识别外置硬盘"); Spacer() } }.settingSwitch()
            Divider()
            Toggle(isOn:$center.options.reconnect) { HStack { Text("重新连接时恢复已授权目录"); Spacer() } }.settingSwitch()
        }.card()
        Text("磁盘与文件夹").font(.headline)
        ScrollView {
            VStack(spacing:12) {
                ForEach(center.disks) { disk in
                    let leases = center.leases.values.filter { center.volume(for: $0.url)?.id == disk.id }
                    let complete = leases.contains { $0.url.path == disk.url.path }
                    VStack(alignment:.leading,spacing:10) {
                        HStack(spacing:12) {
                            Image(systemName: disk.local ? (disk.external ? "externaldrive" : "internaldrive") : "network")
                                .font(.system(size:26)).foregroundStyle(.secondary).frame(width:36)
                            VStack(alignment:.leading,spacing:4) {
                                Text(disk.title).font(.headline)
                                Text(disk.format + " · " + (!disk.local ? "网络" : disk.external ? "外置" : "内置") + " · " + disk.url.path)
                                    .lineLimit(1).truncationMode(.middle).font(.caption).foregroundStyle(.secondary)
                                HStack(spacing:5) {
                                    Circle().fill(disk.readOnly || leases.isEmpty ? Color.orange : Color.green).frame(width:7,height:7)
                                    Text(disk.readOnly ? "只读" : complete ? "已授权磁盘" : leases.isEmpty ? "可按需授权" : "已授权 \(leases.count) 个目录")
                                }.font(.caption)
                            }
                            Spacer()
                            Button("授权访问…") { authorize(disk.url) }
                        }
                        ForEach(center.grants.filter { $0.volume == disk.id }) { grant in grantRow(grant) }
                    }.card()
                }
                ForEach(center.grants.filter { grant in !center.disks.contains { $0.id == grant.volume } }) { grant in
                    grantRow(grant).card()
                }
                Text("书签授权由面板管理。只需授权要操作的目录，系统仍可能限制部分位置。")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        HStack {
            Button { authorize(nil) } label: { Label("添加授权目录",systemImage:"plus") }
            Spacer()
            Button("重新检测磁盘",action:center.refresh)
        }
    }

    private func grantRow(_ grant: Grant) -> some View {
        HStack {
            Image(systemName:"folder")
            Text(grant.path.path).lineLimit(1).truncationMode(.middle).help(grant.path.path)
            Spacer()
            if center.leases[grant.id.uuidString] == nil {
                Text("未连接或授权失效").foregroundStyle(.orange)
            }
            Button("移除授权") { center.forget(grant) }.buttonStyle(.link)
        }.font(.callout)
    }
    private func authorize(_ url: URL?) {
        Task {
            do { _ = try await center.authorize(url) }
            catch is CancellationError {}
            catch { center.alert(error.localizedDescription) }
        }
    }
}
