import XCTest
import CoreGraphics
@testable import SShotCore

// FR-1/3/22/27: overlay selection logic in global (top-left origin, points) coordinates.
final class SelectionStateMachineTests: XCTestCase {
    private let displays = [
        DisplayInfo(id: 1, bounds: CGRect(x: 0, y: 0, width: 1000, height: 800), scale: 2),
        DisplayInfo(id: 2, bounds: CGRect(x: 1000, y: 0, width: 1200, height: 900), scale: 1),
    ]

    func testRegionDragAcrossDisplaysYieldsGlobalRect() {
        var m = SelectionStateMachine(mode: .region, displays: displays)
        m.mouseDown(at: CGPoint(x: 900, y: 100))
        m.mouseDragged(to: CGPoint(x: 1100, y: 300))
        XCTAssertEqual(m.dragRect, CGRect(x: 900, y: 100, width: 200, height: 200))
        // F-010 C: releasing enters adjustment; Enter confirms.
        XCTAssertNil(m.mouseUp(at: CGPoint(x: 1100, y: 300)))
        XCTAssertTrue(m.isAdjusting)
        XCTAssertEqual(m.keyDown(keyCode: 36), .region(CGRect(x: 900, y: 100, width: 200, height: 200)))
    }

    func testTinyRegionCancels() {
        var m = SelectionStateMachine(mode: .region, displays: displays)
        m.mouseDown(at: CGPoint(x: 10, y: 10))
        XCTAssertEqual(m.mouseUp(at: CGPoint(x: 12, y: 30)), .cancelled)
    }

    func testEscapeAndRightClickCancel() {
        let m = SelectionStateMachine(mode: .region, displays: displays)
        XCTAssertEqual(m.keyDown(keyCode: 53), .cancelled)
        XCTAssertNil(m.keyDown(keyCode: 0))
        XCTAssertNil(m.keyDown(keyCode: 36), "Enter does nothing before a region is chosen")
        XCTAssertEqual(m.rightMouseDown(), .cancelled)
    }

    func testMouseUpWithoutDownIsIgnored() {
        var m = SelectionStateMachine(mode: .region, displays: displays)
        XCTAssertNil(m.mouseUp(at: .zero))
    }

    func testWindowHoverPicksFrontmostAndClickSelects() {
        let windows = [WindowInfo(id: 7, bounds: CGRect(x: 100, y: 100, width: 300, height: 200)),
                       WindowInfo(id: 8, bounds: CGRect(x: 50, y: 50, width: 600, height: 500))] // front to back
        var m = SelectionStateMachine(mode: .window, displays: displays, windows: windows)
        m.mouseMoved(to: CGPoint(x: 150, y: 150))
        XCTAssertEqual(m.hovered?.id, 7)
        m.mouseMoved(to: CGPoint(x: 60, y: 60))
        XCTAssertEqual(m.hovered?.id, 8)
        XCTAssertEqual(m.mouseDown(at: CGPoint(x: 60, y: 60)), .window(8))
        m.mouseMoved(to: CGPoint(x: 900, y: 700))
        XCTAssertNil(m.hovered)
        XCTAssertEqual(m.mouseDown(at: CGPoint(x: 900, y: 700)), .cancelled)
    }

    // FR-22: the size label shows output pixels (highest scale among covered displays).
    func testSizeLabelUsesOutputPixels() {
        var m = SelectionStateMachine(mode: .region, displays: displays)
        m.mouseDown(at: CGPoint(x: 1100, y: 100))
        m.mouseDragged(to: CGPoint(x: 1200, y: 150))
        XCTAssertEqual(m.sizeLabel, "100 × 50")          // only the 1x display
        m.mouseDragged(to: CGPoint(x: 900, y: 150))
        XCTAssertEqual(m.sizeLabel, "400 × 100")         // spans the 2x display
        XCTAssertNil(SelectionStateMachine(mode: .region, displays: displays).sizeLabel)
    }

    // Review (2a0c298) W: the label must match the snapped output, not the raw fractional size.
    func testSizeLabelMatchesSnappedOutputForFractionalDrags() {
        var m = SelectionStateMachine(mode: .region, displays: displays)
        m.mouseDown(at: CGPoint(x: 10.3, y: 20.7))
        m.mouseDragged(to: CGPoint(x: 110.7, y: 70.9))
        XCTAssertEqual(m.sizeLabel, "202 × 101") // x 20...222, y 41...142 at 2x
    }

    func testPointerIsTrackedForMagnifier() {
        var m = SelectionStateMachine(mode: .region, displays: displays)
        m.mouseMoved(to: CGPoint(x: 5, y: 6))
        XCTAssertEqual(m.pointer, CGPoint(x: 5, y: 6))
        m.mouseDragged(to: CGPoint(x: 7, y: 8))
        XCTAssertEqual(m.pointer, CGPoint(x: 7, y: 8))
    }
}

// FR-27: compose a region from per-display images.
final class RegionComposerTests: XCTestCase {
    private func solid(_ w: Int, _ h: Int, r: UInt8, g: UInt8, b: UInt8) -> CGImage { makeSolidImage(width: w, height: h, r: r, g: g, b: b) }

    func testSingleDisplayCropUsesItsScale() throws {
        let d = DisplayInfo(id: 1, bounds: CGRect(x: 0, y: 0, width: 100, height: 80), scale: 2)
        let out = try XCTUnwrap(RegionComposer.compose(CGRect(x: 10, y: 10, width: 30, height: 20), displays: [d],
                                                       images: [1: solid(200, 160, r: 255, g: 0, b: 0)]))
        XCTAssertEqual(out.scale, 2)
        XCTAssertEqual(out.image.width, 60)
        XCTAssertEqual(out.image.height, 40)
    }

    /// 1-px black/white checkerboard: any resampling turns it grey, so it detects blur.
    private func checkerboard(_ w: Int, _ h: Int) -> CGImage {
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        for y in 0..<h { for x in 0..<w where (x + y) % 2 == 0 { ctx.fill(CGRect(x: x, y: y, width: 1, height: 1)) } }
        return ctx.makeImage()!
    }

    // Resolution: trackpad selections have fractional point coordinates; the crop must stay a
    // pixel-exact copy of the capture instead of being resampled to a fractional size.
    func testFractionalSelectionIsAPixelExactCrop() throws {
        let d = DisplayInfo(id: 1, bounds: CGRect(x: 0, y: 0, width: 200, height: 150), scale: 2)
        let out = try XCTUnwrap(RegionComposer.compose(CGRect(x: 10.3, y: 20.7, width: 100.4, height: 50.2), displays: [d],
                                                       images: [1: checkerboard(400, 300)]))
        let blurred = (0..<out.image.width).flatMap { x in (0..<out.image.height).map { pixel(out.image, x: x, y: $0) } }
            .filter { $0.g > 10 && $0.g < 245 }
        XCTAssertEqual(blurred.count, 0, "every output pixel must be pure black or white")
        XCTAssertEqual(out.image.width, Int((110.7 * 2).rounded(.up)) - Int((10.3 * 2).rounded(.down)))
    }

    // Review (2a0c298) suggestion: a fractional selection across a 2x/1x seam leaves no black column.
    func testFractionalSelectionAcrossDisplaysHasNoSeamGap() throws {
        let left = DisplayInfo(id: 1, bounds: CGRect(x: 0, y: 0, width: 100, height: 100), scale: 2)
        let right = DisplayInfo(id: 2, bounds: CGRect(x: 100, y: 0, width: 100, height: 100), scale: 1)
        let out = try XCTUnwrap(RegionComposer.compose(CGRect(x: 90.3, y: 20.2, width: 60.3, height: 30.5), displays: [left, right],
                                                       images: [1: solid(200, 200, r: 255, g: 0, b: 0),
                                                                2: solid(100, 100, r: 0, g: 0, b: 255)]))
        XCTAssertEqual(out.image.width, 122)
        for x in 0..<out.image.width {
            let p = pixel(out.image, x: x, y: out.image.height / 2)
            XCTAssertTrue(p.r > 200 || p.b > 200, "column \(x) is not covered")
        }
        XCTAssertEqual(pixel(out.image, x: 19, y: 10).r, 255)
        XCTAssertEqual(pixel(out.image, x: 20, y: 10).b, 255)
    }

    func testSpanningDisplaysUsesHighestScaleAndPlacesEachPart() throws {
        let left = DisplayInfo(id: 1, bounds: CGRect(x: 0, y: 0, width: 100, height: 100), scale: 2)
        let right = DisplayInfo(id: 2, bounds: CGRect(x: 100, y: 0, width: 100, height: 100), scale: 1)
        let out = try XCTUnwrap(RegionComposer.compose(CGRect(x: 50, y: 20, width: 100, height: 40), displays: [left, right],
                                                       images: [1: solid(200, 200, r: 255, g: 0, b: 0),
                                                                2: solid(100, 100, r: 0, g: 0, b: 255)]))
        XCTAssertEqual(out.scale, 2)
        XCTAssertEqual(out.image.width, 200)
        XCTAssertEqual(out.image.height, 80)
        XCTAssertEqual(pixel(out.image, x: 10, y: 40).r, 255)   // left half from the red 2x display
        XCTAssertEqual(pixel(out.image, x: 190, y: 40).b, 255)  // right half from the blue 1x display (upscaled)
    }

    func testGapsBetweenDisplaysAreFilled() throws {
        // Displays of different heights leave an area covered by neither.
        let tall = DisplayInfo(id: 1, bounds: CGRect(x: 0, y: 0, width: 100, height: 200), scale: 1)
        let short = DisplayInfo(id: 2, bounds: CGRect(x: 100, y: 0, width: 100, height: 100), scale: 1)
        let out = try XCTUnwrap(RegionComposer.compose(CGRect(x: 50, y: 50, width: 100, height: 100), displays: [tall, short],
                                                       images: [1: solid(100, 200, r: 255, g: 0, b: 0), 2: solid(100, 100, r: 0, g: 0, b: 255)]))
        let gap = pixel(out.image, x: 90, y: 90) // x=140,y=140 global: below the short display
        XCTAssertEqual([gap.r, gap.g, gap.b], [0, 0, 0])
    }

    func testRegionOutsideAllDisplaysIsNil() {
        let d = DisplayInfo(id: 1, bounds: CGRect(x: 0, y: 0, width: 100, height: 100), scale: 1)
        XCTAssertNil(RegionComposer.compose(CGRect(x: 500, y: 500, width: 10, height: 10), displays: [d], images: [1: makeSolidImage(width: 100, height: 100)]))
    }

    func testDisplayContainingPoint() {
        let a = DisplayInfo(id: 1, bounds: CGRect(x: 0, y: 0, width: 100, height: 100), scale: 1)
        let b = DisplayInfo(id: 2, bounds: CGRect(x: 100, y: 0, width: 100, height: 100), scale: 2)
        XCTAssertEqual(DisplayInfo.containing(CGPoint(x: 150, y: 10), in: [a, b])?.id, 2)
        XCTAssertNil(DisplayInfo.containing(CGPoint(x: 500, y: 10), in: [a, b]))
    }
}
