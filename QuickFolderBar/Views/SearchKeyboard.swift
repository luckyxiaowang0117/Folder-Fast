import SwiftUI
import Quartz
import FolderCore

// Restrict shortcuts to this panel and leave marked text to the input method.
struct SearchKeyboard: NSViewRepresentable {
    let browser: BrowserViewModel
    @Binding var preview: FileItem?
    let requestTrash: ([FileItem]) -> Void

    func makeNSView(context: Context) -> KeyView { KeyView() }

    func updateNSView(_ view: KeyView, context: Context) {
        view.handle = { event in
            SearchShortcut.handle(event, browser: browser, preview: $preview, requestTrash: requestTrash)
        }
    }

    static func dismantleNSView(_ view: KeyView, coordinator: ()) { view.detach() }

    final class KeyView: NSView {
        var handle: ((NSEvent) -> Bool)?
        private var monitor: Any?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            detach()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                let consumed = MainActor.assumeIsolated {
                    guard let self, let window = self.window, event.window === window, window.isKeyWindow,
                          self.handle?(event) == true else { return false }
                    return true
                }
                return consumed ? nil : event
            }
        }
        func detach() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}

@MainActor
package enum SearchShortcut {
    package static func handle(_ event: NSEvent, browser: BrowserViewModel, preview: Binding<FileItem?>,
                               requestTrash: ([FileItem]) -> Void = { _ in }) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let editor = event.window?.firstResponder as? NSTextView
        if editor?.hasMarkedText() == true { return false }
        if let current = preview.wrappedValue {
            if event.keyCode == 53 || event.keyCode == 49 { preview.wrappedValue = nil; return true }
            if event.keyCode == 123 || event.keyCode == 124 {
                let files = browser.selectedFiles
                if let index = files.firstIndex(where: { $0.url == current.url }) {
                    let step = event.keyCode == 123 ? -1 : 1
                    preview.wrappedValue = files[(index + step + files.count) % files.count]
                }
                return true
            }
            return false
        }
        if editor != nil {
            guard flags.isEmpty, browser.searching, [125,126,36,76,53].contains(event.keyCode) else { return false }
        }
        if flags == .command {
            if event.charactersIgnoringModifiers?.lowercased() == "a" {
                let urls = browser.visibleFiles.map(\.url)
                browser.setSelection(Set(urls), focus: urls.first)
                return true
            }
            let files = browser.selectedFiles
            guard !files.isEmpty else { return false }
            if event.keyCode == 36 { NSWorkspace.shared.activateFileViewerSelecting(files.map(\.url)) }
            else if event.charactersIgnoringModifiers?.lowercased() == "c" { browser.copyFiles(files) }
            else if event.keyCode == 51 { requestTrash(files) }
            else { return false }
            return true
        }
        guard flags.isEmpty || flags == .shift else { return false }
        switch event.keyCode {
        case 53:
            if !browser.selectedURLs.isEmpty { browser.clearSelection() }
            else if browser.searching { browser.query = "" }
            else { return false }
        case 123...126:
            guard !browser.visibleFiles.isEmpty else { return false }
            event.window?.makeFirstResponder(nil)
            let stride = browser.store.preferences.display == .icons ? FileGridView.columns.count : 1
            let step = event.keyCode < 125 ? 1 : stride
            browser.moveSelection([123,126].contains(event.keyCode) ? -step : step, extending: flags == .shift)
        case 36, 76:
            let files = browser.selectedFiles
            if !files.isEmpty { browser.openFiles(files) }
            else if browser.searching, let item = browser.search.visible.first?.item { browser.open(item) }
            else { return false }
        case 49:
            guard let item = browser.selectedFiles.first else { return false }
            preview.wrappedValue = item
        default: return false
        }
        return true
    }
}

struct SearchPreview: View {
    let item: FileItem
    let dismiss: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.22).onTapGesture(perform: dismiss)
            VStack(spacing: 8) {
                HStack {
                    IconButton(symbol: "xmark", title: "关闭预览", action: dismiss)
                    Text(item.name).lineLimit(1).truncationMode(.middle).font(.headline)
                    Spacer()
                }
                QuickLookView(url: item.url).clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .padding(12).frame(width: 680, height: 436)
            .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 22))
            .shadow(color: .black.opacity(0.16), radius: 14, y: 5)
        }
    }
}

private struct QuickLookView: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> NSView {
        guard let view = QLPreviewView(frame: NSRect(x: 0, y: 0, width: 640, height: 355), style: .normal) else {
            return NSTextField(labelWithString: "此项目暂时无法预览")
        }
        view.autostarts = false
        view.previewItem = url as NSURL
        return view
    }
    func updateNSView(_ container: NSView, context: Context) {
        guard let view = container as? QLPreviewView else { return }
        if view.previewItem?.previewItemURL != url { view.previewItem = url as NSURL }
    }
    static func dismantleNSView(_ view: NSView, coordinator: ()) { (view as? QLPreviewView)?.close() }
}
