import SwiftUI
import Quartz
import FolderCore

// Restrict shortcuts to this panel and leave marked text to the input method.
struct SearchKeyboard: NSViewRepresentable {
    let browser: BrowserViewModel
    @Binding var preview: FileItem?

    func makeNSView(context: Context) -> KeyView { KeyView() }

    func updateNSView(_ view: KeyView, context: Context) {
        view.handle = { event in
            SearchShortcut.handle(event, browser: browser, preview: $preview)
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
    package static func handle(_ event: NSEvent, browser: BrowserViewModel, preview: Binding<FileItem?>) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let editor = event.window?.firstResponder as? NSTextView
        if editor?.hasMarkedText() == true { return false }
        let search = browser.search
        if preview.wrappedValue != nil {
            if event.keyCode == 53 || event.keyCode == 49 { preview.wrappedValue = nil; return true }
            return false
        }
        if flags == .command {
            if event.keyCode == 36, let item = search.selectedItem { browser.reveal(item); return true }
            if event.charactersIgnoringModifiers?.lowercased() == "c",
               (editor?.selectedRange().length ?? 0) == 0, let item = search.selectedItem {
                browser.copy(item, pathOnly: false)
                return true
            }
            return false
        }
        guard flags.isEmpty else { return false }
        switch event.keyCode {
        case 53: browser.query = ""
        case 125: search.move(1)
        case 126: search.move(-1)
        case 36, 76:
            if let item = search.selectedItem ?? search.visible.first?.item { browser.open(item) }
        case 49:
            guard let item = search.selectedItem else { return false }
            preview.wrappedValue = item
        case 123, 124:
            search.clearSelection()
            return false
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
