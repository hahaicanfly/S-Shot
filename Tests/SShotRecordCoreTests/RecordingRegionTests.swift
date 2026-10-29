import XCTest
import CoreGraphics
import SShotCore
@testable import SShotRecordCore

/// F-013 DEC-6: a recording covers exactly one display; H.264 needs even pixel sizes.
final class RecordingRegionTests: XCTestCase {
    private let left = DisplayInfo(id: 1, bounds: CGRect(x: 0, y: 0, width: 1440, height: 900), scale: 2)
    private let right = DisplayInfo(id: 2, bounds: CGRect(x: 1440, y: 0, width: 1920, height: 1080), scale: 1)

    func testFullDisplay() {
        let t = RecordingRegion.fullDisplay(left)
        XCTAssertEqual(t.displayID, 1)
        XCTAssertEqual(t.sourceRect, CGRect(x: 0, y: 0, width: 1440, height: 900))
        XCTAssertEqual(t.pixelWidth, 2880)
        XCTAssertEqual(t.pixelHeight, 1800)
        XCTAssertEqual(t.scale, 2)
    }

    func testRegionIsDisplayLocal() {
        let t = RecordingRegion.target(for: CGRect(x: 1540, y: 100, width: 400, height: 300), in: [left, right])
        XCTAssertEqual(t?.displayID, 2)
        XCTAssertEqual(t?.sourceRect, CGRect(x: 100, y: 100, width: 400, height: 300))
        XCTAssertEqual(t?.pixelWidth, 400)
        XCTAssertEqual(t?.pixelHeight, 300)
    }

    func testCrossDisplayRegionIsClippedToTheDisplayHoldingItsCentre() {
        // Centre x = 1500 → right display; the part on the left display is dropped.
        let t = RecordingRegion.target(for: CGRect(x: 1300, y: 0, width: 400, height: 200), in: [left, right])
        XCTAssertEqual(t?.displayID, 2)
        XCTAssertEqual(t?.sourceRect, CGRect(x: 0, y: 0, width: 260, height: 200))
    }

    func testCentreOffEveryDisplayFallsBackToLargestOverlap() {
        // Displays of different heights leave a gap below the left one; centre (1250, 990) sits in it.
        // Overlap: left 440 × 20, right 60 × 200 → right wins.
        let t = RecordingRegion.target(for: CGRect(x: 1000, y: 880, width: 500, height: 220), in: [left, right])
        XCTAssertEqual(t?.displayID, 2)
        XCTAssertEqual(t?.sourceRect, CGRect(x: 0, y: 880, width: 60, height: 200))
    }

    func testOddPixelSizesRoundDownToEven() {
        let t = RecordingRegion.target(for: CGRect(x: 1440, y: 0, width: 301, height: 199), in: [left, right])
        XCTAssertEqual(t?.pixelWidth, 300)
        XCTAssertEqual(t?.pixelHeight, 198)
        XCTAssertEqual(t?.sourceRect.size, CGSize(width: 300, height: 198))
    }

    func testFractionalPointsOnRetinaRoundDownToEvenPixels() {
        let t = RecordingRegion.target(for: CGRect(x: 10, y: 10, width: 100.75, height: 50.25), in: [left])
        XCTAssertEqual(t?.pixelWidth, 200)
        XCTAssertEqual(t?.pixelHeight, 100)
        XCTAssertEqual(t?.sourceRect.size, CGSize(width: 100, height: 50))
    }

    func testRegionOutsideEveryDisplayIsRejected() {
        XCTAssertNil(RecordingRegion.target(for: CGRect(x: -500, y: -500, width: 100, height: 100), in: [left, right]))
        XCTAssertNil(RecordingRegion.target(for: CGRect(x: 0, y: 0, width: 100, height: 100), in: []))
    }

    func testRegionTooSmallAfterClippingIsRejected() {
        // Only 2 pt of this region is on the right display, below SelectionGeometry.minimumSide.
        XCTAssertNil(RecordingRegion.target(for: CGRect(x: 3358, y: 0, width: 4, height: 100), in: [right]))
    }
}
