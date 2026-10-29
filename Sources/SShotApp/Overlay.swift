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
    /// Shown on the display under the pointer (F-010 C).
    private lazy var hintBar = HintBar(target: self, action: #selector(confirmAction))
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
        // The overlay under the pointer takes keyboard focus (Esc / Enter); any overlay if the pointer is on no
        // screen frame. Key events reach the controller from that window wherever the pointer goes later.
        guard let (keyWindow, keyView) = key else { return finish(.cancelled) }
        NSApp.activate(ignoringOtherApps: true)
        keyWindow.makeKeyAndOrderFront(nil)
        keyWindow.makeFirstResponder(keyView)
        NSCursor.crosshair.set()
        placeHintBar(in: keyView)
    }

    // MARK: Event forwarding (global points)

    var state: SelectionStateMachine { machine }
    func frozenImage(for id: UInt32) -> CGImage? { frozen[id] }

    func moved(_ p: CGPoint) {
        machine.mouseMoved(to: p)
        cursor(for: machine.hitTest(p)).set()
        redraw()
    }
    func down(_ p: CGPoint, clickCount: Int) {
        if let r = machine.mouseDown(at: p, clickCount: clickCount) { return finish(r) }
        redraw()
        if case .inside = machine.hitTest(p) { NSCursor.closedHand.set() }
    }
    func dragged(_ p: CGPoint) { machine.mouseDragged(to: p); redraw() }
    func up(_ p: CGPoint) {
        if let r = machine.mouseUp(at: p) { return finish(r) }
        cursor(for: machine.hitTest(p)).set()
        redraw()
    }
    func key(_ code: UInt16) -> Bool {
        guard let r = machine.keyDown(keyCode: code) else { return false }
        finish(r)
        return true
    }
    func rightDown() { finish(machine.rightMouseDown()) }

    @objc private func confirmAction() { if let r = machine.confirm() { finish(r) } }

    private func redraw() {
        windows.forEach { $0.contentView?.needsDisplay = true }
        if let p = machine.pointer,
           let view = windows.compactMap({ $0.contentView as? OverlayView }).first(where: { $0.display.bounds.contains(p) }) {
            placeHintBar(in: view)
        } else if let view = hintBar.superview as? OverlayView {
            placeHintBar(in: view)
        }
    }

    /// Top centre of `view`'s display, or bottom centre when that would cover the selection.
    private func placeHintBar(in view: OverlayView) {
        if hintBar.superview !== view { view.addSubview(hintBar) }
        hintBar.update(text: machine.hint, showsConfirm: machine.isAdjusting)
        let size = hintBar.fittingSize
        // Keep clear of the menu bar and the Dock (view is flipped: y grows downwards).
        let screen = view.window?.screen
        let top = screen.map { $0.frame.maxY - $0.visibleFrame.maxY } ?? 0
        let bottom = screen.map { $0.visibleFrame.minY - $0.frame.minY } ?? 0
        var frame = CGRect(x: (view.bounds.width - size.width) / 2, y: top + Theme.Spacing.m, width: size.width, height: size.height)
        if let r = machine.dragRect, view.local(r).intersects(frame.insetBy(dx: 0, dy: -Theme.Spacing.s)) {
            frame.origin.y = view.bounds.height - bottom - size.height - Theme.Spacing.m
        }
        hintBar.frame = frame.integral
    }

    /// macOS 14 has no public diagonal-resize cursor, so corners keep the crosshair (as in the annotator).
    private func cursor(for hit: SelectionHit?) -> NSCursor {
        switch hit {
        case .handle(let h) where !h.isCorner: h.isHorizontalEdge ? .resizeLeftRight : .resizeUpDown
        case .inside: .openHand
        default: .crosshair
        }
    }

    private func finish(_ result: SelectionResult) {
        guard let continuation else { return }
        self.continuation = nil
        hintBar.removeFromSuperview()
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
    let display: DisplayInfo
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
    func local(_ r: CGRect) -> CGRect { r.offsetBy(dx: -display.bounds.minX, dy: -display.bounds.minY) }

    override func keyDown(with event: NSEvent) {
        if !controller.key(event.keyCode) { super.keyDown(with: event) }
    }
    override func mouseMoved(with event: NSEvent) { controller.moved(global(event)) }
    override func mouseDown(with event: NSEvent) { controller.down(global(event), clickCount: event.clickCount) }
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
        NSColor.black.withAlphaComponent(0.45).setFill()
        dim.fill()
        if let r = highlight {
            // White outside, brand blue inside: the edge reads on light and dark content alike.
            NSColor.white.withAlphaComponent(0.9).setStroke()
            let outer = NSBezierPath(rect: r.insetBy(dx: -0.5, dy: -0.5)); outer.lineWidth = 1; outer.stroke()
            Theme.brand.setStroke()
            let inner = NSBezierPath(rect: r.insetBy(dx: 0.75, dy: 0.75)); inner.lineWidth = 1.5; inner.stroke()
            if state.mode == .window { Theme.brand.withAlphaComponent(0.15).setFill(); NSBezierPath(rect: r).fill() }
        }
        if state.isAdjusting, let r = state.dragRect { drawHandles(around: local(r)) }
        if let r = highlight, let label = state.sizeLabel { drawLabel(label, below: r) }
        if state.mode == .region, let frozen, let p = state.pointer, display.bounds.contains(p) {
            drawMagnifier(frozen, at: CGPoint(x: p.x - display.bounds.minX, y: p.y - display.bounds.minY), info: state.pointerLabel)
        }
    }

    /// Eight 8pt grips (grabbed within `SelectionStateMachine.handleHitSize`).
    private func drawHandles(around r: CGRect) {
        let side: CGFloat = 8
        for p in [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.midX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
                  CGPoint(x: r.maxX, y: r.midY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.midX, y: r.maxY),
                  CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.minX, y: r.midY)] {
            let box = NSBezierPath(rect: CGRect(x: p.x - side / 2, y: p.y - side / 2, width: side, height: side))
            NSColor.white.setFill()
            box.fill()
            Theme.brand.setStroke()
            box.lineWidth = 1
            box.stroke()
        }
    }

    /// FR-22: "W × H" under the selection's bottom-right corner (kept inside the screen).
    private func drawLabel(_ text: String, below r: CGRect) {
        let size = (text as NSString).size(withAttributes: Self.labelAttributes)
        var box = CGRect(x: r.maxX - size.width - 12, y: r.maxY + 6, width: size.width + 12, height: size.height + 6)
        if box.maxY > bounds.maxY { box.origin.y = r.maxY - box.height - 6 }
        box.origin.x = max(bounds.minX + 4, box.origin.x)
        Self.drawChip(box)
        (text as NSString).draw(at: CGPoint(x: box.minX + 6, y: box.minY + 3), withAttributes: Self.labelAttributes)
    }

    static let labelAttributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.white]

    /// The dark rounded background shared by the size label, magnifier info and hint bar.
    static func drawChip(_ box: CGRect) {
        NSColor.black.withAlphaComponent(0.75).setFill()
        NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4).fill()
    }

    /// FR-22: enlarged pixels around the pointer, offset so it never covers the pointer itself.
    private func drawMagnifier(_ frozen: CGImage, at p: CGPoint, info: String?) {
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
        let pixel = SelectionGeometry.pixelRect(for: CGRect(origin: p, size: CGSize(width: 1, height: 1)), scale: display.scale).origin
        drawMagnifierInfo(info, hex: PixelColor.hex(in: frozen, x: Int(pixel.x), y: Int(pixel.y)), under: frame)
    }

    /// Pointer coordinates and the sRGB colour code under the magnifier (above it near the bottom edge).
    private func drawMagnifierInfo(_ info: String?, hex: String?, under frame: CGRect) {
        let lines = [info, hex].compactMap { $0 }
        guard !lines.isEmpty else { return }
        let attrs = Self.labelAttributes
        let lineHeight = ("0" as NSString).size(withAttributes: attrs).height
        let swatch: CGFloat = hex == nil ? 0 : lineHeight // colour square plus its gap
        let width = lines.map { ($0 as NSString).size(withAttributes: attrs).width }.max()! + swatch + 12
        var box = CGRect(x: frame.midX - width / 2, y: frame.maxY + 6, width: width, height: lineHeight * CGFloat(lines.count) + 6)
        if box.maxY > bounds.maxY { box.origin.y = frame.minY - box.height - 6 }
        Self.drawChip(box)
        var y = box.minY + 3
        if let info {
            (info as NSString).draw(at: CGPoint(x: box.minX + 6, y: y), withAttributes: attrs)
            y += lineHeight
        }
        if let hex, let color = NSColor(hex: hex) {
            let square = CGRect(x: box.minX + 6, y: y + 2, width: lineHeight - 4, height: lineHeight - 4)
            color.setFill()
            NSBezierPath(rect: square).fill()
            NSColor.white.setStroke()
            NSBezierPath(rect: square).stroke()
            (hex as NSString).draw(at: CGPoint(x: square.maxX + 4, y: y), withAttributes: attrs)
        }
    }
}

/// "#RRGGBB" → sRGB colour, for the magnifier's swatch.
private extension NSColor {
    convenience init?(hex: String) {
        guard hex.count == 7, hex.first == "#", let v = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        self.init(srgbRed: CGFloat(v >> 16 & 0xFF) / 255, green: CGFloat(v >> 8 & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
}

/// The overlay's hint text plus, while adjusting, the "Capture" button (F-010 C).
@MainActor
final class HintBar: NSView {
    private let label = NSTextField(labelWithString: "")
    private let button: FirstMouseButton

    init(target: AnyObject, action: Selector) {
        button = FirstMouseButton(title: L10n.tr("overlay.capture"), image: NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)!,
                                  target: target, action: action)
        super.init(frame: .zero)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = .white
        button.imagePosition = .imageLeading
        button.bezelStyle = .rounded
        button.bezelColor = .controlAccentColor
        button.contentTintColor = .white
        button.controlSize = .small
        let stack = NSStackView(views: [label, button])
        stack.spacing = Theme.Spacing.m
        stack.edgeInsets = NSEdgeInsets(top: Theme.Spacing.s, left: Theme.Spacing.l, bottom: Theme.Spacing.s, right: Theme.Spacing.m)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor), stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor), stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func update(text: String, showsConfirm: Bool) {
        label.stringValue = text
        button.isHidden = !showsConfirm
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.75).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: Theme.panelRadius, yRadius: Theme.panelRadius).fill()
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
    /// Clicks on the bar itself must not start a new selection underneath it.
    override func mouseDown(with event: NSEvent) {}
}

/// Overlay windows are often not key; the first click must still press the button.
final class FirstMouseButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
