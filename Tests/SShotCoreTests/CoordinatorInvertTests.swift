import XCTest
import CoreGraphics
import ImageIO
@testable import SShotCore

// FR-57: the inverted image is what gets copied and saved, even with no annotations.
final class CoordinatorInvertTests: XCTestCase {
    private let black = makeSolidImage(width: 20, height: 20, r: 0, g: 0, b: 0)

    private func make(action: OutputAction = .copyAndSave) -> (CaptureCoordinator, FakeClipboard, FakeFileSystem) {
        let clip = FakeClipboard(); let fs = FakeFileSystem()
        let saver = ScreenshotSaver(fileSystem: fs, now: { Date(timeIntervalSince1970: 0) }, timeZone: TimeZone(identifier: "UTC")!)
        var s = withScratchDefaults { SettingsStore(defaults: $0).load() }
        s.saveDirectory = URL(fileURLWithPath: "/shots")
        s.outputAction = action
        return (CaptureCoordinator(engine: FakeEngine(), clipboard: clip, saver: saver, settings: { s }), clip, fs)
    }

    private func decoded(_ data: Data) -> CGImage {
        CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(data as CFData, nil)!, 0, nil)!
    }

    func testFR57_outputUsesInvertedImage() throws {
        let (c, clip, fs) = make()
        let result = try c.makeOutputSession(image: black, scale: 1).complete(annotations: [], imageOperations: [.invert])
        XCTAssertTrue(result.copied)
        XCTAssertEqual(pixel(clip.copied[0], x: 5, y: 5).r, 255)
        XCTAssertEqual(pixel(decoded(fs.files.values.first!), x: 5, y: 5).r, 255)
    }

    func testFR57_invertOnlyChangeStillOutputs() throws {
        let (c, clip, fs) = make()
        let session = c.makeOutputSession(image: black, scale: 1)
        _ = try session.complete(annotations: [])
        XCTAssertEqual(clip.copied.count, 1)
        _ = try session.complete(annotations: [])
        XCTAssertEqual(clip.copied.count, 1, "unchanged: deduplicated")
        _ = try session.complete(annotations: [], imageOperations: [.invert])
        XCTAssertEqual(clip.copied.count, 2, "only an invert changed, but the output must be redone")
        XCTAssertEqual(pixel(clip.copied[1], x: 5, y: 5).r, 255)
        XCTAssertEqual(fs.files.count, 1, "the file is rewritten in place")
        XCTAssertEqual(pixel(decoded(fs.files.values.first!), x: 5, y: 5).r, 255)
    }

    func testFR57_invertTwiceOutputsOriginalAndDedups() throws {
        let (c, clip, _) = make()
        let session = c.makeOutputSession(image: black, scale: 1)
        _ = try session.complete(annotations: [], imageOperations: [.invert])
        _ = try session.complete(annotations: [], imageOperations: [])
        XCTAssertEqual(clip.copied.count, 2)
        XCTAssertEqual(pixel(clip.copied[1], x: 5, y: 5).r, 0)
    }

    func testFR57_previewClipboardUpdatesOnInvertOnly() throws {
        let (c, clip, _) = make(action: .saveOnly)
        let preview = c.makePreviewClipboard(image: black, scale: 1)
        try preview.update(annotations: [])
        XCTAssertEqual(clip.copied.count, 1)
        try preview.update(annotations: [], imageOperations: [.invert])
        XCTAssertEqual(clip.copied.count, 2)
        XCTAssertEqual(pixel(clip.copied[1], x: 5, y: 5).r, 255)
        XCTAssertEqual(preview.status, .updated)
        try preview.update(annotations: [], imageOperations: [.invert])
        XCTAssertEqual(clip.copied.count, 2, "unchanged: no re-copy")
    }

    func testFR57_cardSaveWithInvertOnlyDoesNotShortcutToOriginal() throws {
        let (c, _, fs) = make()
        _ = try c.save(CapturedImage(image: black, scale: 1), annotations: [], imageOperations: [.invert])
        XCTAssertEqual(pixel(decoded(fs.files.values.first!), x: 5, y: 5).r, 255)
        fs.files.removeAll()
        _ = try c.save(CapturedImage(image: black, scale: 1))
        XCTAssertEqual(pixel(decoded(fs.files.values.first!), x: 5, y: 5).r, 0)
    }
}
