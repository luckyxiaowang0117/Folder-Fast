import SwiftUI
import FolderCore

struct SearchAndToolbarView: View {
    @ObservedObject var browser: BrowserViewModel
    @ObservedObject var store: FolderStore
    @FocusState private var searching: Bool

    var body: some View {
        HStack(spacing: 6) {
            IconButton(symbol: "chevron.left", title: "返回上一级", action: browser.goBack)
                .disabled(!browser.canGoBack)
            HStack(spacing: 7) {
                Menu {
                    Picker("搜索范围", selection: Binding(get: { store.searchScope }, set: { browser.setSearchScope($0) })) {
                        ForEach(SearchScope.allCases, id: \.self) { scope in
                            Text(scope.rawValue).tag(scope)
                        }
                    }.pickerStyle(.inline)
                } label: {
                    Image(systemName: "magnifyingglass")
                }
                .menuStyle(.borderlessButton).fixedSize().help("搜索范围 · " + store.searchScope.rawValue)
                .accessibilityLabel("搜索范围")
                if store.searchScope != .all {
                    Text(store.searchScope.rawValue).font(.caption).foregroundStyle(.secondary)
                }
                TextField(browser.canGoBack ? "搜索“\(browser.directory?.lastPathComponent ?? "")”" : "搜索当前文件夹及子目录",
                          text: $browser.query)
                    .textFieldStyle(.plain).focused($searching)
                    .background {
                        Button("搜索") { searching = true }
                            .keyboardShortcut("f").frame(width: 0, height: 0).clipped()
                            .accessibilityHidden(true)
                    }
                    .onExitCommand {
                        if browser.query.isEmpty { searching = false } else { browser.query = "" }
                    }
                if browser.query.isEmpty && !searching {
                    Text("⌘F").foregroundStyle(.tertiary).font(.system(size: 11))
                } else if !browser.query.isEmpty {
                    IconButton(symbol: "xmark.circle.fill", title: "清除搜索", action: { browser.query = "" })
                }
            }
            .padding(.horizontal, 12).frame(height: 32)
            .background(.primary.opacity(0.06), in: Capsule())
            .overlay(Capsule()
                .strokeBorder(Color.accentColor.opacity(searching ? 0.65 : 0), lineWidth: 1.5))
            .disabled(browser.unavailable)
        }
        .padding(.leading, 16).padding(.trailing, 20).padding(.bottom, 12)
    }
}
