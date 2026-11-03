import XCTest
import CoreGraphics
@testable import SShotCore

/// F-017 (FR-61, FR-62, NFR-4, DEC-7): grid alignment and real output size with a 1x display (A) next to a 2x display (B).
final class MixedScaleSelectionTests: XCTestCase {
    private let a = DisplayInfo(id: 1, bounds: CGRect(x: 0, y: 0, width: 1920, height: 1080), scale: 1)
    private let b = DisplayInfo(id: 2, bounds: CGRect(x: 1920, y: 0, width: 1920, height: 1080), scale: 2)
    private var displays: [DisplayInfo] { [a, b] }

    private func machine(_ preset: SelectionPreset) -> SelectionStateMachine {
        var m = SelectionStateMachine(mode: .region, displays: displays, features: [.presets])
        m.setPreset(preset)
        return m
    }

    private func solid(_ w: Int, _ h: Int) -> CGImage {
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(red: 0.2, green: 0.4, blue: 0.6, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()!
    }

    private func composed(_ r: CGRect) -> CapturedImage? {
        RegionComposer.compose(r, displays: displays, images: [1: solid(1920, 1080), 2: solid(3840, 2160)])
    }

    private func drag(_ m: inout SelectionStateMachine, _ p: CGPoint, _ q: CGPoint) {
        m.mouseDown(at: p); m.mouseDragged(to: q); m.mouseUp(at: q)
    }

    private func assertGrid(_ r: CGRect, _ scale: CGFloat, file: StaticString = #filePath, line: UInt = #line) {
        for v in [r.minX, r.minY, r.width, r.height] {
            XCTAssertEqual(v * scale, (v * scale).rounded(), accuracy: 1e-6, "\(r) @\(scale)x", file: file, line: line)
        }
    }

    /// The size label, the state machine's pixel size and the composed image agree.
    private func assertSizeAgrees(_ m: SelectionStateMachine, file: StaticString = #filePath, line: UInt = #line) throws {
        let r = try XCTUnwrap(m.dragRect, file: file, line: line)
        let size = try XCTUnwrap(m.pixelSize, file: file, line: line)
        XCTAssertEqual(m.sizeLabel, "\(size.width) × \(size.height)", file: file, line: line)
        let out = try XCTUnwrap(composed(r), file: file, line: line)
        XCTAssertEqual(out.image.width, size.width, file: file, line: line)
        XCTAssertEqual(out.image.height, size.height, file: file, line: line)
    }

    func testCase1InsideOneXDisplay() throws {
        var m = machine(.ratio(16, 9))
        drag(&m, CGPoint(x: 100.4, y: 100.6), CGPoint(x: 900.2, y: 500.9))
        assertGrid(m.dragRect!, 1)
        XCTAssertEqual(m.dragRect!.width / m.dragRect!.height, 16.0 / 9.0, accuracy: 0.02)
        try assertSizeAgrees(m)
        XCTAssertEqual(DisplayInfo.outputScale(for: m.dragRect!, in: displays), 1)
    }

    func testCase2InsideTwoXDisplay() throws {
        var m = machine(.ratio(16, 9))
        drag(&m, CGPoint(x: 2000.3, y: 100.6), CGPoint(x: 2900.2, y: 500.9))
        let r = m.dragRect!
        assertGrid(r, 2)
        XCTAssertEqual(r.width * 2 / (r.height * 2), 16.0 / 9.0, accuracy: 0.02)
        XCTAssertEqual(DisplayInfo.outputScale(for: r, in: displays), 2)
        try assertSizeAgrees(m)
    }

    func testCase3CrossingTheBoundaryUsesTheHigherScale() throws {
        var m = machine(.ratio(4, 3))
        drag(&m, CGPoint(x: 1700.3, y: 300.7), CGPoint(x: 2300.1, y: 700.9))
        let r = m.dragRect!
        XCTAssertLessThan(r.minX, 1920)
        XCTAssertGreaterThan(r.maxX, 1920)
        XCTAssertEqual(DisplayInfo.outputScale(for: r, in: displays), 2)
        assertGrid(r, 2)
        XCTAssertEqual(r.width / r.height, 4.0 / 3.0, accuracy: 0.02)
        try assertSizeAgrees(m) // output size only; the 1x part is resampled (NFR-4 exception)
    }

    func testCase4FixedFullHDCentredOnTheBoundary() throws {
        var m = machine(.fixed(1920, 1080))
        m.mouseDown(at: CGPoint(x: 1920, y: 540))
        m.mouseUp(at: CGPoint(x: 1920, y: 540))
        let r = m.dragRect!
        XCTAssertEqual(r.size, CGSize(width: 960, height: 540), "2x scale: 1920 x 1080 pixels")
        XCTAssertEqual(m.sizeLabel, "1920 × 1080")
        assertGrid(r, 2)
        let out = try XCTUnwrap(composed(r))
        XCTAssertEqual(out.image.width, 1920)
        XCTAssertEqual(out.image.height, 1080)
    }

    func testCase4FixedFullHDInsideTheOneXDisplay() throws {
        var m = machine(.fixed(1920, 1080))
        m.mouseDown(at: CGPoint(x: 500, y: 500))
        m.mouseUp(at: CGPoint(x: 500, y: 500))
        let r = m.dragRect!
        XCTAssertEqual(r.size, CGSize(width: 1920, height: 1080), "1x scale: one point per pixel")
        XCTAssertEqual(r.origin, .zero, "pushed inside the screen")
        XCTAssertEqual(DisplayInfo.outputScale(for: r, in: displays), 1)
        try assertSizeAgrees(m)
    }

    func testCase5FixedSizeReachingTheTwoXDisplayConverges() throws {
        var m = machine(.fixed(1920, 1080))
        m.mouseDown(at: CGPoint(x: 1700, y: 540)) // a 1x placement would spill into B
        m.mouseUp(at: CGPoint(x: 1700, y: 540))
        let r = m.dragRect!
        XCTAssertEqual(r.size, CGSize(width: 960, height: 540))
        XCTAssertEqual(m.sizeLabel, "1920 × 1080")
        try assertSizeAgrees(m)
    }

    func testCase6ScaleIsRedecidedWhenResizingBackAndForth() throws {
        var m = machine(.ratio(16, 9))
        drag(&m, CGPoint(x: 2100, y: 200), CGPoint(x: 2740, y: 560))
        let direct = m.dragRect!
        // Drag the right-bottom corner far left into A and back.
        let grip = CGPoint(x: direct.maxX, y: direct.maxY)
        m.mouseDown(at: grip)
        m.mouseDragged(to: CGPoint(x: 1500, y: 700))
        m.mouseDragged(to: grip)
        m.mouseUp(at: grip)
        XCTAssertEqual(m.dragRect!, direct)
    }

    func testCase7LockedBoxAtTheBottomRightEdgeShrinksOnGrid() {
        var m = machine(.ratio(16, 9))
        drag(&m, CGPoint(x: 3500, y: 900), CGPoint(x: 9000, y: 9000))
        let r = m.dragRect!
        XCTAssertLessThanOrEqual(r.maxX, 3840)
        XCTAssertLessThanOrEqual(r.maxY, 1080)
        assertGrid(r, 2)
    }

    func testFieldsKeepPixelsExactAcrossTheBoundary() throws {
        var m = machine(.freeform)
        drag(&m, CGPoint(x: 1800, y: 300), CGPoint(x: 2100, y: 500))
        XCTAssertTrue(m.setPixelSize(width: 800, height: 600))
        try assertSizeAgrees(m)
        XCTAssertEqual(m.pixelSize?.width, 800)
        XCTAssertEqual(m.pixelSize?.height, 600)
    }

    /// Property-style sweep: every preset, many gestures, always whole pixels at the settled scale.
    func testPixelGridHoldsForRandomGestures() {
        var seed: UInt64 = 0x5EED
        func next(_ range: ClosedRange<CGFloat>) -> CGFloat {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return range.lowerBound + CGFloat(seed >> 33) / CGFloat(1 << 31) * (range.upperBound - range.lowerBound)
        }
        let presets: [SelectionPreset] = SelectionPreset.builtInRatios + SelectionPreset.builtInFixed + [.ratio(21, 9)]
        for preset in presets {
            for _ in 0..<60 {
                var m = machine(preset)
                let p = CGPoint(x: next(0...3840), y: next(0...1080)), q = CGPoint(x: next(0...3840), y: next(0...1080))
                drag(&m, p, q)
                guard let r = m.dragRect, m.isAdjusting else { continue }
                let s = DisplayInfo.outputScale(for: r, in: displays) ?? 1
                assertGrid(r, s)
                XCTAssertTrue(m.bounds.contains(r), "\(r) escaped for \(preset)")
                // A fixed size that does not fit the screen at this scale is cut down (documented), so only
                // sizes that fit must be exact.
                if let size = preset.fixedPixelSize, CGFloat(size.width) / s <= m.bounds.width,
                   CGFloat(size.height) / s <= m.bounds.height {
                    XCTAssertEqual(m.pixelSize?.width, size.width)
                    XCTAssertEqual(m.pixelSize?.height, size.height)
                }
            }
        }
    }
}

private extension SelectionStateMachine {
    var bounds: CGRect { displays.map(\.bounds).reduce(.null) { $0.union($1) } }
}
