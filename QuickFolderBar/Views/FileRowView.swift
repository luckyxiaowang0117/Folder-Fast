import SwiftUI
import FolderCore

struct FileRowView: View {
    let item: FileItem
    let browser: BrowserViewModel
    let selected: Bool
    let preview: () -> Void
    let requestTrash: () -> Void
    let requestSingleTrash: () -> Void
    @ViewState private var icon: NSImage?
    @ViewState private var hovering = false

    var body: some View {
        HStack(spacing: 3) {
            Button { browser.selectFile(item.url) } label: {
                HStack(spacing: 9) {
                    Group {
                        if let icon {
                            Image(nsImage: icon).resizable()
                        } else {
                            Image(systemName: item.isDirectory ? "folder.fill" : "doc").resizable()
                                .foregroundStyle(.secondary)
                        }
                    }
                    .scaledToFit()
                    .frame(width: 24, height: 24)
                    Text(item.name)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                }
                .frame(height: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(item.name)
            if hovering {
                HStack(spacing: 1) {
                    IconButton(symbol: "arrow.up.forward.square", title: "打开", action: { browser.open(item) })
                    IconButton(symbol: "magnifyingglass", title: "在访达中显示", action: { browser.reveal(item) })
                    IconButton(symbol: "doc.on.doc", title: "复制文件", action: { browser.copy(item, pathOnly: false) })
                    IconButton(symbol: "link", title: "复制完整路径", action: { browser.copy(item, pathOnly: true) })
                    IconButton(symbol: "trash", title: "移到废纸篓", action: requestSingleTrash, destructive: true)
                }.fileRegion()
            } else {
                if let date = item.modifiedDate {
                    Text(dateLabel(date))
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize()
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.tertiary)
                    .opacity(item.isDirectory ? 1 : 0)
                    .padding(.leading, 2)
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, 6)
        .background(selected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(hovering ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 12))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .fileRegion(item.url)
        .contextMenu { FileActions(item: item, browser: browser, requestTrash: requestTrash, preview: preview) }
        .task(id: item.modifiedDate) {
            let image = await item.icon
            if !Task.isCancelled { icon = image }
        }
    }

    private func dateLabel(_ date: Date) -> String {
        let calendar = Calendar.current
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDateInToday(date) { return "今天 \(time)" }
        if calendar.isDateInYesterday(date) { return "昨天 \(time)" }
        if calendar.isDate(date, equalTo: Date(), toGranularity: .year) {
            return date.formatted(.dateTime.month().day())
        }
        return date.formatted(date: .numeric, time: .omitted)
    }
}
