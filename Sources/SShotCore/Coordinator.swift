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

    @discardableResult
    public func save(_ image: CGImage, settings: Settings) throws -> URL {
        let data = try ImageEncoder.encode(image, format: settings.format)
        try fileSystem.createDirectory(at: settings.saveDirectory)
        let name = FileNamer.fileName(date: now(), format: settings.format,
                                      existing: fileSystem.fileNames(in: settings.saveDirectory), timeZone: timeZone)
        let url = settings.saveDirectory.appendingPathComponent(name)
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

    /// "Done": render annotations, copy to clipboard and save.
    /// `scale` is the capture's backingScaleFactor (annotation widths are in points).
    /// A clipboard failure does not prevent saving; it is rethrown after the file is written.
    @discardableResult
    public func complete(image: CGImage, annotations: [Annotation], scale: CGFloat = 1) throws -> URL {
        let output = AnnotationRenderer.render(base: image, annotations: annotations, scale: scale)
        var clipboardError: Error?
        do { try clipboard.copy(output) } catch { clipboardError = error }
        let url = try saver.save(output, settings: settings())
        if let clipboardError { throw clipboardError }
        return url
    }

    /// "Cancel": nothing is written anywhere.
    public func cancel() {}
}
