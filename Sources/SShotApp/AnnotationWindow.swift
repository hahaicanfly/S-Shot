import AppKit
import SShotCore

/// What an editor has produced so far: annotations plus whole-image operations such as invert (FR-57).
struct EditState {
    var annotations: [Annotation]
    var imageOperations: [ImageOperation]
}

/// Annotation canvas. Gesture decisions live in `DrawingSession` (SShotCore); this view converts
/// coordinates, forwards mouse events and draws (FR-7, 8, 9, 16–18, 21, 29).
final class CanvasView: NSView {
    let base: CGImage
    let scale: CGFloat
    var session: DrawingSession
    var document = AnnotationDocument() { didSet { refreshCommitted(); onDocumentChange?() } }
    /// Called after every document change (add, edit, delete, undo, redo).
    var onDocumentChange: (() -> Void)?
    /// Called when a gesture asks for text input at an image-pixel point.
    var onPlaceText: ((CGPoint) -> Void)?
    /// Called with the OCR region (image pixels) when a text-selection drag ends.
    var onRecognizeText: ((CGRect) -> Void)?
    /// Called with the index of a text annotation that was double-clicked (FR-29).
    var onEditText: ((Int) -> Void)?
    /// Called after a gesture or command that may have changed the selection.
    var onSelectionChange: (() -> Void)?
    /// True from a double-click handed to `onEditText` until its mouseUp, so that click's
    /// drag/up events are not treated as a gesture (and do not un-hide the edited text).
    private var clickHandedOff = false
    /// Left out of the committed layer while it is dragged or re-edited, so it is not drawn twice.
    var hiddenIndex: Int? { didSet { if hiddenIndex != oldValue { refreshCommitted() } } }
    /// Base + committed annotations, re-rendered only when the document changes (not on every drag event).
    private var committed: NSImage
    private var invertedCache: (operations: [ImageOperation], image: CGImage)?

    /// The captured image with the document's whole-image operations applied (FR-57); cached until they change.
    var displayBase: CGImage {
        let ops = document.imageOperations
        if ops.isEmpty { return base }
        if let cache = invertedCache, cache.operations == ops { return cache.image }
        let image = ImageOperations.apply(ops, to: base)
        invertedCache = (ops, image)
        return image
    }

    init(image: CGImage, scale: CGFloat, preferences: AnnotationPreferences) {
        base = image
        self.scale = scale
        session = DrawingSession(preferences: preferences)
        session.scale = scale
        let size = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        committed = NSImage(cgImage: image, size: size)
        super.init(frame: CGRect(origin: .zero, size: size))
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    private func refreshCommitted() {
        let shown = document.annotations.enumerated()
            .filter { $0.offset != hiddenIndex && !session.erasing.contains($0.offset) }.map(\.element)
        committed = NSImage(cgImage: AnnotationRenderer.render(base: displayBase, annotations: shown, scale: scale), size: bounds.size)
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    /// Cursor feedback for grabbable annotations (FR-29). macOS 14 has no public diagonal-resize
    /// cursor, so handles use the crosshair.
    override func mouseMoved(with event: NSEvent) {
        guard !session.isSelectingText else { return }
        switch session.hover(at: imagePoint(event), annotations: document.annotations) {
        case .none: NSCursor.arrow.set()
        case .body: NSCursor.openHand.set()
        case .handle: NSCursor.crosshair.set()
        case .erase: NSCursor.disappearingItem.set()
        }
    }

    /// Undo/redo outside a gesture: the selection index may now name another annotation.
    /// Inverts every colour of the captured image; one undo step (FR-57).
    func invertImage() { session.documentDidChange(); hiddenIndex = nil; document.apply(.invert); onSelectionChange?() }
    func undo() { session.documentDidChange(); hiddenIndex = nil; document.undo(); onSelectionChange?() }
    func redo() { session.documentDidChange(); hiddenIndex = nil; document.redo(); onSelectionChange?() }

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
        clickHandedOff = false // a new press ends any earlier click, even if its mouseUp went elsewhere
        let p = imagePoint(event)
        if event.clickCount == 2, !session.isSelectingText, session.tool != .eraser,
           let i = session.textEditTarget(at: p, annotations: document.annotations) {
            clickHandedOff = true
            onEditText?(i)
            return
        }
        apply(session.begin(at: p, nextNumber: document.nextNumber, annotations: document.annotations))
        if !session.erasing.isEmpty { refreshCommitted() }
        onSelectionChange?()
        needsDisplay = true
    }
    override func mouseDragged(with event: NSEvent) {
        guard !clickHandedOff else { return }
        let erased = session.erasing.count
        session.move(to: imagePoint(event))
        if let i = session.editingIndex { hiddenIndex = i }
        if session.erasing.count != erased { refreshCommitted() } // swept items disappear as the eraser passes
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        guard !clickHandedOff else { clickHandedOff = false; return }
        let outcome = session.end(at: imagePoint(event))
        hiddenIndex = nil
        apply(outcome)
        needsDisplay = true
    }

    func apply(_ outcome: GestureOutcome) {
        switch outcome {
        case .none: break
        case .add(let a): document.add(a)
        case .placeText(let p): onPlaceText?(p)
        case .recognizeText(let rect): onRecognizeText?(rect)
        case .replace(let i, let a): document.replace(at: i, with: a)
        case .remove(let i):
            session.documentDidChange() // later indices shift, so no selection survives a removal
            document.remove(at: i)
            onSelectionChange?()
        case .removeAll(let indices):
            session.documentDidChange()
            document.remove(at: indices)
            onSelectionChange?()
        }
    }

    private func drawSpotlightOutline(_ a: Annotation, in ctx: CGContext) {
        guard let first = a.points.first, let last = a.points.last else { return }
        ctx.saveGState()
        ctx.setStrokeColor(CGColor(gray: 1, alpha: 1))
        ctx.setLineWidth(2 * scale)
        ctx.setLineDash(phase: 0, lengths: [6 * scale, 4 * scale])
        ctx.stroke(SelectionGeometry.normalizedRect(from: first, to: last))
        ctx.restoreGState()
    }

    override func draw(_ dirtyRect: NSRect) {
        committed.draw(in: bounds, from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        // View is flipped (top-left origin); scale view points to image pixels for live previews.
        ctx.saveGState()
        ctx.scaleBy(x: bounds.width / CGFloat(base.width), y: bounds.height / CGFloat(base.height))
        // A spotlight under the pointer is previewed as an outline: its dim layer is drawn once, with the committed ones.
        for live in [session.current, session.editPreview].compactMap({ $0 }) {
            if live.tool == .spotlight { drawSpotlightOutline(live, in: ctx) } else { AnnotationRenderer.draw([live], in: ctx, scale: scale) }
        }
        drawSelection(in: ctx)
        if let selection = session.selection {
            ctx.setFillColor(Theme.brand.withAlphaComponent(0.15).cgColor)
            ctx.fill(selection)
            ctx.setStrokeColor(Theme.brand.cgColor)
            ctx.setLineWidth(1 * scale)
            ctx.stroke(selection)
        }
        ctx.restoreGState()
    }

    /// Dashed frame plus square handles around the selection (or its live preview while dragged).
    private func drawSelection(in ctx: CGContext) {
        guard let i = session.selectedIndex, document.annotations.indices.contains(i) else { return }
        let a = session.editPreview ?? document.annotations[i]
        // One screen point in image pixels, so the chrome keeps its size at any zoom.
        let unit = CGFloat(base.width) / bounds.width / (enclosingScrollView?.magnification ?? 1)
        ctx.saveGState()
        ctx.setStrokeColor(Theme.brand.cgColor)
        ctx.setLineWidth(1 * unit)
        ctx.setLineDash(phase: 0, lengths: [4 * unit, 3 * unit])
        ctx.stroke(AnnotationGeometry.frame(of: a, scale: scale).insetBy(dx: -3 * unit, dy: -3 * unit))
        ctx.setLineDash(phase: 0, lengths: [])
        let side = 8 * unit
        ctx.setFillColor(NSColor.white.cgColor)
        for h in AnnotationGeometry.handles(of: a) {
            let r = CGRect(x: h.point.x - side / 2, y: h.point.y - side / 2, width: side, height: side)
            ctx.fill(r)
            ctx.stroke(r)
        }
        ctx.restoreGState()
    }
}

/// Round colour swatch; the chosen one gets an accent ring with a gap around the colour (F-010 A).
final class SwatchButton: NSButton {
    private let swatchColor: NSColor
    var isChosen = false { didSet { if isChosen != oldValue { needsDisplay = true } } }

    init(color: NSColor, target: AnyObject, action: Selector) {
        swatchColor = color
        super.init(frame: CGRect(x: 0, y: 0, width: 22, height: 22))
        self.target = target
        self.action = action
        isBordered = false
        title = ""
        widthAnchor.constraint(equalToConstant: 22).isActive = true
        heightAnchor.constraint(equalToConstant: 22).isActive = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        if isChosen {
            NSColor.controlAccentColor.setStroke()
            let ring = NSBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1))
            ring.lineWidth = 2
            ring.stroke()
        }
        let dot = NSBezierPath(ovalIn: bounds.insetBy(dx: 4, dy: 4))
        swatchColor.setFill()
        dot.fill()
        NSColor.separatorColor.setStroke() // keeps white and black visible in either appearance
        dot.lineWidth = 1
        dot.stroke()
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
    /// Toolbar groups, order, icons and tooltips come from SShotCore (FR-31, F-010 A).
    private let language = ToolbarLanguage.current()

    private let window: NSWindow
    private let canvas: CanvasView
    private let scrollView = NSScrollView()
    private let recognizer: TextRecognizer
    private let scanner: BarcodeScanner = VisionBarcodeScanner()
    /// Returns true when output succeeded; on false the window stays open so the work isn't lost.
    private let onDone: (EditState) -> Bool
    private var finished = false
    var onClose: (() -> Void)?
    /// Receives the annotations after edits, coalesced so a burst of changes renders once.
    var onAnnotationsChange: ((EditState) -> Void)?
    /// Receives the image as it looks right now (annotations and invert applied) to pin to the screen (FR-54).
    var onPin: ((CGImage) -> Void)?
    private var pendingChange: DispatchWorkItem?
    /// Persists the last-used tool and style (FR-8).
    var onPreferencesChange: ((AnnotationPreferences) -> Void)?
    /// Re-checks the preview clipboard; polled while the window is open so a replacement shows up.
    var clipboardStatus: (() -> ClipboardStatus?)? { didSet { refreshClipboardStatus() } }
    private var clipboardPoll: Task<Void, Never>?

    /// One segmented control per tool group; exactly one segment across them is selected.
    private var toolGroups: [NSSegmentedControl] = []
    private var swatches: [SwatchButton] = []
    private var undoButton: NSButton!
    private var redoButton: NSButton!
    private let contextLabel = NSTextField(labelWithString: "")
    private let hintLabel = NSTextField(labelWithString: "")
    private var colorControls: NSView!
    /// True while OCR runs, so the options row says so.
    private var recognizing = false
    private var widthPopup: NSPopUpButton!
    private var textSizePopup: NSPopUpButton!
    private var redactPopup: NSPopUpButton!
    private let clipboardIcon = NSImageView()
    private let clipboardLabel = NSTextField(labelWithString: "")
    private let zoomLabel = NSTextField(labelWithString: "")
    private var textField: NSTextField?
    private var textPoint: CGPoint = .zero
    /// Index of the text annotation being re-edited; nil while typing a new one (FR-29).
    private var editingTextIndex: Int?

    init(image: CGImage, scale: CGFloat, preferences: AnnotationPreferences,
         recognizer: TextRecognizer = FallbackTextRecognizer.standard(), title: String? = nil,
         onDone: @escaping (EditState) -> Bool) {
        self.onDone = onDone
        self.recognizer = recognizer
        canvas = CanvasView(image: image, scale: scale, preferences: preferences)
        let screen = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1200, height: 800)
        let viewport = CGSize(width: screen.width * 0.8, height: screen.height * 0.75)
        let fit = Zoom.fit(content: canvas.frame.size, in: viewport)
        let shown = CGSize(width: canvas.frame.width * fit, height: canvas.frame.height * fit)
        // Toolbar 44 + options row 28 + status bar 28.
        window = NSWindow(contentRect: CGRect(origin: .zero, size: CGSize(width: max(shown.width, 960), height: shown.height + 100)),
                          styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        super.init()
        window.title = title ?? AnnotatorStatus.title(pixelWidth: image.width, pixelHeight: image.height)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = buildContent()
        scrollView.magnification = fit
        updateZoomLabel()
        window.center()
        canvas.onPlaceText = { [weak self] p in self?.beginText(at: p) }
        canvas.onRecognizeText = { [weak self] rect in self?.recognizeText(in: rect) }
        canvas.onEditText = { [weak self] i in self?.editText(at: i) }
        canvas.onSelectionChange = { [weak self] in self?.updateOptionBar() }
        canvas.onDocumentChange = { [weak self] in
            self?.updateUndoButtons()
            self?.scheduleAnnotationsChange()
        }
        syncToolbar()
    }

    // MARK: Layout

    private func buildContent() -> NSView {
        toolGroups = AnnotatorToolbar.toolGroups.enumerated().map { g, tools in
            let control = NSSegmentedControl(labels: tools.map { _ in "" }, trackingMode: .selectOne,
                                             target: self, action: #selector(toolChanged(_:)))
            control.tag = g
            for (i, tool) in tools.enumerated() {
                let item = AnnotatorToolbar.item(for: tool)
                if let image = symbol(item) {
                    control.setImage(image, forSegment: i)
                } else {
                    control.setLabel(item.title(language), forSegment: i)
                }
                control.setToolTip(item.tooltip(language), forSegment: i)
            }
            return control
        }
        undoButton = iconButton(AnnotatorToolbar.undo, #selector(undoAction))
        redoButton = iconButton(AnnotatorToolbar.redo, #selector(redoAction))
        let invert = iconButton(AnnotatorToolbar.invert, #selector(invertAction))
        let ocr = iconButton(AnnotatorToolbar.ocr, #selector(ocrAction))
        let pin = iconButton(AnnotatorToolbar.pin, #selector(pinAction))
        let cancel = textButton(AnnotatorToolbar.cancel, #selector(cancelAction))
        let done = textButton(AnnotatorToolbar.done, #selector(doneAction))
        done.bezelColor = .controlAccentColor
        done.contentTintColor = .white
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let bar = NSStackView(views: toolGroups + [undoButton, redoButton, invert, ocr, pin, spacer, cancel, done])
        bar.spacing = Theme.Spacing.s
        bar.edgeInsets = NSEdgeInsets(top: Theme.Spacing.s, left: Theme.Spacing.m, bottom: Theme.Spacing.s, right: Theme.Spacing.m)
        bar.setCustomSpacing(Theme.Spacing.l, after: toolGroups.last!)
        bar.setCustomSpacing(Theme.Spacing.xs, after: undoButton)
        bar.setCustomSpacing(Theme.Spacing.l, after: redoButton)
        bar.setCustomSpacing(Theme.Spacing.xs, after: invert)

        widthPopup = popup(AnnotatorToolbar.lineWidthGroup, AnnotatorToolbar.lineWidths.map { ($0.item, Self.lineImage(width: $0.width)) },
                           #selector(widthChanged(_:)))
        textSizePopup = popup(AnnotatorToolbar.textSizeGroup, AnnotatorToolbar.textSizes.enumerated().map { i, e in
            (e.item, symbol(e.item, pointSize: [10, 13, 17][i]))
        }, #selector(textSizeChanged(_:)))
        redactPopup = popup(AnnotatorToolbar.redactEffectGroup, AnnotatorToolbar.redactEffects.map { ($0.item, symbol($0.item)) }, #selector(redactChanged(_:)))
        let optionsRow = buildOptionsRow()

        scrollView.contentView = CenteringClipView()
        scrollView.documentView = canvas
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.allowsMagnification = true
        scrollView.minMagnification = Zoom.steps.first!
        scrollView.maxMagnification = Zoom.steps.last!
        scrollView.backgroundColor = .underPageBackgroundColor
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(clipBoundsChanged),
                                               name: NSView.boundsDidChangeNotification, object: scrollView.contentView)
        decorateCanvas()

        let separator = NSBox()
        separator.boxType = .separator
        let statusBar = buildStatusBar()
        let topSeparator = NSBox()
        topSeparator.boxType = .separator
        let stack = NSStackView(views: [bar, optionsRow, topSeparator, scrollView, separator, statusBar])
        stack.orientation = .vertical
        stack.spacing = 0
        stack.alignment = .leading
        stack.setHuggingPriority(.defaultLow, for: .vertical)
        for view in [bar, optionsRow, topSeparator, scrollView, separator, statusBar] {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        return stack
    }

    /// Thin frame and soft shadow so the capture stands out from the page background.
    private func decorateCanvas() {
        canvas.wantsLayer = true
        guard let layer = canvas.layer else { return }
        layer.masksToBounds = false
        layer.borderWidth = 0.5
        layer.borderColor = NSColor.black.withAlphaComponent(0.2).cgColor
        layer.shadowColor = NSColor.black.cgColor
        layer.shadowOpacity = 0.3
        layer.shadowRadius = 6
        layer.shadowOffset = .zero
        layer.shadowPath = CGPath(rect: canvas.bounds, transform: nil)
    }

    /// Clipboard status on the left; zoom controls and the current zoom on the right (F-010 B).
    private func buildStatusBar() -> NSView {
        clipboardLabel.font = .systemFont(ofSize: 11)
        clipboardLabel.lineBreakMode = .byTruncatingTail
        clipboardIcon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 11, weight: .regular)
        zoomLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        zoomLabel.textColor = .secondaryLabelColor
        zoomLabel.alignment = .right
        zoomLabel.widthAnchor.constraint(equalToConstant: 40).isActive = true
        let fitButton = statusButton(L10n.tr("annotator.fitWindow"), #selector(zoomToFitAction))
        let actualButton = statusButton("100%", #selector(actualSizeAction))
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let bar = NSStackView(views: [clipboardIcon, clipboardLabel, spacer, fitButton, actualButton, zoomLabel])
        bar.spacing = 6
        bar.edgeInsets = NSEdgeInsets(top: 4, left: 10, bottom: 4, right: 10)
        bar.heightAnchor.constraint(equalToConstant: 27).isActive = true
        return bar
    }

    private func statusButton(_ title: String, _ action: Selector) -> NSButton {
        let b = NSButton(title: title, target: self, action: action)
        b.bezelStyle = .accessoryBarAction
        b.controlSize = .small
        b.font = .systemFont(ofSize: 11)
        return b
    }

    private func refreshClipboardStatus() {
        guard let status = clipboardStatus?() else {
            clipboardIcon.image = nil
            clipboardLabel.stringValue = ""
            return
        }
        clipboardIcon.image = NSImage(systemSymbolName: status.symbolName, accessibilityDescription: nil)
        let color: NSColor = status.isWarning ? .systemOrange : .secondaryLabelColor
        clipboardIcon.contentTintColor = color
        clipboardLabel.textColor = color
        clipboardLabel.stringValue = status.text
    }

    /// Called by the owner right after it updated the clipboard.
    func clipboardDidChange() { refreshClipboardStatus() }

    @objc private func clipBoundsChanged() { updateZoomLabel() }

    private func updateZoomLabel() {
        zoomLabel.stringValue = Zoom.percentText(scrollView.magnification)
    }

    @objc private func zoomToFitAction() {
        scrollView.animator().magnification = Zoom.fit(content: canvas.frame.size, in: scrollView.contentSize)
    }

    @objc private func actualSizeAction() { scrollView.animator().magnification = 1 }

    /// The item's SF Symbol (nil if this macOS lacks it, so callers fall back to text).
    private func symbol(_ item: ToolbarItem, pointSize: CGFloat? = nil) -> NSImage? {
        let image = NSImage(systemSymbolName: item.symbolName, accessibilityDescription: item.title(language))
        guard let pointSize else { return image }
        return image?.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: pointSize, weight: .regular))
    }

    /// Icon-only popup; each entry shows its image (or its title when there is none) and a tooltip.
    private func popup(_ group: ToolbarItem, _ entries: [(ToolbarItem, NSImage?)], _ action: Selector) -> NSPopUpButton {
        let p = NSPopUpButton(frame: .zero, pullsDown: false)
        p.setAccessibilityLabel(group.title(language))
        for (item, image) in entries {
            p.addItem(withTitle: image == nil ? item.title(language) : "")
            let menuItem = p.lastItem!
            menuItem.image = image
            menuItem.toolTip = item.tooltip(language)
            menuItem.setAccessibilityLabel(item.title(language))
        }
        p.target = self; p.action = action
        return p
    }

    private func iconButton(_ item: ToolbarItem, _ action: Selector) -> NSButton {
        let b: NSButton
        if let image = symbol(item) {
            b = NSButton(image: image, target: self, action: action)
            b.imagePosition = .imageOnly
        } else {
            b = NSButton(title: item.title(language), target: self, action: action)
        }
        b.bezelStyle = .rounded
        b.toolTip = item.tooltip(language)
        b.setAccessibilityLabel(item.title(language))
        return b
    }

    /// A sample stroke for the line-width popup, drawn as a template so it follows light/dark mode.
    private static func lineImage(width: CGFloat) -> NSImage {
        let image = NSImage(size: CGSize(width: 28, height: 14), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: CGRect(x: 2, y: (rect.height - width) / 2, width: rect.width - 4, height: width),
                         xRadius: width / 2, yRadius: width / 2).fill()
            return true
        }
        image.isTemplate = true
        return image
    }

    /// Context options under the toolbar: whom they apply to, then colour / width / size / effect, or a hint.
    private func buildOptionsRow() -> NSView {
        contextLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        contextLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        hintLabel.font = .systemFont(ofSize: 12)
        hintLabel.textColor = .secondaryLabelColor
        hintLabel.lineBreakMode = .byTruncatingTail
        swatches = AnnotationStyle.presetColors.enumerated().map { i, c in
            let b = SwatchButton(color: NSColor(srgbRed: c.red, green: c.green, blue: c.blue, alpha: c.alpha),
                                 target: self, action: #selector(presetChosen(_:)))
            b.tag = i
            return b
        }
        let custom = iconButton(AnnotatorToolbar.customColor, #selector(customColorAction))
        custom.bezelStyle = .accessoryBarAction
        custom.controlSize = .small
        let colors = NSStackView(views: swatches + [custom])
        colors.spacing = Theme.Spacing.xs
        colorControls = colors
        for p in [widthPopup!, textSizePopup!, redactPopup!] { p.controlSize = .small }
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let row = NSStackView(views: [contextLabel, colors, widthPopup, textSizePopup, redactPopup, hintLabel, spacer])
        row.spacing = Theme.Spacing.m
        row.edgeInsets = NSEdgeInsets(top: 0, left: Theme.Spacing.m, bottom: 0, right: Theme.Spacing.m)
        row.heightAnchor.constraint(equalToConstant: 28).isActive = true
        return row
    }

    /// "✕ Cancel" / "✓ Done": icon plus title, tooltip with the key.
    private func textButton(_ item: ToolbarItem, _ action: Selector) -> NSButton {
        let b = NSButton(title: item.title(language), target: self, action: action)
        if let image = symbol(item) {
            b.image = image
            b.imagePosition = .imageLeading
        }
        b.bezelStyle = .rounded
        b.toolTip = item.tooltip(language)
        return b
    }

    /// Reflects `canvas.session` in the toolbar and persists it.
    private func syncToolbar() {
        let s = canvas.session
        for (g, tools) in AnnotatorToolbar.toolGroups.enumerated() {
            toolGroups[g].selectedSegment = tools.firstIndex(of: s.tool) ?? -1
        }
        let selectedSwatch = AnnotationStyle.presetIndex(of: s.style.color)
        for (i, b) in swatches.enumerated() { b.isChosen = i == selectedSwatch }
        widthPopup.selectItem(at: AnnotationStyle.allowedLineWidths.firstIndex(of: s.style.lineWidth) ?? 1)
        textSizePopup.selectItem(at: TextSize.allCases.firstIndex(of: s.textSize) ?? 1)
        redactPopup.selectItem(at: RedactEffect.allCases.firstIndex(of: s.redactEffect) ?? 0)
        for p in [widthPopup!, textSizePopup!, redactPopup!] { // icon-only: say what is selected
            p.toolTip = p.selectedItem?.toolTip
            p.setAccessibilityValue(p.selectedItem?.accessibilityLabel())
        }
        updateOptionBar()
        updateUndoButtons()
        onPreferencesChange?(s.preferences)
    }

    /// Shows the options that apply to the selected annotation, or to the current tool when nothing is selected.
    private func updateOptionBar() {
        let s = canvas.session
        let mode: OptionBar.Mode = recognizing ? .recognizingText : s.isSelectingText ? .selectingText : .editing
        let state = OptionBar.state(tool: s.tool, selected: OptionBar.selectedKind(index: s.selectedIndex, in: canvas.document.annotations),
                                    mode: mode, language: language)
        contextLabel.stringValue = state.label
        colorControls.isHidden = !state.options.contains(.color)
        widthPopup.isHidden = !state.options.contains(.lineWidth)
        textSizePopup.isHidden = !state.options.contains(.textSize)
        redactPopup.isHidden = !state.options.contains(.redactEffect)
        hintLabel.stringValue = state.hint ?? ""
        hintLabel.isHidden = state.hint == nil
    }

    private func updateUndoButtons() {
        undoButton.isEnabled = canvas.document.canUndo
        redoButton.isEnabled = canvas.document.canRedo
    }

    // MARK: Lifecycle

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(canvas)
        installKeyMonitor()
        clipboardPoll?.cancel()
        clipboardPoll = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self else { return }
                self.refreshClipboardStatus()
            }
        }
    }

    /// Offsets the window from the previous one so several opened images do not stack exactly (F-022);
    /// returns the point for the next call. `.zero` starts a new cascade and leaves the window centred.
    func cascade(from point: NSPoint) -> NSPoint { window.cascadeTopLeft(from: point) }

    /// Brings an already open window back to the front (a card's "Go to window").
    func focus() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// What is drawn right now, including text still being typed, for "save all and quit" (F-011 DEC-4).
    func commitEdits() -> EditState {
        endText(commit: true)
        return currentEdits
    }

    private var currentEdits: EditState {
        EditState(annotations: canvas.document.annotations, imageOperations: canvas.document.imageOperations)
    }

    /// Closes without output, like Cancel (used once "save all" has saved this card).
    func dismiss() { finish(done: false) }

    /// The editor whose "+" last took the shared colour panel; only it may release the panel.
    private static weak var colorPanelOwner: AnnotationWindowController?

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
        case .tool(let t): selectTool(t)
        case .lineWidth(let w): restyle(.lineWidth(w))
        case .undo: canvas.undo()
        case .redo: canvas.redo()
        case .delete: canvas.apply(canvas.session.deleteSelection())
        case .zoomIn: scrollView.animator().magnification = Zoom.zoomIn(from: scrollView.magnification)
        case .zoomOut: scrollView.animator().magnification = Zoom.zoomOut(from: scrollView.magnification)
        case .zoomToFit: zoomToFitAction()
        case .cancel:
            // Esc first drops the selection; with nothing selected it closes the window as before.
            if canvas.session.clearSelection() {
                canvas.needsDisplay = true
                updateOptionBar()
            } else {
                finish(done: false)
            }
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
        selectTool(AnnotatorToolbar.toolGroups[s.tag][s.selectedSegment])
    }
    private func selectTool(_ t: AnnotationTool) {
        canvas.session.selectTool(t)
        canvas.needsDisplay = true
        syncToolbar()
    }
    @objc private func presetChosen(_ b: NSButton) {
        restyle(.color(AnnotationStyle.presetColors[b.tag]))
    }
    /// "+": the system colour panel, closed again with the window.
    @objc private func customColorAction() {
        let panel = NSColorPanel.shared
        let c = canvas.session.style.color
        panel.color = NSColor(srgbRed: c.red, green: c.green, blue: c.blue, alpha: c.alpha)
        panel.setTarget(self)
        panel.setAction(#selector(colorChanged(_:)))
        Self.colorPanelOwner = self
        panel.orderFront(nil)
    }
    @objc private func colorChanged(_ panel: NSColorPanel) {
        let c = panel.color.usingColorSpace(.sRGB) ?? .red
        restyle(.color(RGBAColor(red: c.redComponent, green: c.greenComponent, blue: c.blueComponent, alpha: c.alphaComponent)))
    }
    @objc private func widthChanged(_ p: NSPopUpButton) {
        restyle(.lineWidth(AnnotationStyle.allowedLineWidths[p.indexOfSelectedItem]))
    }
    @objc private func textSizeChanged(_ p: NSPopUpButton) {
        restyle(.textSize(TextSize.allCases[p.indexOfSelectedItem]))
    }
    @objc private func redactChanged(_ p: NSPopUpButton) {
        restyle(.redactEffect(RedactEffect.allCases[p.indexOfSelectedItem]))
    }
    /// Sets the default for new annotations and applies it to the selection when it fits (FR-29).
    private func restyle(_ change: StyleChange) {
        canvas.apply(canvas.session.apply(change, annotations: canvas.document.annotations))
        syncToolbar()
    }
    // While a text field is open the document must not change under it (its index would go stale).
    @objc private func pinAction() {
        guard textField == nil else { return }
        let edits = currentEdits
        onPin?(AnnotationRenderer.render(base: canvas.base, annotations: edits.annotations,
                                         imageOperations: edits.imageOperations, scale: canvas.scale))
    }
    @objc private func invertAction() { if textField == nil { canvas.invertImage() } }
    @objc private func undoAction() { if textField == nil { canvas.undo() } }
    @objc private func redoAction() { if textField == nil { canvas.redo() } }
    @objc private func cancelAction() { finish(done: false) }
    @objc private func doneAction() { finish(done: true) }

    // MARK: Text (FR-17)

    /// Re-opens a placed text annotation for editing; it is hidden from the canvas meanwhile (FR-29).
    private func editText(at index: Int) {
        let annotations = canvas.document.annotations
        guard textField == nil, annotations.indices.contains(index), let origin = annotations[index].points.first,
              case .text(let text, let size) = annotations[index].payload else { return }
        editingTextIndex = index
        canvas.hiddenIndex = index
        beginText(at: origin, text: text, size: size, color: annotations[index].style.color)
    }

    private func beginText(at imagePoint: CGPoint) {
        editingTextIndex = nil
        beginText(at: imagePoint, text: "", size: canvas.session.textSize, color: canvas.session.style.color)
    }

    private func beginText(at imagePoint: CGPoint, text: String, size: TextSize, color c: RGBAColor) {
        textPoint = imagePoint
        let field = NSTextField(string: text)
        let fontSize = size.points
        field.font = .systemFont(ofSize: fontSize)
        field.textColor = NSColor(srgbRed: c.red, green: c.green, blue: c.blue, alpha: c.alpha)
        field.isBordered = true
        field.drawsBackground = false
        field.focusRingType = .none
        field.placeholderString = L10n.tr("annotator.textPlaceholder")
        field.delegate = self
        field.frame = CGRect(origin: canvas.viewPoint(imagePoint), size: CGSize(width: 240, height: fontSize * 1.5))
        canvas.addSubview(field)
        textField = field
        window.makeFirstResponder(field)
    }

    private func endText(commit: Bool) {
        guard let field = textField else { return }
        textField = nil
        if let i = editingTextIndex {
            editingTextIndex = nil
            if commit {
                canvas.apply(canvas.session.editedText(field.stringValue, replacing: i, in: canvas.document.annotations))
            }
            canvas.hiddenIndex = nil
        } else if commit, let a = canvas.session.textAnnotation(field.stringValue, at: textPoint) {
            canvas.document.add(a)
        }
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
        canvas.session.clearSelection()
        canvas.session.isSelectingText = true
        canvas.needsDisplay = true
        updateOptionBar()
        NSCursor.crosshair.push()
    }

    private func stopSelectingText() {
        canvas.session.cancelSelection()
        NSCursor.pop()
        canvas.needsDisplay = true
        updateOptionBar()
    }

    private func recognizeText(in rect: CGRect?) {
        if rect != nil { NSCursor.pop() }
        let region = OCRText.region(of: canvas.displayBase, selection: rect)
        let recognizer = self.recognizer
        recognizing = true
        updateOptionBar()
        let scanner = self.scanner
        Task { @MainActor in
            defer {
                recognizing = false
                updateOptionBar()
            }
            async let found: [DetectedCode] = (try? await scanner.scan(region)) ?? []
            let outcome: Result<String, Error>
            do { outcome = .success(OCRText.joined(try await recognizer.recognize(region))) }
            catch { outcome = .failure(error) }
            let codes = await found
            if !codes.isEmpty {
                // FR-58 / DEC-4: a QR result window replaces the automatic text copy.
                QRResultPanel.present(codes, ocrText: (try? outcome.get()) ?? "", over: self.window)
                return
            }
            switch outcome {
            case .success(let text):
                guard !text.isEmpty else { return HUD.shared.show(L10n.tr("ocr.noText")) }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                HUD.shared.show(L10n.plural("ocr.copied", text.split(separator: "\n").count), kind: .success)
            case .failure(OCRError.timedOut):
                HUD.shared.show(L10n.tr("ocr.timedOut"), kind: .failure)
            case .failure(let error):
                HUD.shared.show(L10n.tr("ocr.failed", error.localizedDescription), kind: .failure)
            }
        }
    }

    private func scheduleAnnotationsChange() {
        pendingChange?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.finished else { return }
            self.onAnnotationsChange?(self.currentEdits)
        }
        pendingChange = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    // MARK: Finish

    private func finish(done: Bool) {
        guard !finished else { return }
        endText(commit: true)
        finished = true
        if done, !onDone(currentEdits) {
            finished = false
            return
        }
        window.close()
    }

    func windowWillClose(_ notification: Notification) {
        finished = true
        pendingChange?.cancel()
        clipboardPoll?.cancel()
        if canvas.session.isSelectingText { NSCursor.pop() }
        if let monitor { NSEvent.removeMonitor(monitor) }
        if Self.colorPanelOwner === self, NSColorPanel.sharedColorPanelExists {
            // The shared panel outlives this window; it must not keep messaging a closed controller.
            // Another open editor that took the panel later keeps it.
            NSColorPanel.shared.setTarget(nil)
            NSColorPanel.shared.setAction(nil)
            if NSColorPanel.shared.isVisible { NSColorPanel.shared.close() }
        }
        onClose?()
    }
}
