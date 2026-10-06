import AppKit
import SShotCore

/// Annotation canvas. Gesture decisions live in `DrawingSession` (SShotCore); this view converts
/// coordinates, forwards mouse events and draws (FR-7, 8, 9, 16–18, 21).
final class CanvasView: NSView {
    let base: CGImage
    let scale: CGFloat
    var session: DrawingSession
    var document = AnnotationDocument() { didSet { refreshCommitted() } }
    /// Called when a gesture asks for text input at an image-pixel point.
    var onPlaceText: ((CGPoint) -> Void)?
    /// Called with the OCR region (image pixels) when a text-selection drag ends.
    var onRecognizeText: ((CGRect) -> Void)?
    /// Base + committed annotations, re-rendered only when the document changes (not on every drag event).
    private var committed: NSImage

    init(image: CGImage, scale: CGFloat, preferences: AnnotationPreferences) {
        base = image
        self.scale = scale
        session = DrawingSession(preferences: preferences)
        let size = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        committed = NSImage(cgImage: image, size: size)
        super.init(frame: CGRect(origin: .zero, size: size))
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    private func refreshCommitted() {
        committed = NSImage(cgImage: AnnotationRenderer.render(base: base, annotations: document.annotations, scale: scale),
                            size: bounds.size)
        needsDisplay = true
    }

    /// View point → image pixel.
    func imagePoint(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x * CGFloat(base.width) / bounds.width, y: p.y * CGFloat(base.height) / bounds.height)
    }

    /// Image pixel → view point.
    func viewPoint(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x * bounds.width / CGFloat(base.width), y: p.y * bounds.height / CGFloat(base.height))
    }

    private func imagePoint(_ e: NSEvent) -> CGPoint { imagePoint(convert(e.locationInWindow, from: nil)) }

    override func mouseDown(with event: NSEvent) {
        handle(session.begin(at: imagePoint(event), nextNumber: document.nextNumber))
        needsDisplay = true
    }
    override func mouseDragged(with event: NSEvent) {
        session.move(to: imagePoint(event))
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        handle(session.end(at: imagePoint(event)))
        needsDisplay = true
    }

    private func handle(_ outcome: GestureOutcome) {
        switch outcome {
        case .none: break
        case .add(let a): document.add(a)
        case .placeText(let p): onPlaceText?(p)
        case .recognizeText(let rect): onRecognizeText?(rect)
        case .replace(let i, let a): document.replace(at: i, with: a)
        case .remove(let i): document.remove(at: i)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        committed.draw(in: bounds, from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        // View is flipped (top-left origin); scale view points to image pixels for live previews.
        ctx.saveGState()
        ctx.scaleBy(x: bounds.width / CGFloat(base.width), y: bounds.height / CGFloat(base.height))
        if let current = session.current { AnnotationRenderer.draw([current], in: ctx, scale: scale) }
        if let selection = session.selection {
            ctx.setFillColor(NSColor.systemBlue.withAlphaComponent(0.15).cgColor)
            ctx.fill(selection)
            ctx.setStrokeColor(NSColor.systemBlue.cgColor)
            ctx.setLineWidth(1 * scale)
            ctx.stroke(selection)
        }
        ctx.restoreGState()
    }
}

/// Keeps a smaller-than-viewport canvas centred inside the scroll view.
final class CenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposedBounds)
        guard let doc = documentView else { return rect }
        if rect.width > doc.frame.width { rect.origin.x = (doc.frame.width - rect.width) / 2 }
        if rect.height > doc.frame.height { rect.origin.y = (doc.frame.height - rect.height) / 2 }
        return rect
    }
}

@MainActor
final class AnnotationWindowController: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    private static let toolOrder: [(AnnotationTool, String)] = [
        (.pen, "畫筆"), (.arrow, "箭頭"), (.rectangle, "矩形"), (.ellipse, "橢圓"),
        (.highlighter, "螢光筆"), (.number, "編號"), (.text, "文字"), (.redact, "遮蔽"),
    ]

    private let window: NSWindow
    private let canvas: CanvasView
    private let scrollView = NSScrollView()
    private let recognizer: TextRecognizer
    /// Returns true when output succeeded; on false the window stays open so the work isn't lost.
    private let onDone: ([Annotation]) -> Bool
    private var finished = false
    var onClose: (() -> Void)?
    /// Persists the last-used tool and style (FR-8).
    var onPreferencesChange: ((AnnotationPreferences) -> Void)?

    private var toolControl: NSSegmentedControl!
    private var colorWell: NSColorWell!
    private var widthPopup: NSPopUpButton!
    private var textSizePopup: NSPopUpButton!
    private var redactPopup: NSPopUpButton!
    private var textField: NSTextField?
    private var textPoint: CGPoint = .zero

    init(image: CGImage, scale: CGFloat, preferences: AnnotationPreferences,
         recognizer: TextRecognizer = VisionTextRecognizer(), onDone: @escaping ([Annotation]) -> Bool) {
        self.onDone = onDone
        self.recognizer = recognizer
        canvas = CanvasView(image: image, scale: scale, preferences: preferences)
        let screen = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1200, height: 800)
        let viewport = CGSize(width: screen.width * 0.8, height: screen.height * 0.75)
        let fit = Zoom.fit(content: canvas.frame.size, in: viewport)
        let shown = CGSize(width: canvas.frame.width * fit, height: canvas.frame.height * fit)
        window = NSWindow(contentRect: CGRect(origin: .zero, size: CGSize(width: max(shown.width, 960), height: shown.height + 44)),
                          styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        super.init()
        window.title = "S-Shot 標註"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = buildContent()
        scrollView.magnification = fit
        window.center()
        canvas.onPlaceText = { [weak self] p in self?.beginText(at: p) }
        canvas.onRecognizeText = { [weak self] rect in self?.recognizeText(in: rect) }
        syncToolbar()
    }

    // MARK: Layout

    private func buildContent() -> NSView {
        toolControl = NSSegmentedControl(labels: Self.toolOrder.map(\.1), trackingMode: .selectOne,
                                         target: self, action: #selector(toolChanged(_:)))
        let swatches = NSStackView(views: AnnotationStyle.presetColors.enumerated().map { i, c in swatch(c, tag: i) })
        swatches.spacing = 3
        colorWell = NSColorWell(frame: NSRect(x: 0, y: 0, width: 36, height: 24))
        colorWell.target = self; colorWell.action = #selector(colorChanged(_:))
        widthPopup = popup(AnnotationStyle.allowedLineWidths.map { "\(Int($0)) pt" }, #selector(widthChanged(_:)))
        textSizePopup = popup(["小", "中", "大"], #selector(textSizeChanged(_:)))
        redactPopup = popup(["馬賽克", "模糊"], #selector(redactChanged(_:)))
        let undo = NSButton(title: "撤銷", target: self, action: #selector(undoAction))
        let redo = NSButton(title: "重做", target: self, action: #selector(redoAction))
        let ocr = NSButton(title: "擷取文字", target: self, action: #selector(ocrAction))
        let cancel = NSButton(title: "取消", target: self, action: #selector(cancelAction))
        let done = NSButton(title: "完成", target: self, action: #selector(doneAction))
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let bar = NSStackView(views: [toolControl, swatches, colorWell, widthPopup, textSizePopup, redactPopup,
                                      undo, redo, ocr, spacer, cancel, done])
        bar.spacing = 8
        bar.edgeInsets = NSEdgeInsets(top: 8, left: 10, bottom: 8, right: 10)

        scrollView.contentView = CenteringClipView()
        scrollView.documentView = canvas
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.allowsMagnification = true
        scrollView.minMagnification = Zoom.steps.first!
        scrollView.maxMagnification = Zoom.steps.last!
        scrollView.backgroundColor = .underPageBackgroundColor

        let stack = NSStackView(views: [bar, scrollView])
        stack.orientation = .vertical
        stack.spacing = 0
        stack.alignment = .leading
        stack.setHuggingPriority(.defaultLow, for: .vertical)
        bar.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        scrollView.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        return stack
    }

    private func popup(_ titles: [String], _ action: Selector) -> NSPopUpButton {
        let p = NSPopUpButton(frame: .zero, pullsDown: false)
        p.addItems(withTitles: titles)
        p.target = self; p.action = action
        return p
    }

    private func swatch(_ c: RGBAColor, tag: Int) -> NSButton {
        let b = NSButton(title: "", target: self, action: #selector(presetChosen(_:)))
        b.tag = tag
        b.isBordered = false
        b.wantsLayer = true
        b.layer?.backgroundColor = NSColor(srgbRed: c.red, green: c.green, blue: c.blue, alpha: c.alpha).cgColor
        b.layer?.cornerRadius = 9
        b.layer?.borderWidth = 1
        b.layer?.borderColor = NSColor.separatorColor.cgColor
        b.widthAnchor.constraint(equalToConstant: 18).isActive = true
        b.heightAnchor.constraint(equalToConstant: 18).isActive = true
        return b
    }

    /// Reflects `canvas.session` in the toolbar and persists it.
    private func syncToolbar() {
        let s = canvas.session
        toolControl.selectedSegment = Self.toolOrder.firstIndex { $0.0 == s.tool } ?? 0
        let c = s.style.color
        colorWell.color = NSColor(srgbRed: c.red, green: c.green, blue: c.blue, alpha: c.alpha)
        widthPopup.selectItem(at: AnnotationStyle.allowedLineWidths.firstIndex(of: s.style.lineWidth) ?? 1)
        textSizePopup.selectItem(at: TextSize.allCases.firstIndex(of: s.textSize) ?? 1)
        redactPopup.selectItem(at: RedactEffect.allCases.firstIndex(of: s.redactEffect) ?? 0)
        textSizePopup.isHidden = s.tool != .text
        redactPopup.isHidden = s.tool != .redact
        widthPopup.isHidden = s.tool == .text || s.tool == .redact
        onPreferencesChange?(s.preferences)
    }

    // MARK: Lifecycle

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
            return self.handleKey(e) ? nil : e
        }
    }

    /// Returns true when the key was consumed.
    private func handleKey(_ e: NSEvent) -> Bool {
        if textField != nil { return false } // the text field handles Return / Esc itself
        let isReturn = e.keyCode == 36 || e.keyCode == 76
        if canvas.session.isSelectingText {
            if e.keyCode == 53 { stopSelectingText(); return true }
            if isReturn { stopSelectingText(); recognizeText(in: nil); return true }
            return false
        }
        if isReturn { finish(done: true); return true }
        guard let command = AnnotatorKeymap.command(characters: e.charactersIgnoringModifiers ?? "",
                                                    modifiers: Self.modifiers(e.modifierFlags), keyCode: e.keyCode) else { return false }
        switch command {
        case .tool(let t): canvas.session.tool = t; syncToolbar()
        case .lineWidth(let w): canvas.session.style.lineWidth = w; syncToolbar()
        case .undo: canvas.document.undo()
        case .redo: canvas.document.redo()
        case .zoomIn: scrollView.animator().magnification = Zoom.zoomIn(from: scrollView.magnification)
        case .zoomOut: scrollView.animator().magnification = Zoom.zoomOut(from: scrollView.magnification)
        case .zoomToFit:
            scrollView.animator().magnification = Zoom.fit(content: canvas.frame.size, in: scrollView.contentSize)
        case .cancel: finish(done: false)
        }
        return true
    }

    private static func modifiers(_ f: NSEvent.ModifierFlags) -> HotkeyModifiers {
        var m: HotkeyModifiers = []
        if f.contains(.command) { m.insert(.command) }
        if f.contains(.shift) { m.insert(.shift) }
        if f.contains(.option) { m.insert(.option) }
        if f.contains(.control) { m.insert(.control) }
        return m
    }

    // MARK: Toolbar actions

    @objc private func toolChanged(_ s: NSSegmentedControl) {
        canvas.session.tool = Self.toolOrder[s.selectedSegment].0
        syncToolbar()
    }
    @objc private func presetChosen(_ b: NSButton) {
        canvas.session.style.color = AnnotationStyle.presetColors[b.tag]
        syncToolbar()
    }
    @objc private func colorChanged(_ w: NSColorWell) {
        let c = w.color.usingColorSpace(.sRGB) ?? .red
        canvas.session.style.color = RGBAColor(red: c.redComponent, green: c.greenComponent, blue: c.blueComponent, alpha: c.alphaComponent)
        syncToolbar()
    }
    @objc private func widthChanged(_ p: NSPopUpButton) {
        canvas.session.style.lineWidth = AnnotationStyle.allowedLineWidths[p.indexOfSelectedItem]
        syncToolbar()
    }
    @objc private func textSizeChanged(_ p: NSPopUpButton) {
        canvas.session.textSize = TextSize.allCases[p.indexOfSelectedItem]
        syncToolbar()
    }
    @objc private func redactChanged(_ p: NSPopUpButton) {
        canvas.session.redactEffect = RedactEffect.allCases[p.indexOfSelectedItem]
        syncToolbar()
    }
    @objc private func undoAction() { canvas.document.undo() }
    @objc private func redoAction() { canvas.document.redo() }
    @objc private func cancelAction() { finish(done: false) }
    @objc private func doneAction() { finish(done: true) }

    // MARK: Text (FR-17)

    private func beginText(at imagePoint: CGPoint) {
        textPoint = imagePoint
        let field = NSTextField(string: "")
        let c = canvas.session.style.color
        let fontSize = canvas.session.textSize.points
        field.font = .systemFont(ofSize: fontSize)
        field.textColor = NSColor(srgbRed: c.red, green: c.green, blue: c.blue, alpha: c.alpha)
        field.isBordered = true
        field.drawsBackground = false
        field.focusRingType = .none
        field.placeholderString = "輸入文字,Enter 完成"
        field.delegate = self
        field.frame = CGRect(origin: canvas.viewPoint(imagePoint), size: CGSize(width: 240, height: fontSize * 1.5))
        canvas.addSubview(field)
        textField = field
        window.makeFirstResponder(field)
    }

    private func endText(commit: Bool) {
        guard let field = textField else { return }
        textField = nil
        if commit, let a = canvas.session.textAnnotation(field.stringValue, at: textPoint) { canvas.document.add(a) }
        field.removeFromSuperview()
        window.makeFirstResponder(canvas)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)): endText(commit: true); return true
        case #selector(NSResponder.cancelOperation(_:)): endText(commit: false); return true
        default: return false
        }
    }

    func controlTextDidEndEditing(_ obj: Notification) { endText(commit: true) }

    // MARK: OCR (FR-21)

    @objc private func ocrAction() {
        guard !canvas.session.isSelectingText else { return } // keep NSCursor push/pop balanced
        canvas.session.isSelectingText = true
        NSCursor.crosshair.push()
        HUD.shared.show("拖曳框選要辨識的範圍;按 Enter 辨識整張,Esc 取消", duration: .seconds(4))
    }

    private func stopSelectingText() {
        canvas.session.cancelSelection()
        NSCursor.pop()
        canvas.needsDisplay = true
    }

    private func recognizeText(in rect: CGRect?) {
        if rect != nil { NSCursor.pop() }
        let region = OCRText.region(of: canvas.base, selection: rect)
        let recognizer = self.recognizer
        Task { @MainActor in
            do {
                let text = OCRText.joined(try await recognizer.recognize(region))
                guard !text.isEmpty else { return HUD.shared.show("未辨識到文字") }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                HUD.shared.show("已複製 \(text.split(separator: "\n").count) 行文字到剪貼簿")
            } catch {
                HUD.shared.show("文字辨識失敗:\(error.localizedDescription)")
            }
        }
    }

    // MARK: Finish

    private func finish(done: Bool) {
        guard !finished else { return }
        endText(commit: true)
        finished = true
        if done, !onDone(canvas.document.annotations) {
            finished = false
            return
        }
        window.close()
    }

    func windowWillClose(_ notification: Notification) {
        finished = true
        if canvas.session.isSelectingText { NSCursor.pop() }
        if let monitor { NSEvent.removeMonitor(monitor) }
        onClose?()
    }
}
