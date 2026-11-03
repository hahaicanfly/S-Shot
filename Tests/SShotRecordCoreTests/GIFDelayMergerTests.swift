import XCTest
@testable import SShotRecordCore

/// F-020 FR-68: identical consecutive GIF frames become one frame with a longer delay.
final class GIFDelayMergerTests: XCTestCase {
    func testDifferentFramesKeepTheirOwnDelay() {
        XCTAssertEqual(GIFDelayMerger.merge(identicalToPrevious: [false, false, false], centisecondsPerFrame: 10), [10, 10, 10])
    }

    func testIdenticalFramesExtendThePreviousOne() {
        XCTAssertEqual(GIFDelayMerger.merge(identicalToPrevious: [false, true, true, false, true], centisecondsPerFrame: 5), [15, 10])
    }

    func testTheFirstFrameAlwaysStartsARun() {
        XCTAssertEqual(GIFDelayMerger.merge(identicalToPrevious: [true, true], centisecondsPerFrame: 2), [4])
    }

    func testNoFramesNoRuns() {
        XCTAssertEqual(GIFDelayMerger.merge(identicalToPrevious: [], centisecondsPerFrame: 10), [])
    }

    func testTotalDelayIsAlwaysFrameCountTimesDelay() {
        // A deterministic pseudo-random pattern, for every offered rate.
        for rate in GIFFrameRate.allCases {
            var seed: UInt64 = 12345
            let flags = (0..<500).map { _ -> Bool in
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                return (seed >> 33) % 3 != 0
            }
            let runs = GIFDelayMerger.merge(identicalToPrevious: flags, centisecondsPerFrame: rate.centiseconds)
            XCTAssertEqual(runs.reduce(0, +), flags.count * rate.centiseconds, "rate \(rate.rawValue)")
            XCTAssertLessThan(runs.count, flags.count)
        }
    }

    func testARunNeverExceedsTheGIFDelayLimit() {
        let flags = [Bool](repeating: true, count: 20_000)
        let runs = GIFDelayMerger.merge(identicalToPrevious: flags, centisecondsPerFrame: 10)
        XCTAssertTrue(runs.allSatisfy { $0 <= GIFRunBuilder.maxCentiseconds })
        XCTAssertGreaterThan(runs.count, 1)
        XCTAssertEqual(runs.reduce(0, +), 200_000)
    }

    func testBuilderReportsAFinishedRunWhenANewOneStarts() {
        var b = GIFRunBuilder(centisecondsPerFrame: 10)
        XCTAssertNil(b.add(identicalToPrevious: false))
        XCTAssertNil(b.add(identicalToPrevious: true))
        XCTAssertEqual(b.add(identicalToPrevious: false), 20)
        XCTAssertEqual(b.finish(), 10)
        XCTAssertNil(b.finish())
    }
}
