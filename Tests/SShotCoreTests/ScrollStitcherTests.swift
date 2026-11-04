import XCTest
import CoreGraphics
@testable import SShotCore

// FR-71 / FR-72: frames scrolled by hand are stitched back into the page they came from, pixel for pixel.
final class ScrollStitcherTests: XCTestCase {
    private static let page = ScrollTestPages.page(width: 320, height: 4000, seed: 5)
    private let frameHeight = 360

    private func frame(_ top: Int, header: Int = 0, scrollbar: Scrollbar? = nil, layout: PixelLayout = .bgra,
                       space: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB)!) -> ScrollFrame {
        ScrollFrame(image: ScrollTestPages.frame(Self.page, top: top, height: frameHeight, header: header,
                                                 scrollbar: scrollbar, layout: layout, space: space), scale: 2)!
    }

    private func stitch(_ tops: [Int], header: Int = 0, scrollbar: Scrollbar? = nil, maxHeight: Int = 30_000,
                        layout: PixelLayout = .bgra) -> (ScrollStitcher, [ScrollStitcher.Outcome]) {
        let stitcher = ScrollStitcher(first: frame(tops[0], header: header, scrollbar: scrollbar, layout: layout),
                                      maxHeight: maxHeight)!
        let outcomes = tops.dropFirst().map { stitcher.add(frame($0, header: header, scrollbar: scrollbar, layout: layout)) }
        return (stitcher, outcomes)
    }

    private func assertMatchesPage(_ image: CGImage?, rows: Range<Int>, width: Int? = nil,
                                   file: StaticString = #filePath, line: UInt = #line) throws {
        let image = try XCTUnwrap(image, file: file, line: line)
        XCTAssertEqual(image.height, rows.count, "height", file: file, line: line)
        XCTAssertEqual(image.width, width ?? Self.page.width, "width", file: file, line: line)
        XCTAssertTrue(ScrollTestPages.rgba(image) == ScrollTestPages.rgba(Self.page, rows: rows, width: width),
                      "pixels differ from the page", file: file, line: line)
    }

    func testFR72_singleFrameIsTheFrameItself() throws {
        let first = frame(700)
        let stitcher = try XCTUnwrap(ScrollStitcher(first: first, maxHeight: 30_000))
        let image = try XCTUnwrap(stitcher.makeImage())
        XCTAssertEqual(stitcher.height, frameHeight)
        XCTAssertTrue(ScrollTestPages.rgba(image) == ScrollTestPages.rgba(first.image))
        try assertMatchesPage(image, rows: 700..<(700 + frameHeight))
    }

    func testFR71_framesStitchBackIntoThePage() throws {
        let tops = [0, 120, 260, 261, 455, 700, 1010]
        let (stitcher, outcomes) = stitch(tops)
        XCTAssertEqual(outcomes, [.added(rows: 120), .added(rows: 140), .added(rows: 1), .added(rows: 194),
                                  .added(rows: 245), .added(rows: 310)])
        XCTAssertEqual(stitcher.height, 1010 + frameHeight)
        try assertMatchesPage(stitcher.makeImage(), rows: 0..<(1010 + frameHeight))
    }

    func testFR71_fixedHeaderAppearsOnceAtTheTop() throws {
        // The header is the page's own top rows, so stitched rows equal the page only if it is not repeated.
        let (stitcher, _) = stitch([0, 150, 330, 600], header: 48)
        try assertMatchesPage(stitcher.makeImage(), rows: 0..<(600 + frameHeight))
    }

    func testFR71_unmovedFramesAddNothing() throws {
        let (stitcher, outcomes) = stitch([300, 300, 300])
        XCTAssertEqual(outcomes, [.unchanged, .unchanged])
        try assertMatchesPage(stitcher.makeImage(), rows: 300..<(300 + frameHeight))
    }

    func testFR71_scrollingUpThenDownAddsNoDuplicates() throws {
        let (stitcher, outcomes) = stitch([0, 200, 150, 120, 330, 500])
        XCTAssertEqual(outcomes, [.added(rows: 200), .unchanged, .unchanged, .added(rows: 130), .added(rows: 170)])
        try assertMatchesPage(stitcher.makeImage(), rows: 0..<(500 + frameHeight))
    }

    func testFR71_lostThenFoundAgainContinues() throws {
        // 100 → 100 + frameHeight leaves no overlap with the last stitched frame: lost, nothing added.
        let (stitcher, outcomes) = stitch([0, 100, 100 + frameHeight, 260, 400])
        XCTAssertEqual(outcomes, [.added(rows: 100), .lost, .added(rows: 160), .added(rows: 140)])
        try assertMatchesPage(stitcher.makeImage(), rows: 0..<(400 + frameHeight))
    }

    func testFR71_scrollbarIsLeftOutOfTheImage() throws {
        let (stitcher, _) = stitch([0, 140, 300, 520], scrollbar: Scrollbar(width: 26))
        XCTAssertEqual(stitcher.scrollbarWidth, 26)
        try assertMatchesPage(stitcher.makeImage(), rows: 0..<(520 + frameHeight), width: Self.page.width - 26)
    }

    func testFR71_rgbaFramesStitchTheSame() throws {
        let (stitcher, _) = stitch([0, 90, 250], layout: .rgba)
        try assertMatchesPage(stitcher.makeImage(), rows: 0..<(250 + frameHeight))
    }

    func testFR72_heightLimitCutsAndStops() throws {
        let (stitcher, outcomes) = stitch([0, 200, 400, 600, 800], maxHeight: 900)
        XCTAssertEqual(outcomes, [.added(rows: 200), .added(rows: 200), .reachedLimit, .reachedLimit])
        XCTAssertTrue(stitcher.isFull)
        XCTAssertEqual(stitcher.height, 900)
        try assertMatchesPage(stitcher.makeImage(), rows: 0..<900)
    }

    func testFR72_firstFrameTallerThanTheLimitIsCut() throws {
        let stitcher = try XCTUnwrap(ScrollStitcher(first: frame(0), maxHeight: 200))
        XCTAssertTrue(stitcher.isFull)
        XCTAssertEqual(stitcher.add(frame(50)), .reachedLimit)
        try assertMatchesPage(stitcher.makeImage(), rows: 0..<200)
    }

    func testFR73_colourSpaceIsKept() throws {
        let p3 = try XCTUnwrap(CGColorSpace(name: CGColorSpace.displayP3))
        let first = frame(400, space: p3)
        let stitcher = try XCTUnwrap(ScrollStitcher(first: first, maxHeight: 30_000))
        XCTAssertEqual(stitcher.add(frame(480, space: p3)), .added(rows: 80))
        let image = try XCTUnwrap(stitcher.makeImage())
        XCTAssertEqual(image.colorSpace?.name, CGColorSpace.displayP3)
        let single = try XCTUnwrap(ScrollStitcher(first: first, maxHeight: 30_000)?.makeImage())
        XCTAssertEqual(single.colorSpace?.name, CGColorSpace.displayP3)
        XCTAssertTrue(ScrollTestPages.rgba(single) == ScrollTestPages.rgba(first.image))
    }

    func testFR71_frameOfAnotherSizeIsLost() {
        let stitcher = ScrollStitcher(first: frame(0), maxHeight: 30_000)!
        let other = ScrollFrame(image: ScrollTestPages.frame(Self.page, top: 50, height: 200), scale: 2)!
        XCTAssertEqual(stitcher.add(other), .lost)
        XCTAssertEqual(stitcher.height, frameHeight)
    }
}
