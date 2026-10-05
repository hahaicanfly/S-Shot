import XCTest
@testable import SShotCore

final class SelectionGeometryTests: XCTestCase {
    // FR-1: drag in any direction yields normalized rect
    func testNormalizedRectHandlesAnyDragDirection() {
        let r = SelectionGeometry.normalizedRect(from: CGPoint(x: 100, y: 80), to: CGPoint(x: 40, y: 20))
        XCTAssertEqual(r, CGRect(x: 40, y: 20, width: 60, height: 60))
    }

    // FR-1: width or height < 4 is treated as cancel
    func testSelectionBelowMinimumIsInvalid() {
        XCTAssertFalse(SelectionGeometry.isValid(CGRect(x: 0, y: 0, width: 3, height: 50)))
        XCTAssertFalse(SelectionGeometry.isValid(CGRect(x: 0, y: 0, width: 50, height: 3.9)))
        XCTAssertTrue(SelectionGeometry.isValid(CGRect(x: 0, y: 0, width: 4, height: 4)))
    }

    // FR-14: point -> pixel conversion, no downscaling
    func testPixelRectScalesByBackingFactor() {
        let r = SelectionGeometry.pixelRect(for: CGRect(x: 10, y: 20, width: 100, height: 50), scale: 2)
        XCTAssertEqual(r, CGRect(x: 20, y: 40, width: 200, height: 100))
    }

    func testPixelRectRoundsToWholePixels() {
        let r = SelectionGeometry.pixelRect(for: CGRect(x: 0.3, y: 0.3, width: 10.4, height: 10.4), scale: 2)
        XCTAssertEqual(r.origin.x.truncatingRemainder(dividingBy: 1), 0)
        XCTAssertEqual(r.width.truncatingRemainder(dividingBy: 1), 0)
    }

    // FR-1/14: clip selection to the display bounds
    func testClippedToDisplayBounds() {
        let display = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let r = SelectionGeometry.clipped(CGRect(x: 900, y: 700, width: 300, height: 300), to: display)
        XCTAssertEqual(r, CGRect(x: 900, y: 700, width: 100, height: 100))
    }
}

final class FileNamerTests: XCTestCase {
    private func date() -> Date {
        var c = DateComponents()
        c.year = 2026; c.month = 10; c.day = 5; c.hour = 14; c.minute = 30; c.second = 9
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal.date(from: c)!
    }

    // FR-13
    func testBaseFileName() {
        let n = FileNamer.fileName(date: date(), format: .png, existing: [], timeZone: TimeZone(identifier: "UTC")!)
        XCTAssertEqual(n, "S-Shot 2026-10-05 14.30.09.png")
    }

    func testJpgExtension() {
        let n = FileNamer.fileName(date: date(), format: .jpg, existing: [], timeZone: TimeZone(identifier: "UTC")!)
        XCTAssertEqual(n, "S-Shot 2026-10-05 14.30.09.jpg")
    }

    // FR-13: same-second collisions get " (2)", " (3)"
    func testCollisionAddsCounter() {
        let tz = TimeZone(identifier: "UTC")!
        let base = "S-Shot 2026-10-05 14.30.09.png"
        XCTAssertEqual(FileNamer.fileName(date: date(), format: .png, existing: [base], timeZone: tz),
                       "S-Shot 2026-10-05 14.30.09 (2).png")
        XCTAssertEqual(FileNamer.fileName(date: date(), format: .png,
                                          existing: [base, "S-Shot 2026-10-05 14.30.09 (2).png"], timeZone: tz),
                       "S-Shot 2026-10-05 14.30.09 (3).png")
    }
}
