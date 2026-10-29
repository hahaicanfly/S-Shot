import XCTest
import AVFoundation
import CoreGraphics
@testable import SShotRecordCore
@testable import SShotRecord

/// F-013 v3: a real ScreenCaptureKit recording with a pause. Needs the Screen Recording permission
/// for the process running the tests and an awake, unlocked display; skipped otherwise.
@MainActor
final class ScreenRecorderTests: XCTestCase {
    func testPausedRecordingJoinsWithoutThePause() async throws {
        try XCTSkipUnless(CGPreflightScreenCaptureAccess(), "no Screen Recording permission")
        // A locked screen / sleeping display lists no displays to ScreenCaptureKit at all.
        try XCTSkipIf(CGDisplayIsAsleep(CGMainDisplayID()) != 0, "display asleep or screen locked")
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("recorder-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let display = CGMainDisplayID()
        let target = RecordingTarget(displayID: display, sourceRect: CGRect(x: 0, y: 0, width: 200, height: 120),
                                     pixelWidth: 200, pixelHeight: 120, scale: 1)
        let first = dir.appendingPathComponent("a.mp4"), second = dir.appendingPathComponent("b.mp4")
        let recorder = ScreenRecorder()
        try await recorder.start(target, to: first, settings: RecordingSettings())
        try await Task.sleep(for: .seconds(1))
        try await recorder.pause()
        try await Task.sleep(for: .seconds(1)) // not recorded
        try await recorder.resume(to: second)
        try await Task.sleep(for: .seconds(1))
        try await recorder.stop()

        let joined = dir.appendingPathComponent("joined.mp4")
        try await ClipJoiner.join([first, second], to: joined)
        let duration = try await AVURLAsset(url: joined).load(.duration).seconds
        XCTAssertEqual(duration, 2, accuracy: 0.4, "the one-second pause must not be in the video")
        let info = try await ClipMedia.info(of: joined)
        XCTAssertEqual(info.pixelWidth, 200)
        XCTAssertEqual(info.pixelHeight, 120)
    }

    func testPauseAndResumeOutsideARecordingDoNothing() async throws {
        let recorder = ScreenRecorder()
        try await recorder.pause()
        try await recorder.resume(to: FileManager.default.temporaryDirectory.appendingPathComponent("unused.mp4"))
        try await recorder.stop()
    }
}
