import AppKit
import SShotCore
import SShotRecord
import SShotRecordCore

/// Screen recording (F-013): hotkey / menu → live region overlay → ScreenRecorder (with a control bar
/// to pause or stop, v3) → recording card → editor with GIF export. Kept apart from the screenshot flow; AppDelegate only routes the menu,
/// the hotkey and card actions here, and merges these cards into the stack.
@MainActor
final class RecordingController {
    /// Cards changed outside a card action (new recording, editor opened or closed); the screen, when
    /// given, is where the recording was made.
    var onCardsChange: ((NSScreen?) -> Void)?
    /// Recording started or ended: the menu bar shows the stop state.
    var onActiveChange: ((Bool) -> Void)?
    /// Paused or resumed (v3): the menu item switches between 暫停錄影 / 繼續錄影.
    var onPausedChange: ((Bool) -> Void)?
    /// A file was written to the save folder.
    var onSaved: ((URL) -> Void)?
    var onError: ((String) -> Void)?
    var onPermissionDenied: (() -> Void)?

    private(set) var queue = RecordingQueue()
    private var session = RecordingSession()
    private let recorder = ScreenRecorder()
    private let indicator = RecordingIndicator()
    private let controls = RecordingControlBar()
    private var clock = RecordingClock()
    private var ticker: Task<Void, Never>?
    /// The recording in progress.
    private var current: (target: RecordingTarget, screen: NSScreen?)?
    /// Its segment files, one more after each resume (v3); a file is added only once its segment has
    /// started, and read by `finish()` from the serial queue, after any pending resume.
    private var segments: [URL] = []
    /// A pause or resume is being applied; further presses wait for it (review v3 W4).
    private var transitioning = false
    /// Pause, resume and stop run one after another, so a stop never joins a segment still being written.
    private var pending: Task<Void, Never>?
    private var thumbnails: [Int: CGImage] = [:]
    private var editors: [Int: RecordingEditorWindow] = [:]
    /// Running GIF exports; the token tells a finished export from a newer one for the same card (review W4).
    private var exports: [Int: (token: UUID, task: Task<Void, Never>)] = [:]
    private let settings: () -> Settings
    /// Read at each use, so changes in Settings apply to the next recording or export (v2).
    private let recordingSettings: () -> RecordingSettings

    init(settings: @escaping () -> Settings, recordingSettings: @escaping () -> RecordingSettings) {
        self.settings = settings
        self.recordingSettings = recordingSettings
        recorder.onUnexpectedStop = { [weak self] error in self?.interrupted(error) }
        controls.onPauseResume = { [weak self] in self?.togglePause() }
        controls.onStop = { [weak self] in self?.toggle() }
    }

    var isActive: Bool { session.isActive }
    var isPaused: Bool { session.isPaused }
    var isSelecting: Bool { session.phase == .selecting }

    // MARK: Recording

    /// ⌥⇧5 and "錄製區域": select a region and record, or stop.
    func toggle() {
        switch session.toggle() {
        case .beginSelection: selectRegionAndRecord()
        case .stop: finish()
        case .none: break
        }
    }

    func recordFullScreen() {
        guard CGPreflightScreenCaptureAccess() else { onPermissionDenied?(); return }
        guard session.startWithoutSelection() else { return }
        let screen = SCKEngine.screenUnderMouse()
        let id = SCKEngine.displayID(of: screen)
        guard let display = SCKEngine.displays().first(where: { $0.id == id }) else {
            session.didEnd()
            onError?(L10n.tr("error.recording.noDisplay"))
            return
        }
        begin(RecordingRegion.fullDisplay(display), frame: nil)
    }

    private func selectRegionAndRecord() {
        guard CGPreflightScreenCaptureAccess() else {
            _ = session.selectionEnded(selected: false)
            onPermissionDenied?()
            return
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(200)) // menu dismissal, as for screenshots
            let displays = SCKEngine.displays()
            // An empty `frozen` map keeps the overlay on the live screen (DEC-6).
            let result = await OverlayController.run(mode: .region, displays: displays)
            guard case .region(let rect) = result else {
                _ = session.selectionEnded(selected: false)
                return
            }
            guard session.selectionEnded(selected: true) else { return }
            guard let target = RecordingRegion.target(for: rect, in: displays),
                  let display = displays.first(where: { $0.id == target.displayID }) else {
                session.didEnd()
                return
            }
            begin(target, frame: target.sourceRect.offsetBy(dx: display.bounds.minX, dy: display.bounds.minY))
        }
    }

    /// `frame`: the recorded region in global top-left points, outlined while recording (nil = whole screen).
    private func begin(_ target: RecordingTarget, frame: CGRect?) {
        let file = Self.temporaryFile()
        let screen = NSScreen.screens.first { SCKEngine.displayID(of: $0) == target.displayID }
        let options = recordingSettings()
        // Shown before the stream starts so they already exist when S-Shot's windows are excluded.
        if let frame, options.showsFrame { indicator.show(around: frame) }
        let visible = screen.flatMap { ScreenSpace.topLeft($0.visibleFrame) } ?? frame ?? .zero
        refreshControls()
        controls.setEnabled(false)
        controls.show(at: RecordingControlsLayout.frame(barSize: RecordingControlBar.size, region: frame, visible: visible))
        Task { @MainActor in
            do {
                try await recorder.start(target, to: file, settings: options)
            } catch {
                indicator.hide()
                controls.hide()
                session.didEnd()
                try? FileManager.default.removeItem(at: file)
                onError?(L10n.tr("error.recording.failed", error.localizedDescription))
                return
            }
            current = (target, screen)
            segments = [file]
            clock.start(at: Date())
            controls.setEnabled(true)
            startTicker()
            onActiveChange?(true)
            if session.didStart() == .stop { finish() } // stop was pressed while starting
        }
    }

    // MARK: Pause (v3)

    /// The control bar's pause button and the menu item.
    func togglePause() {
        guard !transitioning else { return }
        if session.isPaused { resumeRecording() } else { pauseRecording() }
    }

    private func pauseRecording() {
        guard session.pause() else { return }
        clock.pause(at: Date())
        refreshControls()
        onPausedChange?(true)
        beginTransition()
        enqueue { [weak self] in
            guard let self else { return }
            do { try await self.recorder.pause() } catch { self.interrupted(error) }
            self.endTransition()
        }
    }

    private func resumeRecording() {
        guard current != nil, session.resume() else { return }
        clock.resume(at: Date())
        refreshControls()
        onPausedChange?(false)
        let file = Self.temporaryFile()
        beginTransition()
        enqueue { [weak self] in
            guard let self else { return }
            do {
                try await self.recorder.resume(to: file)
                self.segments.append(file)
            } catch {
                try? FileManager.default.removeItem(at: file)
                self.interrupted(error)
            }
            self.endTransition()
        }
    }

    private func beginTransition() {
        transitioning = true
        controls.setEnabled(false)
    }

    private func endTransition() {
        transitioning = false
        if current != nil { controls.setEnabled(true) } // not after finish() hid the bar (review v3 W3)
    }

    /// The stream or a segment failed mid-recording: stop and keep what was recorded so far.
    private func interrupted(_ error: any Error) {
        guard session.phase == .recording || session.phase == .paused else { return }
        _ = session.toggle()
        onError?(L10n.tr("error.recording.interrupted", error.localizedDescription))
        finish()
    }

    private func enqueue(_ work: @escaping @MainActor () async -> Void) {
        let previous = pending
        pending = Task { @MainActor in
            await previous?.value
            await work()
        }
    }

    private func startTicker() {
        ticker?.cancel()
        ticker = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                self?.refreshControls()
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    private func refreshControls() {
        let paused = session.isPaused
        controls.update(label: RecordingText.controlLabel(elapsed: clock.elapsed(at: Date()), paused: paused), paused: paused)
    }

    private static func temporaryFile() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(TempFileName.appTemp(fileExtension: "mp4"))
    }

    private func finish() {
        indicator.hide()
        controls.hide()
        ticker?.cancel()
        ticker = nil
        guard let (target, screen) = current else {
            session.didEnd()
            onActiveChange?(false)
            return
        }
        current = nil
        enqueue { [weak self] in
            guard let self else { return }
            defer {
                self.session.didEnd()
                self.onActiveChange?(false)
            }
            // A stop that reports an error may still have left complete files: keep what reads back.
            var stopError: (any Error)?
            do { try await self.recorder.stop() } catch { stopError = error }
            let parts = self.segments
            self.segments = []
            let file = Self.temporaryFile()
            do {
                try await ClipJoiner.join(parts, to: file)
                try await self.addCard(file, scale: target.scale, screen: screen)
                // Only now: if the joined file did not read back, the parts are still there (review v3 recheck).
                for part in parts { try? FileManager.default.removeItem(at: part) } // a single part was moved
            } catch {
                try? FileManager.default.removeItem(at: file)
                // Never lose recorded segments to a failed join (review v3 Blocker): keep each readable one.
                let readable = await ClipJoiner.readableSegments(parts)
                for part in parts where !readable.contains(part) { try? FileManager.default.removeItem(at: part) }
                var kept = 0
                for part in readable {
                    do {
                        try await self.addCard(part, scale: target.scale, screen: screen)
                        kept += 1
                    } catch {
                        try? FileManager.default.removeItem(at: part)
                    }
                }
                let reason = (stopError ?? error).localizedDescription
                self.onError?(kept > 0 ? L10n.plural("error.recording.joinFailedKept", kept, reason) : L10n.tr("error.recording.failed", reason))
            }
        }
    }

    private func addCard(_ file: URL, scale: CGFloat, screen: NSScreen?) async throws {
        let info = try await ClipMedia.info(of: file)
        let id = queue.add(file: file, recordedAt: Date(), duration: info.duration,
                           pixelWidth: info.pixelWidth, pixelHeight: info.pixelHeight, scale: scale)
        thumbnails[id] = info.thumbnail
        onCardsChange?(screen)
    }

    // MARK: Cards

    /// Recording cards with the time used to order them among screenshot cards (newest first).
    func cardModels() -> [(date: Date, model: CardModel)] {
        queue.items.map { item in
            (item.recordedAt, CardModel(id: .recording(item.id),
                                        imageSize: CGSize(width: item.pixelWidth, height: item.pixelHeight),
                                        thumbnail: thumbnails[item.id], isEditing: item.isEditing,
                                        info: item.infoText(), duration: item.durationText))
        }
    }

    func canSaveOrDiscard(_ id: Int) -> Bool { queue.canSaveOrDiscard(id) }

    /// Copies the MP4 into the save folder and removes the card (closing its editor). On failure the
    /// card stays. The caller refreshes the stack.
    func save(_ id: Int) throws -> URL {
        guard let item = queue.item(id) else { throw CocoaError(.fileNoSuchFile) }
        let url = try copyToSaveFolder(item)
        remove(id)
        return url
    }

    /// The caller refreshes the stack.
    func discard(_ id: Int) { remove(id) }

    /// Launch cleanup (FR-67): removes recording temp files a crash left behind, in the system temp directory
    /// and the save folder (hidden `.partial` staging files only). Runs in the background.
    nonisolated static func cleanStaleTempFiles(saveDirectory: URL) {
        let targets: [(directory: URL, kind: TempDirectoryKind)] = [
            (FileManager.default.temporaryDirectory, .appTemp), (saveDirectory, .saveFolder),
        ]
        Task.detached(priority: .utility) { RecordingTempCleaner.run(scanning: targets) }
    }

    /// Unsaved recordings are temporary files; quitting removes them.
    func removeTemporaryFiles() {
        for item in queue.items { try? FileManager.default.removeItem(at: item.fileURL) }
    }

    private func remove(_ id: Int) {
        guard let item = queue.remove(id) else { return }
        exports.removeValue(forKey: id)?.task.cancel()
        editors.removeValue(forKey: id)?.close()
        thumbnails[id] = nil
        try? FileManager.default.removeItem(at: item.fileURL)
    }

    private func copyToSaveFolder(_ item: PendingRecording) throws -> URL {
        let source = item.fileURL
        return try AtomicFileWriter.write(inFolder: try saveFolder(), fileExtension: "mp4", fileName: Self.fileNamer(.mp4)) {
            try FileManager.default.copyItem(at: source, to: $0)
        }
    }

    /// The save folder, created if needed.
    private func saveFolder() throws -> URL {
        let folder = settings().saveDirectory
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Picks a free `S-Shot <time>.<ext>` name among the folder's files (FR-13 naming); asked again if the
    /// name is taken by the time the finished file is renamed into place (FR-66).
    private nonisolated static func fileNamer(_ format: RecordingFormat) -> @Sendable (Set<String>) -> String {
        { existing in RecordingFileNamer.fileName(date: Date(), format: format, existing: existing) }
    }

    // MARK: Editor (DEC-2/3/9)

    func edit(_ id: Int) {
        if let editor = editors[id] { return editor.focus() }
        guard let item = queue.item(id), queue.beginEditing(id) else { return }
        let editor = RecordingEditorWindow(clip: item.fileURL, title: L10n.tr("editor.title", item.infoText()),
                                           aspect: CGSize(width: CGFloat(item.pixelWidth) / item.scale,
                                                          height: CGFloat(item.pixelHeight) / item.scale),
                                           duration: item.duration, initialRate: recordingSettings().gifRate)
        editor.onSaveGIF = { [weak self] rate, range in self?.exportGIF(id, rate: rate, range: range) }
        editor.onSaveMP4 = { [weak self] range in self?.saveMP4Copy(id, range: range) }
        editor.onCancelExport = { [weak self] in self?.exports[id]?.task.cancel() }
        editor.onClose = { [weak self] in self?.editorClosed(id) }
        editors[id] = editor
        editor.show()
        onCardsChange?(nil)
    }

    private func editorClosed(_ id: Int) {
        editors[id] = nil
        exports.removeValue(forKey: id)?.task.cancel()
        queue.endEditing(id)
        onCardsChange?(nil)
    }

    /// DEC-9: saving from the editor keeps the card for another format. A full range copies the original;
    /// a trimmed range is exported like a GIF, in the background with Cancel (FR-65).
    private func saveMP4Copy(_ id: Int, range: TrimRange) {
        guard let item = queue.item(id) else { return }
        if range.isFull {
            do { onSaved?(try copyToSaveFolder(item)) } catch { onError?(L10n.tr("error.saveFailed", error.localizedDescription)) }
            return
        }
        let source = item.fileURL
        startExport(id, format: .mp4, errorKey: "error.saveFailed") { staged, _ in
            try await ClipTrimmer.trim(source, range: range, to: staged)
        }
    }

    /// The GIF is staged in the save folder and gets its name only when complete, so two exports finishing
    /// in the same second never collide and a failure or cancel leaves nothing behind (FR-66, review W5).
    private func exportGIF(_ id: Int, rate: GIFFrameRate, range: TrimRange) {
        guard let item = queue.item(id) else { return }
        let options = recordingSettings()
        let (source, scale, loops) = (item.fileURL, options.gifScale.divisor(forRecordingScale: item.scale), options.gifLoops)
        startExport(id, format: .gif, errorKey: "error.gif.failed") { staged, progress in
            try await GIFExporter.render(source, to: staged, rate: rate, scale: scale, loops: loops, range: range, progress: progress)
        }
    }

    /// Runs `produce` on a staging file in the save folder; the card's editor shows progress and Cancel.
    private func startExport(_ id: Int, format: RecordingFormat, errorKey: String,
                             produce: @escaping @Sendable (URL, @escaping @Sendable (Double) -> Void) async throws -> Void) {
        guard exports[id] == nil, queue.item(id) != nil, let editor = editors[id] else { return }
        editor.setExportProgress(0)
        let folder: URL
        do { folder = try saveFolder() } catch {
            editor.setExportProgress(nil)
            return onError?(L10n.tr("error.saveFailed", error.localizedDescription)) ?? ()
        }
        let namer = Self.fileNamer(format)
        let token = UUID()
        let task = Task.detached(priority: .userInitiated) { [weak self] in
            var placed: URL?
            var failure: (any Error)?
            do {
                placed = try await AtomicFileWriter.write(inFolder: folder, fileExtension: format.fileExtension, fileName: namer) { staged in
                    try await produce(staged) { p in
                        Task { @MainActor in self?.exportProgressed(id, token: token, p) }
                    }
                }
            } catch {
                failure = error
            }
            let cancelled = Task.isCancelled
            await self?.exportEnded(id, token: token, file: placed, failure: failure, cancelled: cancelled, errorKey: errorKey)
        }
        exports[id] = (token, task)
    }

    private func exportProgressed(_ id: Int, token: UUID, _ value: Double) {
        guard exports[id]?.token == token else { return } // late update after the export ended
        editors[id]?.setExportProgress(value)
    }

    private func exportEnded(_ id: Int, token: UUID, file: URL?, failure: (any Error)?, cancelled: Bool, errorKey: String) {
        if exports[id]?.token == token {
            exports[id] = nil
            editors[id]?.setExportProgress(nil)
        }
        // A cancel that raced a finished export leaves nothing behind either (review W7).
        if cancelled {
            if let file { try? FileManager.default.removeItem(at: file) }
            return
        }
        if let failure {
            let key = failure is AtomicFileWriter.Failure ? "error.saveFailed" : errorKey
            return onError?(L10n.tr(key, failure.localizedDescription)) ?? ()
        }
        if let file { onSaved?(file) }
    }
}
