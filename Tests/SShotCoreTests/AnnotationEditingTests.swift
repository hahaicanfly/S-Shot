import XCTest
import CoreGraphics
@testable import SShotCore

// FR-29: editing placed annotations — snapshot history, hit testing, handles, move/resize, restyle.

private func rect(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat, _ tool: AnnotationTool = .rectangle) -> Annotation {
    Annotation(tool: tool, style: .default, points: [CGPoint(x: x0, y: y0), CGPoint(x: x1, y: y1)],
               payload: tool == .redact ? .redact(.mosaic) : .none)
}

final class AnnotationHistoryTests: XCTestCase {
    func testReplaceAndRemoveAreUndoableSteps() {
        var doc = AnnotationDocument()
        doc.add(rect(0, 0, 10, 10))
        doc.replace(at: 0, with: rect(5, 5, 15, 15))
        XCTAssertEqual(doc.annotations, [rect(5, 5, 15, 15)])
        doc.remove(at: 0)
        XCTAssertTrue(doc.annotations.isEmpty)
        doc.undo()
        XCTAssertEqual(doc.annotations, [rect(5, 5, 15, 15)])
        doc.undo()
        XCTAssertEqual(doc.annotations, [rect(0, 0, 10, 10)])
        doc.redo(); doc.redo()
        XCTAssertTrue(doc.annotations.isEmpty)
        XCTAssertFalse(doc.canRedo)
    }

    func testReplaceClearsRedo() {
        var doc = AnnotationDocument()
        doc.add(rect(0, 0, 10, 10)); doc.add(rect(0, 0, 20, 20)); doc.undo()
        doc.replace(at: 0, with: rect(1, 1, 10, 10))
        XCTAssertFalse(doc.canRedo)
    }

    func testInvalidOrNoOpChangesRecordNothing() {
        var doc = AnnotationDocument()
        doc.add(rect(0, 0, 10, 10))
        doc.replace(at: 3, with: rect(1, 1, 2, 2))
        doc.replace(at: 0, with: rect(0, 0, 10, 10))
        doc.remove(at: -1); doc.remove(at: 1)
        doc.undo()
        XCTAssertTrue(doc.annotations.isEmpty, "only the add should be on the history")
        XCTAssertFalse(doc.canUndo)
    }
}

final class AnnotationGeometryTests: XCTestCase {
    func testRectangleIsHitOnItsOutlineOnly() {
        let a = rect(10, 10, 110, 110)
        XCTAssertTrue(AnnotationGeometry.hits(a, at: CGPoint(x: 10, y: 60), scale: 1))
        XCTAssertTrue(AnnotationGeometry.hits(a, at: CGPoint(x: 62, y: 113), scale: 1))
        XCTAssertFalse(AnnotationGeometry.hits(a, at: CGPoint(x: 60, y: 60), scale: 1), "interior stays free for drawing")
        XCTAssertFalse(AnnotationGeometry.hits(a, at: CGPoint(x: 140, y: 60), scale: 1))
    }

    func testEllipseIsHitNearItsCurveOnly() {
        let a = rect(0, 0, 200, 100, .ellipse)
        XCTAssertTrue(AnnotationGeometry.hits(a, at: CGPoint(x: 100, y: 1), scale: 1))
        XCTAssertTrue(AnnotationGeometry.hits(a, at: CGPoint(x: 199, y: 50), scale: 1))
        XCTAssertFalse(AnnotationGeometry.hits(a, at: CGPoint(x: 100, y: 50), scale: 1))
        XCTAssertFalse(AnnotationGeometry.hits(a, at: CGPoint(x: 5, y: 5), scale: 1), "bounding-box corner is outside the curve")
    }

    // Review W2: a radial estimate scaled by the short radius over-reached along the long axis.
    func testFlatEllipseIsNotHitFarBeyondItsTips() {
        let a = rect(0, 0, 1000, 40, .ellipse) // rx 500, ry 20
        XCTAssertFalse(AnnotationGeometry.hits(a, at: CGPoint(x: 1100, y: 20), scale: 1))
        XCTAssertFalse(AnnotationGeometry.hits(a, at: CGPoint(x: 1010, y: 20), scale: 1))
        XCTAssertTrue(AnnotationGeometry.hits(a, at: CGPoint(x: 1003, y: 20), scale: 1))
        XCTAssertTrue(AnnotationGeometry.hits(a, at: CGPoint(x: 500, y: 2), scale: 1))
    }

    func testRedactNumberAndTextAreHitAnywhereInside() {
        XCTAssertTrue(AnnotationGeometry.hits(rect(0, 0, 100, 100, .redact), at: CGPoint(x: 50, y: 50), scale: 1))
        let n = Annotation(tool: .number, style: .default, points: [CGPoint(x: 50, y: 50)], payload: .number(1))
        XCTAssertTrue(AnnotationGeometry.hits(n, at: CGPoint(x: 55, y: 52), scale: 1))
        XCTAssertFalse(AnnotationGeometry.hits(n, at: CGPoint(x: 90, y: 50), scale: 1))
        let t = Annotation(tool: .text, style: .default, points: [CGPoint(x: 10, y: 10)], payload: .text("Hello\nWorld", .medium))
        XCTAssertTrue(AnnotationGeometry.hits(t, at: CGPoint(x: 20, y: 40), scale: 1), "second line belongs to the block")
        XCTAssertFalse(AnnotationGeometry.hits(t, at: CGPoint(x: 20, y: 120), scale: 1))
    }

    func testLinesAreHitWithinTolerance() {
        let arrow = rect(0, 0, 100, 0, .arrow)
        XCTAssertTrue(AnnotationGeometry.hits(arrow, at: CGPoint(x: 50, y: 4), scale: 1))
        XCTAssertFalse(AnnotationGeometry.hits(arrow, at: CGPoint(x: 50, y: 30), scale: 1))
        let pen = Annotation(tool: .pen, style: .default, points: [.zero, CGPoint(x: 50, y: 0), CGPoint(x: 50, y: 50)])
        XCTAssertTrue(AnnotationGeometry.hits(pen, at: CGPoint(x: 52, y: 30), scale: 1))
        XCTAssertFalse(AnnotationGeometry.hits(pen, at: CGPoint(x: 20, y: 30), scale: 1))
    }

    func testToleranceScalesWithBackingScale() {
        let a = rect(0, 0, 200, 0, .arrow)
        XCTAssertFalse(AnnotationGeometry.hits(a, at: CGPoint(x: 100, y: 12), scale: 1))
        XCTAssertTrue(AnnotationGeometry.hits(a, at: CGPoint(x: 100, y: 12), scale: 2))
    }

    func testTopmostAnnotationWins() {
        let list = [rect(0, 0, 100, 100, .redact), rect(40, 40, 60, 60, .redact)]
        XCTAssertEqual(AnnotationGeometry.topmost(in: list, at: CGPoint(x: 50, y: 50), scale: 1), 1)
        XCTAssertEqual(AnnotationGeometry.topmost(in: list, at: CGPoint(x: 10, y: 10), scale: 1), 0)
        XCTAssertNil(AnnotationGeometry.topmost(in: list, at: CGPoint(x: 300, y: 300), scale: 1))
    }

    func testHandlesExistOnlyForResizableTools() {
        XCTAssertEqual(AnnotationGeometry.handles(of: rect(30, 40, 10, 20)).map(\.point),
                       [CGPoint(x: 10, y: 20), CGPoint(x: 30, y: 20), CGPoint(x: 30, y: 40), CGPoint(x: 10, y: 40)])
        XCTAssertEqual(AnnotationGeometry.handles(of: rect(0, 0, 50, 60, .arrow)).map(\.handle), [.start, .end])
        let n = Annotation(tool: .number, style: .default, points: [.zero], payload: .number(1))
        XCTAssertTrue(AnnotationGeometry.handles(of: n).isEmpty)
        XCTAssertEqual(AnnotationGeometry.handle(of: rect(10, 20, 30, 40), at: CGPoint(x: 31, y: 41), scale: 1), .corner(2))
        XCTAssertNil(AnnotationGeometry.handle(of: rect(10, 20, 30, 40), at: CGPoint(x: 20, y: 30), scale: 1))
    }

    func testTranslateMovesEveryPoint() {
        let pen = Annotation(tool: .pen, style: .default, points: [.zero, CGPoint(x: 5, y: 5)])
        XCTAssertEqual(AnnotationGeometry.translated(pen, by: CGVector(dx: 10, dy: -2)).points,
                       [CGPoint(x: 10, y: -2), CGPoint(x: 15, y: 3)])
    }

    func testCornerResizeKeepsTheOppositeCornerFixed() {
        let a = rect(10, 10, 50, 50, .ellipse)
        // Drag the bottom-right corner (index 2) out, then past the top-left (flip).
        let grown = AnnotationGeometry.resized(a, handle: .corner(2), to: CGPoint(x: 80, y: 70))
        XCTAssertEqual(SelectionGeometry.normalizedRect(from: grown.points[0], to: grown.points[1]),
                       CGRect(x: 10, y: 10, width: 70, height: 60))
        let flipped = AnnotationGeometry.resized(a, handle: .corner(2), to: CGPoint(x: 0, y: 0))
        XCTAssertEqual(SelectionGeometry.normalizedRect(from: flipped.points[0], to: flipped.points[1]),
                       CGRect(x: 0, y: 0, width: 10, height: 10))
        // Top-right corner (index 1) keeps bottom-left fixed.
        let tr = AnnotationGeometry.resized(a, handle: .corner(1), to: CGPoint(x: 70, y: 0))
        XCTAssertEqual(SelectionGeometry.normalizedRect(from: tr.points[0], to: tr.points[1]),
                       CGRect(x: 10, y: 0, width: 60, height: 50))
    }

    func testArrowEndpointsMoveIndependently() {
        let a = rect(0, 0, 100, 0, .arrow)
        XCTAssertEqual(AnnotationGeometry.resized(a, handle: .start, to: CGPoint(x: 5, y: 5)).points,
                       [CGPoint(x: 5, y: 5), CGPoint(x: 100, y: 0)])
        XCTAssertEqual(AnnotationGeometry.resized(a, handle: .end, to: CGPoint(x: 50, y: 50)).points,
                       [.zero, CGPoint(x: 50, y: 50)])
    }

    func testSelectionFrameCoversTheDrawnShape() {
        XCTAssertEqual(AnnotationGeometry.frame(of: rect(30, 40, 10, 20), scale: 1), CGRect(x: 10, y: 20, width: 20, height: 20))
        let n = Annotation(tool: .number, style: AnnotationStyle(color: .init(red: 1, green: 0, blue: 0, alpha: 1), lineWidth: 4),
                           points: [CGPoint(x: 50, y: 50)], payload: .number(1))
        let r = NumberMarker.radius(lineWidth: 4, scale: 2)
        XCTAssertEqual(AnnotationGeometry.frame(of: n, scale: 2), CGRect(x: 50 - r, y: 50 - r, width: 2 * r, height: 2 * r))
        let t = Annotation(tool: .text, style: .default, points: [CGPoint(x: 10, y: 10)], payload: .text("A\nB", .medium))
        let f = AnnotationGeometry.frame(of: t, scale: 1)
        XCTAssertEqual(f.minX, 10); XCTAssertEqual(f.minY, 10)
        XCTAssertGreaterThan(f.height, TextSize.medium.points * 1.25, "two lines tall")
    }

    func testRestyleOnlyTouchesApplicableProperties() {
        let blue = RGBAColor(red: 0, green: 0, blue: 1, alpha: 1)
        let r = AnnotationGeometry.restyled(rect(0, 0, 10, 10), .color(blue))
        XCTAssertEqual(r?.style.color, blue)
        XCTAssertEqual(AnnotationGeometry.restyled(rect(0, 0, 10, 10), .lineWidth(8))?.style.lineWidth, 8)
        XCTAssertNil(AnnotationGeometry.restyled(rect(0, 0, 10, 10), .textSize(.large)))
        XCTAssertNil(AnnotationGeometry.restyled(rect(0, 0, 10, 10, .redact), .color(blue)), "colour has no effect on a redaction")
        XCTAssertEqual(AnnotationGeometry.restyled(rect(0, 0, 10, 10, .redact), .redactEffect(.blur))?.payload, .redact(.blur))
        let t = Annotation(tool: .text, style: .default, points: [.zero], payload: .text("x", .small))
        XCTAssertEqual(AnnotationGeometry.restyled(t, .textSize(.large))?.payload, .text("x", .large))
        XCTAssertNil(AnnotationGeometry.restyled(t, .lineWidth(8)), "text has no line width")
        XCTAssertNil(AnnotationGeometry.restyled(rect(0, 0, 10, 10), .lineWidth(4)), "unchanged → nil")
    }
}

final class DrawingSessionEditingTests: XCTestCase {
    private let shapes = [rect(10, 10, 110, 110), rect(200, 200, 260, 260, .redact)]

    func testClickOnAnnotationSelectsWithoutChangingIt() {
        var s = DrawingSession()
        s.tool = .pen
        XCTAssertEqual(s.begin(at: CGPoint(x: 10, y: 60), nextNumber: 1, annotations: shapes), .none)
        XCTAssertEqual(s.end(at: CGPoint(x: 10, y: 60)), .none)
        XCTAssertEqual(s.selectedIndex, 0)
        XCTAssertNil(s.current, "no pen stroke starts on an annotation")
    }

    func testDragMovesTheHitAnnotationAsOneReplace() {
        var s = DrawingSession()
        s.tool = .number // even the number tool drags instead of placing a new marker
        XCTAssertEqual(s.begin(at: CGPoint(x: 230, y: 230), nextNumber: 1, annotations: shapes), .none)
        s.move(to: CGPoint(x: 240, y: 235))
        XCTAssertEqual(s.editingIndex, 1)
        XCTAssertEqual(s.editPreview?.points, [CGPoint(x: 210, y: 205), CGPoint(x: 270, y: 265)])
        XCTAssertEqual(s.end(at: CGPoint(x: 250, y: 240)), .replace(1, rect(220, 210, 280, 270, .redact)))
        XCTAssertNil(s.editPreview)
        XCTAssertNil(s.editingIndex)
        XCTAssertEqual(s.selectedIndex, 1)
    }

    // Manual #42: single-point annotations (number, text) snapped back after a drag.
    func testNumberAndTextCanBeMoved() {
        let n = Annotation(tool: .number, style: .default, points: [CGPoint(x: 50, y: 50)], payload: .number(1))
        let t = Annotation(tool: .text, style: .default, points: [CGPoint(x: 200, y: 200)], payload: .text("Hi", .medium))
        var s = DrawingSession()
        _ = s.begin(at: CGPoint(x: 50, y: 50), nextNumber: 2, annotations: [n, t])
        XCTAssertEqual(s.end(at: CGPoint(x: 80, y: 90)), .replace(0, AnnotationGeometry.translated(n, by: CGVector(dx: 30, dy: 40))))
        _ = s.begin(at: CGPoint(x: 205, y: 210), nextNumber: 2, annotations: [n, t])
        XCTAssertEqual(s.end(at: CGPoint(x: 215, y: 210)), .replace(1, AnnotationGeometry.translated(t, by: CGVector(dx: 10, dy: 0))))
    }

    func testDraggingASelectedCornerResizes() {
        var s = DrawingSession()
        _ = s.begin(at: CGPoint(x: 10, y: 60), nextNumber: 1, annotations: shapes)
        _ = s.end(at: CGPoint(x: 10, y: 60))
        _ = s.begin(at: CGPoint(x: 111, y: 111), nextNumber: 1, annotations: shapes)
        guard case .replace(0, let a) = s.end(at: CGPoint(x: 150, y: 130)) else { return XCTFail() }
        XCTAssertEqual(SelectionGeometry.normalizedRect(from: a.points[0], to: a.points[1]),
                       CGRect(x: 10, y: 10, width: 140, height: 120))
    }

    func testResizeThatCollapsesTheShapeIsDropped() {
        var s = DrawingSession()
        _ = s.begin(at: CGPoint(x: 230, y: 200), nextNumber: 1, annotations: shapes)
        _ = s.end(at: CGPoint(x: 230, y: 200))
        _ = s.begin(at: CGPoint(x: 260, y: 260), nextNumber: 1, annotations: shapes)
        XCTAssertEqual(s.end(at: CGPoint(x: 201, y: 201)), .none, "a 1-px redaction is not meaningful")
    }

    func testEmptyAreaDeselectsAndDraws() {
        var s = DrawingSession()
        s.tool = .rectangle
        _ = s.begin(at: CGPoint(x: 10, y: 60), nextNumber: 1, annotations: shapes)
        _ = s.end(at: CGPoint(x: 10, y: 60))
        _ = s.begin(at: CGPoint(x: 50, y: 50), nextNumber: 1, annotations: shapes) // inside the hollow rectangle
        XCTAssertNil(s.selectedIndex)
        guard case .add(let a) = s.end(at: CGPoint(x: 80, y: 80)) else { return XCTFail() }
        XCTAssertEqual(a.points, [CGPoint(x: 50, y: 50), CGPoint(x: 80, y: 80)])
        XCTAssertNil(s.selectedIndex, "new annotations are not auto-selected")
    }

    func testSelectedAnnotationBeatsOneDrawnAboveIt() {
        let stacked = [rect(0, 0, 100, 100, .redact), rect(40, 40, 60, 60, .redact)]
        var s = DrawingSession()
        _ = s.begin(at: CGPoint(x: 10, y: 10), nextNumber: 1, annotations: stacked)
        _ = s.end(at: CGPoint(x: 10, y: 10))
        _ = s.begin(at: CGPoint(x: 50, y: 50), nextNumber: 1, annotations: stacked)
        s.move(to: CGPoint(x: 55, y: 50))
        XCTAssertEqual(s.editingIndex, 0)
    }

    func testDeleteAndRestyleTargetTheSelection() {
        var s = DrawingSession()
        XCTAssertEqual(s.deleteSelection(), .none)
        _ = s.begin(at: CGPoint(x: 10, y: 60), nextNumber: 1, annotations: shapes)
        _ = s.end(at: CGPoint(x: 10, y: 60))
        let blue = RGBAColor(red: 0, green: 0, blue: 1, alpha: 1)
        guard case .replace(0, let a) = s.apply(.color(blue), annotations: shapes) else { return XCTFail() }
        XCTAssertEqual(a.style.color, blue)
        XCTAssertEqual(s.style.color, blue, "also becomes the default for the next annotation")
        XCTAssertEqual(s.deleteSelection(), .remove(0))
        XCTAssertNil(s.selectedIndex)
        XCTAssertEqual(s.apply(.lineWidth(8), annotations: shapes), .none)
        XCTAssertEqual(s.style.lineWidth, 8)
    }

    func testClearSelectionAndStaleIndex() {
        var s = DrawingSession()
        _ = s.begin(at: CGPoint(x: 230, y: 230), nextNumber: 1, annotations: shapes)
        _ = s.end(at: CGPoint(x: 230, y: 230))
        XCTAssertTrue(s.clearSelection())
        XCTAssertFalse(s.clearSelection(), "nothing left to clear → caller may treat Esc as close")
        _ = s.begin(at: CGPoint(x: 230, y: 230), nextNumber: 1, annotations: shapes)
        _ = s.end(at: CGPoint(x: 230, y: 230))
        XCTAssertEqual(s.apply(.redactEffect(.blur), annotations: [shapes[0]]), .none, "index beyond the list is ignored")
    }

    // Review W1: after undo/redo the same index can name a different annotation.
    func testDocumentChangeDropsSelectionAndAnyDragInProgress() {
        var s = DrawingSession()
        _ = s.begin(at: CGPoint(x: 230, y: 230), nextNumber: 1, annotations: shapes)
        _ = s.end(at: CGPoint(x: 230, y: 230))
        _ = s.begin(at: CGPoint(x: 230, y: 230), nextNumber: 1, annotations: shapes)
        s.move(to: CGPoint(x: 240, y: 240))
        s.documentDidChange()
        XCTAssertNil(s.selectedIndex)
        XCTAssertNil(s.editPreview)
        XCTAssertNil(s.editingIndex)
        XCTAssertEqual(s.end(at: CGPoint(x: 250, y: 250)), .none, "a drag cut short by undo must not write back")
        XCTAssertEqual(s.deleteSelection(), .none)
    }

    // Batch 2 review W3: picking a tool means "draw next", so it drops the selection.
    func testChoosingAToolDropsTheSelection() {
        var s = DrawingSession()
        _ = s.begin(at: CGPoint(x: 10, y: 60), nextNumber: 1, annotations: shapes)
        _ = s.end(at: CGPoint(x: 10, y: 60))
        s.selectTool(.text)
        XCTAssertEqual(s.tool, .text)
        XCTAssertNil(s.selectedIndex)
    }

    func testHoverReportsBodyAndHandles() {
        var s = DrawingSession()
        XCTAssertEqual(s.hover(at: CGPoint(x: 10, y: 60), annotations: shapes), .body)
        XCTAssertEqual(s.hover(at: CGPoint(x: 111, y: 111), annotations: shapes), .body, "handles only on the selection")
        _ = s.begin(at: CGPoint(x: 10, y: 60), nextNumber: 1, annotations: shapes)
        _ = s.end(at: CGPoint(x: 10, y: 60))
        XCTAssertEqual(s.hover(at: CGPoint(x: 111, y: 111), annotations: shapes), .handle(.corner(2)))
        XCTAssertEqual(s.hover(at: CGPoint(x: 150, y: 50), annotations: shapes), .none)
    }

    func testTextEditing() {
        let t = Annotation(tool: .text, style: .default, points: [CGPoint(x: 10, y: 10)], payload: .text("Hi", .medium))
        let list = [rect(0, 0, 300, 300, .redact), t]
        let s = DrawingSession()
        XCTAssertEqual(s.textEditTarget(at: CGPoint(x: 15, y: 20), annotations: list), 1)
        XCTAssertNil(s.textEditTarget(at: CGPoint(x: 200, y: 200), annotations: list), "the redaction is not text")
        XCTAssertEqual(s.editedText("Bye", replacing: 1, in: list),
                       .replace(1, Annotation(tool: .text, style: .default, points: [CGPoint(x: 10, y: 10)], payload: .text("Bye", .medium))))
        XCTAssertEqual(s.editedText("Hi", replacing: 1, in: list), .none)
        XCTAssertEqual(s.editedText("  ", replacing: 1, in: list), .remove(1))
    }
}

// Eraser: dragging over annotations removes every one it touches, as one undoable step.
final class EraserTests: XCTestCase {
    private let shapes = [rect(10, 10, 110, 110), rect(200, 200, 260, 260, .redact),
                          Annotation(tool: .number, style: .default, points: [CGPoint(x: 400, y: 50)], payload: .number(1))]

    func testEraserRemovesEverythingAlongItsPathInOneStep() {
        var s = DrawingSession()
        s.tool = .eraser
        XCTAssertEqual(s.begin(at: CGPoint(x: 10, y: 60), nextNumber: 2, annotations: shapes), .none)
        XCTAssertEqual(s.erasing, [0])
        s.move(to: CGPoint(x: 230, y: 230))   // a fast jump still sweeps the redaction in between
        s.move(to: CGPoint(x: 230, y: 300))
        XCTAssertEqual(s.erasing, [0, 1])
        XCTAssertEqual(s.end(at: CGPoint(x: 230, y: 320)), .removeAll([0, 1]))
        XCTAssertTrue(s.erasing.isEmpty)
        XCTAssertNil(s.selectedIndex)
    }

    // Batch 3 review W1: both ends miss the redaction (200...260); only the sampled path crosses it.
    func testFastEraserJumpStillSweepsWhatLiesBetween() {
        var s = DrawingSession()
        s.tool = .eraser
        _ = s.begin(at: CGPoint(x: 150, y: 230), nextNumber: 2, annotations: shapes)
        XCTAssertTrue(s.erasing.isEmpty)
        s.move(to: CGPoint(x: 320, y: 230))
        XCTAssertEqual(s.erasing, [1])
    }

    func testEraserNeverMovesAndEmptySweepDoesNothing() {
        var s = DrawingSession()
        s.tool = .eraser
        _ = s.begin(at: CGPoint(x: 600, y: 600), nextNumber: 2, annotations: shapes)
        s.move(to: CGPoint(x: 700, y: 600))
        XCTAssertNil(s.editingIndex)
        XCTAssertNil(s.current)
        XCTAssertEqual(s.end(at: CGPoint(x: 700, y: 650)), .none)
    }

    func testEraserHoverAndKeymap() {
        var s = DrawingSession()
        s.tool = .eraser
        XCTAssertEqual(s.hover(at: CGPoint(x: 400, y: 50), annotations: shapes), .erase)
        XCTAssertEqual(s.hover(at: CGPoint(x: 600, y: 600), annotations: shapes), .none)
        XCTAssertEqual(AnnotatorKeymap.command(characters: "x", modifiers: [], keyCode: 7), .tool(.eraser))
    }

    func testRemovingSeveralIsOneHistoryStep() {
        var doc = AnnotationDocument()
        shapes.forEach { doc.add($0) }
        doc.remove(at: [2, 0])
        XCTAssertEqual(doc.annotations, [shapes[1]])
        doc.undo()
        XCTAssertEqual(doc.annotations, shapes)
        doc.remove(at: [7])
        doc.remove(at: [])
        doc.undo()
        XCTAssertEqual(doc.annotations.count, 2, "out-of-range and empty removals record nothing")
    }
}
