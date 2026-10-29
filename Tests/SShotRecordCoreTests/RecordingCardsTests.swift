import XCTest
import SShotCore
@testable import SShotRecordCore

/// F-013: recording cards share the side stack, batch actions and the quit prompt with screenshots.
final class RecordingCardsTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!
    private let file = URL(fileURLWithPath: "/tmp/clip.mp4")

    private func add(_ q: inout RecordingQueue, at t: Double = 0, duration: Double = 12) -> Int {
        q.add(file: file, recordedAt: Date(timeIntervalSince1970: t), duration: duration,
              pixelWidth: 1440, pixelHeight: 900, scale: 2)
    }

    // MARK: Queue

    func testNewestFirstAndIdsNeverReused() {
        var q = RecordingQueue()
        let a = add(&q), b = add(&q)
        XCTAssertEqual(q.items.map(\.id), [b, a])
        q.remove(b)
        let c = add(&q)
        XCTAssertNotEqual(c, b)
        XCTAssertEqual(q.count, 2)
    }

    func testEditingBlocksSaveAndDiscardAndIsSkippedByBatch() {
        var q = RecordingQueue()
        let a = add(&q), b = add(&q)
        XCTAssertTrue(q.beginEditing(a))
        XCTAssertFalse(q.beginEditing(a))
        XCTAssertFalse(q.canSaveOrDiscard(a))
        XCTAssertTrue(q.canSaveOrDiscard(b))
        XCTAssertEqual(q.batchIDs, [b])
        q.endEditing(a)
        XCTAssertEqual(q.batchIDs, [b, a])
    }

    func testUnknownIdCannotBeSavedOrEdited() {
        var q = RecordingQueue()
        XCTAssertFalse(q.canSaveOrDiscard(7))
        XCTAssertFalse(q.beginEditing(7))
        XCTAssertNil(q.remove(7))
    }

    func testInfoTextShowsTimeDurationAndSize() {
        var q = RecordingQueue()
        let a = add(&q, at: 14 * 3600 + 32 * 60 + 7, duration: 12.4)
        XCTAssertEqual(q.item(a)?.infoText(timeZone: utc), "14:32:07 · 00:12 · 1440 × 900")
        XCTAssertEqual(q.item(a)?.durationText, "00:12")
    }

    // MARK: Quit prompt (DEC-12)

    func testQuitPromptWithoutRecordingsIsTheScreenshotOne() {
        let shots = QuitPrompt.make(pending: 3)!
        let mixed = MixedCards.quitPrompt(shots: 3, clips: 0)
        XCTAssertEqual(mixed?.message, shots.message)
        XCTAssertEqual(mixed?.informative, shots.informative)
        XCTAssertEqual(mixed?.buttons, shots.buttons)
    }

    func testQuitPromptNamesRecordings() {
        XCTAssertEqual(MixedCards.quitPrompt(shots: 0, clips: 1)?.message, "還有 1 段錄影尚未處理")
        XCTAssertEqual(MixedCards.quitPrompt(shots: 2, clips: 1)?.message, "還有 2 張截圖、1 段錄影尚未處理")
        XCTAssertEqual(MixedCards.quitPrompt(shots: 0, clips: 1)?.informative, "直接結束的話,未儲存的錄影會遺失。")
        XCTAssertEqual(MixedCards.quitPrompt(shots: 2, clips: 1)?.informative,
                       "直接結束的話,未儲存的截圖(包括編輯中的標註)和錄影會遺失。")
        XCTAssertEqual(MixedCards.quitPrompt(shots: 0, clips: 1)?.buttons, QuitPrompt.make(pending: 1)!.buttons)
    }

    func testNoQuitPromptWhenNothingPending() {
        XCTAssertNil(MixedCards.quitPrompt(shots: 0, clips: 0))
    }

    // MARK: Batch save summary (DEC-12)

    private let png = URL(fileURLWithPath: "/tmp/a.png")
    private let mp4 = URL(fileURLWithPath: "/tmp/b.mp4")

    func testSummaryWithoutRecordingsIsTheScreenshotOne() {
        XCTAssertEqual(MixedCards.batchSummary(savedShots: [png], savedClips: [], unsaved: 0, hasRecordings: false, error: nil),
                       BatchSaveSummary.content(saved: [png], unsaved: 0, error: nil))
        XCTAssertEqual(MixedCards.batchSummary(savedShots: [], savedClips: [], unsaved: 2, hasRecordings: false, error: "x"),
                       BatchSaveSummary.content(saved: [], unsaved: 2, error: "x"))
    }

    func testSummaryCountsBothKinds() {
        let c = MixedCards.batchSummary(savedShots: [png, png], savedClips: [mp4], unsaved: 0, hasRecordings: true, error: nil)
        XCTAssertEqual(c.kind, .success)
        XCTAssertEqual(c.message, "已儲存 2 張截圖、1 段錄影")
        XCTAssertEqual(c.thumbnailURL, png)
    }

    func testSummaryWithOnlyRecordingsHasNoImageThumbnail() {
        let c = MixedCards.batchSummary(savedShots: [], savedClips: [mp4], unsaved: 0, hasRecordings: true, error: nil)
        XCTAssertEqual(c.message, "已儲存 1 段錄影")
        XCTAssertNil(c.thumbnailURL)
    }

    func testSummaryAfterAFailure() {
        let partial = MixedCards.batchSummary(savedShots: [png], savedClips: [], unsaved: 2, hasRecordings: true, error: "磁碟已滿")
        XCTAssertEqual(partial.kind, .failure)
        XCTAssertEqual(partial.message, "已儲存 1 張截圖,2 項未儲存")
        XCTAssertEqual(partial.detail, "磁碟已滿")
        let none = MixedCards.batchSummary(savedShots: [], savedClips: [], unsaved: 3, hasRecordings: true, error: "磁碟已滿")
        XCTAssertEqual(none.message, "儲存失敗,3 項未儲存")
    }
}
