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
    private lazy var hintBar = HintBar(controller: self)
    private var continuation: CheckedContinuation<SelectionResult, Never>?
    /// Builds the edge indexes after the overlay is up; cancelled when the overlay closes (F-017).
    private var snapTask: Task<Void, Never>?
    private let onPresetChange: ((SelectionPreset) -> Void)?

    private init(machine: SelectionStateMachine, frozen: [UInt32: CGImage], onPresetChange: ((SelectionPreset) -> Void)?) {
        self.machine = machine
        self.frozen = frozen
        self.onPresetChange = onPresetChange
    }

    /// Shows overlays on every display and returns the user's choice.
    /// `frozen` holds per-display captures to show instead of the live screen (region mode).
    /// `features` turns on presets and edge snapping (F-017); screen recording passes none, so its
    /// selection never shows preset controls, applies a remembered preset or snaps.
    static func run(mode: CaptureMode, displays: [DisplayInfo], frozen: [UInt32: CGImage] = [:],
                    windows: [WindowInfo] = [], features: SelectionFeatures = [],
                    preset: SelectionPreset = .freeform,
                    onPresetChange: ((SelectionPreset) -> Void)? = nil) async -> SelectionResult {
        var machine = SelectionStateMachine(mode: mode, displays: displays, windows: windows, features: features)
        machine.setPreset(preset)
        let controller = OverlayController(machine: machine, frozen: frozen, onPresetChange: onPresetChange)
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
        startEdgeIndexes()
    }

    /// Off the main thread, after the overlay is on screen, so NFR-2 never waits for it. Until it is
    /// done (or when it is cancelled) there is simply no snapping.
    private func startEdgeIndexes() {
        guard machine.features.contains(.edgeSnap), !frozen.isEmpty else { return }
        let images = frozen
        snapTask = Task.detached(priority: .userInitiated) { [weak self] in
            var indexes: [UInt32: EdgeIndex] = [:]
            for (id, image) in images {
                guard !Task.isCancelled else { return }
                guard let index = EdgeIndex(image: image, isCancelled: { Task.isCancelled }) else { continue }
                indexes[id] = index
            }
            guard !Task.isCancelled else { return }
            await MainActor.run { [indexes] in
                guard let self else { return }
                self.machine.attachEdgeIndexes(indexes)
                self.redraw()
            }
        }
    }

    // MARK: Event forwarding (global points)

    var state: SelectionStateMachine { machine }
    func frozenImage(for id: UInt32) -> CGImage? { frozen[id] }

    /// Option held = no snapping (FR-63). Read from the live modifier state so it also holds for events
    /// that carry no flags of their own.
    private func syncModifiers(_ flags: NSEvent.ModifierFlags = NSEvent.modifierFlags) {
        machine.bypassSnap = flags.contains(.option)
    }
    func flagsChanged(_ flags: NSEvent.ModifierFlags) { syncModifiers(flags); redraw() }

    func moved(_ p: CGPoint) {
        syncModifiers()
        machine.mouseMoved(to: p)
        cursor(for: machine.hitTest(p)).set()
        redraw()
    }
    func down(_ p: CGPoint, clickCount: Int) {
        syncModifiers()
        endFieldEditing()
        if let r = machine.mouseDown(at: p, clickCount: clickCount) { return finish(r) }
        redraw()
        if case .inside = machine.hitTest(p) { NSCursor.closedHand.set() }
    }
    func dragged(_ p: CGPoint) { syncModifiers(); machine.mouseDragged(to: p); redraw() }
    func up(_ p: CGPoint) {
        syncModifiers()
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

    @objc func confirmAction() { if let r = machine.confirm() { finish(r) } }

    // MARK: Hint bar actions (F-017)

    func choosePreset(_ preset: SelectionPreset) {
        machine.setPreset(preset)
        onPresetChange?(machine.preset)
        redraw()
        returnFocusToOverlay()
    }

    /// "21:9" typed into the custom ratio field; false (and no change) when it is not a ratio.
    func chooseCustomRatio(_ text: String) -> Bool {
        guard let preset = SelectionPreset.parseRatio(text) else { return false }
        choosePreset(preset)
        return true
    }

    func enterSize(width: Int?, height: Int?) -> Bool {
        let ok = machine.setPixelSize(width: width, height: height)
        if ok { redraw() }
        return ok
    }

    func lockCurrentRatio() {
        machine.lockCurrentRatio()
        onPresetChange?(machine.preset)
        redraw()
        returnFocusToOverlay()
    }

    /// Esc / Enter go to the overlay again once a field is done.
    func refresh() { redraw() }

    func returnFocusToOverlay() {
        guard let view = hintBar.superview as? OverlayView else { return }
        view.window?.makeFirstResponder(view)
    }
    private func endFieldEditing() { if hintBar.isEditing { returnFocusToOverlay() } }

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
        hintBar.update(machine)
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
        snapTask?.cancel()
        snapTask = nil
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
    override func flagsChanged(with event: NSEvent) { controller.flagsChanged(event.modifierFlags) }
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
        if state.isAdjusting, let r = state.dragRect, state.preset.fixedPixelSize == nil { drawHandles(around: local(r)) }
        drawSnapGuides(state)
        if let r = highlight, let label = state.sizeLabel { drawLabel(label, below: r) }
        if state.mode == .region, let frozen, let p = state.pointer, display.bounds.contains(p) {
            drawMagnifier(frozen, at: CGPoint(x: p.x - display.bounds.minX, y: p.y - display.bounds.minY), info: state.pointerLabel)
        }
    }

    /// Thin lines at the edges the selection snapped to, only while dragging (FR-63).
    private func drawSnapGuides(_ state: SelectionStateMachine) {
        guard state.snapGuideX != nil || state.snapGuideY != nil else { return }
        NSColor.systemPink.withAlphaComponent(0.9).setStroke()
        let path = NSBezierPath()
        path.lineWidth = 1
        if let x = state.snapGuideX {
            let lx = x - display.bounds.minX
            path.move(to: CGPoint(x: lx, y: bounds.minY)); path.line(to: CGPoint(x: lx, y: bounds.maxY))
        }
        if let y = state.snapGuideY {
            let ly = y - display.bounds.minY
            path.move(to: CGPoint(x: bounds.minX, y: ly)); path.line(to: CGPoint(x: bounds.maxX, y: ly))
        }
        path.stroke()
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

/// The overlay's hint text plus the "Capture" button; in screenshot region mode also the ratio menu and
/// the width / height fields (F-017, FR-61, FR-62).
@MainActor
final class HintBar: NSView, NSTextFieldDelegate {
    private unowned let controller: OverlayController
    private let label = NSTextField(labelWithString: "")
    private let button: FirstMouseButton
    private let presetMenu = FirstMousePopUp(frame: .zero, pullsDown: false)
    private let widthField = FirstMouseTextField()
    private let heightField = FirstMouseTextField()
    private let ratioField = FirstMouseTextField()
    private let lockButton: FirstMouseButton
    private let times = NSTextField(labelWithString: "×")
    private let controls = NSStackView()
    private var shownPreset: SelectionPreset?
    private var wantsCustomField = false
    private var reverting = false

    private static let presets: [SelectionPreset] = SelectionPreset.builtInRatios + SelectionPreset.builtInFixed

    init(controller: OverlayController) {
        self.controller = controller
        button = FirstMouseButton(title: L10n.tr("overlay.capture"), image: NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)!,
                                  target: controller, action: #selector(OverlayController.confirmAction))
        lockButton = FirstMouseButton(title: L10n.tr("selection.preset.custom.lock"),
                                      image: NSImage(systemSymbolName: "lock", accessibilityDescription: nil)!, target: nil, action: nil)
        super.init(frame: .zero)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = .white
        label.lineBreakMode = .byTruncatingTail
        button.imagePosition = .imageLeading
        button.bezelStyle = .rounded
        button.bezelColor = .controlAccentColor
        button.contentTintColor = .white
        button.controlSize = .small
        lockButton.imagePosition = .imageLeading
        lockButton.bezelStyle = .rounded
        lockButton.controlSize = .small
        lockButton.target = self
        lockButton.action = #selector(lockTapped)
        presetMenu.controlSize = .small
        presetMenu.autoenablesItems = false
        presetMenu.target = self
        presetMenu.action = #selector(presetPicked(_:))
        times.font = .systemFont(ofSize: 12)
        times.textColor = .white
        for f in [widthField, heightField, ratioField] {
            f.controlSize = .small
            f.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
            f.alignment = .center
            f.delegate = self
            f.translatesAutoresizingMaskIntoConstraints = false
            f.widthAnchor.constraint(equalToConstant: f === ratioField ? 56 : 58).isActive = true
        }
        widthField.placeholderString = L10n.tr("selection.field.width")
        heightField.placeholderString = L10n.tr("selection.field.height")
        ratioField.placeholderString = "21:9"
        ratioField.isHidden = true
        controls.setViews([presetMenu, ratioField, widthField, times, heightField, lockButton, button], in: .leading)
        controls.spacing = Theme.Spacing.s
        let rows = NSStackView(views: [label, controls])
        rows.orientation = .vertical
        rows.alignment = .centerX
        rows.spacing = Theme.Spacing.s
        rows.edgeInsets = NSEdgeInsets(top: Theme.Spacing.s, left: Theme.Spacing.l, bottom: Theme.Spacing.s, right: Theme.Spacing.m)
        rows.translatesAutoresizingMaskIntoConstraints = false
        addSubview(rows)
        NSLayoutConstraint.activate([
            rows.leadingAnchor.constraint(equalTo: leadingAnchor), rows.trailingAnchor.constraint(equalTo: trailingAnchor),
            rows.topAnchor.constraint(equalTo: topAnchor), rows.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    /// True while a field has the keyboard.
    var isEditing: Bool { [widthField, heightField, ratioField].contains { $0.currentEditor() != nil } }

    func update(_ state: SelectionStateMachine) {
        label.stringValue = state.hint
        button.isHidden = !state.isAdjusting
        let hasPresets = state.features.contains(.presets) && state.mode == .region
        presetMenu.isHidden = !hasPresets
        let fieldsVisible = hasPresets && state.isAdjusting
        for v in [widthField, times, heightField, lockButton] { v.isHidden = !fieldsVisible }
        ratioField.isHidden = !(hasPresets && wantsCustomField)
        lockButton.isHidden = !fieldsVisible || state.preset.fixedPixelSize != nil
        guard hasPresets else { return }
        if shownPreset != state.preset { rebuildMenu(selecting: state.preset); shownPreset = state.preset }
        if fieldsVisible, !isEditing, let size = state.pixelSize {
            widthField.stringValue = String(size.width)
            heightField.stringValue = String(size.height)
        }
    }

    private func rebuildMenu(selecting current: SelectionPreset) {
        let menu = NSMenu()
        func add(_ title: String, _ tag: Int) {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.tag = tag
            menu.addItem(item)
        }
        add(SelectionPreset.freeform.displayName, 0)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem.sectionHeader(title: L10n.tr("selection.preset.ratios")))
        for (i, p) in Self.presets.enumerated() where p.fixedPixelSize == nil { add(p.displayName, i + 1) }
        menu.addItem(NSMenuItem.sectionHeader(title: L10n.tr("selection.preset.sizes")))
        for (i, p) in Self.presets.enumerated() where p.fixedPixelSize != nil { add(p.displayName, i + 1) }
        menu.addItem(.separator())
        add(L10n.tr("selection.preset.custom"), -1)
        if current != .freeform, !Self.presets.contains(current) {
            add(current.displayName, 1000) // a custom ratio in use
        }
        presetMenu.menu = menu
        presetMenu.selectItem(withTag: current == .freeform ? 0 : (Self.presets.firstIndex(of: current).map { $0 + 1 } ?? 1000))
    }

    @objc private func presetPicked(_ sender: NSPopUpButton) {
        let tag = sender.selectedItem?.tag ?? 0
        switch tag {
        case 0: wantsCustomField = false; controller.choosePreset(.freeform)
        case -1:
            wantsCustomField = true
            ratioField.isHidden = false
            ratioField.stringValue = ""
            window?.makeFirstResponder(ratioField)
            shownPreset = nil // restore the menu's title to the active preset
        case 1000: break
        default:
            wantsCustomField = false
            controller.choosePreset(Self.presets[tag - 1])
        }
    }

    @objc private func lockTapped() { controller.lockCurrentRatio() }

    // MARK: Field editing (Enter applies, Esc reverts, both give the keys back to the overlay)

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.insertNewline(_:)) {
            // Applied here; handing focus back ends editing, which must not apply a second time.
            apply(control)
            reverting = true
            controller.returnFocusToOverlay()
            reverting = false
            return true
        }
        if selector == #selector(NSResponder.cancelOperation(_:)) {
            reverting = true
            wantsCustomField = false
            controller.returnFocusToOverlay()
            reverting = false
            controller.refresh() // hides the custom-ratio field and restores the field values
            return true
        }
        return false
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard !reverting, let f = obj.object as? NSControl else { return }
        apply(f) // Tab or a click elsewhere also applies
    }

    private func apply(_ control: NSControl) {
        guard let field = control as? NSTextField else { return }
        if field === ratioField {
            let text = field.stringValue.trimmingCharacters(in: .whitespaces)
            if !text.isEmpty, !controller.chooseCustomRatio(text) { NSSound.beep() }
            wantsCustomField = false
            return
        }
        guard let value = Int(field.stringValue.trimmingCharacters(in: .whitespaces)) else { NSSound.beep(); return }
        let isWidth = field === widthField
        if !controller.enterSize(width: isWidth ? value : nil, height: isWidth ? nil : value) { NSSound.beep() }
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

final class FirstMousePopUp: NSPopUpButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class FirstMouseTextField: NSTextField {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override init(frame: NSRect) {
        super.init(frame: frame)
        isEditable = true
        isBezeled = true
        bezelStyle = .roundedBezel
    }
    required init?(coder: NSCoder) { fatalError() }
}
