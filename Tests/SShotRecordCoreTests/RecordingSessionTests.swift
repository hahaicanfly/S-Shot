import XCTest
@testable import SShotRecordCore

/// F-013: ⌥⇧5 toggles recording; the phases guard against double starts and lost stops.
final class RecordingSessionTests: XCTestCase {
    func testToggleFromIdleBeginsSelection() {
        var s = RecordingSession()
        XCTAssertEqual(s.toggle(), .beginSelection)
        XCTAssertEqual(s.phase, .selecting)
    }

    /// The overlay owns the keyboard while selecting: Esc cancels, ⌥⇧5 does nothing (DEC-14).
    func testToggleWhileSelectingDoesNothing() {
        var s = RecordingSession()
        _ = s.toggle()
        XCTAssertEqual(s.toggle(), .none)
        XCTAssertEqual(s.phase, .selecting)
    }

    func testSelectionMadeStartsRecording() {
        var s = RecordingSession()
        _ = s.toggle()
        XCTAssertTrue(s.selectionEnded(selected: true))
        XCTAssertEqual(s.phase, .starting)
        XCTAssertEqual(s.didStart(), .none)
        XCTAssertEqual(s.phase, .recording)
    }

    func testSelectionDismissedReturnsToIdle() {
        var s = RecordingSession()
        _ = s.toggle()
        XCTAssertFalse(s.selectionEnded(selected: false))
        XCTAssertEqual(s.phase, .idle)
    }

    func testSelectionResultWhenNotSelectingIsIgnored() {
        var s = RecordingSession()
        XCTAssertFalse(s.selectionEnded(selected: true))
        XCTAssertEqual(s.phase, .idle)
    }

    func testToggleWhileRecordingStops() {
        var s = recording()
        XCTAssertEqual(s.toggle(), .stop)
        XCTAssertEqual(s.phase, .stopping)
        XCTAssertEqual(s.toggle(), .none)  // repeated presses while finishing do nothing
        s.didEnd()
        XCTAssertEqual(s.phase, .idle)
    }

    func testStopPressedWhileStartingIsHonouredOnceStarted() {
        var s = RecordingSession()
        _ = s.toggle()
        _ = s.selectionEnded(selected: true)
        XCTAssertEqual(s.toggle(), .none)
        XCTAssertEqual(s.didStart(), .stop)
        XCTAssertEqual(s.phase, .stopping)
    }

    func testFullScreenSkipsSelectionOnlyFromIdle() {
        var s = RecordingSession()
        XCTAssertTrue(s.startWithoutSelection())
        XCTAssertEqual(s.phase, .starting)
        XCTAssertFalse(s.startWithoutSelection())
    }

    func testFailureWhileStartingReturnsToIdleAndForgetsPendingStop() {
        var s = RecordingSession()
        _ = s.startWithoutSelection()
        _ = s.toggle()
        s.didEnd()
        XCTAssertEqual(s.phase, .idle)
        _ = s.startWithoutSelection()
        XCTAssertEqual(s.didStart(), .none)
    }

    func testMenuState() {
        var s = RecordingSession()
        XCTAssertTrue(s.canStart)
        XCTAssertFalse(s.isActive)
        _ = s.toggle()
        XCTAssertFalse(s.canStart)
        XCTAssertFalse(s.isActive)  // still choosing a region: nothing is being recorded
        _ = s.selectionEnded(selected: true)
        XCTAssertTrue(s.isActive)
        _ = s.didStart()
        XCTAssertTrue(s.isActive)
        _ = s.toggle()
        XCTAssertTrue(s.isActive)
    }

    // MARK: Pause (v3)

    func testPauseAndResume() {
        var s = recording()
        XCTAssertTrue(s.pause())
        XCTAssertEqual(s.phase, .paused)
        XCTAssertTrue(s.isActive)
        XCTAssertTrue(s.isPaused)
        XCTAssertFalse(s.pause())
        XCTAssertTrue(s.resume())
        XCTAssertEqual(s.phase, .recording)
        XCTAssertFalse(s.resume())
    }

    func testPauseOnlyWhileRecording() {
        var s = RecordingSession()
        XCTAssertFalse(s.pause())
        _ = s.startWithoutSelection()
        XCTAssertFalse(s.pause()) // still starting
        XCTAssertEqual(s.phase, .starting)
    }

    func testToggleWhilePausedStops() {
        var s = recording()
        _ = s.pause()
        XCTAssertEqual(s.toggle(), .stop)
        XCTAssertEqual(s.phase, .stopping)
        XCTAssertFalse(s.resume())
    }

    private func recording() -> RecordingSession {
        var s = RecordingSession()
        _ = s.startWithoutSelection()
        _ = s.didStart()
        return s
    }
}
