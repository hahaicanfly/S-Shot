import XCTest
@testable import SShotRecordCore

/// F-013: recordings follow the screenshot naming (FR-13) with their own extensions.
final class RecordingNamingTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!
    // 1970-01-02 03:04:05 UTC
    private let date = Date(timeIntervalSince1970: 86_400 + 3 * 3600 + 4 * 60 + 5)

    func testFileNameMatchesScreenshotStem() {
        XCTAssertEqual(RecordingFileNamer.fileName(date: date, format: .mp4, existing: [], timeZone: utc),
                       "S-Shot 1970-01-02 03.04.05.mp4")
        XCTAssertEqual(RecordingFileNamer.fileName(date: date, format: .gif, existing: [], timeZone: utc),
                       "S-Shot 1970-01-02 03.04.05.gif")
    }

    func testCollisionAddsCounter() {
        let existing: Set = ["S-Shot 1970-01-02 03.04.05.gif", "S-Shot 1970-01-02 03.04.05 (2).gif"]
        XCTAssertEqual(RecordingFileNamer.fileName(date: date, format: .gif, existing: existing, timeZone: utc),
                       "S-Shot 1970-01-02 03.04.05 (3).gif")
    }

    func testCollisionOnlyCountsSameExtension() {
        let existing: Set = ["S-Shot 1970-01-02 03.04.05.mp4"]
        XCTAssertEqual(RecordingFileNamer.fileName(date: date, format: .gif, existing: existing, timeZone: utc),
                       "S-Shot 1970-01-02 03.04.05.gif")
    }

    func testDurationText() {
        XCTAssertEqual(RecordingText.duration(0), "00:00")
        XCTAssertEqual(RecordingText.duration(12.4), "00:12")
        XCTAssertEqual(RecordingText.duration(12.6), "00:13")
        XCTAssertEqual(RecordingText.duration(605), "10:05")
        XCTAssertEqual(RecordingText.duration(3723), "1:02:03")
    }

    func testDurationTextWithInvalidInput() {
        XCTAssertEqual(RecordingText.duration(-3), "00:00")
        XCTAssertEqual(RecordingText.duration(.nan), "00:00")
    }
}
