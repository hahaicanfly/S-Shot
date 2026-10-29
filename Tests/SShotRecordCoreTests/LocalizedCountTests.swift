import XCTest
@testable import SShotRecordCore

/// F-014: counted recording messages read correctly in English for 1 and for many (looked up in the
/// English table explicitly; the suite itself runs in the system language, zh-Hant).
final class LocalizedCountTests: XCTestCase {
    private var en: Bundle { L10n.bundle(language: "en")! }
    private let a = URL(fileURLWithPath: "/a.png"), b = URL(fileURLWithPath: "/b.png")

    func testQuitMessageSingularAndPlural() {
        XCTAssertEqual(MixedCards.quitPrompt(shots: 0, clips: 1, in: en)?.message, "Still pending: 1 recording")
        XCTAssertEqual(MixedCards.quitPrompt(shots: 2, clips: 3, in: en)?.message,
                       "Still pending: 2 screenshots and 3 recordings")
        XCTAssertEqual(MixedCards.quitPrompt(shots: 1, clips: 1, in: en)?.message,
                       "Still pending: 1 screenshot and 1 recording")
    }

    func testBatchSummarySingularAndPlural() {
        let one = MixedCards.batchSummary(savedShots: [], savedClips: [a], unsaved: 0, hasRecordings: true,
                                              error: nil, in: en)
        let many = MixedCards.batchSummary(savedShots: [a, b], savedClips: [a, b], unsaved: 0, hasRecordings: true,
                                               error: nil, in: en)
        XCTAssertEqual(one.message, "Saved 1 recording")
        XCTAssertEqual(many.message, "Saved 2 screenshots and 2 recordings")
        let partial = MixedCards.batchSummary(savedShots: [a], savedClips: [], unsaved: 2, hasRecordings: true,
                                                  error: "x", in: en)
        XCTAssertEqual(partial.message, "Saved 1 screenshot, 2 not saved")
    }

    func testChineseKeepsTheOriginalJoiner() {
        let zh = L10n.bundle(language: "zh-Hant")!
        XCTAssertEqual(MixedCards.quitPrompt(shots: 2, clips: 1, in: zh)?.message, "還有 2 張截圖、1 段錄影尚未處理")
    }
}
