import XCTest
import CoreGraphics
@testable import SShotCore

// FR-57: whole-image invert with one undo timeline shared with annotations.
final class ImageOperationsTests: XCTestCase {
    private func rgba(_ image: CGImage, x: Int, y: Int) -> [UInt8] {
        var data = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &data, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setBlendMode(.copy)
        ctx.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
        return data
    }

    private func gradient() -> CGImage {
        let ctx = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for x in 0..<16 { for y in 0..<16 {
            ctx.setFillColor(red: CGFloat(x * 16) / 255, green: CGFloat(y * 16) / 255, blue: 0.3, alpha: 1)
            ctx.fill(CGRect(x: x, y: y, width: 1, height: 1))
        } }
        return ctx.makeImage()!
    }

    private let arrow = Annotation(tool: .arrow, style: .default, points: [CGPoint(x: 2, y: 2), CGPoint(x: 14, y: 14)])

    func testFR57_invertFlipsRGBKeepsAlpha() {
        let out = ImageOperations.apply([.invert], to: makeSolidImage(width: 4, height: 4, r: 10, g: 200, b: 255))
        XCTAssertEqual(rgba(out, x: 1, y: 1), [245, 55, 0, 255])
    }

    func testFR57_invertTwiceRestoresPixels() {
        let base = gradient()
        let twice = ImageOperations.apply([.invert, .invert], to: base)
        for x in 0..<16 { for y in 0..<16 { XCTAssertEqual(rgba(twice, x: x, y: y), rgba(base, x: x, y: y), "(\(x),\(y))") } }
    }

    func testFR57_invertKeepsSize() {
        let out = ImageOperations.apply([.invert], to: makeSolidImage(width: 37, height: 21))
        XCTAssertEqual(out.width, 37); XCTAssertEqual(out.height, 21)
    }

    func testFR57_invertWithAlphaBelowOne() {
        let ctx = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(red: 1, green: 0, blue: 0, alpha: 0.5)
        ctx.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        let half = ctx.makeImage()!
        let before = rgba(half, x: 1, y: 1)
        let once = rgba(ImageOperations.apply([.invert], to: half), x: 1, y: 1)
        XCTAssertEqual(once[3], before[3], "alpha is kept")
        XCTAssertLessThan(once[0], before[0], "red channel inverted (premultiplied)")
        let twice = rgba(ImageOperations.apply([.invert, .invert], to: half), x: 1, y: 1)
        for i in 0..<4 { XCTAssertLessThanOrEqual(abs(Int(twice[i]) - Int(before[i])), 2, "channel \(i)") }
    }

    func testFR57_undoRevertsInvert() {
        var doc = AnnotationDocument()
        doc.apply(.invert)
        XCTAssertEqual(doc.imageOperations, [.invert])
        XCTAssertTrue(doc.canUndo)
        doc.undo()
        XCTAssertEqual(doc.imageOperations, [])
    }

    func testFR57_redoReappliesInvert() {
        var doc = AnnotationDocument()
        doc.apply(.invert)
        doc.undo()
        XCTAssertTrue(doc.canRedo)
        doc.redo()
        XCTAssertEqual(doc.imageOperations, [.invert])
    }

    func testFR57_invertTwiceCancelsInDocument() {
        var doc = AnnotationDocument()
        doc.apply(.invert); doc.apply(.invert)
        XCTAssertEqual(doc.imageOperations, [])
        doc.undo()
        XCTAssertEqual(doc.imageOperations, [.invert])
    }

    func testFR57_undoOrderInterleavesAnnotationsAndInvert() {
        var doc = AnnotationDocument()
        doc.add(arrow)
        doc.apply(.invert)
        doc.add(arrow)
        doc.undo()
        XCTAssertEqual(doc.annotations.count, 1); XCTAssertEqual(doc.imageOperations, [.invert])
        doc.undo()
        XCTAssertEqual(doc.annotations.count, 1); XCTAssertEqual(doc.imageOperations, [])
        doc.undo()
        XCTAssertEqual(doc.annotations.count, 0)
    }

    func testFR57_newEditClearsRedo() {
        var doc = AnnotationDocument()
        doc.apply(.invert)
        doc.undo()
        doc.add(arrow)
        XCTAssertFalse(doc.canRedo)
    }

    func testFR57_annotationsNotInverted() {
        let base = makeSolidImage(width: 20, height: 20, r: 255, g: 255, b: 255)
        let line = Annotation(tool: .rectangle, style: .default, points: [CGPoint(x: 2, y: 2), CGPoint(x: 17, y: 17)])
        let out = AnnotationRenderer.render(base: base, annotations: [line], imageOperations: [.invert])
        let corner = rgba(out, x: 2, y: 8) // on the red rectangle edge
        XCTAssertGreaterThan(corner[0], 200); XCTAssertLessThan(corner[1], 60)
        XCTAssertEqual(rgba(out, x: 10, y: 10).prefix(3), [0, 0, 0], "background is inverted white")
    }

    func testFR57_redactionSeesInvertedBase() {
        let base = makeSolidImage(width: 40, height: 40, r: 255, g: 255, b: 255)
        let red = Annotation(tool: .redact, style: .default, points: [CGPoint(x: 0, y: 0), CGPoint(x: 40, y: 40)], payload: .redact(.mosaic))
        let out = AnnotationRenderer.render(base: base, annotations: [red], imageOperations: [.invert])
        XCTAssertEqual(rgba(out, x: 20, y: 20).prefix(3), [0, 0, 0], "mosaic of the inverted base, not of the original")
    }

    func testFR57_existingDocumentAPIUnchanged() {
        var doc = AnnotationDocument()
        doc.add(arrow); doc.add(arrow)
        doc.remove(at: 0)
        doc.replace(at: 0, with: Annotation(tool: .pen, style: .default, points: [.zero, .zero]))
        XCTAssertEqual(doc.annotations.count, 1)
        doc.undo(); doc.undo(); doc.undo(); doc.undo()
        XCTAssertTrue(doc.annotations.isEmpty)
        XCTAssertEqual(doc.imageOperations, [])
        doc.redo()
        XCTAssertEqual(doc.annotations.count, 1)
    }
}
