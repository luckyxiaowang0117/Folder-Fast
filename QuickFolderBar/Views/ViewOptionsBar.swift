import SwiftUI
import FolderCore

struct ViewOptionsBar: View {
    @ObservedObject var browser: BrowserViewModel
    @ObservedObject var store: FolderStore

    private var options: BrowserPreferences { store.preferences }

    var body: some View {
        HStack(spacing: 0) {
            option("circle.grid.3x3.fill", "显示为图标", options.display == .icons) {
                browser.configure { $0.display = .icons }
            }
            Spacer()
            option("list.bullet", "显示为列表", options.display == .list) {
                browser.configure { $0.display = .list }
            }
            Spacer()
            option("arrow.up", "保持文件夹在顶部", options.foldersFirst) {
                browser.configure { $0.foldersFirst.toggle() }
            }
            Spacer()
            option("arrow.up.arrow.down", "颠倒顺序", options.reversed) {
                browser.configure { $0.reversed.toggle() }
            }
            Spacer()
            Menu {
                Picker("排序方式", selection: Binding(get: { options.sort }, set: { browser.setSort($0) })) {
                    ForEach(SortMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }.pickerStyle(.inline)
            } label: {
                Image(systemName: "line.3.horizontal.decrease.circle.fill")
                    .frame(width: 26, height: 28)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden)
            .scaleEffect(1.16).offset(x: 1)
            .frame(width: 26, height: 28)
            .help("排序方式 · \(options.sort.title)")
            .accessibilityLabel("排序方式，当前为\(options.sort.title)")
        }
        .padding(.horizontal, 2)
        .frame(height: 34)
    }

    private func option(_ symbol: String, _ title: String, _ active: Bool,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            CircleGlyph(symbol: symbol, active: active)
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
        .accessibilityValue(active ? "已开启" : "已关闭")
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

private struct CircleGlyph: View {
    let symbol: String
    let active: Bool
    @ViewState private var hover = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            Circle().fill(.primary.opacity(active ? 0.84 : 0))
            Circle().strokeBorder(.secondary.opacity(active ? 0 : 0.93), lineWidth: 1.35)
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(active ? (scheme == .dark ? Color.black : Color.white) : Color.secondary)
        }
        .frame(width: 16, height: 16)
        .scaleEffect(hover ? 1.13 : 1)
        .animation(.easeOut(duration: 0.12), value: hover)
        .frame(width: 26, height: 28).contentShape(Rectangle())
        .onHover { hover = $0 }
    }
}
