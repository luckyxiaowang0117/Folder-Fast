import SwiftUI
import UniformTypeIdentifiers
import FolderCore

package struct PopoverContentView: View {
    @ObservedObject var browser: BrowserViewModel
    @ObservedObject var store: FolderStore
    @ViewState private var dropTargeted = false
    @ViewState private var pendingTrash: [FileItem]?
    @ViewState private var preview: FileItem?

    @ViewState private var bookmarks: Bool
    @ViewState private var about = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    package init(browser: BrowserViewModel, store: FolderStore, showBookmarks: Bool = false) {
        _bookmarks = ViewState(initialValue: showBookmarks)
        self.browser = browser
        self.store = store
    }

    package var body: some View {
        VStack(spacing: 0) {
            FolderTabsBar(browser: browser, store: store, showBookmarks: { bookmarks.toggle() },
                          showAbout: { about = true })
            if !store.folders.isEmpty {
                SearchAndToolbarView(browser: browser, store: store)
                if browser.searching && !browser.unavailable {
                    SearchFilterBar(search: browser.search)
                }
            }
            Divider()
            if let message = browser.message {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text(message).font(.caption).lineLimit(3).help(message)
                    Spacer(minLength: 0)
                    IconButton(symbol: "xmark", title: "关闭", action: { browser.message = nil })
                }
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(.orange.opacity(0.09))
            }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .fileInteraction(browser, enabled: browser.canUseDirectory && !bookmarks && !about && pendingTrash == nil && preview == nil)
                .contextMenu {
                    if browser.canUseDirectory, let dir = browser.directory {
                        EnhancedMenu(directory: dir, selection: [])
                    }
                }
                .overlay { if dropTargeted && browser.canUseDirectory { dropHint } }
                .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { browser.receive($0) }
            if !store.folders.isEmpty {
                Divider()
                SettingsFooterView(browser: browser)
            }
        }
        .frame(width: 760, height: 500)
        .blur(radius: bookmarks ? 9 : 0)
        .disabled(bookmarks || about || pendingTrash != nil || preview != nil)
        .background {
            if browser.canUseDirectory && !bookmarks && !about && pendingTrash == nil {
                SearchKeyboard(browser: browser, preview: $preview, requestTrash: { pendingTrash = $0 }).frame(width: 0, height: 0)
            }
        }
        .overlay(alignment: .topLeading) {
            if bookmarks {
                ZStack(alignment: .topLeading) {
                    Color.black.opacity(0.14)
                        .background(.regularMaterial.opacity(0.65))
                        .contentShape(Rectangle())
                        .onTapGesture { bookmarks = false }
                    FolderDropdownView(browser: browser, store: store) { bookmarks = false }
                        .padding(.leading, 16).padding(.top, 13)
                        .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .topLeading)))
                }.transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: bookmarks)
        .overlay {
            if let item = pendingTrash { confirmation(item) }
            if about { aboutPanel }
            if let item = preview { SearchPreview(item: item) { preview = nil } }
        }
        .modifier(PanelSurface())
        .onAppear { browser.reload() }
        .onDisappear { pendingTrash = nil; bookmarks = false; about = false; preview = nil; browser.search.stop() }
    }

    @ViewBuilder private var content: some View {
        if store.folders.isEmpty {
            placeholder("folder.badge.plus", "添加常用文件夹", "从菜单栏快速浏览、打开和拖放文件。")
        } else if browser.unavailable {
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle").font(.largeTitle).foregroundStyle(.orange)
                Text("目录不存在或无权访问").font(.headline)
                Text("请检查磁盘连接或重新添加文件夹。").foregroundStyle(.secondary).font(.callout)
                HStack {
                    Button("重试") { browser.reload() }
                    if browser.canGoBack {
                        Button("返回上一级", action: browser.goBack)
                    } else if let id = store.selectedID {
                        Button("移除书签", role: .destructive) { browser.remove(id) }
                    }
                }
            }
        } else if browser.searching {
            SearchResultsView(browser: browser, search: browser.search, store: store,
                              requestSingleTrash: { pendingTrash = [$0] },
                              requestTrash: { pendingTrash = browser.batch(for: $0) }, preview: { preview = $0 })
        } else if browser.loading && browser.items.isEmpty {
            ProgressView("正在读取文件夹…").controlSize(.small)
        } else if browser.items.isEmpty {
            placeholder("folder", "文件夹为空", "将文件拖到这里，即可复制到当前文件夹。")
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    if store.preferences.display == .icons {
                        FileGridView(browser: browser, preview: { preview = $0 }) { pendingTrash = browser.batch(for: $0) }
                    } else {
                        LazyVStack(spacing: 0) {
                            ForEach(browser.items) { item in
                                FileRowView(item: item, browser: browser, selected: browser.selectedURLs.contains(item.url),
                                            preview: { preview = item }, requestTrash: { pendingTrash = browser.batch(for: item) },
                                            requestSingleTrash: { pendingTrash = [item] })
                            }
                        }
                        .padding(.horizontal, 12).padding(.vertical, 6)
                    }
                }
                .id(browser.directory)
                .onChange(of: browser.keyboardTarget) { if let url = $0 { proxy.scrollTo(url) } }
                .onAppear {
                    if let url = browser.locatedURL { proxy.scrollTo(url, anchor: .center) }
                }
            }
        }
    }

    private func placeholder(_ symbol: String, _ title: String, _ detail: String) -> some View {
        VStack(spacing: 9) {
            if store.folders.isEmpty {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 86, height: 86)
            } else {
                Image(systemName: symbol)
                    .font(.system(size: 42, weight: .regular))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Color.accentColor)
                    .padding(.bottom, 5)
            }
            Text(title).font(.system(size: 16, weight: .semibold))
            Text(detail).font(.callout).foregroundStyle(.secondary)
            HStack {
                if !browser.query.isEmpty {
                    Button("清除搜索") { browser.query = "" }
                }
                Button(action: browser.chooseFolder) { Label("添加文件夹", systemImage: "plus") }
                    .buttonStyle(.borderedProminent)
            }
            .padding(.top, 9)
        }
    }

    private var dropHint: some View {
        RoundedRectangle(cornerRadius: 23, style: .continuous)
            .fill(.regularMaterial)
            .overlay {
                RoundedRectangle(cornerRadius: 23, style: .continuous)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
            }
            .overlay {
                Label("松开以复制到当前文件夹", systemImage: "square.and.arrow.down")
                    .font(.headline).foregroundStyle(Color.accentColor)
            }
            .padding(9)
            .allowsHitTesting(false)
    }

    private var aboutPanel: some View {
        ZStack {
            Color.black.opacity(0.17).onTapGesture { about = false }
            VStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 80, height: 80)
                Text("QuickFolderBar").font(.title2.bold())
                Text("版本 " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""))
                    .foregroundStyle(.secondary)
                Text("从菜单栏快速访问常用文件夹。").font(.callout)
                Button("完成") { about = false }.keyboardShortcut(.cancelAction).padding(.top, 8)
            }
            .padding(24).frame(width: 260)
            .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .shadow(color: .black.opacity(0.15), radius: 16, y: 5)
        }
    }

    private func confirmation(_ files: [FileItem]) -> some View {
        ZStack {
            Color.black.opacity(0.15).onTapGesture { pendingTrash = nil }
            VStack(spacing: 16) {
                Text(files.count == 1 ? "将“\(files[0].name)”移到废纸篓？" : "将选中的 \(files.count) 项移到废纸篓？")
                    .font(.headline).multilineTextAlignment(.center).lineLimit(3).truncationMode(.middle)
                HStack {
                    Button("取消") { pendingTrash = nil }.keyboardShortcut(.cancelAction)
                    Button("移到废纸篓", role: .destructive) {
                        pendingTrash = nil
                        browser.trash(files)
                    }
                }
            }
            .padding(20)
            .frame(width: 288)
            .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(color: .black.opacity(0.14), radius: 12, y: 6)
        }
    }
}

// Explicitly select the SwiftUI property wrapper for Command Line Tools builds
// that ship the macOS 27 SDK without the SwiftUI macro plug-in.
typealias ViewState<Value> = SwiftUI.State<Value>
