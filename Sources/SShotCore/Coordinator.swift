import Foundation
import CoreGraphics

public protocol FileSystem: Sendable {
    func createDirectory(at url: URL) throws
    func write(_ data: Data, to url: URL) throws
    func fileNames(in url: URL) -> Set<String>
}

public protocol Clipboard {
    /// `scale` is pixels per point, recorded as the image's DPI.
    func copy(_ image: CGImage, scale: CGFloat) throws
    /// False once something else has been written to the clipboard after our last copy.
    var ownsContents: Bool { get }
    /// Changes with every write (the pasteboard's change count), so a writer can tell whether
    /// the clipboard still holds what *it* wrote.
    var changeToken: Int { get }
}

extension Clipboard {
    public var ownsContents: Bool { true }
    public var changeToken: Int { 0 }
}

/// A captured image plus the backing scale of the display it came from (pixels per point).
public struct CapturedImage: Sendable {
    public let image: CGImage
    public let scale: CGFloat
    public init(image: CGImage, scale: CGFloat) { self.image = image; self.scale = scale }
}

/// What the user chose to capture. Regions are in global coordinates (top-left origin, points).
public enum CaptureTarget: Equatable, Sendable {
    case display(UInt32)
    case region(CGRect)
    case window(UInt32)
}

public protocol CaptureEngine: Sendable {
    func hasPermission() -> Bool
    /// Lets the user pick a target (overlay for region/window; full screen resolves at once). nil = cancelled.
    func select(mode: CaptureMode) async throws -> CaptureTarget?
    /// `fresh` re-samples the screen (after a delay) instead of reusing the frame shown while selecting.
    func capture(_ target: CaptureTarget, fresh: Bool) async throws -> CapturedImage?
    /// Releases anything `select` kept (e.g. frozen frames) when no capture will follow.
    func discardSelection() async
}

/// Delayed-capture countdown (FR-26); sleep is injectable for tests.
public struct Countdown: Sendable {
    private let sleep: @Sendable (Duration) async throws -> Void
    public init(sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.sleep = sleep
    }

    /// Calls `tick(n)` for n = seconds…1, waiting one second after each, then `tick(0)` just before
    /// returning so the UI can remove the countdown before the screen is captured.
    public func run(seconds: Int, isolation: isolated (any Actor)? = #isolation, tick: (Int) -> Void) async throws {
        for n in stride(from: seconds, through: 1, by: -1) {
            tick(n)
            try await sleep(.seconds(1))
        }
        tick(0)
    }
}

public enum CaptureError: Error, Equatable { case permissionDenied }

/// Real file system used by the app.
public struct DiskFileSystem: FileSystem {
    public init() {}
    public func createDirectory(at url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    public func write(_ data: Data, to url: URL) throws { try data.write(to: url, options: .atomic) }
    public func fileNames(in url: URL) -> Set<String> {
        Set((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? [])
    }
}

/// Encodes and writes screenshots (FR-10, 12, 13).
public struct ScreenshotSaver {
    private let fileSystem: FileSystem
    private let now: @Sendable () -> Date
    private let timeZone: TimeZone

    public init(fileSystem: FileSystem = DiskFileSystem(), now: @escaping @Sendable () -> Date = { Date() },
                timeZone: TimeZone = .current) {
        self.fileSystem = fileSystem; self.now = now; self.timeZone = timeZone
    }

    /// Writes a new file, or overwrites `replacing` when it is in the current folder with the current format.
    @discardableResult
    public func save(_ image: CGImage, settings: Settings, scale: CGFloat = 1, replacing: URL? = nil) throws -> URL {
        let data = try ImageEncoder.encode(image, format: settings.format, scale: scale)
        try fileSystem.createDirectory(at: settings.saveDirectory)
        let url: URL
        if let replacing, replacing.pathExtension == settings.format.fileExtension,
           replacing.deletingLastPathComponent().standardizedFileURL.path == settings.saveDirectory.standardizedFileURL.path {
            url = replacing
        } else {
            let name = FileNamer.fileName(date: now(), format: settings.format,
                                          existing: fileSystem.fileNames(in: settings.saveDirectory), timeZone: timeZone)
            url = settings.saveDirectory.appendingPathComponent(name)
        }
        try fileSystem.write(data, to: url)
        return url
    }
}

/// Orchestrates capture -> annotate -> output without touching UI (FR-6, FR-10).
public final class CaptureCoordinator {
    private let engine: CaptureEngine
    private let clipboard: Clipboard
    private let saver: ScreenshotSaver
    private let settings: () -> Settings

    public init(engine: CaptureEngine, clipboard: Clipboard, saver: ScreenshotSaver, settings: @escaping () -> Settings) {
        self.engine = engine; self.clipboard = clipboard; self.saver = saver; self.settings = settings
    }

    /// Select → optional countdown → capture (FR-26). Runs on the caller's actor so the
    /// (non-Sendable) coordinator never crosses isolation domains; `onTick` is called there too.
    public func capture(mode: CaptureMode, delay: Int = 0, countdown: Countdown = Countdown(),
                        isolation: isolated (any Actor)? = #isolation,
                        onTick: (Int) -> Void = { _ in }) async throws -> CapturedImage? {
        guard engine.hasPermission() else { throw CaptureError.permissionDenied }
        guard let target = try await engine.select(mode: mode) else { return nil }
        guard delay > 0 else { return try await engine.capture(target, fresh: false) }
        do {
            try await countdown.run(seconds: delay, tick: onTick)
        } catch {
            await engine.discardSelection()
            throw error
        }
        return try await engine.capture(target, fresh: true)
    }

    /// One "Done" flow per annotator window; supports retrying after a partial failure (FR-10).
    public func makeOutputSession(image: CGImage, scale: CGFloat) -> OutputSession {
        OutputSession(image: image, scale: scale, clipboard: clipboard, saver: saver, settings: settings)
    }

    /// F-011 DEC-1: every new capture goes to the clipboard as soon as it is taken.
    public func copy(_ captured: CapturedImage) throws {
        try clipboard.copy(captured.image, scale: captured.scale)
    }

    /// A preview card's "Save": always writes a file, whatever the after-Done action, and leaves
    /// the clipboard alone (F-011 DEC-5). `annotations` come from an open editor when quitting (DEC-4).
    public func save(_ captured: CapturedImage, annotations: [Annotation] = [],
                     imageOperations: [ImageOperation] = []) throws -> URL {
        let output = annotations.isEmpty && imageOperations.isEmpty ? captured.image
            : AnnotationRenderer.render(base: captured.image, annotations: annotations,
                                        imageOperations: imageOperations, scale: captured.scale)
        return try saver.save(output, settings: settings(), scale: captured.scale)
    }

    /// Clipboard sync for an annotator window; call `update(annotations: [])` when it opens.
    public func makePreviewClipboard(image: CGImage, scale: CGFloat) -> PreviewClipboard {
        PreviewClipboard(image: image, scale: scale, clipboard: clipboard)
    }

    /// One-shot "Done" (no retry state). Returns the saved file, or nil when the action does not save.
    @discardableResult
    public func complete(image: CGImage, annotations: [Annotation], scale: CGFloat = 1) throws -> URL? {
        try makeOutputSession(image: image, scale: scale).complete(annotations: annotations).savedURL
    }

    /// "Cancel": nothing is written anywhere.
    public func cancel() {}
}

public struct OutputResult: Equatable, Sendable {
    public let savedURL: URL?
    public let copied: Bool

    public init(savedURL: URL?, copied: Bool) { self.savedURL = savedURL; self.copied = copied }

    /// Confirmation shown after "Done" (FR-10).
    public var message: String {
        switch (savedURL != nil, copied) {
        case (true, true): L10n.tr("output.copiedAndSaved")
        case (true, false): L10n.tr("output.saved")
        case (false, _): L10n.tr("output.copied")
        }
    }
}

/// Copies and saves an annotated capture, remembering what already succeeded so a retry
/// only redoes the failed step. Edited annotations invalidate both steps; the file is then
/// rewritten in place instead of creating a "(2)" duplicate.
public final class OutputSession {
    private let image: CGImage
    private let scale: CGFloat
    private let clipboard: Clipboard
    private let saver: ScreenshotSaver
    private let settings: () -> Settings
    private var lastAnnotations: [Annotation]?
    private var lastOperations: [ImageOperation] = []
    private var copied = false
    private var savedURL: URL?
    private var saveIsCurrent = false

    init(image: CGImage, scale: CGFloat, clipboard: Clipboard, saver: ScreenshotSaver, settings: @escaping () -> Settings) {
        self.image = image; self.scale = scale; self.clipboard = clipboard; self.saver = saver; self.settings = settings
    }

    /// Runs the steps of the configured `OutputAction` (FR-25); both are attempted and the first
    /// error is rethrown after both ran. `copy: false` skips the clipboard step (the annotator
    /// keeps the clipboard current itself via `PreviewClipboard`).
    public func complete(annotations: [Annotation], imageOperations: [ImageOperation] = [], copy: Bool = true) throws -> OutputResult {
        let current = settings()
        let action = current.outputAction
        if annotations != lastAnnotations || imageOperations != lastOperations {
            copied = false
            saveIsCurrent = false
            lastAnnotations = annotations
            lastOperations = imageOperations
        }
        let needsCopy = copy && action.copies && !copied
        let needsSave = action.saves && !saveIsCurrent
        var firstError: Error?
        if needsCopy || needsSave {
            let output = AnnotationRenderer.render(base: image, annotations: annotations, imageOperations: imageOperations, scale: scale)
            if needsCopy {
                do { try clipboard.copy(output, scale: scale); copied = true } catch { firstError = error }
            }
            if needsSave {
                do {
                    savedURL = try saver.save(output, settings: current, scale: scale, replacing: savedURL)
                    saveIsCurrent = true
                } catch { firstError = firstError ?? error }
            }
        }
        if let firstError { throw firstError }
        return OutputResult(savedURL: action.saves ? savedURL : nil, copied: copy && action.copies && copied)
    }
}

/// Keeps the clipboard showing the annotator's current result while the window is open.
/// Closing stops the syncing; the clipboard keeps its last image (F-011 DEC-1).
public final class PreviewClipboard {
    private let image: CGImage
    private let scale: CGFloat
    private let clipboard: Clipboard
    private var lastAnnotations: [Annotation]?
    private var lastOperations: [ImageOperation] = []
    private var released = false
    /// `Clipboard.changeToken` right after this preview's last write.
    private var token: Int?
    /// What the annotator's status bar shows; nil until the first copy attempt.
    public private(set) var status: ClipboardStatus?

    init(image: CGImage, scale: CGFloat, clipboard: Clipboard) {
        self.image = image; self.scale = scale; self.clipboard = clipboard
    }

    /// Re-copies the rendered image when the annotations changed; a no-op after `release()`.
    public func update(annotations: [Annotation], imageOperations: [ImageOperation] = []) throws {
        guard !released, annotations != lastAnnotations || imageOperations != lastOperations else { return }
        do {
            try clipboard.copy(AnnotationRenderer.render(base: image, annotations: annotations,
                                                         imageOperations: imageOperations, scale: scale), scale: scale)
        } catch {
            status = .failed
            throw error
        }
        lastAnnotations = annotations
        lastOperations = imageOperations
        token = clipboard.changeToken
        status = annotations.isEmpty && imageOperations.isEmpty ? .copied : .updated
    }

    /// True while the clipboard still holds this preview's last write — not another app's, another
    /// editor's or a newer capture's (F-011 review W1/W3).
    public var ownsClipboard: Bool {
        token != nil && clipboard.ownsContents && clipboard.changeToken == token
    }

    /// Re-checks ownership: a copy that something else has since overwritten becomes `.replaced`.
    @discardableResult
    public func refreshStatus() -> ClipboardStatus? {
        if status == .copied || status == .updated, !ownsClipboard { status = .replaced }
        return status
    }

    /// Stops syncing; later updates are ignored.
    public func release() { released = true }
}
