import XCTest
@testable import SShotCore

/// F-017 (FR-61): preset catalog, custom ratio parsing, persistence shape.
final class SelectionPresetTests: XCTestCase {
    func testBuiltInCatalog() {
        XCTAssertEqual(SelectionPreset.builtInRatios, [.ratio(1, 1), .ratio(4, 3), .ratio(3, 2), .ratio(16, 9), .ratio(9, 16)])
        XCTAssertEqual(SelectionPreset.builtInFixed, [.fixed(1280, 720), .fixed(1920, 1080), .fixed(1080, 1920)])
    }

    func testAspectValue() {
        XCTAssertNil(SelectionPreset.freeform.aspect)
        XCTAssertEqual(SelectionPreset.ratio(16, 9).aspect!, 16.0 / 9.0, accuracy: 1e-9)
        XCTAssertEqual(SelectionPreset.fixed(1920, 1080).aspect!, 16.0 / 9.0, accuracy: 1e-9)
        XCTAssertEqual(SelectionPreset.ratio(9, 16).aspect!, 0.5625, accuracy: 1e-9)
    }

    func testFixedPixelSize() {
        XCTAssertEqual(SelectionPreset.fixed(1280, 720).fixedPixelSize?.width, 1280)
        XCTAssertNil(SelectionPreset.ratio(4, 3).fixedPixelSize)
        XCTAssertNil(SelectionPreset.freeform.fixedPixelSize)
    }

    func testParseCustomRatio() {
        XCTAssertEqual(SelectionPreset.parseRatio("16:9"), .ratio(16, 9))
        XCTAssertEqual(SelectionPreset.parseRatio(" 21 : 9 "), .ratio(7, 3), "21:9 reduces to 7:3")
        XCTAssertEqual(SelectionPreset.parseRatio("16x9"), .ratio(16, 9))
        XCTAssertEqual(SelectionPreset.parseRatio("4×3"), .ratio(4, 3))
        XCTAssertEqual(SelectionPreset.parseRatio("1920:1080"), .ratio(16, 9), "reduced by the common divisor")
    }

    func testParseRejectsInvalid() {
        for bad in ["", "16", "a:b", "0:9", "9:0", "-4:3", "16:9:1", "1:0", "99999:1", "1.5:1"] {
            XCTAssertNil(SelectionPreset.parseRatio(bad), bad)
        }
    }

    func testCodableRoundTrip() throws {
        for p in [SelectionPreset.freeform, .ratio(16, 9), .fixed(1920, 1080)] {
            let data = try JSONEncoder().encode(p)
            XCTAssertEqual(try JSONDecoder().decode(SelectionPreset.self, from: data), p)
        }
    }

    func testSanitizedDropsNonsense() {
        XCTAssertEqual(SelectionPreset.ratio(0, 5).sanitized, .freeform)
        XCTAssertEqual(SelectionPreset.fixed(0, 100).sanitized, .freeform)
        XCTAssertEqual(SelectionPreset.fixed(100_000, 100).sanitized, .freeform)
        XCTAssertEqual(SelectionPreset.ratio(16, 9).sanitized, .ratio(16, 9))
    }

    func testDisplayNames() {
        XCTAssertEqual(SelectionPreset.ratio(16, 9).displayName, "16:9")
        XCTAssertEqual(SelectionPreset.fixed(1920, 1080).displayName, "1920 × 1080")
    }
}
