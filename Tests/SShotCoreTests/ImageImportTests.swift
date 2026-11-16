import XCTest
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import CryptoKit
@testable import SShotCore

/// F-022: opening an existing image file. Every file is generated in a temporary directory.
final class ImageImportTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("ImageImportTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: Helpers

    private func write(_ data: Data, _ name: String) throws -> URL {
        let url = dir.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    /// 40 × 20 image: a red 10 × 10 block at the top-left, blue elsewhere.
    private func markedImage() -> CGImage {
        let ctx = CGContext(data: nil, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 20))
        ctx.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 10, width: 10, height: 10))   // CG origin is bottom-left
        return ctx.makeImage()!
    }

    private func encoded(_ image: CGImage, type: UTType, properties: [CFString: Any]? = nil) throws -> Data {
        let data = NSMutableData()
        let dest = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, image, properties as CFDictionary?)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return data as Data
    }

    private func isRed(_ p: (r: UInt8, g: UInt8, b: UInt8)) -> Bool { p.r > 200 && p.g < 60 && p.b < 60 }
    private func isBlue(_ p: (r: UInt8, g: UInt8, b: UInt8)) -> Bool { p.b > 200 && p.r < 60 && p.g < 60 }

    // MARK: Scale from DPI (DEC-3)

    func testScaleFromDPI() {
        XCTAssertEqual(ImageImport.scale(dpiWidth: 144, dpiHeight: 144), 2)
        XCTAssertEqual(ImageImport.scale(dpiWidth: 216, dpiHeight: 216), 3)
        XCTAssertEqual(ImageImport.scale(dpiWidth: 143.99, dpiHeight: 143.99), 2, "PNG stores pixels per metre")
        XCTAssertEqual(ImageImport.scale(dpiWidth: 216.0016, dpiHeight: 216.0016), 3)
        XCTAssertEqual(ImageImport.scale(dpiWidth: 72, dpiHeight: 72), 1)
        XCTAssertEqual(ImageImport.scale(dpiWidth: 300, dpiHeight: 300), 1)
        XCTAssertEqual(ImageImport.scale(dpiWidth: 146.5, dpiHeight: 146.5), 1, "outside the tolerance")
        XCTAssertEqual(ImageImport.scale(dpiWidth: nil, dpiHeight: nil), 1)
        XCTAssertEqual(ImageImport.scale(dpiWidth: 144, dpiHeight: 72), 1, "both axes must agree")
    }

    func testEncodedFilesReadBackWithTheirScale() throws {
        for scale in [1, 2, 3] as [CGFloat] {
            let data = try ImageEncoder.encode(makeSolidImage(width: 12, height: 8), format: .png, scale: scale)
            let loaded = try ImageImport.load(write(data, "s\(Int(scale)).png"))
            XCTAssertEqual(loaded.scale, scale, "scale \(scale)")
            XCTAssertEqual(loaded.image.width, 12)
        }
    }

    func testHighDPIPhotoAndMissingDPIAreScaleOne() throws {
        let img = makeSolidImage(width: 10, height: 10)
        let photo = try encoded(img, type: .jpeg, properties: [kCGImagePropertyDPIWidth: 300, kCGImagePropertyDPIHeight: 300])
        XCTAssertEqual(try ImageImport.load(write(photo, "photo.jpg")).scale, 1)
        let bare = try encoded(img, type: .png)
        XCTAssertEqual(try ImageImport.load(write(bare, "bare.png")).scale, 1)
    }

    // MARK: Size limits (DEC-5)

    func testFitsLimits() {
        XCTAssertTrue(ImageImport.fits(pixelWidth: 30_000, pixelHeight: 1))
        XCTAssertFalse(ImageImport.fits(pixelWidth: 30_001, pixelHeight: 1))
        XCTAssertFalse(ImageImport.fits(pixelWidth: 1, pixelHeight: 30_001))
        XCTAssertTrue(ImageImport.fits(pixelWidth: 12_000, pixelHeight: 13_333))
        XCTAssertFalse(ImageImport.fits(pixelWidth: 16_000, pixelHeight: 10_001), "over 160 million pixels")
        XCTAssertFalse(ImageImport.fits(pixelWidth: 0, pixelHeight: 10))
    }

    func testTooLargeIsRejectedFromTheHeader() throws {
        let wide = CGContext(data: nil, width: 30_001, height: 1, bitsPerComponent: 8, bytesPerRow: 0,
                             space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!.makeImage()!
        let url = try write(encoded(wide, type: .png), "wide.png")
        XCTAssertThrowsError(try ImageImport.load(url)) {
            XCTAssertEqual($0 as? ImageImportError, .tooLarge(pixelWidth: 30_001, pixelHeight: 1))
        }
    }

    // MARK: Orientation

    func testExifOrientationIsAppliedWithoutResizing() throws {
        let data = try encoded(markedImage(), type: .jpeg,
                               properties: [kCGImagePropertyOrientation: 6, kCGImageDestinationLossyCompressionQuality: 1.0])
        let loaded = try ImageImport.load(write(data, "rot.jpg"))
        XCTAssertEqual(loaded.image.width, 20, "width and height swap")
        XCTAssertEqual(loaded.image.height, 40)
        // Orientation 6 turns the picture 90° clockwise: the top-left block ends up top-right.
        XCTAssertTrue(isRed(pixel(loaded.image, x: 16, y: 3)))
        XCTAssertTrue(isBlue(pixel(loaded.image, x: 3, y: 3)))
        XCTAssertTrue(isBlue(pixel(loaded.image, x: 16, y: 30)))
    }

    func testUnrotatedFileKeepsItsPixels() throws {
        let data = try encoded(markedImage(), type: .png)
        let loaded = try ImageImport.load(write(data, "plain.png"))
        XCTAssertEqual(loaded.image.width, 40)
        XCTAssertEqual(loaded.image.height, 20)
        XCTAssertTrue(isRed(pixel(loaded.image, x: 3, y: 3)))
        XCTAssertTrue(isBlue(pixel(loaded.image, x: 30, y: 15)))
    }

    // MARK: Colour conversion

    private func assertEightBitRGB(_ image: CGImage, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(image.colorSpace?.model, .rgb, file: file, line: line)
        XCTAssertEqual(image.bitsPerComponent, 8, file: file, line: line)
        XCTAssertEqual(image.bitsPerPixel, 32, file: file, line: line)
    }

    func testGrayscaleBecomesEightBitRGB() throws {
        let ctx = CGContext(data: nil, width: 6, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 6, height: 4))
        let loaded = try ImageImport.load(write(encoded(ctx.makeImage()!, type: .png), "gray.png"))
        assertEightBitRGB(loaded.image)
        XCTAssertEqual(pixel(loaded.image, x: 2, y: 2).r, 255)
    }

    func testSixteenBitBecomesEightBitRGB() throws {
        let ctx = CGContext(data: nil, width: 6, height: 4, bitsPerComponent: 16, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder16Little.rawValue)!
        ctx.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 6, height: 4))
        let image = ctx.makeImage()!
        XCTAssertEqual(image.bitsPerComponent, 16)
        let loaded = try ImageImport.load(write(encoded(image, type: .png), "deep.png"))
        assertEightBitRGB(loaded.image)
        XCTAssertTrue(isBlue(pixel(loaded.image, x: 2, y: 2)))
    }

    func testEightBitRGBIsReturnedUntouched() {
        let image = makeSolidImage(width: 5, height: 5)
        XCTAssertTrue(ImageImport.normalized(image) === image)
    }

    // MARK: Multi-frame and bad files

    func testAnimatedGIFUsesTheFirstFrame() throws {
        let data = NSMutableData()
        let dest = CGImageDestinationCreateWithData(data, UTType.gif.identifier as CFString, 2, nil)!
        CGImageDestinationAddImage(dest, makeSolidImage(width: 8, height: 8, r: 255, g: 0, b: 0), nil)
        CGImageDestinationAddImage(dest, makeSolidImage(width: 8, height: 8, r: 0, g: 0, b: 255), nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        let loaded = try ImageImport.load(write(data as Data, "anim.gif"))
        XCTAssertTrue(isRed(pixel(loaded.image, x: 4, y: 4)))
    }

    func testBadFilesAreUnreadable() throws {
        let empty = try write(Data(), "empty.png")
        let text = try write(Data("not an image".utf8), "note.png")
        let missing = dir.appendingPathComponent("missing.png")
        for url in [empty, text, missing] {
            XCTAssertThrowsError(try ImageImport.load(url), url.lastPathComponent) {
                XCTAssertEqual($0 as? ImageImportError, .unreadable)
            }
        }
    }

    // MARK: Original file is never touched

    func testLoadingLeavesTheFileUnchanged() throws {
        let url = try write(ImageEncoder.encode(markedImage(), format: .png, scale: 2), "keep.png")
        let hash = { SHA256.hash(data: try! Data(contentsOf: url)) }
        let modified = { try! FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as! Date }
        let before = (hash(), modified())
        _ = try ImageImport.load(url)
        XCTAssertEqual(hash(), before.0)
        XCTAssertEqual(modified(), before.1)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), ["keep.png"], "no sibling files")
    }

    // MARK: Card source name and window title (DEC-1, DEC-4)

    func testSourceNameLivesAndDiesWithTheCard() {
        var q = CaptureQueue()
        let shot = q.add(CapturedImage(image: makeSolidImage(width: 4, height: 4), scale: 1))
        let opened = q.add(CapturedImage(image: makeSolidImage(width: 4, height: 4), scale: 1), sourceName: "photo.jpg")
        XCTAssertNil(q.item(shot)?.sourceName)
        XCTAssertEqual(q.item(opened)?.sourceName, "photo.jpg")
        q.remove(opened)
        XCTAssertNil(q.item(opened))
    }

    func testWindowTitleIncludesTheFileName() {
        let title = AnnotatorStatus.title(fileName: "photo.jpg", pixelWidth: 1440, pixelHeight: 900)
        XCTAssertTrue(title.contains("photo.jpg"))
        XCTAssertTrue(title.contains("1440 × 900"))
        XCTAssertNotEqual(title, AnnotatorStatus.title(pixelWidth: 1440, pixelHeight: 900))
    }
}
