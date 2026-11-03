import AppKit
import AVKit
import SShotRecordCore

/// Edit mode for a recording card: playback, trim range, GIF fps buttons, save as GIF or MP4 (F-013 DEC-2/3,
/// F-020 FR-64). It only reports intents; the app runs the export and feeds progress back. The trim range
/// lives only while this window is open (DEC-2) and applies to both exports.
@MainActor
public final class RecordingEditorWindow: NSObject, NSWindowDelegate {
    public var onSaveGIF: ((GIFFrameRate, TrimRange) -> Void)?
    public var onSaveMP4: ((TrimRange) -> Void)?
    public var onCancelExport: (() -> Void)?
    public var onClose: (() -> Void)?

    private let window: NSWindow
    private let player: AVPlayerView
    private let rates = NSSegmentedControl()
    private let saveGIF = NSButton(title: L10n.tr("editor.saveGIF"), target: nil, action: nil)
    private let saveMP4 = NSButton(title: L10n.tr("editor.saveMP4"), target: nil, action: nil)
    private let progress = NSProgressIndicator()
    private let cancel = NSButton(title: L10n.tr("editor.cancel"), target: nil, action: nil)
    private let timeline: TrimTimelineView
    private let setStart = NSButton(title: L10n.tr("editor.trim.setStart"), target: nil, action: nil)
    private let setEnd = NSButton(title: L10n.tr("editor.trim.setEnd"), target: nil, action: nil)
    private let resetTrim = NSButton(title: L10n.tr("editor.trim.reset"), target: nil, action: nil)
    private let summary = NSTextField(labelWithString: "")
    private var timeObserver: Any?

    /// The part of the clip the exports keep.
    public private(set) var range: TrimRange {
        didSet { rangeChanged(from: oldValue) }
    }

    public var selectedRate: GIFFrameRate { GIFFrameRate.allCases[max(0, rates.selectedSegment)] }

    private let initialRate: GIFFrameRate

    public init(clip url: URL, title: String, aspect: CGSize, duration: Double, initialRate: GIFFrameRate = .default) {
        self.initialRate = initialRate
        range = TrimRange(duration: duration)
        timeline = TrimTimelineView(range: TrimRange(duration: duration))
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
        updateTrimControls()
        // Keeps playback inside the range: at the end point it jumps back to the start (FR-64).
        timeObserver = player.player?.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 20), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time.seconds) }
        }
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
        [saveGIF, saveMP4, rates, setStart, setEnd].forEach { $0.isEnabled = !exporting }
        timeline.isEnabled = !exporting
        updateTrimControls()
    }

    public func windowWillClose(_ notification: Notification) {
        player.player?.pause()
        if let timeObserver { player.player?.removeTimeObserver(timeObserver) }
        timeObserver = nil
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

        timeline.onRangeChange = { [weak self] in self?.range = $0 }
        timeline.onSeek = { [weak self] t in self?.seek(to: t) }
        timeline.heightAnchor.constraint(equalToConstant: 40).isActive = true
        for (button, action) in [(setStart, #selector(setStartPressed)), (setEnd, #selector(setEndPressed)), (resetTrim, #selector(resetPressed))] {
            button.target = self
            button.action = action
            button.controlSize = .small
            button.bezelStyle = .rounded
        }
        summary.textColor = .secondaryLabelColor
        summary.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        summary.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let trimRow = NSStackView(views: [setStart, setEnd, resetTrim, spacer, summary])
        trimRow.orientation = .horizontal
        trimRow.spacing = 8
        trimRow.edgeInsets = NSEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)

        let label = NSTextField(labelWithString: "GIF fps")
        label.textColor = .secondaryLabelColor
        let bar = NSStackView(views: [label, rates, saveGIF, saveMP4, progress, cancel])
        bar.orientation = .horizontal
        bar.spacing = 10
        bar.edgeInsets = NSEdgeInsets(top: 10, left: 14, bottom: 12, right: 14)
        bar.setHuggingPriority(.required, for: .vertical)

        let root = NSStackView(views: [player, timeline, trimRow, bar])
        root.orientation = .vertical
        root.spacing = 0
        root.alignment = .leading
        player.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        timeline.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        trimRow.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        return root
    }

    /// Fits the clip's aspect into at most 960 × 600 points of video plus the bottom bar.
    private static func windowSize(for aspect: CGSize) -> CGSize {
        let maxVideo = CGSize(width: 960, height: 600)
        guard aspect.width > 0, aspect.height > 0 else { return CGSize(width: 720, height: 570) }
        let s = min(maxVideo.width / aspect.width, maxVideo.height / aspect.height, 1)
        return CGSize(width: max(560, aspect.width * s), height: aspect.height * s + 52 + 40 + 28 + 8)
    }

    @objc private func gifPressed() { onSaveGIF?(selectedRate, range) }
    @objc private func mp4Pressed() { onSaveMP4?(range) }
    @objc private func setStartPressed() { range = range.settingStart(currentTime) }
    @objc private func setEndPressed() { range = range.settingEnd(currentTime) }
    @objc private func resetPressed() { range = range.reset() }

    // MARK: Trim (FR-64)

    private var currentTime: Double { player.player?.currentTime().seconds ?? 0 }

    private func seek(to seconds: Double) {
        let time = CMTime(seconds: seconds, preferredTimescale: 600)
        player.player?.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
        timeline.playhead = seconds
    }

    private func tick(_ seconds: Double) {
        guard seconds.isFinite else { return }
        timeline.playhead = seconds
        guard let player = player.player, player.rate != 0, seconds >= range.end - 0.001 else { return }
        seek(to: range.start) // loops inside the range
    }

    private func rangeChanged(from old: TrimRange) {
        timeline.range = range
        updateTrimControls()
        // Keep the shown frame inside the range after a handle moved past the playhead.
        let t = currentTime
        if t.isFinite, range.clamp(t) != t { seek(to: range.clamp(t)) }
    }

    private func updateTrimControls() {
        timeline.range = range
        summary.stringValue = L10n.tr("editor.trim.summary", TrimRange.timeText(range.start), TrimRange.timeText(range.end),
                                      TrimRange.timeText(range.length))
        resetTrim.isEnabled = !range.isFull && progress.isHidden
    }
    @objc private func cancelPressed() { onCancelExport?() }
}

#if DEBUG
// Entry points for tests: the same paths the timeline and buttons take. Not part of release builds.
extension RecordingEditorWindow {
    func simulateTrim(start: Double, end: Double) { timeline.onRangeChange?(range.settingEnd(end).settingStart(start)) }
    func simulateSaveMP4() { mp4Pressed() }
    func simulateSaveGIF() { gifPressed() }
    func simulateReset() { resetPressed() }
}
#endif
