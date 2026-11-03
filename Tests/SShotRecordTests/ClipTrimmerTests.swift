import XCTest
import AVFoundation
import SShotRecordCore
@testable import SShotRecord

/// F-020 FR-65: exporting only the trim range of a recording as MP4.
final class ClipTrimmerTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("clip-trimmer-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func clip() async throws -> URL {
        try await makeTestClip(in: dir, frames: [(0, 0x20), (1, 0x80), (2, 0xE0)], until: 3, width: 64, height: 64)
    }

    private func duration(_ url: URL) async throws -> Double {
        try await AVURLAsset(url: url).load(.duration).seconds
    }

    private func level(_ url: URL, at time: Double) async throws -> Int {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        return try brightness(of: await generator.image(at: CMTime(seconds: time, preferredTimescale: 600)).image)
    }

    private func leftovers() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasSuffix(".partial") || $0.hasPrefix("S-Shot-") }
    }

    func testTrimmedClipHasTheRangeLengthAndStartsAtTheStartFrame() async throws {
        let source = try await clip()
        let out = dir.appendingPathComponent("trimmed.mp4")
        try await ClipTrimmer.trim(source, range: TrimRange(duration: 3, start: 1.5, end: 2.5), to: out)
        let d = try await duration(out)
        XCTAssertEqual(d, 1.0, accuracy: 0.1)
        let l01 = try await level(out, at: 0.1)
        XCTAssertEqual(Double(l01), 0x80, accuracy: 14, "starts on what was on screen at 1.5 s")
        let l09 = try await level(out, at: 0.9)
        XCTAssertEqual(Double(l09), 0xE0, accuracy: 14)
        XCTAssertEqual(try leftovers(), [])
    }

    func testFractionalCutPoints() async throws {
        let source = try await clip()
        let out = dir.appendingPathComponent("frac.mp4")
        try await ClipTrimmer.trim(source, range: TrimRange(duration: 3, start: 0.337, end: 1.9), to: out)
        let d = try await duration(out)
        XCTAssertEqual(d, 1.563, accuracy: 0.1)
    }

    func testStartNearTheVeryBeginning() async throws {
        let source = try await clip()
        let out = dir.appendingPathComponent("near0.mp4")
        try await ClipTrimmer.trim(source, range: TrimRange(duration: 3, start: 0.01, end: 1), to: out)
        let d = try await duration(out)
        XCTAssertEqual(d, 0.99, accuracy: 0.1)
    }

    func testEndPastTheEndOfTheClipIsClamped() async throws {
        let source = try await clip()
        let out = dir.appendingPathComponent("past.mp4")
        // A range made for a longer clip must not overrun this one.
        try await ClipTrimmer.trim(source, range: TrimRange(duration: 10, start: 2, end: 9), to: out)
        let d = try await duration(out)
        XCTAssertEqual(d, 1.0, accuracy: 0.1)
    }

    func testFullRangeIsACopy() async throws {
        let source = try await clip()
        let out = dir.appendingPathComponent("full.mp4")
        try await ClipTrimmer.trim(source, range: TrimRange(duration: 3), to: out)
        XCTAssertEqual(try Data(contentsOf: out), try Data(contentsOf: source))
        XCTAssertEqual(try leftovers(), [])
    }

    func testExistingDestinationIsNotOverwritten() async throws {
        let source = try await clip()
        let out = dir.appendingPathComponent("existing.mp4")
        try Data("precious".utf8).write(to: out)
        for range in [TrimRange(duration: 3, start: 1, end: 2), TrimRange(duration: 3)] {
            do {
                try await ClipTrimmer.trim(source, range: range, to: out)
                XCTFail("expected a failure")
            } catch {}
            XCTAssertEqual(try String(contentsOf: out, encoding: .utf8), "precious")
            XCTAssertEqual(try leftovers(), [])
        }
    }

    func testCancelLeavesNothing() async throws {
        let source = try await clip()
        let out = dir.appendingPathComponent("cancelled.mp4")
        let task = Task { try await ClipTrimmer.trim(source, range: TrimRange(duration: 3, start: 1, end: 2), to: out) }
        task.cancel()
        _ = try? await task.value
        XCTAssertFalse(FileManager.default.fileExists(atPath: out.path))
        XCTAssertEqual(try leftovers(), [])
    }

    func testMissingSourceFailsCleanly() async throws {
        let out = dir.appendingPathComponent("none.mp4")
        do {
            try await ClipTrimmer.trim(dir.appendingPathComponent("missing.mp4"), range: TrimRange(duration: 3, start: 1, end: 2), to: out)
            XCTFail("expected a failure")
        } catch {}
        XCTAssertFalse(FileManager.default.fileExists(atPath: out.path))
        XCTAssertEqual(try leftovers(), [])
    }
}
