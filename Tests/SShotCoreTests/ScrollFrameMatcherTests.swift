import XCTest
import CoreGraphics
@testable import SShotCore

// FR-71: vertical shift between two consecutive frames of a scroll capture, from synthetic pages.
final class ScrollFrameMatcherTests: XCTestCase {
    private static let page = ScrollTestPages.page(width: 320, height: 3000)
    private let frameHeight = 400

    private func frame(_ top: Int, header: Int = 0, scrollbar: Scrollbar? = nil, noise: Int = 0, seed: UInt32 = 0,
                       layout: PixelLayout = .bgra, padding: Int = 0, page: TestPage = page) -> ScrollFrame {
        let image = ScrollTestPages.frame(page, top: top, height: frameHeight, header: header, scrollbar: scrollbar,
                                          noise: noise, noiseSeed: seed, layout: layout, padding: padding)
        return ScrollFrame(image: image, scale: 2)!
    }

    private func shift(_ a: ScrollFrame, _ b: ScrollFrame) -> Int? {
        ScrollFrameMatcher.match(previous: a, current: b)?.shift
    }

    func testFR71_identicalFramesHaveNoShift() {
        XCTAssertEqual(shift(frame(500), frame(500)), 0)
    }

    func testFR71_oneRow() {
        XCTAssertEqual(shift(frame(500), frame(501)), 1)
    }

    func testFR71_typicalScroll() {
        XCTAssertEqual(shift(frame(500), frame(637)), 137)
    }

    func testFR71_largestShiftThatStillOverlapsEnough() {
        let largest = frameHeight - ScrollFrameMatcher.minimumOverlap(contentHeight: frameHeight)
        XCTAssertEqual(shift(frame(500), frame(500 + largest)), largest)
    }

    func testFR71_tooLittleOverlapIsNotGuessed() {
        let overlap = ScrollFrameMatcher.minimumOverlap(contentHeight: frameHeight) / 2
        XCTAssertNil(ScrollFrameMatcher.match(previous: frame(500), current: frame(500 + frameHeight - overlap)))
    }

    func testFR71_scrollingUpGivesANegativeShift() {
        XCTAssertEqual(shift(frame(800), frame(763)), -37)
    }

    func testFR71_fixedHeaderIsFoundAndIgnored() throws {
        let m = try XCTUnwrap(ScrollFrameMatcher.match(previous: frame(500, header: 60), current: frame(610, header: 60)))
        XCTAssertEqual(m.shift, 110)
        XCTAssertEqual(m.headerRows, 60)
    }

    func testFR71_movingScrollbarIsExcluded() throws {
        let bar = Scrollbar(width: 30)
        let m = try XCTUnwrap(ScrollFrameMatcher.match(previous: frame(500, scrollbar: bar), current: frame(700, scrollbar: bar)))
        XCTAssertEqual(m.shift, 200)
        XCTAssertEqual(m.scrollbarWidth, 30)
    }

    func testFR71_noScrollbarReportsNone() throws {
        let m = try XCTUnwrap(ScrollFrameMatcher.match(previous: frame(500), current: frame(580)))
        XCTAssertEqual(m.scrollbarWidth, 0)
        XCTAssertEqual(m.headerRows, 0)
        XCTAssertGreaterThan(m.confidence, 0.9)
    }

    func testFR71_noiseOfTwoLevels() {
        XCTAssertEqual(shift(frame(500, noise: 2, seed: 1), frame(555, noise: 2, seed: 2)), 55)
        XCTAssertEqual(shift(frame(1200, noise: 2, seed: 3), frame(1200, noise: 2, seed: 4)), 0)
    }

    func testFR71_headerScrollbarAndNoiseTogether() throws {
        let bar = Scrollbar(width: 24)
        let m = try XCTUnwrap(ScrollFrameMatcher.match(previous: frame(900, header: 44, scrollbar: bar, noise: 2, seed: 5),
                                                       current: frame(1077, header: 44, scrollbar: bar, noise: 2, seed: 6)))
        XCTAssertEqual(m.shift, 177)
        XCTAssertEqual(m.headerRows, 44)
        XCTAssertEqual(m.scrollbarWidth, 24)
    }

    func testFR71_blankPageIsNotGuessed() {
        let blank = ScrollTestPages.blank(width: 320, height: 2000)
        XCTAssertNil(ScrollFrameMatcher.match(previous: frame(100, page: blank), current: frame(160, page: blank)))
        XCTAssertNil(ScrollFrameMatcher.match(previous: frame(100, page: blank), current: frame(100, page: blank)))
    }

    func testFR71_repeatingPatternIsNotGuessed() {
        let stripes = ScrollTestPages.repeating(width: 320, height: 2000, period: 40)
        XCTAssertNil(ScrollFrameMatcher.match(previous: frame(100, page: stripes), current: frame(190, page: stripes)))
    }

    func testFR71_rgbaAndBGRAInputAgree() {
        let a = frame(500, layout: .rgba), b = frame(500, layout: .bgra)
        XCTAssertEqual(a.gray, b.gray)
        XCTAssertEqual(shift(frame(500, layout: .rgba), frame(620, layout: .bgra)), 120)
    }

    func testFR71_paddedRowsAreReadWithTheirOwnStride() {
        let padded = frame(500, padding: 52), tight = frame(500)
        XCTAssertEqual(padded.gray, tight.gray)
        XCTAssertEqual(shift(frame(500, padding: 52), frame(590, padding: 52)), 90)
    }

    func testFR71_frameKeepsTheOriginalImage() {
        let image = ScrollTestPages.frame(Self.page, top: 0, height: 200)
        let f = ScrollFrame(image: image, scale: 1)!
        XCTAssertTrue(f.image === image)
        XCTAssertEqual(f.width, 320)
        XCTAssertEqual(f.height, 200)
    }

    func testFR71_differentSizesDoNotMatch() {
        let small = ScrollFrame(image: ScrollTestPages.frame(Self.page, top: 0, height: 300), scale: 2)!
        XCTAssertNil(ScrollFrameMatcher.match(previous: frame(0), current: small))
    }

    /// Guards against an O(height² × width) search: one 1600 × 2000 pair (frame preparation included).
    func testFR71_performanceOfALargePair() {
        let big = ScrollTestPages.page(width: 1600, height: 4000, seed: 11)
        let a = ScrollTestPages.frame(big, top: 600, height: 2000, header: 80, scrollbar: Scrollbar(width: 30))
        let b = ScrollTestPages.frame(big, top: 1010, height: 2000, header: 80, scrollbar: Scrollbar(width: 30))
        let previous = ScrollFrame(image: a, scale: 2)!
        var times: [Double] = []
        for _ in 0..<5 {
            let start = Date()
            let current = ScrollFrame(image: b, scale: 2)!
            XCTAssertEqual(ScrollFrameMatcher.match(previous: previous, current: current)?.shift, 410)
            times.append(Date().timeIntervalSince(start) * 1000)
        }
        let median = times.sorted()[2]
        print("ScrollFrameMatcher 1600x2000 median \(Int(median)) ms")
        XCTAssertLessThan(median, 150)
    }
}
