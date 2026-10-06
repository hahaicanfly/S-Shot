import XCTest
import CoreGraphics
@testable import SShotCore

// FR-7/16/17/18/21: mouse gestures → annotations, decided in Core so the canvas only forwards events.
final class DrawingSessionTests: XCTestCase {
    private func drag(_ s: inout DrawingSession, _ points: [CGPoint], nextNumber: Int = 1) -> GestureOutcome {
        _ = s.begin(at: points[0], nextNumber: nextNumber)
        points.dropFirst().dropLast().forEach { s.move(to: $0) }
        return s.end(at: points.last!)
    }

    func testPenCollectsEveryPoint() {
        var s = DrawingSession()
        let out = drag(&s, [CGPoint(x: 0, y: 0), CGPoint(x: 5, y: 5), CGPoint(x: 10, y: 0)])
        guard case .add(let a) = out else { return XCTFail("\(out)") }
        XCTAssertEqual(a.tool, .pen)
        XCTAssertEqual(a.points.count, 4) // begin duplicates the first point so a click still draws a dot
        XCTAssertNil(s.current)
    }

    func testShapesKeepOnlyEndpointsAndIgnoreClicks() {
        var s = DrawingSession()
        s.tool = .ellipse
        guard case .add(let a) = drag(&s, [.zero, CGPoint(x: 3, y: 3), CGPoint(x: 30, y: 20)]) else { return XCTFail() }
        XCTAssertEqual(a.points, [.zero, CGPoint(x: 30, y: 20)])
        XCTAssertEqual(drag(&s, [.zero, .zero]), GestureOutcome.none)
    }

    func testLivePreviewFollowsTheDrag() {
        var s = DrawingSession()
        s.tool = .rectangle
        _ = s.begin(at: .zero, nextNumber: 1)
        s.move(to: CGPoint(x: 10, y: 10))
        XCTAssertEqual(s.current?.points.last, CGPoint(x: 10, y: 10))
    }

    func testRedactCarriesEffectAndNeedsRealArea() {
        var s = DrawingSession()
        s.tool = .redact
        s.redactEffect = .blur
        guard case .add(let a) = drag(&s, [.zero, CGPoint(x: 40, y: 30)]) else { return XCTFail() }
        XCTAssertEqual(a.payload, .redact(.blur))
        XCTAssertEqual(drag(&s, [.zero, CGPoint(x: 40, y: 2)]), GestureOutcome.none)
    }

    func testNumberIsPlacedOnMouseDown() {
        var s = DrawingSession()
        s.tool = .number
        let out = s.begin(at: CGPoint(x: 7, y: 8), nextNumber: 3)
        guard case .add(let a) = out else { return XCTFail("\(out)") }
        XCTAssertEqual(a.payload, .number(3))
        XCTAssertEqual(a.points, [CGPoint(x: 7, y: 8)])
        XCTAssertEqual(s.end(at: CGPoint(x: 7, y: 8)), GestureOutcome.none)
    }

    func testTextAsksForInputThenBuildsAnnotation() {
        var s = DrawingSession()
        s.tool = .text
        s.textSize = .large
        XCTAssertEqual(s.begin(at: CGPoint(x: 4, y: 5), nextNumber: 1), .placeText(at: CGPoint(x: 4, y: 5)))
        XCTAssertEqual(s.end(at: CGPoint(x: 4, y: 5)), GestureOutcome.none)
        XCTAssertEqual(s.textAnnotation("hi", at: CGPoint(x: 4, y: 5))?.payload, .text("hi", .large))
        XCTAssertNil(s.textAnnotation("  \n ", at: .zero), "blank text adds nothing")
    }

    func testOCRSelectionReturnsRegionInsteadOfAnnotation() {
        var s = DrawingSession()
        s.isSelectingText = true
        _ = s.begin(at: CGPoint(x: 50, y: 40), nextNumber: 1)
        s.move(to: CGPoint(x: 20, y: 10))
        XCTAssertEqual(s.selection, CGRect(x: 20, y: 10, width: 30, height: 30))
        XCTAssertNil(s.current)
        XCTAssertEqual(s.end(at: CGPoint(x: 10, y: 10)), .recognizeText(CGRect(x: 10, y: 10, width: 40, height: 30)))
        XCTAssertFalse(s.isSelectingText, "selection mode ends after one region")
        XCTAssertNil(s.selection)
    }

    // Review F-008 b2 W3: leaving selection mode mid-drag must clear the marquee.
    func testCancelSelectionMidDragClearsState() {
        var s = DrawingSession()
        s.isSelectingText = true
        _ = s.begin(at: .zero, nextNumber: 1)
        s.move(to: CGPoint(x: 30, y: 30))
        s.cancelSelection()
        XCTAssertFalse(s.isSelectingText)
        XCTAssertNil(s.selection)
        XCTAssertEqual(s.end(at: CGPoint(x: 40, y: 40)), GestureOutcome.none)
        XCTAssertNil(s.current)
    }

    func testPreferencesRoundTrip() {
        var p = AnnotationPreferences()
        p.tool = .highlighter; p.textSize = .small; p.redactEffect = .blur
        p.style = AnnotationStyle(color: AnnotationStyle.presetColors[4], lineWidth: 8)
        XCTAssertEqual(DrawingSession(preferences: p).preferences, p)
    }
}
