import SwiftUI
import UniformTypeIdentifiers
import FolderCore

private struct FileRegions: PreferenceKey {
    struct Region: Equatable {
        let url: URL?
        let frame: CGRect
    }
    static var defaultValue: [Region] { [] }
    static func reduce(value: inout [Region], nextValue: () -> [Region]) {
        value.append(contentsOf: nextValue())
    }
}

extension View {
    // Nil marks controls which keep their normal single-click behavior.
    func fileRegion(_ url: URL? = nil) -> some View {
        background {
            GeometryReader { geometry in
                Color.clear.preference(key: FileRegions.self, value: [
                    .init(url: url, frame: geometry.frame(in: .named("fileViewport")))
                ])
            }
        }
    }

    func fileInteraction(_ browser: BrowserViewModel, enabled: Bool) -> some View {
        coordinateSpace(name: "fileViewport")
            .overlayPreferenceValue(FileRegions.self) { regions in
                if enabled && !regions.isEmpty {
                    SelectionSurface(browser: browser, regions: regions)
                        .allowsHitTesting(false)
                }
            }
    }
}

private struct SelectionSurface: NSViewRepresentable {
    let browser: BrowserViewModel
    let regions: [FileRegions.Region]

    func makeNSView(context: Context) -> Surface { Surface() }
    func updateNSView(_ view: Surface, context: Context) {
        view.browser = browser
        view.regions = regions
    }
    static func dismantleNSView(_ view: Surface, coordinator: ()) { view.detach() }

    final class Surface: NSView, NSDraggingSource {
        weak var browser: BrowserViewModel?
        var regions: [FileRegions.Region] = []
        private var monitor: Any?
        private var press: (point: CGPoint, url: URL?, modifiers: NSEvent.ModifierFlags, clicks: Int)?
        private var initial: Set<URL> = []
        private var marquee: CGRect? { didSet { needsDisplay = true } }
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func draw(_ dirtyRect: NSRect) {
            guard let marquee else { return }
            let shape = NSBezierPath(rect: marquee)
            NSColor.controlAccentColor.withAlphaComponent(0.12).setFill()
            shape.fill()
            NSColor.controlAccentColor.withAlphaComponent(0.8).setStroke()
            shape.stroke()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            detach()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [
                .leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown
            ]) { [weak self] event in
                let handled = MainActor.assumeIsolated { self?.handle(event) == true }
                return handled ? nil : event
            }
        }

        func detach() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            reset()
        }

        private func reset() {
            press = nil
            initial = []
            marquee = nil
        }

        private func handle(_ event: NSEvent) -> Bool {
            guard let window, event.window === window, let browser else { return false }
            let point = convert(event.locationInWindow, from: nil)
            if event.type == .leftMouseDown || event.type == .rightMouseDown {
                reset()
                guard bounds.contains(point), point.x < bounds.maxX - 10,
                      !regions.contains(where: { $0.url == nil && $0.frame.contains(point) })
                else { return false }
                let url = regions.first { $0.frame.contains(point) }?.url
                let flags = event.modifierFlags
                window.makeFirstResponder(nil)
                if event.type == .rightMouseDown || flags.contains(.control) {
                    if let url {
                        if !browser.selectedURLs.contains(url) { browser.selectFile(url) }
                    } else { browser.clearSelection() }
                    return false // Deliver the original event to the SwiftUI context menu.
                }
                let modify = flags.contains(.command) || flags.contains(.shift)
                press = (point, url, flags, event.clickCount)
                if let url {
                    // Preserve a group until mouse-up in case this becomes a drag.
                    if modify || !browser.selectedURLs.contains(url) {
                        browser.selectFile(url, command: flags.contains(.command), shift: flags.contains(.shift))
                    }
                } else if modify { initial = browser.selectedURLs }
                else { browser.clearSelection() }
                return true
            }

            guard let press else { return false }
            if event.type == .leftMouseUp {
                defer { reset() }
                if let url = press.url, press.modifiers.intersection([.shift,.command]).isEmpty,
                   regions.contains(where: { $0.url == url && $0.frame.contains(point) }) {
                    browser.selectFile(url)
                    if press.clicks == 2, let file = browser.selectedFiles.first { browser.open(file) }
                }
                return true
            }
            guard marquee != nil || hypot(point.x - press.point.x, point.y - press.point.y) >= 4 else { return true }
            if let url = press.url {
                guard browser.selectedURLs.contains(url) else { return true }
                let files = browser.selectedFiles
                reset()
                guard !files.isEmpty else { return true }
                // Reuse a small image for the rest of the pile instead of asking
                // Finder for a separate icon for every file in a large selection.
                let fallback = NSWorkspace.shared.icon(for: .item)
                let items = files.enumerated().map { index, file in
                    let item = NSDraggingItem(pasteboardWriter: file.url as NSURL)
                    let offset = CGFloat(min(index, 4)) * 3
                    let frame = CGRect(x: point.x - 16 + offset, y: point.y - 16 + offset, width: 32, height: 32)
                    item.setDraggingFrame(frame, contents: index < 5 ? NSWorkspace.shared.icon(forFile: file.url.path) : fallback)
                    return item
                }
                browser.draggingFiles = true
                let session = beginDraggingSession(with: items, event: event, source: self)
                session.draggingFormation = .pile
            } else {
                let rect = CGRect(x: min(point.x, press.point.x), y: min(point.y, press.point.y),
                                  width: max(1, abs(point.x - press.point.x)), height: max(1, abs(point.y - press.point.y)))
                    .intersection(bounds)
                marquee = rect
                let hits = regions.compactMap { rect.intersects($0.frame) ? $0.url : nil }
                browser.setSelection(initial.union(hits), focus: hits.last)
            }
            return true
        }

        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            context == .outsideApplication ? [.copy, .move] : []
        }

        func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
            browser?.draggingFiles = false
            if operation.contains(.move) { browser?.reload() }
        }
    }
}
