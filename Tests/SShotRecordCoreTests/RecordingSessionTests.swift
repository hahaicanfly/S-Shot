import XCTest
@testable import SShotRecordCore

/// F-013: ⌥⇧5 toggles recording; the phases guard against double starts and lost stops.
final class RecordingSessionTests: XCTestCase {
    func testToggleFromIdleBeginsSelection() {
        var s = RecordingSession()
        XCTAssertEqual(s.toggle(), .beginSelection)
        XCTAssertEqual(s.phase, .selecting)
    }

    func testToggleWhileSelectingCancels() {
        var s = RecordingSession()
        _ = s.toggle()
        XCTAssertEqual(s.toggle(), .cancelSelection)
        XCTAssertEqual(s.phase, .idle)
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

    func testLateSelectionResultAfterCancelIsIgnored() {
        var s = RecordingSession()
        _ = s.toggle()
        _ = s.toggle()  // cancelled with ⌥⇧5 while the overlay was up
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

    private func recording() -> RecordingSession {
        var s = RecordingSession()
        _ = s.startWithoutSelection()
        _ = s.didStart()
        return s
    }
}
