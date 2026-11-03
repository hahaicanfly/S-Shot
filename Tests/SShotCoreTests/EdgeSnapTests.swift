import XCTest
import CoreGraphics
@testable import SShotCore

/// F-017 (FR-63): the edge index on synthetic images.
final class EdgeSnapTests: XCTestCase {
    /// Grey image where `shade(x, y)` gives the level 0...255.
    private func image(_ w: Int, _ h: Int, shade: (Int, Int) -> UInt8) -> CGImage {
        var data = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let v = shade(x, y)
                let i = (y * w + x) * 4
                data[i] = v; data[i + 1] = v; data[i + 2] = v
            }
        }
        let provider = CGDataProvider(data: Data(data) as CFData)!
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }

    func testFlatImageHasNoEdges() throws {
        let index = try XCTUnwrap(EdgeIndex(image: image(100, 80) { _, _ in 128 }))
        XCTAssertNil(index.snapColumn(near: 50, span: 0..<80, radius: 20))
        XCTAssertNil(index.snapRow(near: 40, span: 0..<100, radius: 20))
    }

    func testVerticalEdgeWithinRadius() throws {
        // Dark on the left, light from x = 60.
        let index = try XCTUnwrap(EdgeIndex(image: image(100, 80) { x, _ in x < 60 ? 20 : 220 }))
        XCTAssertEqual(index.snapColumn(near: 57, span: 10..<70, radius: 5), 60)
        XCTAssertEqual(index.snapColumn(near: 63, span: 10..<70, radius: 5), 60)
        XCTAssertEqual(index.snapColumn(near: 60, span: 10..<70, radius: 0), 60)
        XCTAssertNil(index.snapColumn(near: 40, span: 10..<70, radius: 5), "edge is outside the radius")
        XCTAssertNil(index.snapRow(near: 40, span: 0..<100, radius: 30), "no horizontal edge")
    }

    func testHorizontalEdge() throws {
        let index = try XCTUnwrap(EdgeIndex(image: image(100, 80) { _, y in y < 30 ? 240 : 10 }))
        XCTAssertEqual(index.snapRow(near: 33, span: 5..<95, radius: 4), 30)
        XCTAssertNil(index.snapRow(near: 45, span: 5..<95, radius: 4))
    }

    func testShortLineDoesNotCount() throws {
        // A vertical line only 10 rows tall; the selection spans 60 rows.
        let index = try XCTUnwrap(EdgeIndex(image: image(100, 80) { x, y in x >= 50 && y < 10 ? 0 : 255 }))
        XCTAssertNil(index.snapColumn(near: 50, span: 0..<60, radius: 4), "covers only a sixth of the span")
        XCTAssertEqual(index.snapColumn(near: 50, span: 0..<10, radius: 4), 50, "but is a fine edge for a short selection")
    }

    func testOnlyTheSelectionsSpanIsScored() throws {
        // The edge exists only in rows 40..<80; a selection spanning rows 0..<30 must not snap to it.
        let index = try XCTUnwrap(EdgeIndex(image: image(100, 80) { x, y in y >= 40 && x >= 50 ? 0 : 255 }))
        XCTAssertNil(index.snapColumn(near: 50, span: 0..<30, radius: 4))
        XCTAssertEqual(index.snapColumn(near: 52, span: 45..<75, radius: 4), 50)
    }

    func testStrongerEdgeWins() throws {
        // Faint step at x = 40, strong step at x = 44.
        let index = try XCTUnwrap(EdgeIndex(image: image(100, 20) { x, _ in x < 40 ? 200 : x < 44 ? 150 : 20 }))
        XCTAssertEqual(index.snapColumn(near: 41, span: 0..<20, radius: 6), 44)
    }

    func testEqualEdgesPickTheNearest() throws {
        let index = try XCTUnwrap(EdgeIndex(image: image(100, 20) { x, _ in (x < 40 || x >= 48) ? 255 : 0 }))
        XCTAssertEqual(index.snapColumn(near: 42, span: 0..<20, radius: 10), 40)
        XCTAssertEqual(index.snapColumn(near: 46, span: 0..<20, radius: 10), 48)
    }

    func testBoundariesAndDegenerateImages() throws {
        let index = try XCTUnwrap(EdgeIndex(image: image(10, 10) { x, _ in x < 1 ? 0 : 255 }))
        XCTAssertEqual(index.snapColumn(near: 0, span: 0..<10, radius: 3), 1, "boundary 0 is the image edge and never a result")
        XCTAssertNil(index.snapColumn(near: 5, span: 20..<30, radius: 3), "span outside the image")
        XCTAssertNil(index.snapColumn(near: 5, span: 5..<5, radius: 3), "empty span")
        XCTAssertNil(EdgeIndex(image: image(1, 10) { _, _ in 0 }))
        XCTAssertNil(EdgeIndex(image: image(10, 1) { _, _ in 0 }))
    }

    func testChunkSeamsMatchTheRowByRowResult() throws {
        // Horizontal edges at the chunk boundaries (rows 64, 128) and just around them.
        let rows = EdgeIndex.chunkRows
        let img = image(40, rows * 3) { _, y in (y == rows || y == rows * 2 - 1) ? 0 : 255 }
        let index = try XCTUnwrap(EdgeIndex(image: img))
        XCTAssertNotNil(index.snapRow(near: rows, span: 0..<40, radius: 0), "edge on the first seam")
        XCTAssertNotNil(index.snapRow(near: rows + 1, span: 0..<40, radius: 0), "bottom side of the dark row")
        XCTAssertNotNil(index.snapRow(near: rows * 2 - 1, span: 0..<40, radius: 0))
        XCTAssertNil(index.snapRow(near: rows * 2 + 30, span: 0..<40, radius: 0))
    }

    func testCancellationReturnsNilWithoutCrashing() {
        let img = image(50, EdgeIndex.chunkRows * 4) { x, _ in x < 25 ? 0 : 255 }
        var calls = 0
        let index = EdgeIndex(image: img, isCancelled: { calls += 1; return calls > 2 })
        XCTAssertNil(index)
        XCTAssertGreaterThanOrEqual(calls, 3)
    }

    /// Cost on a 5K display (NFR-2 only needs the build to stay off the main thread; this records the numbers).
    func testFiveKBuildAndQueryCost() throws {
        let w = 5120, h = 2880
        let img = image(w, h) { x, y in (x / 200 + y / 150) % 2 == 0 ? 230 : 40 }
        let t0 = Date()
        let index = try XCTUnwrap(EdgeIndex(image: img))
        let build = Date().timeIntervalSince(t0)
        let t1 = Date()
        var found = 0
        for i in 0..<100 where index.snapColumn(near: 1000 + i, span: 100..<2800, radius: 12) != nil { found += 1 }
        let query = Date().timeIntervalSince(t1) / 100
        print("EdgeIndex 5K build \(String(format: "%.3f", build)) s, query \(String(format: "%.5f", query)) s (debug build), hits \(found)")
        XCTAssertLessThan(build, 30)
        XCTAssertLessThan(query, 0.05)
        XCTAssertGreaterThan(found, 0)
    }
}
