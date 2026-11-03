import XCTest
import CoreGraphics
@testable import SShotCore

// FR-56: the "solid" redaction effect.
final class SolidRedactTests: XCTestCase {
    private func solidRedact(color: RGBAColor = AnnotationStyle.default.color) -> Annotation {
        Annotation(tool: .redact, style: AnnotationStyle(color: color, lineWidth: 4),
                   points: [CGPoint(x: 10, y: 10), CGPoint(x: 40, y: 40)], payload: .redact(.solid))
    }

    func testFR56_solidFillsRectOpaque() {
        let base = makeSolidImage(width: 60, height: 60, r: 200, g: 120, b: 40)
        let out = AnnotationRenderer.render(base: base, annotations: [solidRedact()])
        for (x, y) in [(10, 10), (25, 25), (39, 39)] {
            let p = pixel(out, x: x, y: y)
            XCTAssertEqual([p.r, p.g, p.b], [0, 0, 0], "(\(x),\(y))")
        }
        let outside = pixel(out, x: 50, y: 50)
        XCTAssertEqual([outside.r, outside.g, outside.b], [200, 120, 40])
    }

    func testFR56_solidIgnoresStyleColor() {
        let base = makeSolidImage(width: 60, height: 60)
        let out = AnnotationRenderer.render(base: base, annotations: [solidRedact(color: RGBAColor(red: 0, green: 0, blue: 1, alpha: 1))])
        let p = pixel(out, x: 25, y: 25)
        XCTAssertEqual([p.r, p.g, p.b], [0, 0, 0])
    }

    func testFR56_changingSelectedRedactEffectProducesNewAnnotation() {
        let mosaic = Annotation(tool: .redact, style: .default, points: [.zero, CGPoint(x: 30, y: 30)], payload: .redact(.mosaic))
        let changed = AnnotationGeometry.restyled(mosaic, .redactEffect(.solid))
        XCTAssertEqual(changed?.payload, .redact(.solid))
        XCTAssertNil(AnnotationGeometry.restyled(changed!, .redactEffect(.solid)), "same effect changes nothing")
    }

    func testFR56_changeEffectIsUndoable() {
        var doc = AnnotationDocument()
        let mosaic = Annotation(tool: .redact, style: .default, points: [.zero, CGPoint(x: 30, y: 30)], payload: .redact(.mosaic))
        doc.add(mosaic)
        doc.replace(at: 0, with: AnnotationGeometry.restyled(mosaic, .redactEffect(.solid))!)
        XCTAssertEqual(doc.annotations[0].payload, .redact(.solid))
        doc.undo()
        XCTAssertEqual(doc.annotations[0].payload, .redact(.mosaic))
    }

    func testFR56_oldMosaicBlurDecodeUnchanged() throws {
        XCTAssertEqual(try JSONDecoder().decode(RedactEffect.self, from: Data("\"mosaic\"".utf8)), .mosaic)
        XCTAssertEqual(try JSONDecoder().decode(RedactEffect.self, from: Data("\"blur\"".utf8)), .blur)
        XCTAssertEqual(RedactEffect.allCases, [.mosaic, .blur, .solid])
    }

    func testFR56_toolbarListsThreeEffects() {
        XCTAssertEqual(AnnotatorToolbar.redactEffects.map(\.effect), [.mosaic, .blur, .solid])
    }
}
