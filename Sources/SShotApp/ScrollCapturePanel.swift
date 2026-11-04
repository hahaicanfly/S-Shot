import AppKit
import SShotRecord

/// The floating "1,234 px · status · Done · Cancel" panel shown while a scroll capture runs (F-021
/// FR-70). It never becomes key, so the app being scrolled stays in front and keeps the keyboard; its
/// buttons act on the first click. It is one of S-Shot's own windows, so it is never captured.
@MainActor
final class ScrollCapturePanel {
    var onDone: (() -> Void)?
    var onCancel: (() -> Void)?

    private static let spacing: CGFloat = 8
    private static let insets = NSEdgeInsets(top: 0, left: 14, bottom: 0, right: 8)

    /// Wide enough for the longest height and status text in the current language, so English is
    /// never truncated (F-014 W1).
    static let size: CGSize = {
        let p = ScrollCapturePanel()
        p.heightLabel.stringValue = ScrollCapturePanel.heightText(999_999)
        let content = p.heightLabel.fittingSize.width + statusWidth + p.doneButton.fittingSize.width
            + p.cancelButton.fittingSize.width
        return CGSize(width: ceil(content + 3 * spacing + insets.left + insets.right), height: 38)
    }()

    /// The status column fits the longer of its two texts.
    private static let statusWidth: CGFloat = {
        let label = NSTextField(labelWithString: "")
        label.font = statusFont
        return ["scroll.status.scrolling", "scroll.status.lost"].map { key in
            label.stringValue = L10n.tr(key)
            return label.fittingSize.width
        }.max().map { ceil($0) } ?? 0
    }()
    private static let statusFont = NSFont.systemFont(ofSize: 12)

    private var panel: NSPanel?
    private let heightLabel = NSTextField(labelWithString: "")
    private let statusLabel = NSTextField(labelWithString: "")
    private let doneButton = ClickThroughButton(title: L10n.tr("scroll.done"), target: nil, action: nil)
    private let cancelButton = ClickThroughButton(title: L10n.tr("scroll.cancel"), target: nil, action: nil)

    init() {
        heightLabel.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        heightLabel.textColor = .labelColor
        statusLabel.font = Self.statusFont
        statusLabel.lineBreakMode = .byClipping
        doneButton.target = self
        doneButton.action = #selector(donePressed)
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed)
        for b in [doneButton, cancelButton] {
            b.bezelStyle = .rounded
            b.controlSize = .small
        }
        doneButton.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)
        doneButton.imagePosition = .imageLeading
        doneButton.toolTip = L10n.tr("scroll.done.tooltip")
        cancelButton.toolTip = L10n.tr("scroll.cancel.tooltip")
    }

    static func heightText(_ pixels: Int) -> String { L10n.tr("scroll.height", pixels) }

    /// `frame` in global top-left points (see `RecordingControlsLayout`).
    func show(at frame: CGRect) {
        hide()
        guard let appKit = ScreenSpace.appKit(frame) else { return }
        let panel = NSPanel(contentRect: appKit, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
                            defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]

        let background = NSVisualEffectView(frame: CGRect(origin: .zero, size: appKit.size))
        background.material = .hudWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = appKit.height / 2
        background.layer?.masksToBounds = true
        let row = NSStackView(views: [heightLabel, statusLabel, doneButton, cancelButton])
        row.orientation = .horizontal
        row.spacing = Self.spacing
        row.edgeInsets = Self.insets
        // Pinned with constraints, as the recording bar is (e1aee40): an autoresizing stack sits low.
        row.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            row.topAnchor.constraint(equalTo: background.topAnchor),
            row.bottomAnchor.constraint(equalTo: background.bottomAnchor),
            statusLabel.widthAnchor.constraint(equalToConstant: Self.statusWidth),
        ])
        heightLabel.setContentHuggingPriority(.required, for: .horizontal)
        heightLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        panel.contentView = background
        panel.orderFrontRegardless()
        self.panel = panel
    }

    func update(height: Int, lost: Bool) {
        heightLabel.stringValue = Self.heightText(height)
        statusLabel.stringValue = L10n.tr(lost ? "scroll.status.lost" : "scroll.status.scrolling")
        statusLabel.textColor = lost ? .systemOrange : .secondaryLabelColor
    }

    func hide() {
        panel?.orderOut(nil)
        panel = nil
    }

    @objc private func donePressed() { onDone?() }
    @objc private func cancelPressed() { onCancel?() }
}

/// The panel never becomes key, so its buttons must act on the first click.
private final class ClickThroughButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
