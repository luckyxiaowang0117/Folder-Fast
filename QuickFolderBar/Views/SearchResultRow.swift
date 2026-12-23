import SwiftUI
import FolderCore

struct HighlightedText: View {
    let value: String
    let words: [String]

    var body: some View {
        var label = AttributedString(value)
        for word in words {
            var start = value.startIndex
            while start < value.endIndex,
                  let match = value.range(of: word, options: .caseInsensitive, range: start..<value.endIndex),
                  !match.isEmpty {
                if let lower = AttributedString.Index(match.lowerBound, within: label),
                   let upper = AttributedString.Index(match.upperBound, within: label) {
                    label[lower..<upper][AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] = .accentColor
                    label[lower..<upper][AttributeScopes.SwiftUIAttributes.BackgroundColorAttribute.self] = Color.accentColor.opacity(0.12)
                }
                start = match.upperBound
            }
        }
        return Text(label)
    }
}

struct SearchResultRow: View {
    let result: SearchResult
    let browser: BrowserViewModel
    let selected: Bool
    let requestTrash: () -> Void
    let requestSingleTrash: () -> Void
    let preview: () -> Void
    @ViewState private var icon: NSImage?
    @ViewState private var hovering = false
    private var item: FileItem { result.item }

    var body: some View {
        HStack(spacing: 10) {
            Button { browser.selectFile(item.url) } label: {
                HStack(spacing: 10) {
                    Group {
                        if let icon { Image(nsImage: icon).resizable() }
                        else { Image(systemName: item.isDirectory ? "folder" : "doc").resizable() }
                    }.scaledToFit().frame(width: 26, height: 26)
                    VStack(alignment: .leading, spacing: 3) {
                        HighlightedText(value: item.name, words: browser.search.terms.words)
                            .font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                        if let snippet = result.snippet {
                            HighlightedText(value: snippet, words: browser.search.terms.words)
                                .font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
                        } else if result.fromIndex {
                            Text("Spotlight 正文匹配").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(result.parentPath)
                        .font(.system(size: 11.5)).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                        .frame(width: 200, alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(item.url.path)
            Group {
                if hovering {
                    HStack(spacing: 1) {
                        IconButton(symbol: "eye", title: "快速预览", action: preview)
                        IconButton(symbol: "folder", title: "进入所在文件夹", action: { browser.locate(item) })
                        IconButton(symbol: "magnifyingglass", title: "在访达中显示", action: { browser.reveal(item) })
                        IconButton(symbol: "doc.on.doc", title: "复制文件", action: { browser.copy(item, pathOnly: false) })
                        IconButton(symbol: "trash", title: "移到废纸篓", action: requestSingleTrash, destructive: true)
                    }.fileRegion()
                } else if let date = item.modifiedDate {
                    Text(date.formatted(.dateTime.year(.twoDigits).month(.twoDigits).day().hour().minute()))
                        .font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
                } else {
                    Color.clear.frame(height: 1)
                }
            }.frame(width: 132, alignment: .trailing)
        }
        .padding(.horizontal, 10)
        .frame(height: result.matchesName ? 38 : 50)
        .background(selected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(hovering ? 0.07 : 0),
                    in: RoundedRectangle(cornerRadius: 11))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .fileRegion(item.url)
        .contextMenu { FileActions(item: item, browser: browser, requestTrash: requestTrash, preview: preview) }
        .task(id: item.modifiedDate) {
            let loaded = await item.icon
            if !Task.isCancelled { icon = loaded }
        }
    }
}
