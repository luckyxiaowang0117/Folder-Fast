import SwiftUI
import AppKit

struct PanelSurface: ViewModifier {
    static let radius: CGFloat = 32
    private let outline = RoundedRectangle(cornerRadius: radius, style: .continuous)
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .background {
                PanelBackdrop()
                    .overlay(Color(nsColor: .windowBackgroundColor)
                        .opacity(reduceTransparency ? 1 : 0.26))
                    .allowsHitTesting(false)
            }
            .clipShape(outline)
            .overlay {
                outline.strokeBorder(.white.opacity(scheme == .dark ? 0.16 : 0.52), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .modifier(TransparentWindow())
    }
}

private struct TransparentWindow: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.containerBackground(.clear, for: .window)
        } else {
            content
        }
    }
}

private struct PanelBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> FrostedView {
        let view = FrostedView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: FrostedView, context: Context) {}

    final class FrostedView: NSVisualEffectView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, let root = window.contentView else { return }
            // Clip the host as well so the system window never fills the corners.
            window.isOpaque = false
            window.backgroundColor = .clear
            root.wantsLayer = true
            root.layer?.cornerCurve = .continuous
            root.layer?.cornerRadius = PanelSurface.radius
            root.layer?.masksToBounds = true
            window.invalidateShadow()
        }
    }
}
