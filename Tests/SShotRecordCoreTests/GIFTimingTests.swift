import XCTest
@testable import SShotRecordCore

/// F-013 DEC-3: GIF frame rates offered as 10 / 20 / 50 fps buttons.
final class GIFTimingTests: XCTestCase {
    func testOfferedRatesInButtonOrder() {
        XCTAssertEqual(GIFFrameRate.allCases.map(\.rawValue), [10, 20, 50])
        XCTAssertEqual(GIFFrameRate.allCases.map(\.title), ["10", "20", "50"])
        XCTAssertEqual(GIFFrameRate.default, .fps10)
    }

    func testDelaysAreWholeCentiseconds() {
        XCTAssertEqual(GIFFrameRate.fps10.centiseconds, 10)
        XCTAssertEqual(GIFFrameRate.fps20.centiseconds, 5)
        XCTAssertEqual(GIFFrameRate.fps50.centiseconds, 2)
        XCTAssertEqual(GIFFrameRate.fps50.delay, 0.02, accuracy: 1e-12)
    }

    func testFrameTimesCoverTheClipFromZero() {
        let t = GIFSchedule.frameTimes(duration: 1.0, rate: .fps10)
        XCTAssertEqual(t.count, 10)
        XCTAssertEqual(t.first, 0)
        XCTAssertEqual(t.last!, 0.9, accuracy: 1e-12)
    }

    func testPartialLastFrameIsKept() {
        // 1.05 s at 10 fps: frames at 0.0 … 1.0 so the tail is not dropped.
        XCTAssertEqual(GIFSchedule.frameTimes(duration: 1.05, rate: .fps10).count, 11)
    }

    func testFrameTimesDoNotAccumulateFloatError() {
        let t = GIFSchedule.frameTimes(duration: 60, rate: .fps50)
        XCTAssertEqual(t.count, 3000)
        XCTAssertEqual(t[2999], 59.98, accuracy: 1e-9)
    }

    func testTinyClipStillHasOneFrame() {
        XCTAssertEqual(GIFSchedule.frameTimes(duration: 0.01, rate: .fps10), [0])
    }

    func testEmptyOrInvalidDurationHasNoFrames() {
        XCTAssertEqual(GIFSchedule.frameTimes(duration: 0, rate: .fps10), [])
        XCTAssertEqual(GIFSchedule.frameTimes(duration: -1, rate: .fps10), [])
        XCTAssertEqual(GIFSchedule.frameTimes(duration: .nan, rate: .fps10), [])
        XCTAssertEqual(GIFSchedule.frameTimes(duration: .infinity, rate: .fps10), [])
    }

    // F-020 FR-65: a trimmed GIF samples the range, starting at its start.
    func testRangedFrameTimesStartAtTheRangeStart() {
        let range = TrimRange(duration: 10, start: 2.5, end: 3.5)
        let t = GIFSchedule.frameTimes(range: range, rate: .fps10)
        XCTAssertEqual(t.count, 10)
        XCTAssertEqual(t.first!, 2.5, accuracy: 1e-9)
        XCTAssertEqual(t.last!, 3.4, accuracy: 1e-9)
    }

    func testFullRangeGivesTheSameTimesAsTheWholeClip() {
        for rate in GIFFrameRate.allCases {
            XCTAssertEqual(GIFSchedule.frameTimes(range: TrimRange(duration: 7.3), rate: rate),
                           GIFSchedule.frameTimes(duration: 7.3, rate: rate))
        }
    }

    func testRangedFrameTimesKeepAPartialLastFrameAndStayInsideTheRange() {
        let range = TrimRange(duration: 10, start: 1, end: 2.05)
        let t = GIFSchedule.frameTimes(range: range, rate: .fps10)
        XCTAssertEqual(t.count, 11)
        XCTAssertTrue(t.allSatisfy { $0 >= range.start && $0 < range.end })
    }

    func testRangedFrameTimesDoNotDrift() {
        let t = GIFSchedule.frameTimes(range: TrimRange(duration: 120, start: 30.5, end: 90.5), rate: .fps50)
        XCTAssertEqual(t.count, 3000)
        XCTAssertEqual(t[2999], 30.5 + 59.98, accuracy: 1e-9)
    }

    func testEmptyRangeHasNoFrames() {
        XCTAssertEqual(GIFSchedule.frameTimes(range: TrimRange(duration: 0), rate: .fps10), [])
    }

    // DEC-5: GIF is written at 1x (points) to keep files small.
    func testOutputSizeIsOneX() {
        let s = GIFSchedule.outputSize(pixelWidth: 2880, pixelHeight: 1800, scale: 2)
        XCTAssertEqual(s.width, 1440)
        XCTAssertEqual(s.height, 900)
    }

    func testOutputSizeNeverZero() {
        let s = GIFSchedule.outputSize(pixelWidth: 1, pixelHeight: 1, scale: 2)
        XCTAssertEqual(s.width, 1)
        XCTAssertEqual(s.height, 1)
    }

    func testOutputSizeWithInvalidScaleKeepsPixels() {
        let s = GIFSchedule.outputSize(pixelWidth: 640, pixelHeight: 480, scale: 0)
        XCTAssertEqual(s.width, 640)
        XCTAssertEqual(s.height, 480)
    }
}
