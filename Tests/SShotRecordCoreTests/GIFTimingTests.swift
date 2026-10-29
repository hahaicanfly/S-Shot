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
