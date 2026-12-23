import SwiftUI
import FolderCore

struct SettingsFooterView: View {
    @ObservedObject var browser: BrowserViewModel

    var body: some View {
        HStack(spacing: 8) {
            if browser.importing > 0 {
                ProgressView().controlSize(.small)
                Text("正在复制 \(browser.importing) 项")
            } else if browser.searching {
                if !browser.selectedURLs.isEmpty {
                    Text("已选择 \(browser.selectedURLs.count) 项").fixedSize()
                }
                SearchStatus(search: browser.search)
            } else if !browser.selectedURLs.isEmpty {
                Text("已选择 \(browser.selectedURLs.count) 项，共 \(browser.items.count) 项")
            } else {
                Text("\(browser.items.count) 个项目")

            }
            Spacer(minLength: 0)
            if browser.canGoBack, let directory = browser.directory {
                Text(directory.lastPathComponent)
                    .lineLimit(1).truncationMode(.middle).help(directory.path)
                Image(systemName: "chevron.right").font(.system(size: 9))
            }
            Button(action: browser.openInFinder) {
                Label("在访达中打开", systemImage: "folder")
            }
            .fixedSize().buttonStyle(.plain).disabled(!browser.canUseDirectory)
            .help(browser.directory?.path ?? "在访达中打开当前目录")
        }
        .foregroundStyle(.secondary)
        .font(.system(size: 11.5))
        .padding(.horizontal, 23)
        .frame(height: 42)
    }
}
