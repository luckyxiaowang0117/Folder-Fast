import SwiftUI
import FolderCore

struct FileGridItemView: View {
    let item: FileItem
    let browser: BrowserViewModel
    let requestTrash: () -> Void
    var hit: SearchResult? = nil
    var selected = false
    var preview: (() -> Void)? = nil
    @ViewState private var hovering = false
    @ViewState private var icon: NSImage?
    @ViewState private var thumbnail: NSImage?
    @Environment(\.displayScale) private var scale

    var body: some View {
        Button { browser.open(item) } label: {
            VStack(spacing: 4) {
                Group {
                    if let thumbnail {
                        Image(nsImage: thumbnail).resizable()
                            .scaledToFit().clipShape(RoundedRectangle(cornerRadius: 4))
                            .shadow(color: .black.opacity(0.15), radius: 1.5, y: 1)
                    } else if let icon {
                        Image(nsImage: icon).resizable().scaledToFit()
                    } else {
                        Image(systemName: item.isDirectory ? "folder.fill" : "doc")
                            .font(.system(size: 36)).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 48, height: 48)
                HighlightedText(value: item.name, words: hit == nil ? [] : browser.search.terms.words)
                    .lineLimit(2, reservesSpace: true).multilineTextAlignment(.center)
                    .truncationMode(.middle).font(.system(size: 12))
                    .frame(maxWidth: .infinity, alignment: .top)
            }
            .padding(.horizontal, 3)
            .frame(maxWidth: .infinity).frame(height: 90)
            .background(selected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(hovering ? 0.085 : 0), in: RoundedRectangle(cornerRadius: 15))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(hit.map { item.url.path + ($0.snippet.map { "\n" + $0 } ?? ($0.fromIndex ? "\nSpotlight 正文匹配" : "")) } ?? item.name)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .onDrag { FileTransfer.provider(for: item.url) }
        .contextMenu { FileActions(item: item, browser: browser, requestTrash: requestTrash, preview: preview) }
        .task(id: item.modifiedDate) {
            thumbnail = nil
            let loaded = await item.icon
            guard !Task.isCancelled else { return }
            icon = loaded
            if item.isImage, let preview = await ThumbnailService.shared.preview(for: item, scale: scale),
               !Task.isCancelled { thumbnail = preview }
        }
    }
}

struct FileActions: View {
    let item: FileItem
    let browser: BrowserViewModel
    let requestTrash: () -> Void
    var preview: (() -> Void)? = nil
    var body: some View {
        Button("打开") { browser.open(item) }
        if let preview {
            Button("快速预览", action: preview)
            Button("进入所在文件夹") { browser.locate(item) }
        }
        Button("在访达中显示") { browser.reveal(item) }
        Divider()
        Button("复制文件") { browser.copy(item, pathOnly: false) }
        EnhancedMenu(directory: item.url.deletingLastPathComponent(), selection: [item.url], fallback: {
            browser.copy(item, pathOnly: true)
        })
        Divider()
        Button("移到废纸篓…", role: .destructive, action: requestTrash)
    }
}
