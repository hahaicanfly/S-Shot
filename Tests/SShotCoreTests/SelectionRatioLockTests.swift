import XCTest
import CoreGraphics
@testable import SShotCore

/// F-017 (FR-61): locked aspect ratio while drawing, resizing and moving; results stay on the pixel grid.
final class SelectionRatioLockTests: XCTestCase {
    private let retina = [DisplayInfo(id: 1, bounds: CGRect(x: 0, y: 0, width: 1000, height: 800), scale: 2)]
    private let plain = [DisplayInfo(id: 1, bounds: CGRect(x: 0, y: 0, width: 1000, height: 800), scale: 1)]

    private func machine(_ displays: [DisplayInfo], preset: SelectionPreset) -> SelectionStateMachine {
        var m = SelectionStateMachine(mode: .region, displays: displays, features: [.presets])
        m.setPreset(preset)
        return m
    }

    private func assertOnGrid(_ r: CGRect, scale: CGFloat, file: StaticString = #filePath, line: UInt = #line) {
        for v in [r.minX, r.minY, r.width, r.height] {
            XCTAssertEqual(v * scale, (v * scale).rounded(), accuracy: 1e-6, "\(r) not on 1/\(scale) grid", file: file, line: line)
        }
    }

    private func assertRatio(_ r: CGRect, _ aspect: CGFloat, scale: CGFloat, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(r.width, r.height * aspect, accuracy: aspect / scale + 1e-6, "\(r) is not \(aspect):1", file: file, line: line)
    }

    private func draw(_ m: inout SelectionStateMachine, from a: CGPoint, to b: CGPoint) {
        m.mouseDown(at: a)
        m.mouseDragged(to: b)
        m.mouseUp(at: b)
    }

    func testDrawKeepsRatioInEveryDirection() {
        for (scale, displays) in [(CGFloat(2), retina), (CGFloat(1), plain)] {
            for target in [CGPoint(x: 700, y: 500), CGPoint(x: 100, y: 500), CGPoint(x: 700, y: 100), CGPoint(x: 100, y: 100)] {
                var m = machine(displays, preset: .ratio(16, 9))
                draw(&m, from: CGPoint(x: 400.3, y: 300.7), to: target)
                let r = m.dragRect!
                assertRatio(r, 16.0 / 9.0, scale: scale)
                assertOnGrid(r, scale: scale)
                XCTAssertTrue(m.isAdjusting)
            }
        }
    }

    func testLargerDraggedSideDecides() {
        var wide = machine(plain, preset: .ratio(1, 1))
        draw(&wide, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 300, y: 150))
        XCTAssertEqual(wide.dragRect!.size, CGSize(width: 200, height: 200))
        var tall = machine(plain, preset: .ratio(1, 1))
        draw(&tall, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 150, y: 400))
        XCTAssertEqual(tall.dragRect!.size, CGSize(width: 300, height: 300))
    }

    func testDrawShrinksToStayInsideTheScreen() {
        var m = machine(plain, preset: .ratio(16, 9))
        draw(&m, from: CGPoint(x: 900, y: 700), to: CGPoint(x: 5000, y: 5000))
        let r = m.dragRect!
        XCTAssertLessThanOrEqual(r.maxX, 1000)
        XCTAssertLessThanOrEqual(r.maxY, 800)
        assertRatio(r, 16.0 / 9.0, scale: 1)
        XCTAssertEqual(r.minX, 900)
        XCTAssertEqual(r.minY, 700)
    }

    func testAllHandlesKeepRatioAndTheOppositeSide() {
        for scale in [CGFloat(1), 2] {
            let displays = scale == 1 ? plain : retina
            for handle in SelectionHandle.allCases {
                for delta in [CGPoint(x: 40, y: 25), CGPoint(x: -40, y: -25), CGPoint(x: 60, y: -10), CGPoint(x: -15, y: 55)] {
                    var m = machine(displays, preset: .ratio(4, 3))
                    draw(&m, from: CGPoint(x: 300, y: 300), to: CGPoint(x: 500, y: 450)) // 200 x 150
                    let before = m.dragRect!
                    let grip = handle.pointForTest(in: before)
                    m.mouseDown(at: grip)
                    m.mouseDragged(to: CGPoint(x: grip.x + delta.x, y: grip.y + delta.y))
                    m.mouseUp(at: CGPoint(x: grip.x + delta.x, y: grip.y + delta.y))
                    let r = m.dragRect!
                    assertRatio(r, 4.0 / 3.0, scale: scale)
                    assertOnGrid(r, scale: scale)
                    // The side or corner across from the handle stays put, unless the drag flipped past it.
                    let tolerance = 1 / scale + 1e-6
                    switch handle {
                    case .right where r.minX >= before.minX - tolerance: XCTAssertEqual(r.minX, before.minX, accuracy: tolerance)
                    case .left where r.maxX <= before.maxX + tolerance: XCTAssertEqual(r.maxX, before.maxX, accuracy: tolerance)
                    case .bottom where r.minY >= before.minY - tolerance: XCTAssertEqual(r.minY, before.minY, accuracy: tolerance)
                    case .top where r.maxY <= before.maxY + tolerance: XCTAssertEqual(r.maxY, before.maxY, accuracy: tolerance)
                    default: break
                    }
                }
            }
        }
    }

    func testEdgeHandleGrowsOtherAxisAroundCentre() {
        var m = machine(plain, preset: .ratio(2, 1))
        draw(&m, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 300, y: 200)) // 200 x 100
        let r0 = m.dragRect!
        let grip = CGPoint(x: r0.maxX, y: r0.midY)
        m.mouseDown(at: grip)
        m.mouseDragged(to: CGPoint(x: grip.x + 100, y: grip.y))
        m.mouseUp(at: CGPoint(x: grip.x + 100, y: grip.y))
        let r = m.dragRect!
        XCTAssertEqual(r.width, 300)
        XCTAssertEqual(r.height, 150)
        XCTAssertEqual(r.midY, r0.midY, accuracy: 0.5)
        XCTAssertEqual(r.minX, r0.minX)
    }

    func testMoveKeepsSizeAndStaysOnGrid() {
        var m = machine(retina, preset: .ratio(16, 9))
        draw(&m, from: CGPoint(x: 200, y: 200), to: CGPoint(x: 560, y: 402))
        let before = m.dragRect!
        let inside = CGPoint(x: before.midX, y: before.midY)
        m.mouseDown(at: inside)
        m.mouseDragged(to: CGPoint(x: inside.x + 33.37, y: inside.y + 12.81))
        m.mouseUp(at: CGPoint(x: inside.x + 33.37, y: inside.y + 12.81))
        let r = m.dragRect!
        XCTAssertEqual(r.size, before.size)
        assertOnGrid(r, scale: 2)
    }

    func testFreeformWithPresetsFeatureMatchesPlainMachine() {
        var locked = SelectionStateMachine(mode: .region, displays: retina, features: [.presets])
        var plainMachine = SelectionStateMachine(mode: .region, displays: retina)
        let gestures: [(CGPoint, CGPoint)] = [(CGPoint(x: 10.3, y: 20.7), CGPoint(x: 400.9, y: 333.1)),
                                              (CGPoint(x: 600, y: 600), CGPoint(x: 100, y: 50))]
        for (a, b) in gestures {
            locked.mouseDown(at: a); plainMachine.mouseDown(at: a)
            locked.mouseDragged(to: b); plainMachine.mouseDragged(to: b)
            XCTAssertEqual(locked.mouseUp(at: b), plainMachine.mouseUp(at: b))
            XCTAssertEqual(locked.dragRect, plainMachine.dragRect)
        }
    }

    func testPresetIgnoredWithoutTheFeature() {
        var m = SelectionStateMachine(mode: .region, displays: plain)
        m.setPreset(.ratio(1, 1))
        XCTAssertEqual(m.preset, .freeform)
        draw(&m, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 300, y: 150))
        XCTAssertEqual(m.dragRect, CGRect(x: 100, y: 100, width: 200, height: 50))
    }

    func testChoosingARatioRefitsTheCurrentRegion() {
        var m = SelectionStateMachine(mode: .region, displays: plain, features: [.presets])
        draw(&m, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 500, y: 300)) // 400 x 200
        m.setPreset(.ratio(1, 1))
        let r = m.dragRect!
        XCTAssertEqual(r.width, r.height, accuracy: 1)
        XCTAssertEqual(r.midX, 300, accuracy: 1)
        XCTAssertEqual(r.midY, 200, accuracy: 1)
        m.setPreset(.freeform)
        XCTAssertEqual(m.dragRect, r, "going back to free leaves the region as it is")
    }

    func testTinyDragStillCancels() {
        var m = machine(plain, preset: .ratio(16, 9))
        m.mouseDown(at: CGPoint(x: 100, y: 100))
        XCTAssertEqual(m.mouseUp(at: CGPoint(x: 101, y: 101)), .cancelled)
    }
}

private extension SelectionHandle {
    func pointForTest(in r: CGRect) -> CGPoint {
        switch self {
        case .topLeft: CGPoint(x: r.minX, y: r.minY)
        case .top: CGPoint(x: r.midX, y: r.minY)
        case .topRight: CGPoint(x: r.maxX, y: r.minY)
        case .right: CGPoint(x: r.maxX, y: r.midY)
        case .bottomRight: CGPoint(x: r.maxX, y: r.maxY)
        case .bottom: CGPoint(x: r.midX, y: r.maxY)
        case .bottomLeft: CGPoint(x: r.minX, y: r.maxY)
        case .left: CGPoint(x: r.minX, y: r.midY)
        }
    }
}
