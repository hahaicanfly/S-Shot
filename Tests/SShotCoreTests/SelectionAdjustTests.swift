import XCTest
import CoreGraphics
@testable import SShotCore

/// F-010 C: after the drag the region stays adjustable until it is confirmed.
final class SelectionAdjustTests: XCTestCase {
    private let displays = [
        DisplayInfo(id: 1, bounds: CGRect(x: 0, y: 0, width: 1000, height: 800), scale: 2),
        DisplayInfo(id: 2, bounds: CGRect(x: 1000, y: 0, width: 1200, height: 900), scale: 1),
    ]
    private let start = CGRect(x: 100, y: 100, width: 200, height: 100)

    /// A machine in the adjusting state with `start` selected.
    private func adjusting() -> SelectionStateMachine {
        var m = SelectionStateMachine(mode: .region, displays: displays)
        m.mouseDown(at: CGPoint(x: 100, y: 100))
        m.mouseDragged(to: CGPoint(x: 300, y: 200))
        XCTAssertNil(m.mouseUp(at: CGPoint(x: 300, y: 200)))
        return m
    }

    func testConfirmWithEnterKeypadEnterOrButton() {
        XCTAssertEqual(adjusting().keyDown(keyCode: 36), .region(start))
        XCTAssertEqual(adjusting().keyDown(keyCode: 76), .region(start))
        XCTAssertEqual(adjusting().confirm(), .region(start))
        XCTAssertNil(SelectionStateMachine(mode: .region, displays: displays).confirm())
        XCTAssertEqual(adjusting().keyDown(keyCode: 53), .cancelled)
    }

    func testHitTesting() {
        let m = adjusting()
        XCTAssertEqual(m.hitTest(CGPoint(x: 100, y: 100)), .handle(.topLeft))
        XCTAssertEqual(m.hitTest(CGPoint(x: 205, y: 104)), .handle(.top), "within the 14pt target")
        XCTAssertEqual(m.hitTest(CGPoint(x: 300, y: 150)), .handle(.right))
        XCTAssertEqual(m.hitTest(CGPoint(x: 300, y: 200)), .handle(.bottomRight))
        XCTAssertEqual(m.hitTest(CGPoint(x: 160, y: 150)), .inside)
        XCTAssertEqual(m.hitTest(CGPoint(x: 500, y: 500)), .outside)
        XCTAssertNil(SelectionStateMachine(mode: .region, displays: displays).hitTest(.zero))
        XCTAssertEqual(SelectionHandle.allCases.count, 8)
    }

    func testDragHandleResizes() {
        var m = adjusting()
        XCTAssertNil(m.mouseDown(at: CGPoint(x: 300, y: 200)))
        m.mouseDragged(to: CGPoint(x: 350, y: 260))
        XCTAssertEqual(m.dragRect, CGRect(x: 100, y: 100, width: 250, height: 160))
        XCTAssertNil(m.mouseUp(at: CGPoint(x: 350, y: 260)))
        XCTAssertTrue(m.isAdjusting)
        m.mouseDown(at: CGPoint(x: 100, y: 180)) // left edge
        m.mouseDragged(to: CGPoint(x: 60, y: 999)) // edges ignore the other axis
        XCTAssertEqual(m.dragRect, CGRect(x: 60, y: 100, width: 290, height: 160))
    }

    func testResizingPastTheOppositeEdgeFlips() {
        var m = adjusting()
        m.mouseDown(at: CGPoint(x: 300, y: 150)) // right edge
        m.mouseDragged(to: CGPoint(x: 40, y: 150))
        XCTAssertEqual(m.dragRect, CGRect(x: 40, y: 100, width: 60, height: 100))
    }

    func testResizeTooSmallRevertsOnRelease() {
        var m = adjusting()
        m.mouseDown(at: CGPoint(x: 300, y: 150))
        m.mouseDragged(to: CGPoint(x: 102, y: 150))
        m.mouseUp(at: CGPoint(x: 102, y: 150))
        XCTAssertEqual(m.dragRect, start)
        XCTAssertTrue(m.isAdjusting)
    }

    func testDragInsideMovesAndStaysOnScreen() {
        var m = adjusting()
        m.mouseDown(at: CGPoint(x: 150, y: 150))
        m.mouseDragged(to: CGPoint(x: 160, y: 170))
        XCTAssertEqual(m.dragRect, CGRect(x: 110, y: 120, width: 200, height: 100))
        m.mouseDragged(to: CGPoint(x: -500, y: -500))
        XCTAssertEqual(m.dragRect, CGRect(x: 0, y: 0, width: 200, height: 100), "clamped to the displays")
        m.mouseDragged(to: CGPoint(x: 5000, y: 5000))
        XCTAssertEqual(m.dragRect, CGRect(x: 2000, y: 800, width: 200, height: 100))
        XCTAssertNil(m.mouseUp(at: CGPoint(x: 5000, y: 5000)))
    }

    func testResizeIsClampedToTheDisplays() {
        var m = adjusting()
        m.mouseDown(at: CGPoint(x: 100, y: 100))
        m.mouseDragged(to: CGPoint(x: -50, y: -50))
        XCTAssertEqual(m.dragRect, CGRect(x: 0, y: 0, width: 300, height: 200))
    }

    func testDoubleClickInsideConfirmsButNotOnAHandle() {
        var m = adjusting()
        XCTAssertNil(m.mouseDown(at: CGPoint(x: 150, y: 150), clickCount: 1))
        XCTAssertNil(m.mouseUp(at: CGPoint(x: 150, y: 150)))
        XCTAssertEqual(m.mouseDown(at: CGPoint(x: 150, y: 150), clickCount: 2), .region(start))
        var n = adjusting()
        XCTAssertNil(n.mouseDown(at: CGPoint(x: 100, y: 100), clickCount: 2))
    }

    func testDragOutsideStartsANewSelection() {
        var m = adjusting()
        m.mouseDown(at: CGPoint(x: 500, y: 500))
        XCTAssertFalse(m.isAdjusting)
        m.mouseDragged(to: CGPoint(x: 600, y: 650))
        XCTAssertEqual(m.dragRect, CGRect(x: 500, y: 500, width: 100, height: 150))
        XCTAssertNil(m.mouseUp(at: CGPoint(x: 600, y: 650)))
        XCTAssertEqual(m.keyDown(keyCode: 36), .region(CGRect(x: 500, y: 500, width: 100, height: 150)))
    }

    func testClickOutsideKeepsThePreviousSelection() {
        var m = adjusting()
        m.mouseDown(at: CGPoint(x: 500, y: 500))
        XCTAssertNil(m.mouseUp(at: CGPoint(x: 501, y: 501)), "a stray click does not cancel the capture")
        XCTAssertTrue(m.isAdjusting)
        XCTAssertEqual(m.dragRect, start)
    }

    func testHints() {
        var m = SelectionStateMachine(mode: .region, displays: displays)
        XCTAssertEqual(m.hint, "拖曳選取範圍・Esc 取消")
        m.mouseDown(at: CGPoint(x: 100, y: 100))
        m.mouseDragged(to: CGPoint(x: 300, y: 200))
        m.mouseUp(at: CGPoint(x: 300, y: 200))
        XCTAssertEqual(m.hint, "拖曳把手調整・Enter 截取・Esc 取消")
        XCTAssertEqual(SelectionStateMachine(mode: .window, displays: displays).hint, "點選要截取的視窗・Esc 取消")
    }

    func testPointerLabel() {
        var m = SelectionStateMachine(mode: .region, displays: displays)
        XCTAssertNil(m.pointerLabel)
        m.mouseMoved(to: CGPoint(x: 812.6, y: 344.2))
        XCTAssertEqual(m.pointerLabel, "812, 344")
    }
}

/// F-010 C: the magnifier's colour code, in sRGB.
final class PixelColorTests: XCTestCase {
    /// 2 × 2 sRGB image: top row red, blue; bottom row green, white (top-left pixel coordinates).
    private func quad() -> CGImage {
        let ctx = CGContext(data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        // CG's origin is bottom-left: y = 1 is the top row.
        for (x, y, r, g, b) in [(0, 1, 1.0, 0.0, 0.0), (1, 1, 0, 0, 1), (0, 0, 0, 1, 0), (1, 0, 1, 1, 1)] as [(Int, Int, CGFloat, CGFloat, CGFloat)] {
            ctx.setFillColor(red: r, green: g, blue: b, alpha: 1)
            ctx.fill(CGRect(x: x, y: y, width: 1, height: 1))
        }
        return ctx.makeImage()!
    }

    func testHexUsesTopLeftPixelCoordinates() {
        let image = quad()
        XCTAssertEqual(PixelColor.hex(in: image, x: 0, y: 0), "#FF0000")
        XCTAssertEqual(PixelColor.hex(in: image, x: 1, y: 0), "#0000FF")
        XCTAssertEqual(PixelColor.hex(in: image, x: 0, y: 1), "#00FF00")
        XCTAssertEqual(PixelColor.hex(in: image, x: 1, y: 1), "#FFFFFF")
    }

    func testOutOfBoundsIsNil() {
        XCTAssertNil(PixelColor.hex(in: quad(), x: 2, y: 0))
        XCTAssertNil(PixelColor.hex(in: quad(), x: 0, y: -1))
    }

    func testDisplayP3IsConvertedToSRGB() {
        let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.displayP3)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(colorSpace: CGColorSpace(name: CGColorSpace.displayP3)!, components: [0.5, 0.5, 0.5, 1])!)
        ctx.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        // Neutral grey is the same in both spaces (shared white point and transfer curve).
        let hex = PixelColor.hex(in: ctx.makeImage()!, x: 0, y: 0)
        XCTAssertEqual(hex?.count, 7)
        XCTAssertTrue(["#7F7F7F", "#808080"].contains(hex ?? ""), hex ?? "nil")
    }
}
