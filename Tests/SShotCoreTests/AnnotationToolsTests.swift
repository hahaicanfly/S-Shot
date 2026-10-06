import XCTest
import CoreGraphics
@testable import SShotCore

private let red = RGBAColor(red: 1, green: 0, blue: 0, alpha: 1)

// FR-16: ellipse, highlighter, numbered markers.
final class AnnotationToolsTests: XCTestCase {
    func testEllipseOutlineTouchesEdgesButNotCorners() {
        let a = Annotation(tool: .ellipse, style: AnnotationStyle(color: red, lineWidth: 8),
                           points: [CGPoint(x: 20, y: 20), CGPoint(x: 80, y: 80)])
        let out = AnnotationRenderer.render(base: makeSolidImage(width: 100, height: 100), annotations: [a])
        XCTAssertLessThan(pixel(out, x: 20, y: 50).g, 60)  // leftmost point of the ellipse
        XCTAssertEqual(pixel(out, x: 22, y: 22).g, 255)    // bounding-box corner stays clear
        XCTAssertEqual(pixel(out, x: 50, y: 50).g, 255)    // hollow
    }

    func testHighlighterIsTranslucent() {
        let a = Annotation(tool: .highlighter, style: AnnotationStyle(color: red, lineWidth: 4),
                           points: [CGPoint(x: 10, y: 50), CGPoint(x: 90, y: 50)])
        let p = pixel(AnnotationRenderer.render(base: makeSolidImage(width: 100, height: 100), annotations: [a]), x: 50, y: 50)
        XCTAssertGreaterThan(p.r, 200)
        XCTAssertGreaterThan(p.g, 100)   // tinted, not opaque
        XCTAssertLessThan(p.g, 230)
    }

    func testHighlighterIsWiderThanPen() {
        let pen = Annotation(tool: .pen, style: AnnotationStyle(color: red, lineWidth: 4),
                             points: [CGPoint(x: 10, y: 50), CGPoint(x: 90, y: 50)])
        var hl = pen; hl.tool = .highlighter
        let base = makeSolidImage(width: 100, height: 100)
        XCTAssertEqual(pixel(AnnotationRenderer.render(base: base, annotations: [pen]), x: 50, y: 56).g, 255)
        XCTAssertLessThan(pixel(AnnotationRenderer.render(base: base, annotations: [hl]), x: 50, y: 56).g, 250)
    }

    func testNumberMarkerDrawsFilledDisc() {
        let a = Annotation(tool: .number, style: AnnotationStyle(color: red, lineWidth: 4),
                           points: [CGPoint(x: 50, y: 50)], payload: .number(1))
        let out = AnnotationRenderer.render(base: makeSolidImage(width: 100, height: 100), annotations: [a])
        let r = NumberMarker.radius(lineWidth: 4, scale: 1)
        XCTAssertLessThan(pixel(out, x: 50 + Int(r) - 3, y: 50).g, 60) // inside the disc, away from the digit
        XCTAssertEqual(pixel(out, x: 50 + Int(r) + 3, y: 50).g, 255)   // outside
        let inner = Int(r * 0.6)
        let digitPixels = (50 - inner...50 + inner).flatMap { x in (50 - inner...50 + inner).map { pixel(out, x: x, y: $0) } }
            .filter { $0.g > 200 }
        XCTAssertFalse(digitPixels.isEmpty, "white digit should be drawn inside the disc")
    }

    // Regression: the context's text position advances after each digit is drawn, so measuring
    // the next digit against it shifted every later number off the disc centre.
    func testEveryNumberIsCentredInItsDiscWhenSeveralAreDrawn() {
        let style = AnnotationStyle(color: red, lineWidth: 8)
        let centres = (0..<10).map { CGPoint(x: 40 + $0 * 70, y: 50) }
        let markers = centres.enumerated().map { i, c in
            Annotation(tool: .number, style: style, points: [c], payload: .number(i + 1))
        }
        let out = AnnotationRenderer.render(base: makeSolidImage(width: 720, height: 100), annotations: markers)
        let r = NumberMarker.radius(lineWidth: 8, scale: 1)
        let inner = Int(r * 0.85)
        for (i, c) in centres.enumerated() {
            let cx = Int(c.x), cy = Int(c.y)
            var sx = 0, sy = 0, n = 0
            for x in (cx - inner)...(cx + inner) {
                for y in (cy - inner)...(cy + inner) where (x - cx) * (x - cx) + (y - cy) * (y - cy) <= inner * inner {
                    if pixel(out, x: x, y: y).g > 200 { sx += x; sy += y; n += 1 }
                }
            }
            XCTAssertGreaterThan(n, 0, "number \(i + 1) should be drawn inside its disc")
            guard n > 0 else { continue }
            XCTAssertEqual(Double(sx) / Double(n), Double(cx), accuracy: 2.5, "number \(i + 1) horizontally off-centre")
            XCTAssertEqual(Double(sy) / Double(n), Double(cy), accuracy: 2.5, "number \(i + 1) vertically off-centre")
        }
    }

    // FR-17: text is drawn below/right of its anchor, in the chosen colour, scaled like line widths.
    func testTextRendersBelowAnchor() {
        let a = Annotation(tool: .text, style: AnnotationStyle(color: red, lineWidth: 4),
                           points: [CGPoint(x: 10, y: 40)], payload: .text("HHHH", .large))
        let out = AnnotationRenderer.render(base: makeSolidImage(width: 200, height: 120), annotations: [a])
        let below = (10...120).flatMap { x in (40...80).map { pixel(out, x: x, y: $0) } }
        let above = (10...120).flatMap { x in (0...36).map { pixel(out, x: x, y: $0) } }
        XCTAssertTrue(below.contains { $0.r > 200 && $0.g < 80 }, "red glyphs expected under the anchor")
        XCTAssertTrue(above.allSatisfy { $0.g == 255 }, "nothing drawn above the anchor")
    }

    func testMultilineTextStacksLines() {
        let one = Annotation(tool: .text, style: .default, points: [CGPoint(x: 10, y: 10)], payload: .text("H", .medium))
        var two = one; two.payload = .text("H\nH", .medium)
        let base = makeSolidImage(width: 100, height: 120)
        let lineHeight = Int(TextSize.medium.points * 1.25)
        let probeY = 10 + lineHeight + 8
        let row = { (img: CGImage) in (10...30).map { pixel(img, x: $0, y: probeY) }.contains { $0.g < 80 } }
        XCTAssertFalse(row(AnnotationRenderer.render(base: base, annotations: [one])))
        XCTAssertTrue(row(AnnotationRenderer.render(base: base, annotations: [two])))
    }

    func testTextSizePoints() {
        XCTAssertEqual(TextSize.allCases.map(\.points), [14, 20, 32])
    }

    // FR-18: redaction hides detail inside the rectangle and leaves the rest untouched.
    private func checkerboard(_ size: Int) -> CGImage {
        let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
        ctx.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        for x in stride(from: 0, to: size, by: 2) { for y in stride(from: 0, to: size, by: 2) where (x / 2 + y / 2) % 2 == 0 {
            ctx.fill(CGRect(x: x, y: y, width: 2, height: 2))
        } }
        return ctx.makeImage()!
    }

    private func redact(_ effect: RedactEffect) -> (out: CGImage, base: CGImage) {
        let base = checkerboard(96)
        let a = Annotation(tool: .redact, style: .default, points: [CGPoint(x: 0, y: 0), CGPoint(x: 48, y: 48)],
                           payload: .redact(effect))
        return (AnnotationRenderer.render(base: base, annotations: [a]), base)
    }

    func testMosaicMakesUniformBlocks() {
        let (out, base) = redact(.mosaic)
        let block = Int(Redaction.mosaicBlock(scale: 1))
        let first = pixel(out, x: 0, y: 0)
        for x in 0..<block { for y in 0..<block { XCTAssertEqual(pixel(out, x: x, y: y).g, first.g) } }
        XCTAssertEqual(pixel(out, x: 70, y: 70).g, pixel(base, x: 70, y: 70).g) // outside untouched
    }

    // Review F-008 b2 W1: a region that is not a multiple of the block size must stay fully opaque.
    func testMosaicOfPartialBlocksIsOpaque() {
        let base = checkerboard(96)
        let a = Annotation(tool: .redact, style: .default, points: [CGPoint(x: 5, y: 7), CGPoint(x: 55, y: 47)],
                           payload: .redact(.mosaic))
        let out = AnnotationRenderer.render(base: base, annotations: [a])
        for x in 5..<55 { for y in 7..<47 { XCTAssertEqual(alpha(out, x: x, y: y), 255, "(\(x),\(y))") } }
    }

    private func alpha(_ image: CGImage, x: Int, y: Int) -> UInt8 {
        var data = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &data, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setBlendMode(.copy)
        ctx.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
        return data[3]
    }

    func testBlurRemovesHighContrastDetail() {
        let (out, base) = redact(.blur)
        XCTAssertEqual(abs(Int(pixel(base, x: 20, y: 20).g) - Int(pixel(base, x: 22, y: 20).g)), 255)
        XCTAssertLessThan(abs(Int(pixel(out, x: 20, y: 20).g) - Int(pixel(out, x: 22, y: 20).g)), 60)
        XCTAssertEqual(pixel(out, x: 70, y: 70).g, pixel(base, x: 70, y: 70).g)
    }

    func testNextNumberFollowsPlacedMarkersAndUndo() {
        var doc = AnnotationDocument()
        XCTAssertEqual(doc.nextNumber, 1)
        doc.add(Annotation(tool: .number, style: .default, points: [.zero], payload: .number(1)))
        doc.add(Annotation(tool: .pen, style: .default, points: [.zero, CGPoint(x: 1, y: 1)]))
        doc.add(Annotation(tool: .number, style: .default, points: [.zero], payload: .number(2)))
        XCTAssertEqual(doc.nextNumber, 3)
        doc.undo()
        XCTAssertEqual(doc.nextNumber, 2)
    }
}
