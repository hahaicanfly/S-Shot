import AppKit
import SShotRecordCore

/// Floating "● 00:12 | 暫停 | 結束" bar shown while recording (F-013 v3). Never recorded: it is one
/// of S-Shot's own windows. It can be dragged anywhere.
@MainActor
public final class RecordingControlBar {
    public var onPauseResume: (() -> Void)?
    public var onStop: (() -> Void)?

    /// Wide enough for the longest state in the current language: paused, past an hour, with the
    /// longer of the pause / resume titles (F-014 review W1: English needs more room than Chinese).
    public static let size: CGSize = {
        let bar = RecordingControlBar()
        bar.label.stringValue = RecordingText.controlLabel(elapsed: 10 * 3600, paused: true)
        let pauseWidth = [L10n.tr("controls.pause"), L10n.tr("controls.resume")].map { title in
            bar.pauseButton.title = title
            return bar.pauseButton.fittingSize.width
        }.max() ?? 0
        let content = bar.label.fittingSize.width + pauseWidth + bar.stopButton.fittingSize.width
        return CGSize(width: max(236, ceil(content + 2 * spacing + insets.left + insets.right)), height: 38)
    }()
    private static let spacing: CGFloat = 8
    private static let insets = NSEdgeInsets(top: 0, left: 14, bottom: 0, right: 8)

    private var panel: NSPanel?
    private let label = NSTextField(labelWithString: "● 00:00")
    private let pauseButton = ClickThroughButton(title: L10n.tr("controls.pause"), target: nil, action: nil)
    private let stopButton = ClickThroughButton(title: L10n.tr("controls.stop"), target: nil, action: nil)

    public init() {
        label.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        label.textColor = .labelColor
        pauseButton.target = self
        pauseButton.action = #selector(pausePressed)
        stopButton.target = self
        stopButton.action = #selector(stopPressed)
        for (b, symbol) in [(pauseButton, "pause.fill"), (stopButton, "stop.fill")] {
            b.bezelStyle = .rounded
            b.controlSize = .small
            b.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            b.imagePosition = .imageLeading
        }
        stopButton.contentTintColor = .systemRed
        stopButton.toolTip = L10n.tr("controls.stop.tooltip")
    }

    /// `frame` in global top-left points (see `RecordingControlsLayout`).
    public func show(at frame: CGRect) {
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
        let row = NSStackView(views: [label, pauseButton, stopButton])
        row.orientation = .horizontal
        row.spacing = Self.spacing
        row.edgeInsets = Self.insets
        // Pinned with constraints: with an autoresizing frame the stack shrinks to its fitting
        // height at the bottom of the bar, so its contents sat below centre.
        row.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            row.topAnchor.constraint(equalTo: background.topAnchor),
            row.bottomAnchor.constraint(equalTo: background.bottomAnchor),
        ])
        panel.contentView = background
        panel.orderFrontRegardless()
        self.panel = panel
    }

    public func update(label text: String, paused: Bool) {
        label.stringValue = text
        label.textColor = paused ? .secondaryLabelColor : .labelColor
        pauseButton.title = L10n.tr(paused ? "controls.resume" : "controls.pause")
        pauseButton.image = NSImage(systemSymbolName: paused ? "play.fill" : "pause.fill", accessibilityDescription: nil)
        pauseButton.toolTip = L10n.tr(paused ? "controls.resume.tooltip" : "controls.pause.tooltip")
    }

    /// Disabled while a pause or resume is being applied.
    public func setEnabled(_ enabled: Bool) {
        pauseButton.isEnabled = enabled
    }

    public func hide() {
        panel?.orderOut(nil)
        panel = nil
    }

    @objc private func pausePressed() { onPauseResume?() }
    @objc private func stopPressed() { onStop?() }
}

/// The bar's panel never becomes key, so its buttons must act on the first click.
private final class ClickThroughButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
