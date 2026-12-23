import SwiftUI
import FolderCore

struct SearchResultsView: View {
    @ObservedObject var browser: BrowserViewModel
    @ObservedObject var search: SearchViewModel
    @ObservedObject var store: FolderStore
    let requestSingleTrash: (FileItem) -> Void
    let requestTrash: (FileItem) -> Void
    let preview: (FileItem) -> Void

    var body: some View {
        if search.groups.isEmpty {
            VStack(spacing: 10) {
                if search.running || browser.loading {
                    ProgressView().controlSize(.small)
                    Text("正在搜索当前目录及子目录…").foregroundStyle(.secondary)
                } else {
                    Image(systemName: "magnifyingglass").font(.largeTitle).foregroundStyle(.secondary)
                    Text(search.stopped ? "搜索已停止" : "未找到匹配项").font(.headline)
                    Text(search.skipped > 0 || search.indexUnavailable ? "有部分项目未能检查。" : "试试其他关键词或更改搜索范围。")
                        .font(.callout).foregroundStyle(.secondary)
                    HStack {
                        Button("清除搜索") { browser.query = "" }
                        Button("添加文件夹", action: browser.chooseFolder)
                    }
                }
            }
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(search.displayed) { group in
                            header(group)
                            if !search.collapsed.contains(group.id) {
                                if store.preferences.display == .icons {
                                    LazyVGrid(columns: FileGridView.columns, spacing: 5) {
                                        ForEach(group.results) { hit in
                                            FileGridItemView(item: hit.item, browser: browser,
                                                requestTrash: { requestTrash(hit.item) },
                                                hit: hit, selected: browser.selectedURLs.contains(hit.id),
                                                preview: { preview(hit.item) })
                                            .id(hit.id)
                                        }
                                    }.padding(.horizontal, 4).padding(.bottom, 5)
                                } else {
                                    ForEach(group.results) { hit in
                                        SearchResultRow(result: hit, browser: browser, selected: browser.selectedURLs.contains(hit.id),
                                            requestTrash: { requestTrash(hit.item) }, requestSingleTrash: { requestSingleTrash(hit.item) }, preview: { preview(hit.item) })
                                            .id(hit.id)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 5)
                }
                .id(search.filter)
                .onChange(of: browser.keyboardTarget) { id in
                    if let id { proxy.scrollTo(id) }
                }
            }
        }
    }

    private func header(_ group: SearchGroup) -> some View {
        Button { search.toggle(group.id) } label: {
            HStack(spacing: 8) {
                Image(systemName: search.collapsed.contains(group.id) ? "chevron.right" : "chevron.down")
                    .font(.system(size: 10, weight: .semibold)).frame(width: 12)
                Text(group.id.rawValue).font(.system(size: 12, weight: .semibold))
                Rectangle().fill(.primary.opacity(0.09)).frame(height: 0.5)
                Text("\(group.results.count) 项").font(.caption).foregroundStyle(.secondary)
            }.frame(height: 31).padding(.horizontal, 9).contentShape(Rectangle())
        }.buttonStyle(.plain).fileRegion()
    }
}
