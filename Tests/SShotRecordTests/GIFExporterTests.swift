import XCTest
import AVFoundation
import ImageIO
import SShotRecordCore
@testable import SShotRecord

/// F-013: GIF export and card info on a real (synthesized) MP4 — no screen-recording permission needed.
final class GIFExporterTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("gif-exporter-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func testExportsEveryRateWithMatchingFramesDelayAndLoop() async throws {
        let clip = try await makeClip(seconds: 1, width: 320, height: 200)
        for rate in GIFFrameRate.allCases {
            let out = dir.appendingPathComponent("out-\(rate.rawValue).gif")
            try await GIFExporter.export(clip, to: out, rate: rate, scale: 2) { _ in }
            let source = try XCTUnwrap(CGImageSourceCreateWithURL(out as CFURL, nil))
            XCTAssertEqual(CGImageSourceGetCount(source), rate.rawValue, "\(rate)")

            let frame = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 1, nil) as? [String: Any])
            let gif = try XCTUnwrap(frame[kCGImagePropertyGIFDictionary as String] as? [String: Any])
            let delay = try XCTUnwrap(gif[kCGImagePropertyGIFUnclampedDelayTime as String] as? Double)
            XCTAssertEqual(delay, rate.delay, accuracy: 0.001, "\(rate)")
            XCTAssertEqual(frame[kCGImagePropertyPixelWidth as String] as? Int, 160, "1x output (DEC-5)")

            let file = try XCTUnwrap(CGImageSourceCopyProperties(source, nil) as? [String: Any])
            let loop = (file[kCGImagePropertyGIFDictionary as String] as? [String: Any])?[kCGImagePropertyGIFLoopCount as String]
            XCTAssertEqual(loop as? Int, 0, "loops forever")
        }
    }

    /// Screen recordings only get a new frame when the screen changes: each GIF frame must show
    /// the last frame at or before its time.
    func testSparseFramesHoldUntilTheNextChange() async throws {
        let clip = try await makeClip(frames: [(0, 0x20), (0.5, 0xE0)], until: 1, width: 64, height: 64)
        let out = dir.appendingPathComponent("sparse.gif")
        try await GIFExporter.export(clip, to: out, rate: .fps10, scale: 1) { _ in }
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(out as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetCount(source), 10)
        let levels = try (0..<10).map { try brightness(of: XCTUnwrap(CGImageSourceCreateImageAtIndex(source, $0, nil))) }
        XCTAssertTrue(levels[0..<5].allSatisfy { $0 < 0x80 }, "\(levels)")
        XCTAssertTrue(levels[5..<10].allSatisfy { $0 > 0x80 }, "\(levels)")
    }

    /// v2 "循環播放" off: no loop count is written, so viewers play it once.
    func testPlayOnceWritesNoLoopCount() async throws {
        let clip = try await makeClip(seconds: 1, width: 160, height: 100)
        let out = dir.appendingPathComponent("once.gif")
        try await GIFExporter.export(clip, to: out, rate: .fps10, scale: 1, loops: false) { _ in }
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(out as CFURL, nil))
        let file = CGImageSourceCopyProperties(source, nil) as? [String: Any]
        let gif = file?[kCGImagePropertyGIFDictionary as String] as? [String: Any]
        // Looping lives in the NETSCAPE2.0 application extension; without it a GIF plays once,
        // which ImageIO reports back as a loop count of 1.
        let netscape = Data("NETSCAPE2.0".utf8)
        XCTAssertNil(try Data(contentsOf: out).range(of: netscape))
        XCTAssertEqual(gif?[kCGImagePropertyGIFLoopCount as String] as? Int, 1)
        let looping = dir.appendingPathComponent("loop.gif")
        try await GIFExporter.export(clip, to: looping, rate: .fps10, scale: 1) { _ in }
        XCTAssertNotNil(try Data(contentsOf: looping).range(of: netscape))
        XCTAssertEqual(CGImageSourceGetCount(source), 10)
    }

    func testProgressReachesOne() async throws {
        let clip = try await makeClip(seconds: 1, width: 160, height: 100)
        let last = LastValue()
        try await GIFExporter.export(clip, to: dir.appendingPathComponent("p.gif"), rate: .fps10, scale: 1) { last.set($0) }
        XCTAssertEqual(last.get(), 1, accuracy: 1e-9)
    }

    func testCancelLeavesNoFile() async throws {
        let clip = try await makeClip(seconds: 2, width: 320, height: 200)
        let out = dir.appendingPathComponent("cancelled.gif")
        let task = Task { try await GIFExporter.export(clip, to: out, rate: .fps50, scale: 1) { _ in } }
        task.cancel()
        do {
            try await task.value
            XCTFail("expected cancellation")
        } catch is CancellationError {}
        XCTAssertFalse(FileManager.default.fileExists(atPath: out.path))
        XCTAssertEqual(stagingFiles(), [])
    }

    /// F-020 FR-66: an existing file at the destination is never replaced, and nothing is left behind.
    func testExistingDestinationIsNotOverwritten() async throws {
        let clip = try await makeClip(seconds: 1, width: 64, height: 64)
        let out = dir.appendingPathComponent("existing.gif")
        try Data("precious".utf8).write(to: out)
        do {
            try await GIFExporter.export(clip, to: out, rate: .fps10, scale: 1) { _ in }
            XCTFail("expected a failure")
        } catch {}
        XCTAssertEqual(try String(contentsOf: out, encoding: .utf8), "precious")
        XCTAssertEqual(stagingFiles(), [])
    }

    func testFailureLeavesTheExistingDestinationAndNoStagingFile() async throws {
        let out = dir.appendingPathComponent("existing2.gif")
        try Data("precious".utf8).write(to: out)
        do {
            try await GIFExporter.export(dir.appendingPathComponent("missing.mp4"), to: out, rate: .fps10, scale: 1) { _ in }
            XCTFail("expected a failure")
        } catch {}
        XCTAssertEqual(try String(contentsOf: out, encoding: .utf8), "precious")
        XCTAssertEqual(stagingFiles(), [])
    }

    func testClipInfo() async throws {
        let clip = try await makeClip(seconds: 1, width: 320, height: 200)
        let info = try await ClipMedia.info(of: clip)
        XCTAssertEqual(info.duration, 1, accuracy: 0.05)
        XCTAssertEqual(info.pixelWidth, 320)
        XCTAssertEqual(info.pixelHeight, 200)
        XCTAssertLessThanOrEqual(max(info.thumbnail.width, info.thumbnail.height), 400)
    }

    // MARK: Helpers

    private func stagingFiles() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasSuffix(".partial") || $0.hasPrefix("S-Shot-") }
    }

    private final class LastValue: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0.0
        func set(_ v: Double) { lock.withLock { value = v } }
        func get() -> Double { lock.withLock { value } }
    }

    private func makeClip(seconds: Int, width: Int, height: Int) async throws -> URL {
        try await makeTestClip(in: dir, seconds: seconds, width: width, height: height)
    }

    private func makeClip(frames: [(time: Double, level: UInt8)], until: Double, width: Int, height: Int) async throws -> URL {
        try await makeTestClip(in: dir, frames: frames, until: until, width: width, height: height)
    }
}
