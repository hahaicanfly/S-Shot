import AppKit
import SShotCore

/// Annotation canvas: shows the screenshot and records strokes in image-pixel coordinates (FR-7, 8, 9).
final class CanvasView: NSView {
    let base: CGImage
    let scale: CGFloat
    var document = AnnotationDocument() { didSet { refreshCommitted() } }
    /// Base + committed annotations, re-rendered only when the document changes (not on every drag event).
    private var committed: NSImage
    var tool: AnnotationTool = .pen
    var style = AnnotationStyle.default
    private var current: Annotation? { didSet { needsDisplay = true } }

    init(image: CGImage, size: CGSize, scale: CGFloat) {
        base = image
        self.scale = scale
        committed = NSImage(cgImage: image, size: size)
        super.init(frame: CGRect(origin: .zero, size: size))
    }

    private func refreshCommitted() {
        committed = NSImage(cgImage: AnnotationRenderer.render(base: base, annotations: document.annotations, scale: scale),
                            size: bounds.size)
        needsDisplay = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    private func imagePoint(_ e: NSEvent) -> CGPoint {
        let p = convert(e.locationInWindow, from: nil)
        return CGPoint(x: p.x * CGFloat(base.width) / bounds.width, y: p.y * CGFloat(base.height) / bounds.height)
    }

    override func mouseDown(with event: NSEvent) {
        let p = imagePoint(event)
        current = Annotation(tool: tool, style: style, points: [p, p])
    }
    override func mouseDragged(with event: NSEvent) {
        guard var a = current else { return }
        let p = imagePoint(event)
        if a.tool == .pen { a.points.append(p) } else { a.points = [a.points[0], p] }
        current = a
    }
    override func mouseUp(with event: NSEvent) {
        guard var a = current else { return }
        let p = imagePoint(event)
        if a.tool == .pen { a.points.append(p) } else { a.points = [a.points[0], p] }
        current = nil
        if a.points.count >= 2, a.points.first != a.points.last || a.tool == .pen { document.add(a) }
    }

    override func draw(_ dirtyRect: NSRect) {
        committed.draw(in: bounds, from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
        guard let current, let ctx = NSGraphicsContext.current?.cgContext else { return }
        // View is flipped (top-left origin); scale view points to image pixels for the live stroke.
        ctx.saveGState()
        ctx.scaleBy(x: bounds.width / CGFloat(base.width), y: bounds.height / CGFloat(base.height))
        AnnotationRenderer.draw([current], in: ctx, scale: scale)
        ctx.restoreGState()
    }

    func undo() { document.undo() }
    func redo() { document.redo() }
}

@MainActor
final class AnnotationWindowController: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private let canvas: CanvasView
    private let image: CGImage
    /// Returns true when output succeeded; on false the window stays open so the work isn't lost.
    private let onDone: ([Annotation]) -> Bool
    private var finished = false
    var onClose: (() -> Void)?

    init(image: CGImage, scale: CGFloat, onDone: @escaping ([Annotation]) -> Bool) {
        self.image = image
        self.onDone = onDone
        let screen = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1200, height: 800)
        var size = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        let fit = min(1, (screen.width * 0.8) / size.width, (screen.height * 0.75) / size.height)
        size = CGSize(width: size.width * fit, height: size.height * fit)
        canvas = CanvasView(image: image, size: size, scale: scale)
        window = NSWindow(contentRect: CGRect(origin: .zero, size: CGSize(width: max(size.width, 520), height: size.height + 44)),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init()
        window.title = "S-Shot 標註"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = buildContent(canvasSize: size)
        window.center()
    }

    private func buildContent(canvasSize: CGSize) -> NSView {
        let tools = NSSegmentedControl(labels: ["畫筆", "箭頭", "矩形"], trackingMode: .selectOne,
                                       target: self, action: #selector(toolChanged(_:)))
        tools.selectedSegment = 0
        let color = NSColorWell(frame: NSRect(x: 0, y: 0, width: 36, height: 24))
        color.color = .systemRed
        color.target = self; color.action = #selector(colorChanged(_:))
        let width = NSPopUpButton(frame: .zero, pullsDown: false)
        width.addItems(withTitles: AnnotationStyle.allowedLineWidths.map { "\(Int($0)) pt" })
        width.selectItem(at: 1)
        width.target = self; width.action = #selector(widthChanged(_:))
        let undo = NSButton(title: "撤銷", target: self, action: #selector(undoAction))
        let redo = NSButton(title: "重做", target: self, action: #selector(redoAction))
        let cancel = NSButton(title: "取消", target: self, action: #selector(cancelAction))
        let done = NSButton(title: "完成", target: self, action: #selector(doneAction))
        done.keyEquivalent = "\r"
        let spacer = NSView()
        let bar = NSStackView(views: [tools, color, width, undo, redo, spacer, cancel, done])
        bar.spacing = 8
        bar.edgeInsets = NSEdgeInsets(top: 8, left: 10, bottom: 8, right: 10)
        let stack = NSStackView(views: [bar, canvas])
        stack.orientation = .vertical
        stack.spacing = 0
        stack.alignment = .leading
        canvas.widthAnchor.constraint(equalToConstant: canvasSize.width).isActive = true
        canvas.heightAnchor.constraint(equalToConstant: canvasSize.height).isActive = true
        return stack
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(canvas)
        installKeyMonitor()
    }

    private var monitor: Any?
    private func installKeyMonitor() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self, e.window === self.window else { return e }
            if e.keyCode == 53 { self.finish(done: false); return nil } // Esc = Cancel: no output
            guard e.modifierFlags.contains(.command), e.charactersIgnoringModifiers?.lowercased() == "z" else { return e }
            if e.modifierFlags.contains(.shift) { self.canvas.redo() } else { self.canvas.undo() }
            return nil
        }
    }

    @objc private func toolChanged(_ s: NSSegmentedControl) {
        canvas.tool = [.pen, .arrow, .rectangle][s.selectedSegment]
    }
    @objc private func colorChanged(_ w: NSColorWell) {
        let c = w.color.usingColorSpace(.sRGB) ?? .red
        canvas.style.color = RGBAColor(red: c.redComponent, green: c.greenComponent, blue: c.blueComponent, alpha: c.alphaComponent)
    }
    @objc private func widthChanged(_ p: NSPopUpButton) {
        canvas.style.lineWidth = AnnotationStyle.allowedLineWidths[p.indexOfSelectedItem]
    }
    @objc private func undoAction() { canvas.undo() }
    @objc private func redoAction() { canvas.redo() }
    @objc private func cancelAction() { finish(done: false) }
    @objc private func doneAction() { finish(done: true) }

    private func finish(done: Bool) {
        guard !finished else { return }
        finished = true
        if done, !onDone(canvas.document.annotations) {
            finished = false
            return
        }
        window.close()
    }

    func windowWillClose(_ notification: Notification) {
        finished = true
        if let monitor { NSEvent.removeMonitor(monitor) }
        onClose?()
    }
}
