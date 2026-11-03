import XCTest
import CoreGraphics
@testable import SShotCore

// FR-54: size and zoom of a pinned image window.
final class PinGeometryTests: XCTestCase {
    func testFR54_initialSizeFitsScreen() {
        // 6000 x 4000 px at 2x = 3000 x 2000 pt, on a 1440 x 900 screen: shrink to at most 80% in both directions.
        let size = PinGeometry.initialSize(pixels: CGSize(width: 6000, height: 4000), backingScale: 2,
                                           visible: CGSize(width: 1440, height: 900))
        XCTAssertLessThanOrEqual(size.width, 1440 * 0.8 + 0.001)
        XCTAssertLessThanOrEqual(size.height, 900 * 0.8 + 0.001)
        XCTAssertEqual(size.width / size.height, 1.5, accuracy: 0.001, "aspect ratio kept")
    }

    func testFR54_smallImageKeepsNativePointSize() {
        let size = PinGeometry.initialSize(pixels: CGSize(width: 400, height: 200), backingScale: 2,
                                           visible: CGSize(width: 1440, height: 900))
        XCTAssertEqual(size, CGSize(width: 200, height: 100))
    }

    func testFR54_zoomClampedToRange() {
        XCTAssertEqual(PinGeometry.clampedScale(0.01), 0.1)
        XCTAssertEqual(PinGeometry.clampedScale(100), 8)
        XCTAssertEqual(PinGeometry.clampedScale(1.5), 1.5)
    }

    func testFR54_zoomKeepsAnchorFixed() {
        let base = CGSize(width: 200, height: 100)
        let frame = CGRect(x: 100, y: 300, width: 200, height: 100)
        let anchor = CGPoint(x: 150, y: 325) // a quarter across, a quarter up
        let zoomed = PinGeometry.zoomedFrame(frame, factor: 2, anchor: anchor, baseSize: base)
        XCTAssertEqual(zoomed.size, CGSize(width: 400, height: 200))
        XCTAssertEqual((anchor.x - zoomed.minX) / zoomed.width, 0.25, accuracy: 0.0001)
        XCTAssertEqual((anchor.y - zoomed.minY) / zoomed.height, 0.25, accuracy: 0.0001)
    }

    func testFR54_zoomedFrameRespectsLimits() {
        let base = CGSize(width: 200, height: 100)
        let big = PinGeometry.zoomedFrame(CGRect(x: 0, y: 0, width: 1600, height: 800), factor: 4, anchor: .zero, baseSize: base)
        XCTAssertEqual(big.width, 1600, "already at the 8x limit")
        let small = PinGeometry.zoomedFrame(CGRect(x: 0, y: 0, width: 20, height: 10), factor: 0.1, anchor: .zero, baseSize: base)
        XCTAssertEqual(small.width, 20, "already at the 0.1x limit")
    }

    func testFR54_stepZoomFactors() {
        XCTAssertEqual(PinGeometry.stepFactor(zoomIn: true), 1.25)
        XCTAssertEqual(PinGeometry.stepFactor(zoomIn: false), 0.8)
    }

    func testFR54_magnificationFactor() {
        XCTAssertEqual(PinGeometry.factor(magnification: 0.5), 1.5, accuracy: 0.0001)
        XCTAssertEqual(PinGeometry.factor(scrollDeltaY: 10), 1.1, accuracy: 0.0001)
        XCTAssertEqual(PinGeometry.factor(scrollDeltaY: -10), 1 / 1.1, accuracy: 0.0001)
    }
}
