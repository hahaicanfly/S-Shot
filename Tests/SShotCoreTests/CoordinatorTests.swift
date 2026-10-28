import XCTest
import CoreGraphics
import ImageIO
@testable import SShotCore

// MARK: - Fakes

final class Recorder: @unchecked Sendable { var items: [String] = [] }

final class FakeFileSystem: FileSystem, @unchecked Sendable {
    var directories: Set<String> = []
    var files: [String: Data] = [:]
    var failWrites = false
    func createDirectory(at url: URL) throws { directories.insert(url.path) }
    func write(_ data: Data, to url: URL) throws {
        if failWrites { throw FailingFileSystem.Failure() }
        files[url.path] = data
    }
    func fileNames(in url: URL) -> Set<String> {
        Set(files.keys.filter { URL(fileURLWithPath: $0).deletingLastPathComponent().path == url.path }
            .map { URL(fileURLWithPath: $0).lastPathComponent })
    }
}

final class FailingFileSystem: FileSystem {
    struct Failure: Error {}
    func createDirectory(at url: URL) throws {}
    func write(_ data: Data, to url: URL) throws { throw Failure() }
    func fileNames(in url: URL) -> Set<String> { [] }
}

final class FakeClipboard: Clipboard {
    struct Failure: Error {}
    var copied: [CGImage] = []
    var scales: [CGFloat] = []
    var shouldFail = false
    var owned = true
    var ownsContents: Bool { owned }
    /// Like the pasteboard's change count: bumped by every write.
    private(set) var changeToken = 0
    func copy(_ image: CGImage, scale: CGFloat) throws {
        if shouldFail { throw Failure() }
        copied.append(image)
        scales.append(scale)
        owned = true // like the pasteboard: our write makes us the owner again
        changeToken += 1
    }
}

final class FakeEngine: CaptureEngine, @unchecked Sendable {
    var permission = true
    var result: CGImage?
    var scale: CGFloat = 1
    var requestedModes: [CaptureMode] = []
    var target: CaptureTarget? = .display(1)
    var captures: [(CaptureTarget, Bool)] = []
    var log: [String] = []
    func hasPermission() -> Bool { permission }
    func select(mode: CaptureMode) async throws -> CaptureTarget? {
        requestedModes.append(mode)
        log.append("select")
        return result == nil ? nil : target
    }
    func discardSelection() async { log.append("discard") }
    func capture(_ target: CaptureTarget, fresh: Bool) async throws -> CapturedImage? {
        captures.append((target, fresh))
        log.append("capture(fresh: \(fresh))")
        return result.map { CapturedImage(image: $0, scale: scale) }
    }
}

private func settings(dir: String = "/shots", format: ImageFormat = .png, action: OutputAction = .copyAndSave) -> Settings {
    var s = withScratchDefaults { SettingsStore(defaults: $0).load() }
    s.saveDirectory = URL(fileURLWithPath: dir)
    s.format = format
    s.outputAction = action
    return s
}

// MARK: - ScreenshotSaver (FR-10, 12, 13)

final class ScreenshotSaverTests: XCTestCase {
    func testCreatesDirectoryAndWritesFile() throws {
        let fs = FakeFileSystem()
        let saver = ScreenshotSaver(fileSystem: fs, now: { Date(timeIntervalSince1970: 0) }, timeZone: TimeZone(identifier: "UTC")!)
        let url = try saver.save(makeSolidImage(width: 10, height: 10), settings: settings())
        XCTAssertTrue(fs.directories.contains("/shots"))
        XCTAssertEqual(url.path, "/shots/S-Shot 1970-01-01 00.00.00.png")
        XCTAssertNotNil(fs.files[url.path])
    }

    func testSameSecondDoesNotOverwrite() throws {
        let fs = FakeFileSystem()
        let saver = ScreenshotSaver(fileSystem: fs, now: { Date(timeIntervalSince1970: 0) }, timeZone: TimeZone(identifier: "UTC")!)
        let a = try saver.save(makeSolidImage(width: 10, height: 10), settings: settings())
        let b = try saver.save(makeSolidImage(width: 10, height: 10), settings: settings())
        XCTAssertNotEqual(a, b)
        XCTAssertEqual(fs.files.count, 2)
    }

    // Review gap: write failures propagate to the caller
    func testWriteFailureThrows() {
        let saver = ScreenshotSaver(fileSystem: FailingFileSystem())
        XCTAssertThrowsError(try saver.save(makeSolidImage(width: 10, height: 10), settings: settings())) {
            XCTAssertTrue($0 is FailingFileSystem.Failure)
        }
    }

    func testJpgSetting() throws {
        let fs = FakeFileSystem()
        let saver = ScreenshotSaver(fileSystem: fs, now: { Date(timeIntervalSince1970: 0) }, timeZone: TimeZone(identifier: "UTC")!)
        let url = try saver.save(makeSolidImage(width: 10, height: 10), settings: settings(format: .jpg))
        XCTAssertEqual(url.pathExtension, "jpg")
    }
}

// MARK: - CaptureCoordinator (FR-1/6/10)

final class CaptureCoordinatorTests: XCTestCase {
    private func make(permission: Bool = true, image: CGImage? = makeSolidImage(width: 50, height: 40),
                      action: OutputAction = .copyAndSave)
        -> (CaptureCoordinator, FakeEngine, FakeClipboard, FakeFileSystem) {
        let engine = FakeEngine(); engine.permission = permission; engine.result = image
        let clip = FakeClipboard(); let fs = FakeFileSystem()
        let saver = ScreenshotSaver(fileSystem: fs, now: { Date(timeIntervalSince1970: 0) }, timeZone: TimeZone(identifier: "UTC")!)
        let s = settings(action: action)
        return (CaptureCoordinator(engine: engine, clipboard: clip, saver: saver, settings: { s }), engine, clip, fs)
    }

    func testPermissionDeniedThrowsAndDoesNotCapture() async {
        let (c, engine, _, _) = make(permission: false)
        do { _ = try await c.capture(mode: .region); XCTFail("expected throw") }
        catch { XCTAssertEqual(error as? CaptureError, .permissionDenied) }
        XCTAssertTrue(engine.requestedModes.isEmpty)
    }

    func testCancelledCaptureReturnsNil() async throws {
        let (c, _, _, fs) = make(image: nil)
        let img = try await c.capture(mode: .region)
        XCTAssertNil(img)
        XCTAssertTrue(fs.files.isEmpty)
    }

    // Review S1: the scale travels with the image instead of being guessed later from the mouse.
    func testCaptureReturnsEngineScale() async throws {
        let (c, engine, _, _) = make()
        engine.scale = 2
        let captured = try await c.capture(mode: .fullScreen)
        XCTAssertEqual(captured?.scale, 2)
        XCTAssertEqual(captured?.image.width, 50)
    }

    // FR-26: select first, then count down, then capture a fresh frame.
    func testDelayedCaptureSelectsThenCountsDownThenCapturesFresh() async throws {
        let (c, engine, _, _) = make()
        engine.target = .region(CGRect(x: 1, y: 2, width: 30, height: 40))
        let sleeps = Recorder()
        let countdown = Countdown(sleep: { sleeps.items.append("\($0)") })
        var ticks: [Int] = []
        _ = try await c.capture(mode: .region, delay: 3, countdown: countdown) { n in
            ticks.append(n); engine.log.append("tick \(n)")
        }
        XCTAssertEqual(ticks, [3, 2, 1, 0])
        XCTAssertEqual(sleeps.items.count, 3)
        XCTAssertEqual(engine.log, ["select", "tick 3", "tick 2", "tick 1", "tick 0", "capture(fresh: true)"])
        XCTAssertEqual(engine.captures.first?.0, .region(CGRect(x: 1, y: 2, width: 30, height: 40)))
    }

    // Review F-008 b3 W1: a cancelled countdown must let the engine drop what select() kept.
    func testCancelledCountdownDiscardsSelectionAndSkipsCapture() async {
        let (c, engine, _, _) = make()
        do {
            _ = try await c.capture(mode: .region, delay: 3, countdown: Countdown(sleep: { _ in throw CancellationError() }))
            XCTFail("expected cancellation")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        XCTAssertEqual(engine.log, ["select", "discard"])
    }

    func testImmediateCaptureReusesWhatWasSelected() async throws {
        let (c, engine, _, _) = make()
        _ = try await c.capture(mode: .fullScreen)
        XCTAssertEqual(engine.log, ["select", "capture(fresh: false)"])
    }

    func testCancelledSelectionSkipsCountdown() async throws {
        let (c, engine, _, _) = make(image: nil)
        var ticks: [Int] = []
        let out = try await c.capture(mode: .region, delay: 5, countdown: Countdown(sleep: { _ in })) { ticks.append($0) }
        XCTAssertNil(out)
        XCTAssertTrue(ticks.isEmpty)
        XCTAssertTrue(engine.captures.isEmpty)
    }

    func testCaptureForwardsMode() async throws {
        let (c, engine, _, _) = make()
        _ = try await c.capture(mode: .window)
        XCTAssertEqual(engine.requestedModes, [.window])
    }

    // FR-10: finish copies to clipboard AND saves
    func testCompleteCopiesAndSaves() throws {
        let (c, _, clip, fs) = make()
        let url = try XCTUnwrap(c.complete(image: makeSolidImage(width: 50, height: 40), annotations: []))
        XCTAssertEqual(clip.copied.count, 1)
        XCTAssertNotNil(fs.files[url.path])
    }

    func testCompleteOutputIncludesAnnotationsAtFullPixelSize() throws {
        let (c, _, clip, _) = make()
        let a = Annotation(tool: .pen, style: .default, points: [CGPoint(x: 5, y: 20), CGPoint(x: 45, y: 20)])
        _ = try c.complete(image: makeSolidImage(width: 50, height: 40), annotations: [a])
        XCTAssertEqual(clip.copied[0].width, 50)
        XCTAssertLessThan(pixel(clip.copied[0], x: 25, y: 20).g, 60)
    }

    // Review W3a: a clipboard failure must surface, but must not lose the file.
    func testClipboardFailureIsReportedAndFileStillSaved() {
        let (c, _, clip, fs) = make()
        clip.shouldFail = true
        XCTAssertThrowsError(try c.complete(image: makeSolidImage(width: 50, height: 40), annotations: [])) {
            XCTAssertTrue($0 is FakeClipboard.Failure)
        }
        XCTAssertEqual(fs.files.count, 1)
    }

    // Review W4: line width is in points, so the output scales it by the capture scale.
    func testCompleteScalesLineWidth() throws {
        let (c, _, clip, _) = make()
        let a = Annotation(tool: .pen, style: .default, points: [CGPoint(x: 5, y: 20), CGPoint(x: 95, y: 20)])
        _ = try c.complete(image: makeSolidImage(width: 100, height: 40), annotations: [a], scale: 2)
        XCTAssertLessThan(pixel(clip.copied[0], x: 50, y: 23).g, 60)
    }

    // Resolution: the capture scale reaches both outputs so they carry the right DPI.
    func testOutputsCarryTheCaptureScale() throws {
        let (c, _, clip, fs) = make()
        _ = try c.complete(image: makeSolidImage(width: 100, height: 40), annotations: [], scale: 2)
        XCTAssertEqual(clip.scales, [2])
        let data = try XCTUnwrap(fs.files.values.first)
        let props = CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithData(data as CFData, nil)!, 0, nil) as! [CFString: Any]
        XCTAssertEqual(props[kCGImagePropertyDPIWidth] as? Double, 144)
    }

    // FR-10 (v1.1): a retry only redoes the step that failed — no duplicate "(2)" file.
    func testRetryAfterClipboardFailureDoesNotSaveAgain() throws {
        let (c, _, clip, fs) = make()
        let session = c.makeOutputSession(image: makeSolidImage(width: 50, height: 40), scale: 1)
        clip.shouldFail = true
        XCTAssertThrowsError(try session.complete(annotations: []))
        clip.shouldFail = false
        let result = try session.complete(annotations: [])
        XCTAssertEqual(fs.files.count, 1)
        XCTAssertEqual(clip.copied.count, 1)
        XCTAssertEqual(result.savedURL.map { fs.files[$0.path] != nil }, true)
    }

    func testRetryAfterSaveFailureDoesNotCopyAgain() throws {
        let (c, _, clip, fs) = make()
        let session = c.makeOutputSession(image: makeSolidImage(width: 50, height: 40), scale: 1)
        fs.failWrites = true
        XCTAssertThrowsError(try session.complete(annotations: []))
        fs.failWrites = false
        _ = try session.complete(annotations: [])
        XCTAssertEqual(clip.copied.count, 1)
        XCTAssertEqual(fs.files.count, 1)
    }

    func testRetryWithEditedAnnotationsRewritesSameFileAndRecopies() throws {
        let (c, _, clip, fs) = make()
        let session = c.makeOutputSession(image: makeSolidImage(width: 50, height: 40), scale: 1)
        clip.shouldFail = true
        XCTAssertThrowsError(try session.complete(annotations: []))
        let first = try XCTUnwrap(fs.files.first)
        clip.shouldFail = false
        let a = Annotation(tool: .pen, style: .default, points: [CGPoint(x: 5, y: 20), CGPoint(x: 45, y: 20)])
        let result = try session.complete(annotations: [a])
        XCTAssertEqual(fs.files.count, 1)
        XCTAssertEqual(result.savedURL?.path, first.key)
        XCTAssertNotEqual(fs.files[first.key], first.value)
        XCTAssertEqual(clip.copied.count, 1)
    }

    func testReplacingIsIgnoredWhenFormatChanged() throws {
        let fs = FakeFileSystem()
        let saver = ScreenshotSaver(fileSystem: fs, now: { Date(timeIntervalSince1970: 0) }, timeZone: TimeZone(identifier: "UTC")!)
        let png = try saver.save(makeSolidImage(width: 10, height: 10), settings: settings())
        let jpg = try saver.save(makeSolidImage(width: 10, height: 10), settings: settings(format: .jpg), replacing: png)
        XCTAssertNotEqual(png, jpg)
        XCTAssertEqual(fs.files.count, 2)
    }

    func testReplacingIsIgnoredWhenFolderChanged() throws {
        let fs = FakeFileSystem()
        let saver = ScreenshotSaver(fileSystem: fs, now: { Date(timeIntervalSince1970: 0) }, timeZone: TimeZone(identifier: "UTC")!)
        let a = try saver.save(makeSolidImage(width: 10, height: 10), settings: settings(dir: "/a"))
        let b = try saver.save(makeSolidImage(width: 10, height: 10), settings: settings(dir: "/b"), replacing: a)
        XCTAssertEqual(b.path, "/b/S-Shot 1970-01-01 00.00.00.png")
    }

    // FR-10: HUD wording comes from the result, not from App-layer branching.
    func testOutputResultMessage() {
        let url = URL(fileURLWithPath: "/x.png")
        XCTAssertEqual(OutputResult(savedURL: url, copied: true).message, "已複製並儲存")
        XCTAssertEqual(OutputResult(savedURL: url, copied: false).message, "已儲存")
        XCTAssertEqual(OutputResult(savedURL: nil, copied: true).message, "已複製到剪貼簿")
    }

    // FR-25: completion action
    func testCopyOnlyWritesNoFile() throws {
        let (c, _, clip, fs) = make(action: .copyOnly)
        let r = try c.makeOutputSession(image: makeSolidImage(width: 50, height: 40), scale: 1).complete(annotations: [])
        XCTAssertEqual(clip.copied.count, 1)
        XCTAssertTrue(fs.files.isEmpty)
        XCTAssertEqual(r, OutputResult(savedURL: nil, copied: true))
        XCTAssertEqual(r.message, "已複製到剪貼簿")
    }

    func testSaveOnlyLeavesClipboardAlone() throws {
        let (c, _, clip, fs) = make(action: .saveOnly)
        let r = try c.makeOutputSession(image: makeSolidImage(width: 50, height: 40), scale: 1).complete(annotations: [])
        XCTAssertTrue(clip.copied.isEmpty)
        XCTAssertEqual(fs.files.count, 1)
        XCTAssertFalse(r.copied)
        XCTAssertEqual(r.message, "已儲存")
    }

    func testCopyOnlyIgnoresSaveFailures() throws {
        let (c, _, clip, fs) = make(action: .copyOnly)
        fs.failWrites = true
        XCTAssertNoThrow(try c.makeOutputSession(image: makeSolidImage(width: 50, height: 40), scale: 1).complete(annotations: []))
        XCTAssertEqual(clip.copied.count, 1)
    }

    func testDefaultsAreCopyAndSaveWithAnnotation() {
        let s = Settings.defaults()
        XCTAssertEqual(s.outputAction, .copyAndSave)
        XCTAssertFalse(s.skipAnnotation)
        XCTAssertFalse(s.includeWindowShadow) // FR-24
    }

    // FR-25: switching the action between retries only adds the missing step.
    func testActionChangedBetweenRetriesAddsOnlyMissingStep() throws {
        let fs = FakeFileSystem(), clip = FakeClipboard()
        let saver = ScreenshotSaver(fileSystem: fs, now: { Date(timeIntervalSince1970: 0) }, timeZone: TimeZone(identifier: "UTC")!)
        let box = Recorder()
        box.items = ["copyOnly"]
        let c = CaptureCoordinator(engine: FakeEngine(), clipboard: clip, saver: saver,
                                   settings: { settings(action: OutputAction(rawValue: box.items[0])!) })
        let session = c.makeOutputSession(image: makeSolidImage(width: 50, height: 40), scale: 1)
        _ = try session.complete(annotations: [])
        box.items = ["copyAndSave"]
        let r = try session.complete(annotations: [])
        XCTAssertEqual(clip.copied.count, 1)
        XCTAssertEqual(fs.files.count, 1)
        XCTAssertEqual(r.message, "已複製並儲存")
    }

    // The annotator's "Done" saves only; the clipboard is handled by PreviewClipboard.
    func testCompleteWithoutCopySkipsClipboard() throws {
        let (c, _, clip, fs) = make(action: .copyAndSave)
        let r = try c.makeOutputSession(image: makeSolidImage(width: 50, height: 40), scale: 1)
            .complete(annotations: [], copy: false)
        XCTAssertTrue(clip.copied.isEmpty)
        XCTAssertEqual(fs.files.count, 1)
        XCTAssertFalse(r.copied)
        XCTAssertEqual(r.message, "已儲存")
    }

    // Preview: copied when the annotator opens and kept in step with edits; since F-011 (DEC-1)
    // closing stops the syncing but leaves the clipboard as it is.
    func testPreviewClipboardCopiesOnOpenAndFollowsEdits() throws {
        let (c, _, clip, _) = make(action: .saveOnly)
        let preview = c.makePreviewClipboard(image: makeSolidImage(width: 50, height: 40), scale: 2)
        XCTAssertTrue(clip.copied.isEmpty)
        try preview.update(annotations: [])
        XCTAssertEqual(clip.copied.count, 1)
        XCTAssertEqual(clip.scales, [2])
        let rect = Annotation(tool: .rectangle, style: .default, points: [CGPoint(x: 1, y: 1), CGPoint(x: 11, y: 11)])
        try preview.update(annotations: [rect])
        XCTAssertEqual(clip.copied.count, 2)
        try preview.update(annotations: [rect]) // unchanged: no re-copy
        XCTAssertEqual(clip.copied.count, 2)
        preview.release()
        preview.release()
        try preview.update(annotations: []) // ignored once released
        XCTAssertEqual(clip.copied.count, 2)
    }

    // FR-10: cancel leaves no trace
    func testCancelProducesNothing() {
        let (c, _, clip, fs) = make()
        c.cancel()
        XCTAssertTrue(clip.copied.isEmpty)
        XCTAssertTrue(fs.files.isEmpty)
    }
}
