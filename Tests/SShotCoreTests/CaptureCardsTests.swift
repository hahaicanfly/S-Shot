import XCTest
import CoreGraphics
@testable import SShotCore

/// F-011: pending captures shown as preview cards; continuous capture.
final class CaptureQueueTests: XCTestCase {
    private func captured(_ w: Int = 40, _ h: Int = 30) -> CapturedImage {
        CapturedImage(image: makeSolidImage(width: w, height: h), scale: 2)
    }

    func testNewestFirstWithStableIDs() {
        var q = CaptureQueue()
        XCTAssertTrue(q.isEmpty)
        let a = q.add(captured())
        let b = q.add(captured())
        XCTAssertNotEqual(a, b)
        XCTAssertEqual(q.items.map(\.id), [b, a])
        XCTAssertEqual(q.count, 2)
        XCTAssertEqual(q.item(a)?.scale, 2)
        XCTAssertEqual(q.remove(b)?.id, b)
        XCTAssertNil(q.remove(b), "already gone")
        XCTAssertEqual(q.items.map(\.id), [a])
        let c = q.add(captured())
        XCTAssertNotEqual(c, b, "ids are never reused")
    }

    func testEditingBlocksSecondEditorSaveAndDiscard() {
        var q = CaptureQueue()
        let a = q.add(captured())
        XCTAssertTrue(q.beginEditing(a))
        XCTAssertFalse(q.beginEditing(a), "one editor per card")
        XCTAssertEqual(q.item(a)?.isEditing, true)
        XCTAssertFalse(q.canSaveOrDiscard(a))
        q.endEditing(a)
        XCTAssertTrue(q.canSaveOrDiscard(a))
        XCTAssertFalse(q.beginEditing(99), "unknown card")
        XCTAssertFalse(q.canSaveOrDiscard(99))
    }

}

final class CardStackLayoutTests: XCTestCase {
    func testCardSizeKeepsAspectWithinLimits() {
        XCTAssertEqual(CardStackLayout.cardSize(forImage: CGSize(width: 1600, height: 1000)), CGSize(width: 200, height: 125))
        XCTAssertEqual(CardStackLayout.cardSize(forImage: CGSize(width: 3000, height: 500)).height, 100, "wide images: minimum height")
        XCTAssertEqual(CardStackLayout.cardSize(forImage: CGSize(width: 500, height: 3000)).height, 160, "tall images: maximum height")
        XCTAssertEqual(CardStackLayout.cardSize(forImage: .zero), CGSize(width: 200, height: 100))
    }

    func testThumbnailFitsInsideTheCard() {
        let fit = CardStackLayout.thumbnailRect(forImage: CGSize(width: 500, height: 3000), in: CGSize(width: 200, height: 160))
        XCTAssertEqual(fit.height, 160)
        XCTAssertEqual(fit.width, 160 * 500 / 3000, accuracy: 0.001)
        XCTAssertEqual(fit.midX, 100, accuracy: 0.001, "centred")
    }

    func testCollapsedShowsUpToThreeLayersOffsetUpLeft() {
        let sizes = Array(repeating: CGSize(width: 200, height: 120), count: 5)
        let l = CardStackLayout.collapsed(sizes: sizes)
        XCTAssertEqual(l.panelSize, CGSize(width: 212, height: 132)) // 2 offsets of 6pt
        XCTAssertEqual(l.frames.count, 3, "only three layers are drawn")
        XCTAssertEqual(l.frames[0], CGRect(x: 12, y: 0, width: 200, height: 120), "newest at the bottom-right")
        XCTAssertEqual(l.frames[1], CGRect(x: 6, y: 6, width: 200, height: 120))
        XCTAssertEqual(l.frames[2], CGRect(x: 0, y: 12, width: 200, height: 120))
        XCTAssertFalse(l.scrolls)
    }

    func testCollapsedBackLayersUseTheTopCardSize() {
        let l = CardStackLayout.collapsed(sizes: [CGSize(width: 200, height: 100), CGSize(width: 200, height: 160)])
        XCTAssertEqual(l.frames[1].size, CGSize(width: 200, height: 100))
        XCTAssertEqual(l.panelSize, CGSize(width: 206, height: 106))
    }

    func testSingleCardAndEmpty() {
        let one = CardStackLayout.collapsed(sizes: [CGSize(width: 200, height: 125)])
        XCTAssertEqual(one.panelSize, CGSize(width: 200, height: 125))
        XCTAssertEqual(one.frames, [CGRect(x: 0, y: 0, width: 200, height: 125)])
        XCTAssertEqual(CardStackLayout.collapsed(sizes: []).panelSize, .zero)
        XCTAssertEqual(CardStackLayout.expanded(sizes: [], maxHeight: 500).panelSize, .zero)
    }

    func testExpandedStacksUpwardsNewestStaysInPlace() {
        // F-012: every expanded card gains an 18pt info row; a 28pt header sits 8pt above the list.
        let l = CardStackLayout.expanded(sizes: [CGSize(width: 200, height: 100), CGSize(width: 200, height: 150)], maxHeight: 1000)
        XCTAssertEqual(l.frames[0], CGRect(x: 0, y: 0, width: 200, height: 118))
        XCTAssertEqual(l.frames[1], CGRect(x: 0, y: 126, width: 200, height: 168)) // 8pt gap
        XCTAssertEqual(l.contentHeight, 294)
        XCTAssertEqual(l.panelSize, CGSize(width: 200, height: 294 + 8 + 28))
        XCTAssertFalse(l.scrolls)
    }

    func testExpandedScrollsWhenTallerThanTheScreen() {
        let l = CardStackLayout.expanded(sizes: Array(repeating: CGSize(width: 200, height: 160), count: 10), maxHeight: 700)
        XCTAssertTrue(l.scrolls)
        XCTAssertEqual(l.panelSize, CGSize(width: 200, height: 700))
        XCTAssertEqual(l.contentHeight, 10 * (160 + 18) + 9 * 8)
        XCTAssertEqual(l.frames.count, 10)
    }

    func testPanelSitsInTheBottomRightOfTheVisibleFrame() {
        let visible = CGRect(x: 1000, y: 80, width: 1200, height: 800) // AppKit coordinates, Dock below
        XCTAssertEqual(CardStackLayout.panelOrigin(size: CGSize(width: 212, height: 132), visibleFrame: visible),
                       CGPoint(x: 1000 + 1200 - 16 - 212, y: 80 + 16))
        XCTAssertEqual(CardStackLayout.maxExpandedHeight(visibleFrame: visible), 800 - 32)
    }
}

final class CaptureCardOutputTests: XCTestCase {
    private func make(action: OutputAction) -> (CaptureCoordinator, FakeClipboard, FakeFileSystem) {
        let clip = FakeClipboard(), fs = FakeFileSystem()
        let saver = ScreenshotSaver(fileSystem: fs, now: { Date(timeIntervalSince1970: 0) }, timeZone: TimeZone(identifier: "UTC")!)
        var s = Settings.defaults()
        s.saveDirectory = URL(fileURLWithPath: "/shots")
        s.outputAction = action
        return (CaptureCoordinator(engine: FakeEngine(), clipboard: clip, saver: saver, settings: { s }), clip, fs)
    }

    // DEC-1: every capture goes to the clipboard at once.
    func testCopyOnCapture() throws {
        let (c, clip, _) = make(action: .saveOnly)
        try c.copy(CapturedImage(image: makeSolidImage(width: 10, height: 10), scale: 2))
        XCTAssertEqual(clip.copied.count, 1)
        XCTAssertEqual(clip.scales, [2])
    }

    // DEC-5: the card's Save always saves, whatever "after Done" says, and leaves the clipboard alone.
    func testCardSaveIgnoresOutputActionAndClipboard() throws {
        let (c, clip, fs) = make(action: .copyOnly)
        let url = try c.save(CapturedImage(image: makeSolidImage(width: 10, height: 10), scale: 1))
        XCTAssertEqual(url.deletingLastPathComponent().path, "/shots")
        XCTAssertEqual(fs.files.count, 1)
        XCTAssertTrue(clip.copied.isEmpty)
    }

    // DEC-4: "save all and quit" keeps the annotations of cards whose editor is open.
    func testCardSaveRendersAnnotations() throws {
        let (c, _, fs) = make(action: .copyAndSave)
        let base = CapturedImage(image: makeSolidImage(width: 20, height: 20), scale: 1)
        let plain = try c.save(base)
        let rect = Annotation(tool: .rectangle, style: .default, points: [CGPoint(x: 2, y: 2), CGPoint(x: 15, y: 15)])
        let annotated = try c.save(base, annotations: [rect])
        XCTAssertNotEqual(plain, annotated)
        XCTAssertNotEqual(fs.files[plain.path], fs.files[annotated.path])
    }

    func testCardSaveFailureThrows() {
        let (c, _, fs) = make(action: .copyAndSave)
        fs.failWrites = true
        XCTAssertThrowsError(try c.save(CapturedImage(image: makeSolidImage(width: 10, height: 10), scale: 1)))
    }

    // DEC-1: closing the annotator no longer clears the clipboard.
    func testPreviewReleaseKeepsTheClipboard() throws {
        let (c, clip, _) = make(action: .copyAndSave)
        let preview = c.makePreviewClipboard(image: makeSolidImage(width: 10, height: 10), scale: 1)
        try preview.update(annotations: [])
        preview.release()
        XCTAssertEqual(clip.copied.count, 1)
        try preview.update(annotations: [Annotation(tool: .rectangle, style: .default, points: [.zero, CGPoint(x: 5, y: 5)])])
        XCTAssertEqual(clip.copied.count, 1, "no syncing after release")
    }

    // Review W3: with several editors open, each one knows whether the clipboard still holds *its* image.
    func testEachPreviewTracksItsOwnClipboardWrite() throws {
        let (c, _, _) = make(action: .copyAndSave)
        let a = c.makePreviewClipboard(image: makeSolidImage(width: 10, height: 10), scale: 1)
        let b = c.makePreviewClipboard(image: makeSolidImage(width: 12, height: 12), scale: 1)
        try a.update(annotations: [])
        XCTAssertTrue(a.ownsClipboard)
        try b.update(annotations: [])
        XCTAssertFalse(a.ownsClipboard, "another editor wrote after A")
        XCTAssertEqual(a.refreshStatus(), .replaced)
        XCTAssertEqual(b.refreshStatus(), .copied)
        try c.copy(CapturedImage(image: makeSolidImage(width: 8, height: 8), scale: 1)) // a new capture
        XCTAssertEqual(b.refreshStatus(), .replaced)
    }

    func testPreviewDoesNotOwnBeforeItsFirstCopy() {
        let (c, _, _) = make(action: .copyAndSave)
        XCTAssertFalse(c.makePreviewClipboard(image: makeSolidImage(width: 10, height: 10), scale: 1).ownsClipboard)
    }

    // Review W2: a non-RGB capture still gets a thumbnail (a nil result used to be retried forever).
    func testThumbnailOfAGrayImage() throws {
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 800, height: 400, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        let thumb = try XCTUnwrap(ImageThumbnail.make(try XCTUnwrap(ctx.makeImage()), maxPixels: 200))
        XCTAssertEqual(thumb.width, 200)
    }

    func testThumbnailIsDownscaled() throws {
        let thumb = try XCTUnwrap(ImageThumbnail.make(makeSolidImage(width: 1600, height: 1000), maxPixels: 400))
        XCTAssertEqual(thumb.width, 400)
        XCTAssertEqual(thumb.height, 250)
        let small = try XCTUnwrap(ImageThumbnail.make(makeSolidImage(width: 100, height: 50), maxPixels: 400))
        XCTAssertEqual(small.width, 100, "never upscaled")
    }
}

/// DEC-4: quitting with unhandled cards asks first.
final class QuitPromptTests: XCTestCase {
    func testNoPromptWithoutPendingCaptures() {
        XCTAssertNil(QuitPrompt.make(pending: 0))
    }

    func testPromptTextAndChoices() throws {
        let p = try XCTUnwrap(QuitPrompt.make(pending: 3))
        XCTAssertEqual(p.message, "還有 3 張截圖尚未處理")
        XCTAssertEqual(p.buttons, ["全部儲存後結束", "直接結束", "取消"])
        XCTAssertEqual(QuitPrompt.choice(forButtonIndex: 0), .saveAllAndQuit)
        XCTAssertEqual(QuitPrompt.choice(forButtonIndex: 1), .quit)
        XCTAssertEqual(QuitPrompt.choice(forButtonIndex: 2), .cancel)
        XCTAssertEqual(QuitPrompt.choice(forButtonIndex: 9), .cancel)
    }
}
