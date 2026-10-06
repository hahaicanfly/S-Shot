import XCTest
import CoreGraphics
@testable import SShotCore

// FR-21: OCR of the whole capture or a selected region, on-device.
final class TextRecognitionTests: XCTestCase {
    private func image(with text: String) -> CGImage {
        let ctx = CGContext(data: nil, width: 600, height: 120, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 600, height: 120))
        ctx.translateBy(x: 0, y: 120); ctx.scaleBy(x: 1, y: -1)
        TextDrawing.drawBlock(text, topLeft: CGPoint(x: 20, y: 30), fontSize: 48, color: CGColor(gray: 0, alpha: 1), in: ctx)
        return ctx.makeImage()!
    }

    func testVisionRecognizesRenderedText() async throws {
        let lines = try await VisionTextRecognizer().recognize(image(with: "HELLO 2026"))
        XCTAssertTrue(OCRText.joined(lines).contains("HELLO"), "got \(lines)")
    }

    func testBlankImageYieldsNoText() async throws {
        let lines = try await VisionTextRecognizer().recognize(makeSolidImage(width: 200, height: 100))
        XCTAssertTrue(lines.isEmpty)
    }

    func testRegionCropUsesSelectionOrWholeImage() {
        let base = makeSolidImage(width: 300, height: 200)
        let cropped = OCRText.region(of: base, selection: CGRect(x: 10, y: 20, width: 100, height: 50))
        XCTAssertEqual(cropped.width, 100); XCTAssertEqual(cropped.height, 50)
        XCTAssertEqual(OCRText.region(of: base, selection: CGRect(x: 10, y: 20, width: 2, height: 50)).width, 300, "tiny selection = whole image")
        XCTAssertEqual(OCRText.region(of: base, selection: nil).width, 300)
        XCTAssertEqual(OCRText.region(of: base, selection: CGRect(x: 250, y: 150, width: 100, height: 100)).width, 50, "clipped to image")
    }

    func testReadingOrderIsTopToBottomThenLeftToRight() {
        let boxes: [(String, CGRect)] = [
            ("bottom", CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.1)),
            ("top-right", CGRect(x: 0.6, y: 0.8, width: 0.3, height: 0.1)),
            ("top-left", CGRect(x: 0.1, y: 0.82, width: 0.3, height: 0.1)),
        ]
        XCTAssertEqual(OCRText.readingOrder(boxes, box: \.1).map(\.0), ["top-left", "top-right", "bottom"])
    }

    func testJoinTrimsEmptyLines() {
        XCTAssertEqual(OCRText.joined(["a", " ", "b"]), "a\nb")
        XCTAssertEqual(OCRText.joined([]), "")
    }
}
