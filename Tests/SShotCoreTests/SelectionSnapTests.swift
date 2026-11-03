import XCTest
import CoreGraphics
@testable import SShotCore

/// Shared synthetic frozen image: a dark block (300..<600 x 200..<500) on white, 1x, 1000 x 800.
enum SnapFixture {
    static let display = DisplayInfo(id: 1, bounds: CGRect(x: 0, y: 0, width: 1000, height: 800), scale: 1)

    static func image(width w: Int = 1000, height h: Int = 800, dark: CGRect = CGRect(x: 300, y: 200, width: 300, height: 300)) -> CGImage {
        var data = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w where dark.contains(CGPoint(x: x, y: y)) {
                let i = (y * w + x) * 4
                data[i] = 20; data[i + 1] = 20; data[i + 2] = 20
            }
        }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: CGDataProvider(data: Data(data) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }

    static func indexes() -> [UInt32: EdgeIndex] { [1: EdgeIndex(image: image())!] }
}

/// F-017 (FR-63): snapping while drawing, resizing and moving.
final class SelectionSnapTests: XCTestCase {
    private func machine(features: SelectionFeatures = [.edgeSnap, .presets], attach: Bool = true) -> SelectionStateMachine {
        var m = SelectionStateMachine(mode: .region, displays: [SnapFixture.display], features: features)
        if attach { m.attachEdgeIndexes(SnapFixture.indexes()) }
        return m
    }

    private func draw(_ m: inout SelectionStateMachine, _ p: CGPoint, _ q: CGPoint) {
        m.mouseDown(at: p); m.mouseDragged(to: q); m.mouseUp(at: q)
    }

    func testDrawCornerSnapsToTheBlockCorner() {
        var m = machine()
        draw(&m, CGPoint(x: 250, y: 150), CGPoint(x: 603, y: 503))
        XCTAssertEqual(m.dragRect, CGRect(x: 250, y: 150, width: 350, height: 350))
    }

    func testNoSnapWhenFarFromEdges() {
        var m = machine()
        draw(&m, CGPoint(x: 250, y: 150), CGPoint(x: 680, y: 620))
        XCTAssertEqual(m.dragRect, CGRect(x: 250, y: 150, width: 430, height: 470))
    }

    func testNoSnapBeforeTheIndexArrives() {
        var m = machine(attach: false)
        XCTAssertFalse(m.isSnappingAvailable)
        draw(&m, CGPoint(x: 250, y: 150), CGPoint(x: 603, y: 503))
        XCTAssertEqual(m.dragRect, CGRect(x: 250, y: 150, width: 353, height: 353))
    }

    func testOptionBypassesAndReapplies() {
        var m = machine()
        m.bypassSnap = true
        draw(&m, CGPoint(x: 250, y: 150), CGPoint(x: 603, y: 503))
        XCTAssertEqual(m.dragRect, CGRect(x: 250, y: 150, width: 353, height: 353))
        // Holding then releasing Option during a drag, without moving the mouse.
        var n = machine()
        n.mouseDown(at: CGPoint(x: 250, y: 150))
        n.mouseDragged(to: CGPoint(x: 603, y: 503))
        XCTAssertEqual(n.dragRect, CGRect(x: 250, y: 150, width: 350, height: 350))
        n.bypassSnap = true
        XCTAssertEqual(n.dragRect, CGRect(x: 250, y: 150, width: 353, height: 353))
        n.bypassSnap = false
        XCTAssertEqual(n.dragRect, CGRect(x: 250, y: 150, width: 350, height: 350))
    }

    func testGuidesShowWhileDraggingAndClearOnRelease() {
        var m = machine()
        m.mouseDown(at: CGPoint(x: 250, y: 150))
        m.mouseDragged(to: CGPoint(x: 603, y: 503))
        XCTAssertEqual(m.snapGuideX, 600)
        XCTAssertEqual(m.snapGuideY, 500)
        m.mouseUp(at: CGPoint(x: 603, y: 503))
        XCTAssertNil(m.snapGuideX)
        XCTAssertNil(m.snapGuideY)
    }

    func testResizeEdgeSnapsOnlyItsOwnAxis() {
        var m = machine()
        draw(&m, CGPoint(x: 250, y: 150), CGPoint(x: 660, y: 560))
        let r = m.dragRect!
        let grip = CGPoint(x: r.maxX, y: r.midY)
        m.mouseDown(at: grip)
        m.mouseDragged(to: CGPoint(x: 603, y: grip.y + 4))
        m.mouseUp(at: CGPoint(x: 603, y: grip.y + 4))
        XCTAssertEqual(m.dragRect!.maxX, 600)
        XCTAssertEqual(m.dragRect!.maxY, r.maxY, "a right-edge drag never moves the bottom")
    }

    func testResizeCornerSnapsBothAxes() {
        var m = machine()
        draw(&m, CGPoint(x: 250, y: 150), CGPoint(x: 660, y: 560))
        let r = m.dragRect!
        m.mouseDown(at: CGPoint(x: r.maxX, y: r.maxY))
        m.mouseDragged(to: CGPoint(x: 604, y: 497))
        m.mouseUp(at: CGPoint(x: 604, y: 497))
        XCTAssertEqual(m.dragRect!.maxX, 600)
        XCTAssertEqual(m.dragRect!.maxY, 500)
    }

    func testMovingSnapsTheNearestEdge() {
        var m = machine()
        draw(&m, CGPoint(x: 100, y: 250), CGPoint(x: 250, y: 450)) // 150 x 200, beside the block, inside its y range
        m.setPreset(.freeform)
        let r = m.dragRect!
        let inside = CGPoint(x: r.midX, y: r.midY)
        m.mouseDown(at: inside)
        m.mouseDragged(to: CGPoint(x: inside.x + 200, y: inside.y)) // right edge would be at 450; left edge at 300 is 0 away
        m.mouseUp(at: CGPoint(x: inside.x + 200, y: inside.y))
        XCTAssertEqual(m.dragRect!.minX, 300, "left edge lands on the block's left edge")
        XCTAssertEqual(m.dragRect!.size, r.size)
        // Release near, not on, the edge: the right edge (at 603 + ...) can snap to 600 as well.
        var n = machine()
        draw(&n, CGPoint(x: 100, y: 250), CGPoint(x: 250, y: 450))
        let q = n.dragRect!
        let c = CGPoint(x: q.midX, y: q.midY)
        n.mouseDown(at: c)
        n.mouseDragged(to: CGPoint(x: c.x + 355, y: c.y)) // right edge at 605
        n.mouseUp(at: CGPoint(x: c.x + 355, y: c.y))
        XCTAssertEqual(n.dragRect!.maxX, 600)
    }

    func testSnapAndRatioLockStillGiveTheRatio() {
        var m = machine()
        m.setPreset(.ratio(1, 1))
        draw(&m, CGPoint(x: 250, y: 150), CGPoint(x: 603, y: 503))
        let r = m.dragRect!
        XCTAssertEqual(r.width, r.height, accuracy: 1)
        XCTAssertEqual(r.maxX, 600, accuracy: 1)
    }

    func testHintMentionsOptionOnlyWhileSnappingIsAvailable() {
        var withSnap = machine()
        draw(&withSnap, CGPoint(x: 250, y: 150), CGPoint(x: 603, y: 503))
        XCTAssertEqual(withSnap.hint, L10n.tr("overlay.hint.adjustSnap"))
        var without = machine(attach: false)
        draw(&without, CGPoint(x: 250, y: 150), CGPoint(x: 603, y: 503))
        XCTAssertEqual(without.hint, L10n.tr("overlay.hint.adjust"))
    }

    func testFeatureOffIgnoresIndexes() {
        var m = machine(features: [.presets])
        m.attachEdgeIndexes(SnapFixture.indexes())
        XCTAssertFalse(m.isSnappingAvailable)
        draw(&m, CGPoint(x: 250, y: 150), CGPoint(x: 603, y: 503))
        XCTAssertEqual(m.dragRect, CGRect(x: 250, y: 150, width: 353, height: 353))
    }
}
