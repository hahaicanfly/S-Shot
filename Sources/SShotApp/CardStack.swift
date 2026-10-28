import AppKit
import SShotCore

/// S-Shot's own windows that screen captures must leave out (the card panel), by window number.
@MainActor
enum CaptureExclusions {
    static var windowIDs: Set<CGWindowID> = []
}

/// What a card shows; the controller rebuilds these from `CaptureQueue` (F-011).
struct CardModel {
    let id: Int
    let imageSize: CGSize
    let thumbnail: CGImage?
    let isEditing: Bool
}

/// Preview cards in the bottom-right corner of the capture's screen: a collapsed stack that
/// expands into a column on hover (F-011 DEC-7/8). Layout comes from `CardStackLayout` (SShotCore).
@MainActor
final class CardStackController {
    var onEdit: ((Int) -> Void)?
    var onSave: ((Int) -> Void)?
    var onDiscard: ((Int) -> Void)?

    private let panel: NSPanel
    private let root = CardRootView()
    private let scrollView = NSScrollView()
    private let content = NSView()
    private let countBadge = NSTextField(labelWithString: "")
    private var cards: [CardModel] = []
    private var views: [Int: CardView] = [:]
    private var expanded = false
    private var hoverTask: Task<Void, Never>?
    private var screen: NSScreen?
    /// Room around the cards for their shadows.
    private static let inset: CGFloat = 12

    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = root
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.verticalScrollElasticity = .none
        scrollView.documentView = content
        root.addSubview(scrollView)
        countBadge.font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        countBadge.textColor = .white
        countBadge.alignment = .center
        countBadge.wantsLayer = true
        countBadge.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.7).cgColor
        countBadge.layer?.cornerRadius = 9
        root.onHover = { [weak self] inside in self?.hoverChanged(inside) }
    }

    /// Replaces the cards; `screen` (when given) moves the stack to that display.
    func update(_ cards: [CardModel], on screen: NSScreen? = nil) {
        if let screen { self.screen = screen }
        let added = !Set(cards.map(\.id)).isSubset(of: Set(self.cards.map(\.id)))
        self.cards = cards
        let ids = Set(cards.map(\.id))
        for (id, view) in views where !ids.contains(id) {
            view.removeFromSuperview()
            views[id] = nil
        }
        for model in cards {
            let view = views[model.id] ?? makeView(model.id)
            view.model = model
        }
        guard !cards.isEmpty else {
            panel.orderOut(nil)
            expanded = false
            return
        }
        if cards.count == 1 {
            expanded = false
            hoverTask?.cancel()
        }
        layout(animated: panel.isVisible, scrollToNewest: added)
        if !panel.isVisible {
            panel.orderFrontRegardless()
            CaptureExclusions.windowIDs.insert(CGWindowID(panel.windowNumber))
        }
    }

    private func makeView(_ id: Int) -> CardView {
        let view = CardView()
        view.onEdit = { [weak self] in self?.onEdit?(id) }
        view.onSave = { [weak self] in self?.onSave?(id) }
        view.onDiscard = { [weak self] in self?.onDiscard?(id) }
        views[id] = view
        content.addSubview(view)
        return view
    }

    private func hoverChanged(_ inside: Bool) {
        hoverTask?.cancel()
        let want = inside && cards.count > 1
        guard want != expanded else { return }
        hoverTask = Task { [weak self] in
            try? await Task.sleep(for: want ? CardStackLayout.expandDelay : CardStackLayout.collapseDelay)
            guard let self, !Task.isCancelled else { return }
            self.expanded = want && self.cards.count > 1 // a card may have gone while waiting
            self.layout(animated: true, scrollToNewest: true)
        }
    }

    /// `scrollToNewest` only when a card is added or the stack opens/closes, so a refresh (thumbnail
    /// ready, card being edited) keeps the user's scroll position.
    private func layout(animated: Bool, scrollToNewest: Bool) {
        // The capture's screen may have been unplugged since.
        if let s = screen, !NSScreen.screens.contains(s) { screen = nil }
        let visible = (screen ?? SCKEngine.screenUnderMouse()).visibleFrame
        let sizes = cards.map { CardStackLayout.cardSize(forImage: $0.imageSize) }
        let frames = expanded
            ? CardStackLayout.expanded(sizes: sizes, maxHeight: CardStackLayout.maxExpandedHeight(visibleFrame: visible) - 2 * Self.inset)
            : CardStackLayout.collapsed(sizes: sizes)
        let i = Self.inset
        let panelSize = CGSize(width: frames.panelSize.width + 2 * i, height: frames.panelSize.height + 2 * i)
        var origin = CardStackLayout.panelOrigin(size: frames.panelSize, visibleFrame: visible)
        origin.x -= i; origin.y -= i
        let panelFrame = CGRect(origin: origin, size: panelSize)
        let contentSize = CGSize(width: panelSize.width, height: frames.contentHeight + 2 * i)

        // Collapsed: only the drawn layers are shown, newest in front; expanded: every card.
        let shown = Array(cards.prefix(frames.frames.count))
        for (n, model) in cards.enumerated() {
            guard let view = views[model.id] else { continue }
            view.isHidden = n >= shown.count
            view.isInteractive = expanded || n == 0
        }
        for model in shown.reversed() { // re-add back to front so the newest card is on top
            if let view = views[model.id] { content.addSubview(view, positioned: .above, relativeTo: nil) }
        }
        countBadge.removeFromSuperview()
        if !expanded, cards.count > 1, let top = frames.frames.first {
            countBadge.stringValue = "\(cards.count)"
            let w = max(18, countBadge.fittingSize.width + 8)
            // Top-right corner of the front card (content is not flipped: y grows upwards).
            countBadge.frame = CGRect(x: top.maxX + i - w + 4, y: top.maxY + i - 14, width: w, height: 18)
            content.addSubview(countBadge, positioned: .above, relativeTo: nil)
        }

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = animated ? 0.2 : 0
            ctx.allowsImplicitAnimation = true
            panel.animator().setFrame(panelFrame, display: true)
            scrollView.frame = CGRect(origin: .zero, size: panelSize)
            content.frame = CGRect(origin: .zero, size: contentSize)
            for (n, model) in shown.enumerated() {
                views[model.id]?.animator().frame = frames.frames[n].offsetBy(dx: i, dy: i)
            }
        }
        scrollView.hasVerticalScroller = frames.scrolls
        if scrollToNewest || !frames.scrolls { scrollView.contentView.scroll(to: .zero) } // newest at the bottom
    }
}

/// Reports the pointer entering and leaving the whole panel (the app is usually inactive).
final class CardRootView: NSView {
    var onHover: ((Bool) -> Void)?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }
    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }
}

/// One preview card: uncropped thumbnail on a blurred backdrop; on hover Edit / Save and ✕ (DEC-8).
@MainActor
final class CardView: NSView {
    var onEdit: (() -> Void)?
    var onSave: (() -> Void)?
    var onDiscard: (() -> Void)?
    var model: CardModel? { didSet { refresh() } }
    /// Collapsed stacks only let the front card react to the pointer.
    var isInteractive = true { didSet { if !isInteractive { setHover(false) } } }

    private let clip = NSView()
    private let backdrop = NSVisualEffectView()
    private let imageView = NSImageView()
    private let dim = NSView()
    private let editButton = FirstMouseButton(title: "Edit", target: nil, action: nil)
    private let saveButton = FirstMouseButton(title: "Save", target: nil, action: nil)
    private let closeButton = FirstMouseButton(title: "", target: nil, action: nil)
    private let editingBadge = NSTextField(labelWithString: "✎ 編輯中")
    private var hovering = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.3
        layer?.shadowRadius = 6
        layer?.shadowOffset = CGSize(width: 0, height: -2)

        clip.wantsLayer = true
        clip.layer?.cornerRadius = Theme.panelRadius
        clip.layer?.masksToBounds = true
        clip.layer?.borderWidth = 0.5
        clip.layer?.borderColor = NSColor.black.withAlphaComponent(0.2).cgColor
        backdrop.material = .hudWindow
        backdrop.state = .active
        imageView.imageScaling = .scaleProportionallyUpOrDown
        dim.wantsLayer = true
        dim.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.35).cgColor
        dim.isHidden = true

        editButton.target = self; editButton.action = #selector(edit)
        saveButton.target = self; saveButton.action = #selector(save)
        closeButton.target = self; closeButton.action = #selector(discard)
        for b in [editButton, saveButton] {
            b.bezelStyle = .rounded
            b.controlSize = .small
        }
        editButton.bezelColor = .controlAccentColor
        editButton.contentTintColor = .white
        editButton.toolTip = "編輯這張截圖"
        saveButton.toolTip = "儲存到存檔資料夾"
        closeButton.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "捨棄")
        closeButton.isBordered = false
        closeButton.contentTintColor = .white
        closeButton.toolTip = "捨棄這張截圖"
        closeButton.setAccessibilityLabel("捨棄")
        editButton.setAccessibilityLabel("編輯")
        saveButton.setAccessibilityLabel("儲存")
        closeButton.isHidden = true

        editingBadge.font = .systemFont(ofSize: 11, weight: .semibold)
        editingBadge.textColor = .white
        editingBadge.alignment = .center
        editingBadge.wantsLayer = true
        editingBadge.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.6).cgColor
        editingBadge.layer?.cornerRadius = 4

        addSubview(clip)
        for v in [backdrop, imageView, dim, editingBadge] as [NSView] { clip.addSubview(v) }
        dim.addSubview(editButton)
        dim.addSubview(saveButton)
        addSubview(closeButton)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        clip.frame = bounds
        layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: Theme.panelRadius, cornerHeight: Theme.panelRadius, transform: nil)
        backdrop.frame = clip.bounds
        dim.frame = clip.bounds
        if let model {
            imageView.frame = CardStackLayout.thumbnailRect(forImage: model.imageSize, in: bounds.size)
        }
        let e = editButton.fittingSize, s = saveButton.fittingSize
        let total = e.width + Theme.Spacing.s + s.width
        editButton.frame = CGRect(x: (bounds.width - total) / 2, y: (bounds.height - e.height) / 2, width: e.width, height: e.height)
        saveButton.frame = CGRect(x: editButton.frame.maxX + Theme.Spacing.s, y: (bounds.height - s.height) / 2,
                                  width: s.width, height: s.height)
        closeButton.frame = CGRect(x: Theme.Spacing.xs, y: bounds.height - 22 - Theme.Spacing.xs, width: 22, height: 22)
        let b = editingBadge.fittingSize
        editingBadge.frame = CGRect(x: (bounds.width - b.width - 12) / 2, y: Theme.Spacing.s, width: b.width + 12, height: b.height + 2)
    }

    private func refresh() {
        guard let model else { return }
        if let thumb = model.thumbnail { imageView.image = NSImage(cgImage: thumb, size: .zero) }
        editingBadge.isHidden = !model.isEditing
        editButton.title = model.isEditing ? "前往視窗" : "Edit"
        editButton.setAccessibilityLabel(model.isEditing ? "前往標註視窗" : "編輯")
        saveButton.isEnabled = !model.isEditing
        closeButton.isEnabled = !model.isEditing
        setAccessibilityLabel(model.isEditing ? "截圖預覽(編輯中)" : "截圖預覽")
        needsLayout = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }
    override func mouseEntered(with event: NSEvent) { if isInteractive { setHover(true) } }
    override func mouseExited(with event: NSEvent) { setHover(false) }
    override func hitTest(_ point: NSPoint) -> NSView? { isInteractive ? super.hitTest(point) : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func setHover(_ on: Bool) {
        guard on != hovering else { return }
        hovering = on
        dim.isHidden = !on
        closeButton.isHidden = !on
    }

    @objc private func edit() { onEdit?() }
    @objc private func save() { onSave?() }
    @objc private func discard() { onDiscard?() }
}
