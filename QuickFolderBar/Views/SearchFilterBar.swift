import SwiftUI
import FolderCore

struct SearchFilterBar: View {
    @ObservedObject var search: SearchViewModel

    var body: some View {
        HStack(spacing: 6) {
            pill("全部", search.count, nil)
            ForEach(search.groups.prefix(4)) { group in
                pill(group.id.rawValue, group.results.count, group.id)
            }
            if search.groups.count > 4 {
                let selected = search.groups.dropFirst(4).first { $0.id == search.filter }
                Menu {
                    ForEach(search.groups.dropFirst(4)) { group in
                        Button {
                            search.choose(group.id)
                        } label: {
                            let name = "\(group.id.rawValue)  \(group.results.count)"
                            if search.filter == group.id { Label(name, systemImage: "checkmark") }
                            else { Text(name) }
                        }
                    }
                } label: {
                    Text(selected.map { "\($0.id.rawValue)  \($0.results.count)" } ?? "更多")
                }
                .menuStyle(.borderlessButton).fixedSize()
                .padding(.horizontal, 7).frame(height: 25)
                .background(Color.accentColor.opacity(selected == nil ? 0 : 0.15), in: Capsule())
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 19).padding(.bottom, 10)
    }

    private func pill(_ title: String, _ count: Int, _ category: FileCategory?) -> some View {
        let selected = search.filter == category
        return Button { search.choose(category) } label: {
            HStack(spacing: 6) {
                Text(title)
                Text(count.formatted()).monospacedDigit().foregroundStyle(.secondary)
            }
            .lineLimit(1).padding(.horizontal, 10).frame(height: 25)
            .foregroundStyle(selected ? Color.accentColor : Color.primary)
            .background(selected ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.045), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct SearchStatus: View {
    @ObservedObject var search: SearchViewModel

    var body: some View {
        HStack(spacing: 8) {
            if search.running {
                ProgressView().controlSize(.small)
                Text("已扫描 \(search.scanned) 项 · 已检查正文 \(search.checked) 项 · 找到 \(search.count) 项")
                Button("停止", action: search.stop).buttonStyle(.link)
            } else {
                Text("\(search.stopped ? "已停止 · " : "")找到 \(search.count) 项 · \(search.groups.count) 种类型 · \(search.elapsed, specifier: "%.1f") 秒")
            }
            if search.skipped > 0 || search.indexUnavailable {
                Label(search.skipped > 0 ? "跳过 \(search.skipped) 项" : "索引不可用",
                      systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .help("部分目录或正文无法读取，搜索结果可能不完整。" +
                          (search.indexUnavailable ? "Spotlight 未能完成检索。" : ""))
            }
        }.lineLimit(1)
    }
}
