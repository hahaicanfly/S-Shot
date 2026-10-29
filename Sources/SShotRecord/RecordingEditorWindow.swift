import AppKit
import AVKit
import SShotRecordCore

/// Edit mode for a recording card: playback, GIF fps buttons, save as GIF or MP4 (F-013 DEC-2/3).
/// It only reports intents; the app runs the export and feeds progress back.
@MainActor
public final class RecordingEditorWindow: NSObject, NSWindowDelegate {
    public var onSaveGIF: ((GIFFrameRate) -> Void)?
    public var onSaveMP4: (() -> Void)?
    public var onCancelExport: (() -> Void)?
    public var onClose: (() -> Void)?

    private let window: NSWindow
    private let player: AVPlayerView
    private let rates = NSSegmentedControl()
    private let saveGIF = NSButton(title: L10n.tr("editor.saveGIF"), target: nil, action: nil)
    private let saveMP4 = NSButton(title: L10n.tr("editor.saveMP4"), target: nil, action: nil)
    private let progress = NSProgressIndicator()
    private let cancel = NSButton(title: L10n.tr("editor.cancel"), target: nil, action: nil)

    public var selectedRate: GIFFrameRate { GIFFrameRate.allCases[max(0, rates.selectedSegment)] }

    private let initialRate: GIFFrameRate

    public init(clip url: URL, title: String, aspect: CGSize, initialRate: GIFFrameRate = .default) {
        self.initialRate = initialRate
        player = AVPlayerView()
        player.player = AVPlayer(url: url)
        player.controlsStyle = .inline
        window = NSWindow(contentRect: NSRect(origin: .zero, size: Self.windowSize(for: aspect)),
                          styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        super.init()
        window.title = title
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = makeContent()
        window.center()
    }

    public func show() {
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    public func focus() { show() }

    public func close() { window.close() }

    /// nil = idle; 0…1 = exporting (buttons disabled, progress and Cancel shown).
    public func setExportProgress(_ value: Double?) {
        let exporting = value != nil
        progress.isHidden = !exporting
        cancel.isHidden = !exporting
        progress.doubleValue = value ?? 0
        [saveGIF, saveMP4, rates].forEach { $0.isEnabled = !exporting }
    }

    public func windowWillClose(_ notification: Notification) {
        player.player?.pause()
        onClose?()
    }

    private func makeContent() -> NSView {
        rates.segmentCount = GIFFrameRate.allCases.count
        rates.trackingMode = .selectOne
        for (i, rate) in GIFFrameRate.allCases.enumerated() {
            rates.setLabel(rate.title, forSegment: i)
            rates.setWidth(44, forSegment: i)
        }
        rates.selectedSegment = GIFFrameRate.allCases.firstIndex(of: initialRate) ?? 0

        saveGIF.target = self
        saveGIF.action = #selector(gifPressed)
        saveGIF.keyEquivalent = "\r"
        saveMP4.target = self
        saveMP4.action = #selector(mp4Pressed)
        cancel.target = self
        cancel.action = #selector(cancelPressed)
        progress.style = .bar
        progress.isIndeterminate = false
        progress.minValue = 0
        progress.maxValue = 1
        progress.widthAnchor.constraint(greaterThanOrEqualToConstant: 120).isActive = true
        setExportProgress(nil)

        let label = NSTextField(labelWithString: "GIF fps")
        label.textColor = .secondaryLabelColor
        let bar = NSStackView(views: [label, rates, saveGIF, saveMP4, progress, cancel])
        bar.orientation = .horizontal
        bar.spacing = 10
        bar.edgeInsets = NSEdgeInsets(top: 10, left: 14, bottom: 12, right: 14)
        bar.setHuggingPriority(.required, for: .vertical)

        let root = NSStackView(views: [player, bar])
        root.orientation = .vertical
        root.spacing = 0
        root.alignment = .leading
        player.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        return root
    }

    /// Fits the clip's aspect into at most 960 × 600 points of video plus the bottom bar.
    private static func windowSize(for aspect: CGSize) -> CGSize {
        let maxVideo = CGSize(width: 960, height: 600)
        guard aspect.width > 0, aspect.height > 0 else { return CGSize(width: 720, height: 500) }
        let s = min(maxVideo.width / aspect.width, maxVideo.height / aspect.height, 1)
        return CGSize(width: max(560, aspect.width * s), height: aspect.height * s + 52)
    }

    @objc private func gifPressed() { onSaveGIF?(selectedRate) }
    @objc private func mp4Pressed() { onSaveMP4?() }
    @objc private func cancelPressed() { onCancelExport?() }
}
