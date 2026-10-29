import XCTest
@testable import SShotCore

/// F-014: counted messages read correctly in English for 1 and for many. The suite runs in the
/// system language (zh-Hant), so these look the text up in the English table explicitly.
final class LocalizedCountTests: XCTestCase {
    private var en: Bundle { L10n.bundle(language: "en")! }

    func testBatchSavedSingularAndPlural() {
        let one = BatchSaveSummary.content(saved: [URL(fileURLWithPath: "/a.png")], unsaved: 0, error: nil, in: en)
        let many = BatchSaveSummary.content(saved: [URL(fileURLWithPath: "/a.png"), URL(fileURLWithPath: "/b.png")],
                                            unsaved: 0, error: nil, in: en)
        XCTAssertEqual(one.message, "Saved 1 screenshot")
        XCTAssertEqual(many.message, "Saved 2 screenshots")
    }

    func testBatchFailureTexts() {
        let u = URL(fileURLWithPath: "/a.png")
        XCTAssertEqual(BatchSaveSummary.content(saved: [], unsaved: 3, error: "x", in: en).message,
                       "Save failed, 3 not saved")
        XCTAssertEqual(BatchSaveSummary.content(saved: [u], unsaved: 2, error: "x", in: en).message,
                       "Saved 1, 2 not saved")
    }

    func testQuitMessageSingularAndPlural() {
        XCTAssertEqual(QuitPrompt.make(pending: 1, in: en)?.message, "1 screenshot has not been handled yet")
        XCTAssertEqual(QuitPrompt.make(pending: 4, in: en)?.message, "4 screenshots have not been handled yet")
    }

    /// Number only, so "Discard 12?" fits the half-width batch button (review W3).
    func testDiscardConfirmationIsShortInEnglish() {
        XCTAssertEqual(L10n.text("cards.batch.confirmDiscard", in: en, [12]), "Discard 12?")
    }

    func testChineseHasNoNumberAgreement() {
        let zh = L10n.bundle(language: "zh-Hant")!
        XCTAssertEqual(QuitPrompt.make(pending: 1, in: zh)?.message, "還有 1 張截圖尚未處理")
    }
}
