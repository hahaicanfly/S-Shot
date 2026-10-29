import XCTest
import CoreGraphics
@testable import SShotCore

/// F-012: batch actions on the expanded card list, and per-card info.
final class CardBatchTests: XCTestCase {
    private func captured(_ w: Int = 40, _ h: Int = 30) -> CapturedImage {
        CapturedImage(image: makeSolidImage(width: w, height: h), scale: 2)
    }
    private let utc = TimeZone(identifier: "UTC")!

    // MARK: Card info (DEC-3)

    func testCaptureTimeIsRecorded() {
        var q = CaptureQueue()
        let t = Date(timeIntervalSince1970: 1_000)
        let a = q.add(captured(), at: t)
        XCTAssertEqual(q.item(a)?.capturedAt, t)
    }

    func testInfoTextShowsTimeAndPixelSize() {
        var q = CaptureQueue()
        // 1970-01-01 14:32:07 UTC
        let a = q.add(captured(1440, 900), at: Date(timeIntervalSince1970: 14 * 3600 + 32 * 60 + 7))
        XCTAssertEqual(q.item(a)?.infoText(timeZone: utc), "14:32:07 · 1440 × 900")
    }

    func testInfoTextUses24HourClock() {
        var q = CaptureQueue()
        let a = q.add(captured(8, 6), at: Date(timeIntervalSince1970: 23 * 3600 + 5))
        XCTAssertEqual(q.item(a)?.infoText(timeZone: utc), "23:00:05 · 8 × 6")
    }

    // MARK: Batch targets (DEC-2)

    func testBatchSkipsEditingCardsNewestFirst() {
        var q = CaptureQueue()
        let a = q.add(captured()), b = q.add(captured()), c = q.add(captured())
        XCTAssertEqual(q.batchIDs, [c, b, a])
        q.beginEditing(b)
        XCTAssertEqual(q.batchIDs, [c, a])
        q.beginEditing(a); q.beginEditing(c)
        XCTAssertEqual(q.batchIDs, [])
        XCTAssertEqual(CaptureQueue().batchIDs, [])
    }

    // MARK: Header buttons and discard confirmation (DEC-1)

    func testHeaderTitlesAndEnabledState() {
        let idle = BatchBar.state(count: 3, confirmingDiscard: false)
        XCTAssertEqual(idle.saveTitle, "全部儲存 (3)")
        XCTAssertEqual(idle.discardTitle, "全部捨棄")
        XCTAssertTrue(idle.isEnabled)
        XCTAssertFalse(idle.isConfirming)

        let confirming = BatchBar.state(count: 2, confirmingDiscard: true)
        XCTAssertEqual(confirming.discardTitle, "確定捨棄 2 張?")
        XCTAssertTrue(confirming.isConfirming)

        let none = BatchBar.state(count: 0, confirmingDiscard: true)
        XCTAssertFalse(none.isEnabled, "every card is being edited")
        XCTAssertFalse(none.isConfirming, "nothing to confirm")
        XCTAssertEqual(none.discardTitle, "全部捨棄")
    }

    func testDiscardNeedsASecondPressWithinTimeout() {
        var confirm = DiscardConfirmation()
        let t0 = Date(timeIntervalSince1970: 0)
        XCTAssertEqual(confirm.press(at: t0), .armed)
        XCTAssertTrue(confirm.isArmed(at: t0.addingTimeInterval(2.9)))
        XCTAssertEqual(confirm.press(at: t0.addingTimeInterval(2.9)), .confirmed)
        XCTAssertFalse(confirm.isArmed(at: t0.addingTimeInterval(3)), "confirming disarms")
        XCTAssertEqual(confirm.press(at: t0.addingTimeInterval(3)), .armed, "starts over")
    }

    func testDiscardTimesOut() {
        var confirm = DiscardConfirmation()
        let t0 = Date(timeIntervalSince1970: 0)
        confirm.press(at: t0)
        XCTAssertFalse(confirm.isArmed(at: t0.addingTimeInterval(DiscardConfirmation.timeout + 0.01)))
        XCTAssertEqual(confirm.press(at: t0.addingTimeInterval(DiscardConfirmation.timeout + 0.01)), .armed,
                       "a late second press only re-arms")
        XCTAssertEqual(DiscardConfirmation.timeout, 3)
    }

    func testDiscardResetsOnCollapse() {
        var confirm = DiscardConfirmation()
        let t0 = Date(timeIntervalSince1970: 0)
        confirm.press(at: t0)
        confirm.reset()
        XCTAssertFalse(confirm.isArmed(at: t0))
        XCTAssertEqual(confirm.press(at: t0.addingTimeInterval(1)), .armed)
    }

    // MARK: Save-all result

    func testSaveAllSuccessMessage() {
        let url = URL(fileURLWithPath: "/tmp/a.png")
        let c = BatchSaveSummary.content(saved: [url], unsaved: 0, error: nil)
        XCTAssertEqual(c.kind, .success)
        XCTAssertEqual(c.message, "已儲存 1 張截圖")
        XCTAssertEqual(c.thumbnailURL, url)
    }

    func testSaveAllPartialFailureMessage() {
        let urls = [URL(fileURLWithPath: "/tmp/a.png"), URL(fileURLWithPath: "/tmp/b.png")]
        let c = BatchSaveSummary.content(saved: urls, unsaved: 3, error: "磁碟已滿")
        XCTAssertEqual(c.kind, .failure)
        XCTAssertEqual(c.message, "已儲存 2 張,3 張未儲存")
        XCTAssertEqual(c.detail, "磁碟已滿")
        XCTAssertNil(c.thumbnailURL)
    }

    func testSaveAllFailsAtFirstCard() {
        let c = BatchSaveSummary.content(saved: [], unsaved: 2, error: "沒有權限")
        XCTAssertEqual(c.kind, .failure)
        XCTAssertEqual(c.message, "儲存失敗,2 張未儲存")
        XCTAssertEqual(c.detail, "沒有權限")
    }

    // MARK: Expanded layout with header and info row

    func testExpandedLayoutReservesHeaderAndInfoRow() {
        let sizes = [CGSize(width: 200, height: 120), CGSize(width: 200, height: 100)]
        let f = CardStackLayout.expanded(sizes: sizes, maxHeight: 1000)
        let info = CardStackLayout.infoHeight, gap = CardStackLayout.gap, header = CardStackLayout.headerHeight
        XCTAssertEqual(f.frames[0], CGRect(x: 0, y: 0, width: 200, height: 120 + info))
        XCTAssertEqual(f.frames[1], CGRect(x: 0, y: 120 + info + gap, width: 200, height: 100 + info))
        let list = 220 + 2 * info + gap
        XCTAssertEqual(f.contentHeight, list)
        XCTAssertEqual(f.listHeight, list)
        XCTAssertEqual(f.header, CGRect(x: 0, y: list + gap, width: 200, height: header))
        XCTAssertEqual(f.panelSize, CGSize(width: 200, height: list + gap + header))
        XCTAssertFalse(f.scrolls)
    }

    func testExpandedListScrollsBelowAFixedHeader() {
        let sizes = Array(repeating: CGSize(width: 200, height: 150), count: 10)
        let f = CardStackLayout.expanded(sizes: sizes, maxHeight: 500)
        let header = CardStackLayout.headerHeight, gap = CardStackLayout.gap
        XCTAssertEqual(f.panelSize.height, 500)
        XCTAssertEqual(f.listHeight, 500 - header - gap)
        XCTAssertEqual(f.header?.minY, f.listHeight + gap)
        XCTAssertTrue(f.scrolls)
    }

    func testFractionalCardsThatFitDoNotScroll() {
        // Image-ratio heights are fractional; subtracting the header back out must not leave a 1-ULP overflow.
        let heights: [CGFloat] = [160, 160, 110.8695652173913]
        for n in 1...heights.count {
            let f = CardStackLayout.expanded(sizes: heights.prefix(n).map { CGSize(width: 200, height: $0) }, maxHeight: 2000)
            XCTAssertFalse(f.scrolls, "\(n) cards")
            XCTAssertEqual(f.listHeight, f.contentHeight)
        }
    }

    func testCollapsedStackHasNoHeader() {
        let f = CardStackLayout.collapsed(sizes: [CGSize(width: 200, height: 120)])
        XCTAssertNil(f.header)
        XCTAssertEqual(f.listHeight, f.panelSize.height)
        XCTAssertEqual(f.frames[0].height, 120, "no info row while collapsed")
    }

    func testThumbnailSitsAboveTheInfoRow() {
        let card = CGSize(width: 200, height: 120 + CardStackLayout.infoHeight)
        let r = CardStackLayout.thumbnailRect(forImage: CGSize(width: 400, height: 240), in: card,
                                              reservingBottom: CardStackLayout.infoHeight)
        XCTAssertEqual(r, CGRect(x: 0, y: CardStackLayout.infoHeight, width: 200, height: 120))
    }
}
