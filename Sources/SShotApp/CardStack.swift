import AppKit
import SShotCore

/// S-Shot's own windows that screen captures must leave out (the card panel), by window number.
@MainActor
enum CaptureExclusions {
    static var windowIDs: Set<CGWindowID> = []
}

/// Screenshots and recordings keep separate id counters; a card is one of either (F-013).
enum CardID: Hashable {
    case capture(Int)
    case recording(Int)
}

/// What a card shows; the controller rebuilds these from `CaptureQueue` and `RecordingQueue` (F-011, F-013).
struct CardModel {
    let id: CardID
    let imageSize: CGSize
    let thumbnail: CGImage?
    let isEditing: Bool
    /// "time · size", shown while the list is expanded (F-012 DEC-3).
    let info: String
    /// Recording cards show "▶ 00:12" on the thumbnail; nil for screenshots.
    var duration: String? = nil
}

/// Preview cards in the bottom-right corner of the capture's screen: a collapsed stack that
/// expands into a column on hover (F-011 DEC-7/8). Layout comes from `CardStackLayout` (SShotCore).
@MainActor
final class CardStackController {
    var onEdit: ((CardID) -> Void)?
    var onSave: ((CardID) -> Void)?
    var onDiscard: ((CardID) -> Void)?
    var onPin: ((CardID) -> Void)?
    var onSaveAll: (() -> Void)?
    var onDiscardAll: (() -> Void)?

    private let panel: NSPanel
    private let root = CardRootView()
    private let scrollView = NSScrollView()
    private let content = NSView()
    private let countBadge = NSTextField(labelWithString: "")
    private let header = BatchHeaderView()
    private var cards: [CardModel] = []
    /// Card ids top to bottom (newest first), for batch actions across screenshots and recordings.
    var order: [CardID] { cards.map(\.id) }
    private var views: [CardID: CardView] = [:]
    private var expanded = false
    private var hoverTask: Task<Void, Never>?
    private var confirmation = DiscardConfirmation()
    private var confirmationTask: Task<Void, Never>?
    /// Batch size when "discard all" was armed; any change disarms it (F-012 review S2).
    private var armedCount = 0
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
        header.isHidden = true
        header.onSaveAll = { [weak self] in self?.onSaveAll?() }
        header.onDiscardAll = { [weak self] in self?.discardAllPressed() }
        root.addSubview(header)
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
        // A pending "discard all" must not take a card the user has not seen yet.
        if added { resetConfirmation() }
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
        refreshHeader()
        guard !cards.isEmpty else {
            panel.orderOut(nil)
            expanded = false
            resetConfirmation()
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

    private func makeView(_ id: CardID) -> CardView {
        let view = CardView()
        view.onEdit = { [weak self] in self?.onEdit?(id) }
        view.onSave = { [weak self] in self?.onSave?(id) }
        view.onDiscard = { [weak self] in self?.onDiscard?(id) }
        view.onPin = { [weak self] in self?.onPin?(id) }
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
            if !self.expanded { self.resetConfirmation() }
            self.layout(animated: true, scrollToNewest: true)
        }
    }

    // MARK: Batch header (F-012)

    /// DEC-1: the first press turns the button into "確定捨棄 N 張?" for a few seconds; the second acts.
    private func discardAllPressed() {
        switch confirmation.press(at: Date()) {
        case .confirmed:
            resetConfirmation()
            onDiscardAll?()
        case .armed:
            armedCount = batchCount
            refreshHeader()
            confirmationTask?.cancel()
            confirmationTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(DiscardConfirmation.timeout))
                guard let self, !Task.isCancelled else { return }
                self.resetConfirmation()
            }
        }
    }

    private func resetConfirmation() {
        confirmationTask?.cancel()
        confirmation.reset()
        refreshHeader()
    }

    private var batchCount: Int { cards.filter { !$0.isEditing }.count } // DEC-2: editing cards are skipped

    private func refreshHeader() {
        var armed = confirmation.isArmed(at: Date())
        if armed, batchCount != armedCount { // an editor closed or opened: confirm what is shown now
            confirmationTask?.cancel()
            confirmation.reset()
            armed = false
        }
        header.state = BatchBar.state(count: batchCount, confirmingDiscard: armed)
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
        // Under a header the list keeps only the gap above its cards, so it never scrolls behind the header.
        let top = frames.header == nil ? i : CardStackLayout.gap
        let listSize = CGSize(width: panelSize.width, height: i + frames.listHeight + top)
        let contentSize = CGSize(width: panelSize.width, height: i + frames.contentHeight + top)
        header.isHidden = frames.header == nil
        if let h = frames.header { header.frame = h.offsetBy(dx: i, dy: i) }

        // Collapsed: only the drawn layers are shown, newest in front; expanded: every card.
        let shown = Array(cards.prefix(frames.frames.count))
        for (n, model) in cards.enumerated() {
            guard let view = views[model.id] else { continue }
            view.isHidden = n >= shown.count
            view.isInteractive = expanded || n == 0
            view.showsInfo = expanded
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
            scrollView.frame = CGRect(origin: .zero, size: listSize)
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
    var onPin: (() -> Void)?
    var model: CardModel? { didSet { refresh() } }
    /// Collapsed stacks only let the front card react to the pointer.
    var isInteractive = true { didSet { if !isInteractive { setHover(false) } } }
    /// Expanded cards show "time · size" in a row under the thumbnail (F-012 DEC-3).
    var showsInfo = false { didSet { if showsInfo != oldValue { infoLabel.isHidden = !showsInfo; needsLayout = true } } }

    private let clip = NSView()
    private let backdrop = NSVisualEffectView()
    private let imageView = NSImageView()
    private let dim = NSView()
    private let editButton = FirstMouseButton(title: "Edit", target: nil, action: nil)
    private let saveButton = FirstMouseButton(title: "Save", target: nil, action: nil)
    private let closeButton = FirstMouseButton(title: "", target: nil, action: nil)
    private let pinButton = FirstMouseButton(title: "", target: nil, action: nil)
    private let editingBadge = NSTextField(labelWithString: L10n.tr("cards.badge.editing"))
    private let durationBadge = NSTextField(labelWithString: "")
    private let infoLabel = NSTextField(labelWithString: "")
    private var hovering = false
    /// Only screenshots can be pinned (FR-54); recordings have no still image.
    private var pinsAvailable = true { didSet { updateHoverControls() } }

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
        editButton.toolTip = L10n.tr("cards.tooltip.edit.screenshot")
        saveButton.toolTip = L10n.tr("cards.tooltip.save")
        closeButton.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: L10n.tr("cards.accessibility.discard"))
        closeButton.isBordered = false
        closeButton.contentTintColor = .white
        closeButton.toolTip = L10n.tr("cards.tooltip.discard.screenshot")
        closeButton.setAccessibilityLabel(L10n.tr("cards.accessibility.discard"))
        editButton.setAccessibilityLabel(L10n.tr("cards.accessibility.edit"))
        saveButton.setAccessibilityLabel(L10n.tr("cards.accessibility.save"))
        closeButton.isHidden = true
        pinButton.target = self; pinButton.action = #selector(pin)
        pinButton.image = NSImage(systemSymbolName: "pin.circle.fill", accessibilityDescription: L10n.tr("pin.card.tooltip"))
        pinButton.isBordered = false
        pinButton.contentTintColor = .white
        pinButton.toolTip = L10n.tr("pin.card.tooltip")
        pinButton.setAccessibilityLabel(L10n.tr("pin.card.tooltip"))
        pinButton.isHidden = true

        editingBadge.font = .systemFont(ofSize: 11, weight: .semibold)
        editingBadge.textColor = .white
        editingBadge.alignment = .center
        editingBadge.wantsLayer = true
        editingBadge.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.6).cgColor
        editingBadge.layer?.cornerRadius = 4

        durationBadge.font = .monospacedDigitSystemFont(ofSize: 10, weight: .semibold)
        durationBadge.textColor = .white
        durationBadge.alignment = .center
        durationBadge.wantsLayer = true
        durationBadge.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.6).cgColor
        durationBadge.layer?.cornerRadius = 4
        durationBadge.isHidden = true

        infoLabel.font = .monospacedDigitSystemFont(ofSize: 10, weight: .regular)
        infoLabel.textColor = .secondaryLabelColor
        infoLabel.alignment = .center
        infoLabel.lineBreakMode = .byTruncatingTail
        infoLabel.isHidden = true

        addSubview(clip)
        for v in [backdrop, imageView, durationBadge, infoLabel, dim, editingBadge] as [NSView] { clip.addSubview(v) }
        dim.addSubview(editButton)
        dim.addSubview(saveButton)
        addSubview(closeButton)
        addSubview(pinButton)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        clip.frame = bounds
        layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: Theme.panelRadius, cornerHeight: Theme.panelRadius, transform: nil)
        backdrop.frame = clip.bounds
        dim.frame = clip.bounds
        let info = showsInfo ? CardStackLayout.infoHeight : 0
        if let model {
            imageView.frame = CardStackLayout.thumbnailRect(forImage: model.imageSize, in: bounds.size, reservingBottom: info)
        }
        infoLabel.frame = CGRect(x: Theme.Spacing.xs, y: (info - 13) / 2, width: bounds.width - 2 * Theme.Spacing.xs, height: 13)
        // Buttons and the editing badge stay within the thumbnail area, above the info row.
        let midY = info + (bounds.height - info) / 2
        let e = editButton.fittingSize, s = saveButton.fittingSize
        let total = e.width + Theme.Spacing.s + s.width
        editButton.frame = CGRect(x: (bounds.width - total) / 2, y: midY - e.height / 2, width: e.width, height: e.height)
        saveButton.frame = CGRect(x: editButton.frame.maxX + Theme.Spacing.s, y: midY - s.height / 2,
                                  width: s.width, height: s.height)
        closeButton.frame = CGRect(x: Theme.Spacing.xs, y: bounds.height - 22 - Theme.Spacing.xs, width: 22, height: 22)
        pinButton.frame = CGRect(x: bounds.width - 22 - Theme.Spacing.xs, y: bounds.height - 22 - Theme.Spacing.xs, width: 22, height: 22)
        let b = editingBadge.fittingSize
        editingBadge.frame = CGRect(x: (bounds.width - b.width - 12) / 2, y: info + Theme.Spacing.s, width: b.width + 12, height: b.height + 2)
        let d = durationBadge.fittingSize
        durationBadge.frame = CGRect(x: bounds.width - d.width - 10 - Theme.Spacing.xs, y: info + Theme.Spacing.xs,
                                     width: d.width + 10, height: d.height + 2)
    }

    private func refresh() {
        guard let model else { return }
        if let thumb = model.thumbnail { imageView.image = NSImage(cgImage: thumb, size: .zero) }
        editingBadge.isHidden = !model.isEditing
        infoLabel.stringValue = model.info
        durationBadge.stringValue = model.duration.map { "▶ \($0)" } ?? ""
        durationBadge.isHidden = model.duration == nil
        let isShot = model.duration == nil
        editButton.title = model.isEditing ? L10n.tr("cards.goToWindow") : "Edit"
        editButton.setAccessibilityLabel(model.isEditing
            ? L10n.tr(isShot ? "cards.accessibility.goToAnnotation" : "cards.accessibility.goToRecordingEditor")
            : L10n.tr("cards.accessibility.edit"))
        editButton.toolTip = L10n.tr(isShot ? "cards.tooltip.edit.screenshot" : "cards.tooltip.edit.recording")
        closeButton.toolTip = L10n.tr(isShot ? "cards.tooltip.discard.screenshot" : "cards.tooltip.discard.recording")
        saveButton.isEnabled = !model.isEditing
        closeButton.isEnabled = !model.isEditing
        pinButton.isEnabled = !model.isEditing
        pinsAvailable = isShot
        setAccessibilityLabel(L10n.tr(isShot ? (model.isEditing ? "cards.accessibility.screenshotEditing" : "cards.accessibility.screenshot")
                                             : (model.isEditing ? "cards.accessibility.recordingEditing" : "cards.accessibility.recording")))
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
        updateHoverControls()
    }

    private func updateHoverControls() {
        closeButton.isHidden = !hovering
        pinButton.isHidden = !hovering || !pinsAvailable
    }

    @objc private func edit() { onEdit?() }
    @objc private func save() { onSave?() }
    @objc private func discard() { onDiscard?() }
    @objc private func pin() { onPin?() }
}

/// "全部儲存 (N)" / "全部捨棄" above the expanded list (F-012); titles and state come from `BatchBar`.
@MainActor
final class BatchHeaderView: NSView {
    var onSaveAll: (() -> Void)?
    var onDiscardAll: (() -> Void)?
    var state = BatchBar.state(count: 0, confirmingDiscard: false) { didSet { refresh() } }

    private let backdrop = NSVisualEffectView()
    private let saveButton = FirstMouseButton(title: "", target: nil, action: nil)
    private let discardButton = FirstMouseButton(title: "", target: nil, action: nil)

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        backdrop.material = .hudWindow
        backdrop.state = .active
        backdrop.wantsLayer = true
        backdrop.layer?.cornerRadius = Theme.panelRadius
        backdrop.layer?.masksToBounds = true
        addSubview(backdrop)
        saveButton.target = self; saveButton.action = #selector(saveAll)
        discardButton.target = self; discardButton.action = #selector(discardAll)
        saveButton.toolTip = L10n.tr("cards.tooltip.saveAll")
        discardButton.toolTip = L10n.tr("cards.tooltip.discardAll")
        for b in [saveButton, discardButton] {
            b.bezelStyle = .rounded
            b.controlSize = .small
            b.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            b.lineBreakMode = .byTruncatingTail
            addSubview(b)
        }
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        backdrop.frame = bounds
        let pad = Theme.Spacing.xs, h = saveButton.fittingSize.height
        let w = (bounds.width - 2 * pad - Theme.Spacing.xs) / 2, y = (bounds.height - h) / 2
        saveButton.frame = CGRect(x: pad, y: y, width: w, height: h)
        discardButton.frame = CGRect(x: saveButton.frame.maxX + Theme.Spacing.xs, y: y, width: w, height: h)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func refresh() {
        saveButton.title = state.saveTitle
        discardButton.title = state.discardTitle
        saveButton.isEnabled = state.isEnabled
        discardButton.isEnabled = state.isEnabled
        discardButton.bezelColor = state.isConfirming ? .systemRed : nil
        discardButton.contentTintColor = state.isConfirming ? .white : nil
        saveButton.setAccessibilityLabel(state.saveTitle)
        discardButton.setAccessibilityLabel(state.discardTitle)
    }

    @objc private func saveAll() { onSaveAll?() }
    @objc private func discardAll() { onDiscardAll?() }
}
