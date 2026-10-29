import AppKit
import SShotCore
import SShotRecord
import SShotRecordCore

/// Screen recording (F-013): ⌥⇧5 / menu → live region overlay → ScreenRecorder → recording card →
/// editor with GIF export. Kept apart from the screenshot flow; AppDelegate only routes the menu,
/// the hotkey and card actions here, and merges these cards into the stack.
@MainActor
final class RecordingController {
    /// Cards changed outside a card action (new recording, editor opened or closed); the screen, when
    /// given, is where the recording was made.
    var onCardsChange: ((NSScreen?) -> Void)?
    /// Recording started or ended: the menu bar shows the stop state.
    var onActiveChange: ((Bool) -> Void)?
    /// A file was written to the save folder.
    var onSaved: ((URL) -> Void)?
    var onError: ((String) -> Void)?
    var onPermissionDenied: (() -> Void)?

    private(set) var queue = RecordingQueue()
    private var session = RecordingSession()
    private let recorder = ScreenRecorder()
    private let indicator = RecordingIndicator()
    private var current: (file: URL, target: RecordingTarget, screen: NSScreen?)?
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
        recorder.onUnexpectedStop = { [weak self] _ in
            guard let self, self.session.phase == .recording else { return }
            _ = self.session.toggle()
            self.finish()
        }
    }

    var isActive: Bool { session.isActive }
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
            onError?("錄影失敗:找不到要錄影的螢幕")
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
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("S-Shot-\(UUID().uuidString).mp4")
        let screen = NSScreen.screens.first { SCKEngine.displayID(of: $0) == target.displayID }
        let options = recordingSettings()
        // Shown before the stream starts so it already exists when S-Shot's windows are excluded.
        if let frame, options.showsFrame { indicator.show(around: frame) }
        Task { @MainActor in
            do {
                try await recorder.start(target, to: file, settings: options)
            } catch {
                indicator.hide()
                session.didEnd()
                try? FileManager.default.removeItem(at: file)
                onError?("錄影失敗:\(error.localizedDescription)")
                return
            }
            current = (file, target, screen)
            onActiveChange?(true)
            if session.didStart() == .stop { finish() } // stop was pressed while starting
        }
    }

    private func finish() {
        indicator.hide()
        guard let (file, target, screen) = current else {
            session.didEnd()
            onActiveChange?(false)
            return
        }
        current = nil
        Task { @MainActor in
            defer {
                session.didEnd()
                onActiveChange?(false)
            }
            // A stop that reports an error may still have left a complete file: keep it if it reads back.
            var stopError: (any Error)?
            do { try await recorder.stop() } catch { stopError = error }
            do {
                let info = try await ClipMedia.info(of: file)
                let id = queue.add(file: file, recordedAt: Date(), duration: info.duration,
                                   pixelWidth: info.pixelWidth, pixelHeight: info.pixelHeight, scale: target.scale)
                thumbnails[id] = info.thumbnail
                onCardsChange?(screen)
            } catch {
                try? FileManager.default.removeItem(at: file)
                onError?("錄影失敗:\((stopError ?? error).localizedDescription)")
            }
        }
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
        let destination = try newFile(.mp4)
        try FileManager.default.copyItem(at: item.fileURL, to: destination)
        return destination
    }

    /// A free `S-Shot <time>.<ext>` name in the save folder (FR-13 naming).
    private func newFile(_ format: RecordingFormat) throws -> URL {
        let folder = settings().saveDirectory
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let existing = Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
        return folder.appendingPathComponent(RecordingFileNamer.fileName(date: Date(), format: format, existing: existing))
    }

    // MARK: Editor (DEC-2/3/9)

    func edit(_ id: Int) {
        if let editor = editors[id] { return editor.focus() }
        guard let item = queue.item(id), queue.beginEditing(id) else { return }
        let editor = RecordingEditorWindow(clip: item.fileURL, title: "錄影 \(item.infoText())",
                                           aspect: CGSize(width: CGFloat(item.pixelWidth) / item.scale,
                                                          height: CGFloat(item.pixelHeight) / item.scale),
                                           initialRate: recordingSettings().gifRate)
        editor.onSaveGIF = { [weak self] rate in self?.exportGIF(id, rate: rate) }
        editor.onSaveMP4 = { [weak self] in self?.saveMP4Copy(id) }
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

    /// DEC-9: saving from the editor keeps the card for another format.
    private func saveMP4Copy(_ id: Int) {
        guard let item = queue.item(id) else { return }
        do { onSaved?(try copyToSaveFolder(item)) } catch { onError?("儲存失敗:\(error.localizedDescription)") }
    }

    /// The GIF is written to a temporary file; its name in the save folder is picked only when it is
    /// complete, so two exports finishing in the same second never collide (review W5).
    private func exportGIF(_ id: Int, rate: GIFFrameRate) {
        guard exports[id] == nil, let item = queue.item(id), let editor = editors[id] else { return }
        editor.setExportProgress(0)
        let options = recordingSettings()
        let (source, scale, loops) = (item.fileURL, options.gifScale.divisor(forRecordingScale: item.scale), options.gifLoops)
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("S-Shot-\(UUID().uuidString).gif")
        let token = UUID()
        let task = Task.detached(priority: .userInitiated) { [weak self] in
            var failure: (any Error)?
            do {
                try await GIFExporter.export(source, to: temp, rate: rate, scale: scale, loops: loops) { p in
                    Task { @MainActor in self?.exportProgressed(id, token: token, p) }
                }
            } catch {
                failure = error
            }
            let cancelled = Task.isCancelled
            await self?.exportEnded(id, token: token, file: temp, failure: failure, cancelled: cancelled)
        }
        exports[id] = (token, task)
    }

    private func exportProgressed(_ id: Int, token: UUID, _ value: Double) {
        guard exports[id]?.token == token else { return } // late update after the export ended
        editors[id]?.setExportProgress(value)
    }

    private func exportEnded(_ id: Int, token: UUID, file: URL, failure: (any Error)?, cancelled: Bool) {
        if exports[id]?.token == token {
            exports[id] = nil
            editors[id]?.setExportProgress(nil)
        }
        // A cancel that raced a finished export leaves nothing behind either (review W7).
        guard !cancelled, failure == nil else {
            try? FileManager.default.removeItem(at: file)
            if !cancelled, let failure { onError?("GIF 轉檔失敗:\(failure.localizedDescription)") }
            return
        }
        do {
            let destination = try newFile(.gif)
            try FileManager.default.moveItem(at: file, to: destination)
            onSaved?(destination)
        } catch {
            try? FileManager.default.removeItem(at: file)
            onError?("儲存失敗:\(error.localizedDescription)")
        }
    }
}
