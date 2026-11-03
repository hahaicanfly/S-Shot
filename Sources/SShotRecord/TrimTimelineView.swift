import AppKit
import SShotRecordCore

/// Timeline of the recording editor: a track with two draggable handles for the start and end of the kept
/// range and a playhead (F-020 FR-64). It only reports changes; the window owns the range.
@MainActor
final class TrimTimelineView: NSView {
    var onRangeChange: ((TrimRange) -> Void)?
    /// Clicking the track outside the handles moves the playhead.
    var onSeek: ((Double) -> Void)?

    var range: TrimRange { didSet { needsDisplay = true; updateAccessibilityValue() } }
    var playhead: Double = 0 { didSet { needsDisplay = true } }
    var isEnabled = true { didSet { needsDisplay = true } }

    private enum Handle { case start, end }
    private var dragging: Handle?
    private let inset: CGFloat = 10
    private let handleWidth: CGFloat = 10

    init(range: TrimRange) {
        self.range = range
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
        setAccessibilityLabel(L10n.tr("editor.trim.timeline"))
        updateAccessibilityValue()
        toolTip = L10n.tr("editor.trim.timeline")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var acceptsFirstResponder: Bool { isEnabled }
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 40) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Geometry

    private var trackRect: NSRect { NSRect(x: inset, y: 8, width: max(1, bounds.width - 2 * inset), height: bounds.height - 16) }

    private func x(for time: Double) -> CGFloat {
        guard range.duration > 0 else { return trackRect.minX }
        return trackRect.minX + CGFloat(time / range.duration) * trackRect.width
    }

    private func time(at x: CGFloat) -> Double {
        guard range.duration > 0 else { return 0 }
        return Double(min(max((x - trackRect.minX) / trackRect.width, 0), 1)) * range.duration
    }

    private func handle(at point: NSPoint) -> Handle? {
        let (s, e) = (x(for: range.start), x(for: range.end))
        let near = handleWidth
        let (ds, de) = (abs(point.x - s), abs(point.x - e))
        guard min(ds, de) <= near else { return nil }
        // At the same distance (a very short range) the end handle wins when the click is to the right of the start.
        return ds < de || (ds == de && point.x < s) ? .start : .end
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        let track = trackRect
        let alpha: CGFloat = isEnabled ? 1 : 0.4
        NSColor.quaternaryLabelColor.setFill()
        NSBezierPath(roundedRect: track, xRadius: 4, yRadius: 4).fill()

        let kept = NSRect(x: x(for: range.start), y: track.minY, width: max(1, x(for: range.end) - x(for: range.start)), height: track.height)
        NSColor.controlAccentColor.withAlphaComponent(0.35 * alpha).setFill()
        kept.fill()

        for edge in [x(for: range.start), x(for: range.end)] {
            let grip = NSRect(x: edge - handleWidth / 2, y: track.minY - 3, width: handleWidth, height: track.height + 6)
            NSColor.controlAccentColor.withAlphaComponent(alpha).setFill()
            NSBezierPath(roundedRect: grip, xRadius: 3, yRadius: 3).fill()
            NSColor.white.withAlphaComponent(0.9 * alpha).setFill()
            NSRect(x: grip.midX - 0.5, y: grip.minY + 6, width: 1, height: grip.height - 12).fill()
        }

        NSColor.labelColor.withAlphaComponent(alpha).setFill()
        NSRect(x: x(for: playhead) - 1, y: track.minY - 6, width: 2, height: track.height + 12).fill()
    }

    override var focusRingMaskBounds: NSRect { trackRect }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: trackRect, xRadius: 4, yRadius: 4).fill() }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        dragging = handle(at: point)
        if dragging == nil { onSeek?(range.clamp(time(at: point.x))) } else { drag(to: point) }
    }

    override func mouseDragged(with event: NSEvent) {
        guard isEnabled, dragging != nil else { return }
        drag(to: convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) { dragging = nil }

    private func drag(to point: NSPoint) {
        let t = time(at: point.x)
        switch dragging {
        case .start: onRangeChange?(range.settingStart(t))
        case .end: onRangeChange?(range.settingEnd(t))
        case nil: break
        }
    }

    // MARK: Keyboard (arrows move the nearest handle to the playhead side by 0.1 s; shift = 1 s)

    override func keyDown(with event: NSEvent) {
        guard isEnabled else { return super.keyDown(with: event) }
        let step = event.modifierFlags.contains(.shift) ? 1.0 : 0.1
        let alt = event.modifierFlags.contains(.option)
        switch event.keyCode {
        case 123: nudge(-step, end: alt) // left arrow
        case 124: nudge(step, end: alt) // right arrow
        default: super.keyDown(with: event)
        }
    }

    /// Moves the start (or the end with Option) by `delta` seconds.
    private func nudge(_ delta: Double, end: Bool) {
        onRangeChange?(end ? range.settingEnd(range.end + delta) : range.settingStart(range.start + delta))
    }

    private func updateAccessibilityValue() {
        setAccessibilityValue(L10n.tr("editor.trim.summary", TrimRange.timeText(range.start), TrimRange.timeText(range.end),
                                      TrimRange.timeText(range.length)))
    }
}
