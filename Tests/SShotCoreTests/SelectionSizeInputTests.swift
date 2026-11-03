import XCTest
import CoreGraphics
@testable import SShotCore

/// F-017 (FR-61, FR-62): fixed resolutions, the width / height fields, custom ratio lock.
final class SelectionSizeInputTests: XCTestCase {
    private let retina = [DisplayInfo(id: 1, bounds: CGRect(x: 0, y: 0, width: 1600, height: 1000), scale: 2)]

    private func machine(_ preset: SelectionPreset = .freeform) -> SelectionStateMachine {
        var m = SelectionStateMachine(mode: .region, displays: retina, features: [.presets])
        m.setPreset(preset)
        return m
    }

    private func draw(_ m: inout SelectionStateMachine, _ p: CGPoint, _ q: CGPoint) {
        m.mouseDown(at: p); m.mouseDragged(to: q); m.mouseUp(at: q)
    }

    func testFixedSizeIsPlacedAroundTheClick() {
        var m = machine(.fixed(1280, 720))
        m.mouseDown(at: CGPoint(x: 800, y: 500))
        XCTAssertEqual(m.dragRect?.size, CGSize(width: 640, height: 360), "2x: 1280 x 720 pixels")
        m.mouseUp(at: CGPoint(x: 800, y: 500))
        XCTAssertTrue(m.isAdjusting)
        XCTAssertEqual(m.sizeLabel, "1280 × 720")
        XCTAssertEqual(m.dragRect?.midX ?? 0, 800, accuracy: 0.5)
    }

    func testFixedSizeFollowsThePointerWhileDragging() {
        var m = machine(.fixed(1280, 720))
        m.mouseDown(at: CGPoint(x: 700, y: 500))
        m.mouseDragged(to: CGPoint(x: 900, y: 450))
        XCTAssertEqual(m.dragRect?.midX ?? 0, 900, accuracy: 0.5)
        XCTAssertEqual(m.dragRect?.midY ?? 0, 450, accuracy: 0.5)
        XCTAssertEqual(m.sizeLabel, "1280 × 720")
    }

    func testFixedSizeHasNoHandlesButCanMove() {
        var m = machine(.fixed(1280, 720))
        m.mouseDown(at: CGPoint(x: 800, y: 500)); m.mouseUp(at: CGPoint(x: 800, y: 500))
        let r = m.dragRect!
        XCTAssertEqual(m.hitTest(CGPoint(x: r.maxX - 1, y: r.maxY - 1)), .inside, "a corner is not a handle")
        let inside = CGPoint(x: r.midX, y: r.midY)
        m.mouseDown(at: inside); m.mouseDragged(to: CGPoint(x: inside.x + 50, y: inside.y + 20)); m.mouseUp(at: CGPoint(x: inside.x + 50, y: inside.y + 20))
        XCTAssertEqual(m.dragRect!.size, r.size)
        XCTAssertEqual(m.dragRect!.minX, r.minX + 50, accuracy: 0.5)
        XCTAssertEqual(m.sizeLabel, "1280 × 720")
    }

    func testFixedSizeTooLargeIsCutToTheScreenKeepingProportion() {
        var m = machine(.fixed(6000, 3000))
        m.mouseDown(at: CGPoint(x: 800, y: 500)); m.mouseUp(at: CGPoint(x: 800, y: 500))
        let r = m.dragRect!
        XCTAssertLessThanOrEqual(r.width, 1600)
        XCTAssertLessThanOrEqual(r.height, 1000)
        XCTAssertEqual(r.width / r.height, 2, accuracy: 0.02)
    }

    func testChoosingAFixedSizeResizesTheCurrentRegionAroundItsCentre() {
        var m = machine()
        draw(&m, CGPoint(x: 700, y: 400), CGPoint(x: 900, y: 600))
        m.setPreset(.fixed(1920, 1080))
        XCTAssertEqual(m.sizeLabel, "1920 × 1080")
        XCTAssertEqual(m.dragRect!.midX, 800, accuracy: 1)
    }

    func testWidthFieldFreeKeepsHeight() {
        var m = machine()
        draw(&m, CGPoint(x: 100, y: 100), CGPoint(x: 500, y: 300)) // 800 x 400 px
        XCTAssertTrue(m.setPixelSize(width: 1000))
        XCTAssertEqual(m.pixelSize?.width, 1000)
        XCTAssertEqual(m.pixelSize?.height, 400)
        XCTAssertEqual(m.dragRect!.midX, 300, accuracy: 0.5)
        XCTAssertEqual(m.dragRect!.midY, 200, accuracy: 0.5)
    }

    func testWidthFieldUnderRatioLockDrivesHeight() {
        var m = machine(.ratio(4, 3))
        draw(&m, CGPoint(x: 100, y: 100), CGPoint(x: 500, y: 400))
        XCTAssertTrue(m.setPixelSize(width: 800))
        XCTAssertEqual(m.pixelSize?.width, 800)
        XCTAssertEqual(m.pixelSize?.height, 600)
        XCTAssertTrue(m.setPixelSize(height: 300))
        XCTAssertEqual(m.pixelSize?.height, 300)
        XCTAssertEqual(m.pixelSize?.width, 400)
    }

    func testFieldsAreClampedToTheScreen() {
        var m = machine()
        draw(&m, CGPoint(x: 100, y: 100), CGPoint(x: 500, y: 300))
        XCTAssertTrue(m.setPixelSize(width: 99_999, height: 99_999))
        let r = m.dragRect!
        XCTAssertLessThanOrEqual(r.width, 1600)
        XCTAssertLessThanOrEqual(r.height, 1000)
        XCTAssertGreaterThanOrEqual(r.minX, 0)
        XCTAssertGreaterThanOrEqual(r.minY, 0)
    }

    func testEditingUnderAFixedSizeLeavesThePreset() {
        var m = machine(.fixed(1280, 720))
        m.mouseDown(at: CGPoint(x: 800, y: 500)); m.mouseUp(at: CGPoint(x: 800, y: 500))
        XCTAssertTrue(m.setPixelSize(width: 1000))
        XCTAssertEqual(m.preset, .freeform)
        XCTAssertEqual(m.pixelSize?.width, 1000)
        XCTAssertEqual(m.pixelSize?.height, 720)
    }

    func testInvalidFieldValuesAreRejected() {
        var m = machine()
        XCTAssertFalse(m.setPixelSize(width: 100), "no region yet")
        draw(&m, CGPoint(x: 100, y: 100), CGPoint(x: 500, y: 300))
        XCTAssertFalse(m.setPixelSize(width: 0))
        XCTAssertFalse(m.setPixelSize(height: -5))
        XCTAssertEqual(m.pixelSize?.width, 800)
    }

    func testTinyValuesKeepTheMinimumSide() {
        var m = machine()
        draw(&m, CGPoint(x: 100, y: 100), CGPoint(x: 500, y: 300))
        XCTAssertTrue(m.setPixelSize(width: 1, height: 1))
        XCTAssertTrue(SelectionGeometry.isValid(m.dragRect!))
    }

    func testLockCurrentRatioKeepsTheProportionWhileDragging() {
        var m = machine()
        draw(&m, CGPoint(x: 100, y: 100), CGPoint(x: 500, y: 300))
        m.setPixelSize(width: 1200, height: 400)
        m.lockCurrentRatio()
        XCTAssertEqual(m.preset, .ratio(3, 1))
        let r = m.dragRect!
        m.mouseDown(at: CGPoint(x: r.maxX, y: r.maxY))
        m.mouseDragged(to: CGPoint(x: r.maxX + 90, y: r.maxY + 5))
        m.mouseUp(at: CGPoint(x: r.maxX + 90, y: r.maxY + 5))
        XCTAssertEqual(m.dragRect!.width / m.dragRect!.height, 3, accuracy: 0.05)
    }

    func testPresetsAreIgnoredWithoutTheFeature() {
        var m = SelectionStateMachine(mode: .region, displays: retina)
        m.mouseDown(at: CGPoint(x: 100, y: 100)); m.mouseDragged(to: CGPoint(x: 500, y: 300)); m.mouseUp(at: CGPoint(x: 500, y: 300))
        XCTAssertFalse(m.setPixelSize(width: 50))
        m.lockCurrentRatio()
        XCTAssertEqual(m.preset, .freeform)
    }
}
