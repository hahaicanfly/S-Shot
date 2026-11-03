import XCTest
import CoreGraphics
@testable import SShotCore

// FR-55: spotlight keeps the dragged rectangle bright and dims everything else, as one layer.
final class SpotlightTests: XCTestCase {
    private func spot(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) -> Annotation {
        Annotation(tool: .spotlight, style: .default, points: [CGPoint(x: x0, y: y0), CGPoint(x: x1, y: y1)])
    }
    private let base = makeSolidImage(width: 200, height: 200, r: 255, g: 255, b: 255)

    private func brightness(_ image: CGImage, _ x: Int, _ y: Int) -> Int { Int(pixel(image, x: x, y: y).g) }

    func testFR55_insideRectKeepsOriginalPixels() {
        let out = AnnotationRenderer.render(base: base, annotations: [spot(20, 20, 80, 80)])
        XCTAssertEqual(brightness(out, 50, 50), 255)
        XCTAssertEqual(brightness(out, 20, 20), 255)
    }

    func testFR55_outsideRectIsDimmed() {
        let out = AnnotationRenderer.render(base: base, annotations: [spot(20, 20, 80, 80)])
        let dimmed = brightness(out, 150, 150)
        XCTAssertLessThan(dimmed, 140)
        XCTAssertGreaterThan(dimmed, 90, "dimmed, not black")
    }

    func testFR55_overlappingRectsStayBright() {
        let out = AnnotationRenderer.render(base: base, annotations: [spot(20, 20, 100, 100), spot(60, 60, 140, 140)])
        XCTAssertEqual(brightness(out, 80, 80), 255, "the overlap is inside both rectangles")
        XCTAssertEqual(brightness(out, 30, 30), 255)
        XCTAssertEqual(brightness(out, 130, 130), 255)
        XCTAssertLessThan(brightness(out, 180, 180), 140)
    }

    func testFR55_twoSpotlightsDimOnlyOnce() {
        let single = AnnotationRenderer.render(base: base, annotations: [spot(10, 10, 40, 40)])
        let double = AnnotationRenderer.render(base: base, annotations: [spot(10, 10, 40, 40), spot(100, 100, 130, 130)])
        XCTAssertEqual(brightness(double, 180, 20), brightness(single, 180, 20), "outside both: same dim as one spotlight")
        XCTAssertEqual(brightness(double, 115, 115), 255)
    }

    func testFR55_exportMatchesSize() {
        let out = AnnotationRenderer.render(base: base, annotations: [spot(20, 20, 80, 80)])
        XCTAssertEqual(out.width, 200); XCTAssertEqual(out.height, 200)
    }

    func testFR55_spotlightThenRedactOrdering() {
        // The mosaic straddles the spotlight edge (x = 100). Order decides whether it averages dimmed pixels.
        let mosaic = Annotation(tool: .redact, style: .default, points: [CGPoint(x: 80, y: 20), CGPoint(x: 140, y: 80)],
                                payload: .redact(.mosaic))
        let light = spot(0, 0, 100, 200)
        let spotFirst = AnnotationRenderer.render(base: base, annotations: [light, mosaic])
        let redactFirst = AnnotationRenderer.render(base: base, annotations: [mosaic, light])
        XCTAssertGreaterThan(brightness(spotFirst, 102, 50), brightness(redactFirst, 102, 50) + 30,
                             "the mosaic drawn after the spotlight averaged bright and dim pixels; drawn before, it was dimmed whole")
        XCTAssertNotEqual(brightness(spotFirst, 102, 50), brightness(redactFirst, 102, 50))
    }

    func testFR55_dragMakesSpotlightAnnotation() {
        var s = DrawingSession()
        s.tool = .spotlight
        _ = s.begin(at: CGPoint(x: 10, y: 10), nextNumber: 1)
        s.move(to: CGPoint(x: 60, y: 50))
        guard case .add(let a) = s.end(at: CGPoint(x: 60, y: 50)) else { return XCTFail("expected add") }
        XCTAssertEqual(a.tool, .spotlight)
        XCTAssertEqual(a.points.first, CGPoint(x: 10, y: 10))
    }

    func testFR55_tinyDragIgnored() {
        var s = DrawingSession()
        s.tool = .spotlight
        _ = s.begin(at: CGPoint(x: 10, y: 10), nextNumber: 1)
        XCTAssertEqual(s.end(at: CGPoint(x: 11, y: 11)), .none)
    }

    func testFR55_hitTestInsideSelectsSpotlight() {
        XCTAssertTrue(AnnotationGeometry.hits(spot(0, 0, 100, 100), at: CGPoint(x: 50, y: 50), scale: 1))
        XCTAssertFalse(AnnotationGeometry.hits(spot(0, 0, 100, 100), at: CGPoint(x: 150, y: 50), scale: 1))
        XCTAssertEqual(AnnotationGeometry.handles(of: spot(0, 0, 100, 100)).count, 4)
    }

    func testFR55_colourAndWidthDoNotApply() {
        XCTAssertNil(AnnotationGeometry.restyled(spot(0, 0, 10, 10), .color(RGBAColor(red: 0, green: 0, blue: 1, alpha: 1))))
        XCTAssertNil(AnnotationGeometry.restyled(spot(0, 0, 10, 10), .lineWidth(8)))
    }

    func testFR55_undoRemovesSpotlight() {
        var doc = AnnotationDocument()
        doc.add(spot(0, 0, 50, 50))
        doc.undo()
        XCTAssertTrue(doc.annotations.isEmpty)
    }

    func testFR55_toolbarContainsSpotlightWithShortcutS() {
        XCTAssertTrue(AnnotatorToolbar.toolGroups.contains([.redact, .spotlight, .eraser]))
        XCTAssertEqual(AnnotatorToolbar.item(for: .spotlight).shortcut, "S")
        XCTAssertEqual(AnnotatorKeymap.command(characters: "s", modifiers: [], keyCode: 1), .tool(.spotlight))
    }

    func testFR55_optionBarHasNoStyleOptions() {
        let state = OptionBar.state(tool: .spotlight, selected: nil, language: .chinese)
        XCTAssertTrue(state.options.isEmpty)
    }
}
