import XCTest
import AVFoundation
@testable import SShotRecord

/// F-013 v3: a paused recording is several segments joined into one MP4 without re-encoding.
final class ClipJoinerTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("clip-joiner-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func testJoinsSegmentsInOrder() async throws {
        let dark = try await makeTestClip(in: dir, frames: [(0, 0x20)], until: 1, width: 64, height: 64)
        let bright = try await makeTestClip(in: dir, frames: [(0, 0xE0)], until: 1.5, width: 64, height: 64)
        let out = dir.appendingPathComponent("joined.mp4")
        try await ClipJoiner.join([dark, bright], to: out)

        let asset = AVURLAsset(url: out)
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(duration, 2.5, accuracy: 0.05)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let early = try await generator.image(at: CMTime(seconds: 0.5, preferredTimescale: 600)).image
        let late = try await generator.image(at: CMTime(seconds: 2, preferredTimescale: 600)).image
        XCTAssertLessThan(try brightness(of: early), 0x80)
        XCTAssertGreaterThan(try brightness(of: late), 0x80)
    }

    /// F-020 FR-66: joining never replaces an existing file and leaves no staging file behind.
    func testJoinDoesNotOverwriteAnExistingDestination() async throws {
        let dark = try await makeTestClip(in: dir, frames: [(0, 0x20)], until: 1, width: 64, height: 64)
        let bright = try await makeTestClip(in: dir, frames: [(0, 0xE0)], until: 1, width: 64, height: 64)
        let out = dir.appendingPathComponent("existing.mp4")
        try Data("precious".utf8).write(to: out)
        do {
            try await ClipJoiner.join([dark, bright], to: out)
            XCTFail("expected a failure")
        } catch {}
        XCTAssertEqual(try String(contentsOf: out, encoding: .utf8), "precious")
        let left = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasSuffix(".partial") || $0.hasPrefix("S-Shot-") }
        XCTAssertEqual(left, [])
    }

    func testSingleSegmentIsMovedAsIs() async throws {
        let clip = try await makeTestClip(in: dir, seconds: 1, width: 64, height: 64)
        let out = dir.appendingPathComponent("single.mp4")
        try await ClipJoiner.join([clip], to: out)
        let duration = try await AVURLAsset(url: out).load(.duration).seconds
        XCTAssertEqual(duration, 1, accuracy: 0.05)
        XCTAssertFalse(FileManager.default.fileExists(atPath: clip.path))
    }

    /// Review v3 Blocker: a segment cut short (resume timed out, stopped at once) must not cost the
    /// good ones.
    func testUnreadableSegmentsAreSkipped() async throws {
        let dark = try await makeTestClip(in: dir, frames: [(0, 0x20)], until: 1, width: 64, height: 64)
        let broken = dir.appendingPathComponent("broken.mp4")
        try Data("not a movie".utf8).write(to: broken)
        let empty = dir.appendingPathComponent("empty.mp4")
        try Data().write(to: empty)
        let bright = try await makeTestClip(in: dir, frames: [(0, 0xE0)], until: 1.5, width: 64, height: 64)
        let out = dir.appendingPathComponent("joined.mp4")
        try await ClipJoiner.join([dark, broken, empty, bright], to: out)
        let duration = try await AVURLAsset(url: out).load(.duration).seconds
        XCTAssertEqual(duration, 2.5, accuracy: 0.05)
    }

    func testOnlyUnreadableSegmentsIsAnError() async throws {
        let broken = dir.appendingPathComponent("broken.mp4")
        try Data("not a movie".utf8).write(to: broken)
        do {
            try await ClipJoiner.join([broken], to: dir.appendingPathComponent("none.mp4"))
            XCTFail("expected an error")
        } catch {}
    }

    func testReadableSegmentsFiltersOutBrokenFiles() async throws {
        let good = try await makeTestClip(in: dir, seconds: 1, width: 64, height: 64)
        let broken = dir.appendingPathComponent("broken.mp4")
        try Data("x".utf8).write(to: broken)
        let missing = dir.appendingPathComponent("missing.mp4")
        let readable = await ClipJoiner.readableSegments([broken, good, missing])
        XCTAssertEqual(readable, [good])
    }

    func testNoSegmentsIsAnError() async {
        do {
            try await ClipJoiner.join([], to: dir.appendingPathComponent("none.mp4"))
            XCTFail("expected an error")
        } catch {}
    }
}
