import Foundation
import CoreGraphics

public protocol FileSystem: Sendable {
    func createDirectory(at url: URL) throws
    func write(_ data: Data, to url: URL) throws
    func fileNames(in url: URL) -> Set<String>
}

public protocol Clipboard {
    func copy(_ image: CGImage) throws
}

/// A captured image plus the backing scale of the display it came from (pixels per point).
public struct CapturedImage: @unchecked Sendable {
    public let image: CGImage // immutable CF type
    public let scale: CGFloat
    public init(image: CGImage, scale: CGFloat) { self.image = image; self.scale = scale }
}

public protocol CaptureEngine: Sendable {
    func hasPermission() -> Bool
    /// Returns nil when the user cancelled.
    func capture(mode: CaptureMode) async throws -> CapturedImage?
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
    public func save(_ image: CGImage, settings: Settings, replacing: URL? = nil) throws -> URL {
        let data = try ImageEncoder.encode(image, format: settings.format)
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

    /// Runs on the caller's actor so the (non-Sendable) coordinator never crosses isolation domains.
    public func capture(mode: CaptureMode, isolation: isolated (any Actor)? = #isolation) async throws -> CapturedImage? {
        guard engine.hasPermission() else { throw CaptureError.permissionDenied }
        return try await engine.capture(mode: mode)
    }

    /// One "Done" flow per annotator window; supports retrying after a partial failure (FR-10).
    public func makeOutputSession(image: CGImage, scale: CGFloat) -> OutputSession {
        OutputSession(image: image, scale: scale, clipboard: clipboard, saver: saver, settings: settings)
    }

    /// One-shot "Done" (no retry state). `scale` is the capture's backingScaleFactor.
    @discardableResult
    public func complete(image: CGImage, annotations: [Annotation], scale: CGFloat = 1) throws -> URL {
        let result = try makeOutputSession(image: image, scale: scale).complete(annotations: annotations)
        return result.savedURL!
    }

    /// "Cancel": nothing is written anywhere.
    public func cancel() {}
}

public struct OutputResult: Equatable, Sendable {
    public let savedURL: URL?
    public let copied: Bool

    /// Confirmation shown after "Done" (FR-10).
    public var message: String {
        switch (savedURL != nil, copied) {
        case (true, true): "已複製並儲存"
        case (true, false): "已儲存"
        case (false, _): "已複製到剪貼簿"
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
    private var copied = false
    private var savedURL: URL?
    private var saveIsCurrent = false

    init(image: CGImage, scale: CGFloat, clipboard: Clipboard, saver: ScreenshotSaver, settings: @escaping () -> Settings) {
        self.image = image; self.scale = scale; self.clipboard = clipboard; self.saver = saver; self.settings = settings
    }

    /// Clipboard and file are both attempted; the first error is rethrown after both ran.
    public func complete(annotations: [Annotation]) throws -> OutputResult {
        if annotations != lastAnnotations {
            copied = false
            saveIsCurrent = false
            lastAnnotations = annotations
        }
        guard !copied || !saveIsCurrent else { return OutputResult(savedURL: savedURL, copied: true) }
        let output = AnnotationRenderer.render(base: image, annotations: annotations, scale: scale)
        var firstError: Error?
        if !copied {
            do { try clipboard.copy(output); copied = true } catch { firstError = error }
        }
        if !saveIsCurrent {
            do {
                savedURL = try saver.save(output, settings: settings(), replacing: savedURL)
                saveIsCurrent = true
            } catch { firstError = firstError ?? error }
        }
        if let firstError { throw firstError }
        return OutputResult(savedURL: savedURL, copied: copied)
    }
}
