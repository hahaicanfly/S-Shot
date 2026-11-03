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
            // The clip is 30 fps: sampling it faster repeats pictures, which FR-68 folds into longer frames.
            let distinct = min(rate.rawValue, 30)
            XCTAssertEqual(CGImageSourceGetCount(source), distinct, "\(rate)")
            XCTAssertEqual(try gifFrames(out).map(\.delay).reduce(0, +), 1.0, accuracy: 1e-9, "total length stays 1 s, \(rate)")

            let frame = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 1, nil) as? [String: Any])
            let gif = try XCTUnwrap(frame[kCGImagePropertyGIFDictionary as String] as? [String: Any])
            let delay = try XCTUnwrap(gif[kCGImagePropertyGIFUnclampedDelayTime as String] as? Double)
            // Folded frames last a whole number of sampling steps; unfolded ones (rate <= 30 fps) one step exactly.
            let steps = (try gifFrames(out)).map { ($0.delay * 100 / Double(rate.centiseconds)).rounded() }
            XCTAssertTrue(try gifFrames(out).allSatisfy { abs($0.delay * 100 / Double(rate.centiseconds) - ($0.delay * 100 / Double(rate.centiseconds)).rounded()) < 1e-6 }, "\(rate)")
            XCTAssertEqual(steps.reduce(0, +), Double(rate.rawValue), "\(rate)")
            if rate.rawValue <= 30 {
                XCTAssertEqual(delay, rate.delay, accuracy: 0.001, "\(rate)")
                XCTAssertTrue(steps.allSatisfy { $0 == 1 }, "\(rate)")
            }
            XCTAssertEqual(frame[kCGImagePropertyPixelWidth as String] as? Int, 160, "1x output (DEC-5)")

            let file = try XCTUnwrap(CGImageSourceCopyProperties(source, nil) as? [String: Any])
            let loop = (file[kCGImagePropertyGIFDictionary as String] as? [String: Any])?[kCGImagePropertyGIFLoopCount as String]
            XCTAssertEqual(loop as? Int, 0, "loops forever")
        }
    }

    /// Screen recordings only get a new frame when the screen changes: each GIF frame must show
    /// the last frame at or before its time. Identical samples are folded into one longer frame (FR-68).
    func testSparseFramesHoldUntilTheNextChange() async throws {
        let clip = try await makeClip(frames: [(0, 0x20), (0.5, 0xE0)], until: 1, width: 64, height: 64)
        let out = dir.appendingPathComponent("sparse.gif")
        try await GIFExporter.export(clip, to: out, rate: .fps10, scale: 1) { _ in }
        let frames = try gifFrames(out)
        XCTAssertEqual(frames.count, 2, "ten samples, two distinct pictures")
        assertDelays(frames, [0.5, 0.5])
        XCTAssertLessThan(frames[0].level, 0x80)
        XCTAssertGreaterThan(frames[1].level, 0x80)
    }

    /// FR-68: the folded GIF lasts exactly as long as the unfolded schedule says.
    func testFoldedFramesKeepTheTotalDuration() async throws {
        for rate in GIFFrameRate.allCases {
            let clip = try await makeClip(frames: [(0, 0x20), (0.7, 0x80), (1.9, 0xE0)], until: 3, width: 64, height: 64)
            let out = dir.appendingPathComponent("fold-\(rate.rawValue).gif")
            try await GIFExporter.export(clip, to: out, rate: rate, scale: 1) { _ in }
            let frames = try gifFrames(out)
            XCTAssertEqual(frames.count, 3, "rate \(rate.rawValue)")
            XCTAssertEqual(frames.map(\.delay).reduce(0, +),
                           Double(GIFSchedule.frameTimes(duration: 3, rate: rate).count * rate.centiseconds) / 100, accuracy: 1e-9)
        }
    }

    /// FR-68: frames that differ are all kept with their own delay.
    func testChangingFramesAreNotFolded() async throws {
        let clip = try await makeClip(seconds: 1, width: 64, height: 64)
        let out = dir.appendingPathComponent("moving.gif")
        try await GIFExporter.export(clip, to: out, rate: .fps10, scale: 1) { _ in }
        let frames = try gifFrames(out)
        XCTAssertEqual(frames.count, 10)
        XCTAssertTrue(frames.allSatisfy { abs($0.delay - 0.1) < 1e-9 })
    }

    /// FR-65: only the range is exported, starting with what was on screen at the start point.
    func testTrimmedRangeStartsWithTheFrameShownAtTheStart() async throws {
        let clip = try await makeClip(frames: [(0, 0x20), (1, 0x80), (2, 0xE0)], until: 3, width: 64, height: 64)
        let out = dir.appendingPathComponent("trim.gif")
        try await GIFExporter.export(clip, to: out, rate: .fps10, scale: 1, range: TrimRange(duration: 3, start: 1.5, end: 2.5)) { _ in }
        let frames = try gifFrames(out)
        XCTAssertEqual(frames.count, 2)
        XCTAssertEqual(frames.map(\.delay).reduce(0, +), 1.0, accuracy: 1e-9)
        XCTAssertEqual(Double(frames[0].level), 0x80, accuracy: 12)
        XCTAssertEqual(Double(frames[1].level), 0xE0, accuracy: 12)
    }

    /// The start point falls inside a long still period (variable frame rate): the first GIF frame is the
    /// picture of that period, not nothing and not the next change.
    func testTrimStartInsideAStillPeriodUsesTheEarlierFrame() async throws {
        let clip = try await makeClip(frames: [(0, 0x20), (2, 0xE0)], until: 3, width: 64, height: 64)
        let out = dir.appendingPathComponent("still.gif")
        try await GIFExporter.export(clip, to: out, rate: .fps10, scale: 1, range: TrimRange(duration: 3, start: 1.0, end: 2.5)) { _ in }
        let frames = try gifFrames(out)
        XCTAssertEqual(frames.count, 2)
        assertDelays(frames, [1.0, 0.5])
        XCTAssertLessThan(frames[0].level, 0x80)
        XCTAssertGreaterThan(frames[1].level, 0x80)
    }

    func testFractionalStartAndEndPastTheClipEnd() async throws {
        let clip = try await makeClip(frames: [(0, 0x20), (1, 0xE0)], until: 2, width: 64, height: 64)
        let out = dir.appendingPathComponent("frac.gif")
        let range = TrimRange(duration: 2, start: 0.55, end: 5)
        try await GIFExporter.export(clip, to: out, rate: .fps20, scale: 1, range: range) { _ in }
        let frames = try gifFrames(out)
        XCTAssertEqual(frames.map(\.delay).reduce(0, +), Double(GIFSchedule.frameTimes(range: range, rate: .fps20).count * 5) / 100, accuracy: 1e-9)
        XCTAssertEqual(frames.count, 2)
    }

    func testTrimStartAtZeroAndFullRangeMatchTheUntrimmedExport() async throws {
        let clip = try await makeClip(seconds: 1, width: 64, height: 64)
        let plain = dir.appendingPathComponent("plain.gif")
        let full = dir.appendingPathComponent("full.gif")
        try await GIFExporter.export(clip, to: plain, rate: .fps10, scale: 1) { _ in }
        try await GIFExporter.export(clip, to: full, rate: .fps10, scale: 1, range: TrimRange(duration: 1)) { _ in }
        let (a, b) = try (gifFrames(plain), gifFrames(full))
        XCTAssertEqual(a.map(\.delay), b.map(\.delay))
        XCTAssertEqual(a.map(\.level), b.map(\.level))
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

    private func gifFrames(_ url: URL) throws -> [(delay: Double, level: Int)] {
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        return try (0..<CGImageSourceGetCount(source)).map { i in
            let props = CGImageSourceCopyPropertiesAtIndex(source, i, nil) as? [String: Any]
            let gif = props?[kCGImagePropertyGIFDictionary as String] as? [String: Any]
            let delay = (gif?[kCGImagePropertyGIFUnclampedDelayTime as String] as? Double) ?? 0
            return (delay, try brightness(of: XCTUnwrap(CGImageSourceCreateImageAtIndex(source, i, nil))))
        }
    }

    private func assertDelays(_ frames: [(delay: Double, level: Int)], _ expected: [Double], line: UInt = #line) {
        XCTAssertEqual(frames.count, expected.count, line: line)
        for (f, e) in zip(frames, expected) { XCTAssertEqual(f.delay, e, accuracy: 1e-9, line: line) }
    }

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
