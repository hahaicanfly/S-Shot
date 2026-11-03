import AppKit
import SShotCore

/// A pinned image: a borderless, always-on-top panel owned by the app, so it outlives the annotation
/// window or card it came from (FR-54). Zoom with pinch, ⌥/⌘ + scroll, or ⌘+ / ⌘-; right-click for the menu.
@MainActor
final class PinWindowController: NSObject, NSWindowDelegate {
    private let panel: PinPanel
    private let captured: CapturedImage
    private let onCopy: (CapturedImage) -> Void
    private let onSave: (CapturedImage) -> Void
    /// Called once, after the panel has closed.
    var onClose: ((PinWindowController) -> Void)?

    /// `index` offsets successive pins so they do not stack exactly on top of each other.
    init(captured: CapturedImage, index: Int, onCopy: @escaping (CapturedImage) -> Void, onSave: @escaping (CapturedImage) -> Void) {
        self.captured = captured
        self.onCopy = onCopy
        self.onSave = onSave
        let screen = SCKEngine.screenUnderMouse()
        let size = PinGeometry.initialSize(pixels: CGSize(width: captured.image.width, height: captured.image.height),
                                           backingScale: captured.scale, visible: screen.visibleFrame.size)
        let visible = screen.visibleFrame
        let offset = CGFloat(index % 8) * 24
        let origin = CGPoint(x: visible.midX - size.width / 2 + offset, y: visible.midY - size.height / 2 - offset)
        panel = PinPanel(contentRect: CGRect(origin: origin, size: size), baseSize: size)
        super.init()
        panel.delegate = self
        let view = PinContentView(image: NSImage(cgImage: captured.image, size: size))
        view.controller = self
        panel.contentView = view
    }

    func show() { panel.orderFrontRegardless() }
    /// Closes the panel; `windowWillClose` then calls `onClose`, which removes this controller from `AppDelegate.pins`.
    func close() { panel.close() }

    fileprivate func copy() { onCopy(captured) }
    fileprivate func save() { onSave(captured) }

    fileprivate func zoom(factor: CGFloat, anchor: CGPoint) {
        panel.setFrame(PinGeometry.zoomedFrame(panel.frame, factor: factor, anchor: anchor, baseSize: panel.baseSize), display: true)
    }

    fileprivate func zoomAtCenter(factor: CGFloat) {
        zoom(factor: factor, anchor: CGPoint(x: panel.frame.midX, y: panel.frame.midY))
    }

    /// Back to 100% (the size the pin opened at), keeping the centre.
    fileprivate func resetZoom() {
        let current = panel.frame.width / panel.baseSize.width
        zoomAtCenter(factor: 1 / current)
    }

    func windowWillClose(_ notification: Notification) { onClose?(self) }

    fileprivate func makeMenu() -> NSMenu {
        let menu = NSMenu()
        for (key, action, shortcut) in [("pin.menu.copy", #selector(PinContentView.copyAction), "c"),
                                        ("pin.menu.save", #selector(PinContentView.saveAction), "s"),
                                        ("pin.menu.close", #selector(PinContentView.closeAction), "w")] {
            let item = NSMenuItem(title: L10n.tr(key), action: action, keyEquivalent: shortcut)
            item.keyEquivalentModifierMask = .command
            menu.addItem(item)
        }
        return menu
    }
}

private final class PinPanel: NSPanel {
    /// Size at 100%; zoom is measured against it.
    let baseSize: CGSize

    init(contentRect: CGRect, baseSize: CGSize) {
        self.baseSize = baseSize
        super.init(contentRect: contentRect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true
        hasShadow = true
        backgroundColor = .clear
        isOpaque = false
        setAccessibilityLabel(L10n.tr("pin.accessibility"))
    }

    // Borderless panels refuse key status by default; keys (Esc, ⌘+) need it.
    override var canBecomeKey: Bool { true }
}

private final class PinContentView: NSView {
    weak var controller: PinWindowController?
    private let imageView = NSImageView()

    init(image: NSImage) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.borderWidth = 0.5
        layer?.borderColor = NSColor.black.withAlphaComponent(0.3).cgColor
        imageView.image = image
        imageView.imageScaling = .scaleAxesIndependently
        imageView.autoresizingMask = [.width, .height]
        addSubview(imageView)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        imageView.frame = bounds
    }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { controller?.close() } else { super.mouseDown(with: event) }
    }

    override func menu(for event: NSEvent) -> NSMenu? { controller?.makeMenu() }

    override func magnify(with event: NSEvent) {
        controller?.zoom(factor: PinGeometry.factor(magnification: event.magnification), anchor: NSEvent.mouseLocation)
    }

    override func scrollWheel(with event: NSEvent) {
        // A pin has nothing to scroll, but plain scrolling over it should not resize it by accident.
        guard event.modifierFlags.contains(.option) || event.modifierFlags.contains(.command) else { return super.scrollWheel(with: event) }
        controller?.zoom(factor: PinGeometry.factor(scrollDeltaY: event.scrollingDeltaY), anchor: NSEvent.mouseLocation)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .option, .control]) == .command else { return false }
        switch event.charactersIgnoringModifiers {
        case "=", "+": controller?.zoomAtCenter(factor: PinGeometry.stepFactor(zoomIn: true))
        case "-": controller?.zoomAtCenter(factor: PinGeometry.stepFactor(zoomIn: false))
        case "0": controller?.resetZoom()
        case "c": controller?.copy()
        case "s": controller?.save()
        case "w": controller?.close()
        default: return false
        }
        return true
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { controller?.close() } else { super.keyDown(with: event) }
    }

    @objc func copyAction() { controller?.copy() }
    @objc func saveAction() { controller?.save() }
    @objc func closeAction() { controller?.close() }
}
