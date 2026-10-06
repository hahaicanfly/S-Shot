import AppKit
import CoreGraphics
import SShotCore

/// One transparent overlay window per display (FR-1, FR-3, FR-22, FR-27). Selection logic lives in
/// `SelectionStateMachine` (SShotCore); the views only convert coordinates, forward events and draw.
@MainActor
final class OverlayController {
    private var machine: SelectionStateMachine
    private let frozen: [UInt32: CGImage]
    private var windows: [OverlayWindow] = []
    private var continuation: CheckedContinuation<SelectionResult, Never>?

    private init(machine: SelectionStateMachine, frozen: [UInt32: CGImage]) {
        self.machine = machine
        self.frozen = frozen
    }

    /// Shows overlays on every display and returns the user's choice.
    /// `frozen` holds per-display captures to show instead of the live screen (region mode).
    static func run(mode: CaptureMode, displays: [DisplayInfo], frozen: [UInt32: CGImage] = [:],
                    windows: [WindowInfo] = []) async -> SelectionResult {
        let controller = OverlayController(machine: SelectionStateMachine(mode: mode, displays: displays, windows: windows),
                                           frozen: frozen)
        return await withCheckedContinuation { cont in
            controller.continuation = cont
            controller.present()
        }
    }

    private func present() {
        let mouse = NSEvent.mouseLocation
        var key: (OverlayWindow, OverlayView)?
        for screen in NSScreen.screens {
            guard let display = machine.displays.first(where: { $0.id == SCKEngine.displayID(of: screen) }) else { continue }
            let view = OverlayView(frame: CGRect(origin: .zero, size: screen.frame.size), display: display, controller: self)
            let w = OverlayWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.level = .screenSaver
            w.isOpaque = false
            w.backgroundColor = .clear
            w.hasShadow = false
            w.acceptsMouseMovedEvents = true
            w.isReleasedWhenClosed = false
            w.contentView = view
            w.setFrame(screen.frame, display: true)
            windows.append(w)
            w.orderFrontRegardless()
            if key == nil || NSMouseInRect(mouse, screen.frame, false) { key = (w, view) }
        }
        // The overlay under the pointer takes keyboard focus (Esc); any overlay if the pointer is on no screen frame.
        guard let (keyWindow, keyView) = key else { return finish(.cancelled) }
        NSApp.activate(ignoringOtherApps: true)
        keyWindow.makeKeyAndOrderFront(nil)
        keyWindow.makeFirstResponder(keyView)
    }

    // MARK: Event forwarding (global points)

    var state: SelectionStateMachine { machine }
    func frozenImage(for id: UInt32) -> CGImage? { frozen[id] }

    func moved(_ p: CGPoint) { machine.mouseMoved(to: p); redraw() }
    func down(_ p: CGPoint) { if let r = machine.mouseDown(at: p) { finish(r) } else { redraw() } }
    func dragged(_ p: CGPoint) { machine.mouseDragged(to: p); redraw() }
    func up(_ p: CGPoint) { if let r = machine.mouseUp(at: p) { finish(r) } }
    func key(_ code: UInt16) -> Bool {
        guard let r = machine.keyDown(keyCode: code) else { return false }
        finish(r)
        return true
    }
    func rightDown() { finish(machine.rightMouseDown()) }

    private func redraw() { windows.forEach { $0.contentView?.needsDisplay = true } }

    private func finish(_ result: SelectionResult) {
        guard let continuation else { return }
        self.continuation = nil
        windows.forEach { $0.orderOut(nil); $0.contentView = nil } // views hold the controller strongly
        windows.removeAll()
        NSCursor.arrow.set()
        continuation.resume(returning: result)
    }

    static func visibleWindows() -> [WindowInfo] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let me = getpid()
        return list.compactMap { d in
            guard (d[kCGWindowLayer as String] as? Int) == 0,
                  (d[kCGWindowOwnerPID as String] as? Int32) != me,
                  (d[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let id = d[kCGWindowNumber as String] as? CGWindowID,
                  let dict = d[kCGWindowBounds as String] as? NSDictionary,
                  let b = CGRect(dictionaryRepresentation: dict as CFDictionary),
                  b.width >= 50, b.height >= 30 else { return nil }
            return WindowInfo(id: id, bounds: b)
        }
    }
}

final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

@MainActor
final class OverlayView: NSView {
    private let display: DisplayInfo
    /// Strong on purpose: while the overlay is up, its views are the only owners of the controller
    /// (`run` returns only when it finishes). `finish()` drops the windows, which breaks the cycle.
    private let controller: OverlayController
    private static let magnifierSource: CGFloat = 16   // points sampled around the pointer
    private static let magnifierSize: CGFloat = 128    // points on screen

    init(frame: CGRect, display: DisplayInfo, controller: OverlayController) {
        self.display = display
        self.controller = controller
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    /// View points are this display's points; global = local + display origin (both top-left origin).
    /// This also holds for drags that leave the window, so a selection can span displays.
    private func global(_ e: NSEvent) -> CGPoint {
        let p = convert(e.locationInWindow, from: nil)
        return CGPoint(x: p.x + display.bounds.minX, y: p.y + display.bounds.minY)
    }
    private func local(_ r: CGRect) -> CGRect { r.offsetBy(dx: -display.bounds.minX, dy: -display.bounds.minY) }

    override func keyDown(with event: NSEvent) {
        if !controller.key(event.keyCode) { super.keyDown(with: event) }
    }
    override func mouseMoved(with event: NSEvent) { controller.moved(global(event)) }
    override func mouseDown(with event: NSEvent) { controller.down(global(event)) }
    override func mouseDragged(with event: NSEvent) { controller.dragged(global(event)) }
    override func mouseUp(with event: NSEvent) { controller.up(global(event)) }
    override func rightMouseDown(with event: NSEvent) { controller.rightDown() }

    override func draw(_ dirtyRect: NSRect) {
        let state = controller.state
        let frozen = controller.frozenImage(for: display.id)
        if let frozen {
            NSImage(cgImage: frozen, size: bounds.size).draw(in: bounds, from: .zero, operation: .copy,
                                                             fraction: 1, respectFlipped: true, hints: nil)
        }
        let highlight: CGRect? = switch state.mode {
        case .window: state.hovered.map { local($0.bounds) }
        default: state.dragRect.map(local)
        }
        let dim = NSBezierPath(rect: bounds)
        if let r = highlight { dim.append(NSBezierPath(rect: r)); dim.windingRule = .evenOdd }
        NSColor.black.withAlphaComponent(0.3).setFill()
        dim.fill()
        if let r = highlight {
            (state.mode == .window ? NSColor.systemBlue : NSColor.white).setStroke()
            let border = NSBezierPath(rect: r); border.lineWidth = 1.5; border.stroke()
            if state.mode == .window { NSColor.systemBlue.withAlphaComponent(0.15).setFill(); NSBezierPath(rect: r).fill() }
        }
        if let r = highlight, let label = state.sizeLabel { drawLabel(label, below: r) }
        if state.mode == .region, let frozen, let p = state.pointer, display.bounds.contains(p) {
            drawMagnifier(frozen, at: CGPoint(x: p.x - display.bounds.minX, y: p.y - display.bounds.minY))
        }
    }

    /// FR-22: "W × H" under the selection's bottom-right corner (kept inside the screen).
    private func drawLabel(_ text: String, below r: CGRect) {
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
                                                    .foregroundColor: NSColor.white]
        let size = (text as NSString).size(withAttributes: attrs)
        var box = CGRect(x: r.maxX - size.width - 12, y: r.maxY + 6, width: size.width + 12, height: size.height + 6)
        if box.maxY > bounds.maxY { box.origin.y = r.maxY - box.height - 6 }
        box.origin.x = max(bounds.minX + 4, box.origin.x)
        NSColor.black.withAlphaComponent(0.75).setFill()
        NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4).fill()
        (text as NSString).draw(at: CGPoint(x: box.minX + 6, y: box.minY + 3), withAttributes: attrs)
    }

    /// FR-22: enlarged pixels around the pointer, offset so it never covers the pointer itself.
    private func drawMagnifier(_ frozen: CGImage, at p: CGPoint) {
        let s = Self.magnifierSource, m = Self.magnifierSize
        let source = SelectionGeometry.clipped(
            SelectionGeometry.pixelRect(for: CGRect(x: p.x - s / 2, y: p.y - s / 2, width: s, height: s), scale: display.scale),
            to: CGRect(x: 0, y: 0, width: frozen.width, height: frozen.height))
        guard !source.isEmpty, let crop = frozen.cropping(to: source),
              let ctx = NSGraphicsContext.current?.cgContext else { return }
        var frame = CGRect(x: p.x + 20, y: p.y + 20, width: m, height: m)
        if frame.maxX > bounds.maxX { frame.origin.x = p.x - 20 - m }
        if frame.maxY > bounds.maxY { frame.origin.y = p.y - 20 - m }
        ctx.saveGState()
        ctx.addEllipse(in: frame)
        ctx.clip()
        ctx.interpolationQuality = .none
        // Flipped view: draw the image upright by flipping locally around the frame.
        ctx.translateBy(x: 0, y: frame.minY + frame.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(crop, in: frame)
        ctx.restoreGState()
        NSColor.systemRed.withAlphaComponent(0.8).setStroke()
        let cross = NSBezierPath()
        cross.move(to: CGPoint(x: frame.midX, y: frame.minY)); cross.line(to: CGPoint(x: frame.midX, y: frame.maxY))
        cross.move(to: CGPoint(x: frame.minX, y: frame.midY)); cross.line(to: CGPoint(x: frame.maxX, y: frame.midY))
        cross.lineWidth = 1
        cross.stroke()
        NSColor.white.setStroke()
        let ring = NSBezierPath(ovalIn: frame); ring.lineWidth = 2; ring.stroke()
    }
}
