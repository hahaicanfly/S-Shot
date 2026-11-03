import XCTest
@testable import SShotRecordCore

/// F-020 FR-64: the trim range of the recording editor.
final class TrimRangeTests: XCTestCase {
    func testStartsAsTheWholeClip() {
        let r = TrimRange(duration: 10)
        XCTAssertEqual(r.start, 0)
        XCTAssertEqual(r.end, 10)
        XCTAssertTrue(r.isFull)
        XCTAssertEqual(r.length, 10)
    }

    func testClampsBothEndsIntoTheClip() {
        let r = TrimRange(duration: 10, start: -3, end: 99)
        XCTAssertEqual(r.start, 0)
        XCTAssertEqual(r.end, 10)
        XCTAssertTrue(r.isFull)
    }

    func testEndPastTheEndOfTheClipIsClamped() {
        let r = TrimRange(duration: 10, start: 4, end: 10.4)
        XCTAssertEqual(r.end, 10)
        XCTAssertEqual(r.start, 4)
        XCTAssertFalse(r.isFull)
    }

    func testCutPointNearTheVeryStartIsKept() {
        let r = TrimRange(duration: 10, start: 0.01, end: 10)
        XCTAssertEqual(r.start, 0.01, accuracy: 1.0 / 600)
        XCTAssertFalse(r.isFull)
        let tiny = TrimRange(duration: 10, start: 0.0002, end: 10)
        XCTAssertEqual(tiny.start, 0, "less than a grid step from the start counts as the start")
        XCTAssertTrue(tiny.isFull)
    }

    func testFractionalSecondsSnapToTheSixHundredthGrid() {
        let r = TrimRange(duration: 10, start: 1.2345, end: 5.6789)
        XCTAssertEqual(r.start * 600, (r.start * 600).rounded(), accuracy: 1e-9)
        XCTAssertEqual(r.end * 600, (r.end * 600).rounded(), accuracy: 1e-9)
        XCTAssertEqual(r.start, 1.2345, accuracy: 1.0 / 1200 + 1e-9)
    }

    func testMinimumLengthPushesTheEndOut() {
        let r = TrimRange(duration: 10, start: 3, end: 3.05)
        XCTAssertEqual(r.start, 3)
        XCTAssertEqual(r.length, TrimRange.minLength, accuracy: 1.0 / 600)
    }

    func testMinimumLengthAtTheEndPullsTheStartBack() {
        let r = TrimRange(duration: 10, start: 9.95, end: 10)
        XCTAssertEqual(r.end, 10)
        XCTAssertEqual(r.length, TrimRange.minLength, accuracy: 1.0 / 600)
    }

    func testReversedPointsAreNotAccepted() {
        let r = TrimRange(duration: 10, start: 7, end: 2)
        XCTAssertGreaterThanOrEqual(r.length, TrimRange.minLength - 1e-9)
        XCTAssertLessThanOrEqual(r.end, 10)
        XCTAssertGreaterThanOrEqual(r.start, 0)
    }

    func testSettingStartNeverCrossesTheEnd() {
        let r = TrimRange(duration: 10, start: 2, end: 6)
        XCTAssertEqual(r.settingStart(5.9).end, 6)
        XCTAssertEqual(r.settingStart(5.9).start, 6 - TrimRange.minLength, accuracy: 1.0 / 600)
        XCTAssertEqual(r.settingStart(-4).start, 0)
        XCTAssertEqual(r.settingStart(3).end, 6)
    }

    func testSettingEndNeverCrossesTheStartOrTheClip() {
        let r = TrimRange(duration: 10, start: 2, end: 6)
        XCTAssertEqual(r.settingEnd(2.01).start, 2)
        XCTAssertEqual(r.settingEnd(2.01).end, 2 + TrimRange.minLength, accuracy: 1.0 / 600)
        XCTAssertEqual(r.settingEnd(50).end, 10)
        XCTAssertEqual(r.settingEnd(8).start, 2)
    }

    func testBadInputsFallBackToTheWholeClip() {
        XCTAssertEqual(TrimRange(duration: 10, start: .nan, end: 5).start, 0)
        XCTAssertEqual(TrimRange(duration: 10, start: 1, end: .infinity).end, 10)
        XCTAssertTrue(TrimRange(duration: 10, start: .nan, end: .nan).isFull)
    }

    func testClipShorterThanTheMinimumIsAlwaysFull() {
        let r = TrimRange(duration: 0.1, start: 0.05, end: 0.1)
        XCTAssertTrue(r.isFull)
        XCTAssertEqual(r.end, 0.1)
        XCTAssertEqual(TrimRange(duration: .nan).length, 0)
        XCTAssertEqual(TrimRange(duration: -2).length, 0)
    }

    func testSettingPointsOnAShortClipKeepsItWhole() {
        let r = TrimRange(duration: 0.1)
        XCTAssertTrue(r.settingStart(0.05).isFull)
        XCTAssertTrue(r.settingEnd(0.05).isFull)
    }

    func testResetGoesBackToFull() {
        XCTAssertTrue(TrimRange(duration: 10, start: 2, end: 3).reset().isFull)
    }

    func testClampingAPlaybackPosition() {
        let r = TrimRange(duration: 10, start: 2, end: 6)
        XCTAssertEqual(r.clamp(1), 2)
        XCTAssertEqual(r.clamp(4), 4)
        XCTAssertEqual(r.clamp(9), 6)
    }

    func testTimeTextShowsTenthsOfASecond() {
        XCTAssertEqual(TrimRange.timeText(0), "0:00.0")
        XCTAssertEqual(TrimRange.timeText(2.5), "0:02.5")
        XCTAssertEqual(TrimRange.timeText(65.04), "1:05.0")
        XCTAssertEqual(TrimRange.timeText(599.96), "10:00.0")
        XCTAssertEqual(TrimRange.timeText(-3), "0:00.0")
        XCTAssertEqual(TrimRange.timeText(.nan), "0:00.0")
    }
}
