import XCTest
import CoreImage
import CoreGraphics
@testable import SShotCore

// FR-58: QR code detection next to OCR; links open only for http(s).
final class BarcodeScanningTests: XCTestCase {
    private func qrImage(_ text: String) -> CGImage {
        let filter = CIFilter(name: "CIQRCodeGenerator")!
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        let scaled = filter.outputImage!.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        // White margin so the detector has a quiet zone.
        let canvas = CGRect(x: -32, y: -32, width: scaled.extent.width + 64, height: scaled.extent.height + 64)
        let white = CIImage(color: .white).cropped(to: canvas)
        return CIContext().createCGImage(scaled.composited(over: white), from: canvas)!
    }

    func testFR58_detectsGeneratedQR() async throws {
        let codes = try await VisionBarcodeScanner().scan(qrImage("https://example.com/a?b=1"))
        XCTAssertEqual(codes.map(\.payload), ["https://example.com/a?b=1"])
    }

    func testFR58_noQRReturnsEmpty() async throws {
        let codes = try await VisionBarcodeScanner().scan(makeSolidImage(width: 200, height: 200))
        XCTAssertTrue(codes.isEmpty)
    }

    func testFR58_httpsIsLink() {
        XCTAssertEqual(QRPayload.classify("https://example.com/x"), .link(URL(string: "https://example.com/x")!))
        XCTAssertEqual(QRPayload.classify("HTTP://example.com"), .link(URL(string: "HTTP://example.com")!))
    }

    func testFR58_fileSchemeIsTextOnly() {
        XCTAssertEqual(QRPayload.classify("file:///etc/passwd"), .text("file:///etc/passwd"))
    }

    func testFR58_javascriptAndCustomSchemesAreTextOnly() {
        XCTAssertEqual(QRPayload.classify("javascript:alert(1)"), .text("javascript:alert(1)"))
        XCTAssertEqual(QRPayload.classify("myapp://open"), .text("myapp://open"))
        XCTAssertEqual(QRPayload.classify("https://"), .text("https://"), "no host")
    }

    func testFR58_trimsWhitespaceAndControlChars() {
        XCTAssertEqual(QRPayload.classify("  https://example.com\n"), .link(URL(string: "https://example.com")!))
        XCTAssertEqual(QRPayload.classify("https://exa\u{0007}mple.com"), .text("https://exa\u{0007}mple.com"),
                       "embedded control characters are never opened")
    }

    func testFR58_multipleOrderedByReading() {
        let a = DetectedCode(payload: "bottom", box: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2))
        let b = DetectedCode(payload: "top", box: CGRect(x: 0.1, y: 0.7, width: 0.2, height: 0.2))
        XCTAssertEqual(QRPayload.inReadingOrder([a, b]).map(\.payload), ["top", "bottom"])
    }

    func testFR58_longPayloadTruncatedForDisplay() {
        let long = String(repeating: "a", count: 500)
        let shown = QRPayload.displayText(long, limit: 100)
        XCTAssertEqual(shown.count, 101) // 100 + ellipsis
        XCTAssertTrue(shown.hasSuffix("…"))
        XCTAssertEqual(QRPayload.displayText("short", limit: 100), "short")
    }

    func testFR58_openableLinkOnlyWhenExactlyOneLink() {
        let link = DetectedCode(payload: "https://a.example", box: .zero)
        let other = DetectedCode(payload: "https://b.example", box: .zero)
        let text = DetectedCode(payload: "hello", box: .zero)
        XCTAssertEqual(QRPayload.openableLink(in: [text, link]), URL(string: "https://a.example"))
        XCTAssertNil(QRPayload.openableLink(in: [link, other]), "ambiguous: copy only")
        XCTAssertNil(QRPayload.openableLink(in: [text]))
    }

    func testFR58_joinedForClipboard() {
        let a = DetectedCode(payload: "one", box: .zero), b = DetectedCode(payload: "two", box: .zero)
        XCTAssertEqual(QRPayload.joined([a, b]), "one\ntwo")
    }
}
