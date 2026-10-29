import XCTest
import CoreGraphics
@testable import SShotRecordCore

/// F-013 v3: the control bar shown while recording — elapsed time without pauses, and placement.
final class RecordingControlsTests: XCTestCase {
    private func at(_ s: Double) -> Date { Date(timeIntervalSince1970: s) }

    // MARK: Clock

    func testElapsedRunsFromStart() {
        var c = RecordingClock()
        c.start(at: at(100))
        XCTAssertEqual(c.elapsed(at: at(112.5)), 12.5, accuracy: 1e-9)
    }

    func testPausedTimeIsNotCounted() {
        var c = RecordingClock()
        c.start(at: at(0))
        c.pause(at: at(10))
        XCTAssertEqual(c.elapsed(at: at(25)), 10, accuracy: 1e-9) // frozen while paused
        c.resume(at: at(30))
        XCTAssertEqual(c.elapsed(at: at(35)), 15, accuracy: 1e-9)
    }

    func testNotStartedIsZero() {
        XCTAssertEqual(RecordingClock().elapsed(at: at(50)), 0)
    }

    func testRepeatedPauseOrResumeIsHarmless() {
        var c = RecordingClock()
        c.start(at: at(0))
        c.resume(at: at(5))
        c.pause(at: at(10))
        c.pause(at: at(20))
        XCTAssertEqual(c.elapsed(at: at(30)), 10, accuracy: 1e-9)
    }

    // MARK: Label

    func testLabel() {
        XCTAssertEqual(RecordingText.controlLabel(elapsed: 12.4, paused: false), "● 00:12")
        XCTAssertEqual(RecordingText.controlLabel(elapsed: 12.4, paused: true), "已暫停 00:12")
    }

    // MARK: Placement (global top-left points)

    private let visible = CGRect(x: 0, y: 25, width: 1440, height: 850) // below the menu bar, above the Dock
    private let bar = CGSize(width: 220, height: 36)

    func testBelowTheRegionCentred() {
        let f = RecordingControlsLayout.frame(barSize: bar, region: CGRect(x: 400, y: 200, width: 400, height: 300), visible: visible)
        XCTAssertEqual(f.midX, 600)
        XCTAssertEqual(f.minY, 500 + RecordingControlsLayout.gap)
        XCTAssertEqual(f.size, bar)
    }

    func testAboveWhenNoRoomBelow() {
        let f = RecordingControlsLayout.frame(barSize: bar, region: CGRect(x: 400, y: 500, width: 400, height: 360), visible: visible)
        XCTAssertEqual(f.maxY, 500 - RecordingControlsLayout.gap)
    }

    func testInsideAtTheBottomWhenNoRoomEitherSide() {
        let f = RecordingControlsLayout.frame(barSize: bar, region: visible, visible: visible)
        XCTAssertEqual(f.maxY, visible.maxY - RecordingControlsLayout.insideMargin)
        XCTAssertEqual(f.midX, visible.midX)
    }

    func testFullScreenUsesTheBottomInside() {
        let f = RecordingControlsLayout.frame(barSize: bar, region: nil, visible: visible)
        XCTAssertEqual(f.maxY, visible.maxY - RecordingControlsLayout.insideMargin)
        XCTAssertEqual(f.midX, visible.midX)
    }

    func testKeptOnScreenHorizontally() {
        let left = RecordingControlsLayout.frame(barSize: bar, region: CGRect(x: 0, y: 100, width: 40, height: 40), visible: visible)
        XCTAssertEqual(left.minX, visible.minX + RecordingControlsLayout.edgeMargin)
        let right = RecordingControlsLayout.frame(barSize: bar, region: CGRect(x: 1420, y: 100, width: 20, height: 40), visible: visible)
        XCTAssertEqual(right.maxX, visible.maxX - RecordingControlsLayout.edgeMargin)
    }
}
