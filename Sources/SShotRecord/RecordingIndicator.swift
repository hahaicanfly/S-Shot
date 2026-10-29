import AppKit

/// Red frame drawn just outside the region being recorded. ScreenRecorder leaves S-Shot's own
/// windows out, so it never shows up in the recording either (DEC-7).
@MainActor
public final class RecordingIndicator {
    private var panel: NSPanel?
    private static let gap: CGFloat = 3
    private static let lineWidth: CGFloat = 2

    public init() {}

    /// `rect` is in global top-left points, as the region overlay returns it.
    public func show(around rect: CGRect) {
        hide()
        guard let appKit = ScreenSpace.appKit(rect) else { return }
        let outset = Self.gap + Self.lineWidth
        let panel = NSPanel(contentRect: appKit.insetBy(dx: -outset, dy: -outset),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.contentView = FrameView()
        panel.orderFrontRegardless()
        self.panel = panel
    }

    public func hide() {
        panel?.orderOut(nil)
        panel = nil
    }

    private final class FrameView: NSView {
        override func draw(_ dirtyRect: NSRect) {
            let path = NSBezierPath(rect: bounds.insetBy(dx: RecordingIndicator.lineWidth / 2,
                                                         dy: RecordingIndicator.lineWidth / 2))
            path.lineWidth = RecordingIndicator.lineWidth
            path.setLineDash([6, 4], count: 2, phase: 0)
            NSColor.systemRed.setStroke()
            path.stroke()
        }
    }
}

/// Global top-left points (ScreenCaptureKit / overlay space) ↔ AppKit screen coordinates.
@MainActor
public enum ScreenSpace {
    public static func appKit(_ rect: CGRect) -> CGRect? {
        guard let primary = NSScreen.screens.first else { return nil }
        return CGRect(x: rect.minX, y: primary.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
    }

    public static func topLeft(_ rect: CGRect) -> CGRect? { appKit(rect) } // the flip is its own inverse
}
