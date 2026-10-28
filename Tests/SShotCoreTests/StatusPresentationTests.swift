import XCTest
@testable import SShotCore

/// F-010 batch 1: annotator title/status bar, clipboard status, HUD content, status-bar menu.
final class StatusPresentationTests: XCTestCase {

    // MARK: Annotator title and zoom

    func testAnnotatorTitleShowsPixelSize() {
        XCTAssertEqual(AnnotatorStatus.title(pixelWidth: 1440, pixelHeight: 900), "S-Shot 標註 — 1440 × 900")
    }

    func testZoomPercentRounds() {
        XCTAssertEqual(Zoom.percentText(1), "100%")
        XCTAssertEqual(Zoom.percentText(0.6667), "67%")
        XCTAssertEqual(Zoom.percentText(2), "200%")
    }

    // MARK: Clipboard status

    func testClipboardStatusTextAndWarning() {
        XCTAssertEqual(ClipboardStatus.copied.text, "已複製到剪貼簿")
        XCTAssertEqual(ClipboardStatus.updated.text, "已更新(含標註)")
        XCTAssertEqual(ClipboardStatus.replaced.text, "剪貼簿已被其他內容取代")
        XCTAssertEqual(ClipboardStatus.failed.text, "複製到剪貼簿失敗")
        XCTAssertFalse(ClipboardStatus.copied.isWarning)
        XCTAssertFalse(ClipboardStatus.updated.isWarning)
        XCTAssertTrue(ClipboardStatus.replaced.isWarning)
        XCTAssertTrue(ClipboardStatus.failed.isWarning)
    }

    func testPreviewStatusFollowsCopiesAndAnnotations() throws {
        let clip = FakeClipboard()
        let preview = PreviewClipboard(image: makeSolidImage(width: 20, height: 20), scale: 1, clipboard: clip)
        XCTAssertNil(preview.status, "nothing copied yet")
        try preview.update(annotations: [])
        XCTAssertEqual(preview.status, .copied)
        let rect = Annotation(tool: .rectangle, style: .default, points: [CGPoint(x: 1, y: 1), CGPoint(x: 9, y: 9)])
        try preview.update(annotations: [rect])
        XCTAssertEqual(preview.status, .updated)
        try preview.update(annotations: []) // all annotations undone: the plain capture is on the clipboard again
        XCTAssertEqual(preview.status, .copied)
    }

    func testPreviewStatusDetectsReplacementAndRecovers() throws {
        let clip = FakeClipboard()
        let preview = PreviewClipboard(image: makeSolidImage(width: 20, height: 20), scale: 1, clipboard: clip)
        XCTAssertNil(preview.refreshStatus(), "no status before the first copy, even if not owned")
        try preview.update(annotations: [])
        XCTAssertEqual(preview.refreshStatus(), .copied)
        clip.owned = false // e.g. the user copied text elsewhere, or OCR wrote to the pasteboard
        XCTAssertEqual(preview.refreshStatus(), .replaced)
        XCTAssertEqual(preview.status, .replaced)
        let rect = Annotation(tool: .rectangle, style: .default, points: [CGPoint(x: 1, y: 1), CGPoint(x: 9, y: 9)])
        try preview.update(annotations: [rect]) // the next edit takes the clipboard back
        XCTAssertEqual(preview.refreshStatus(), .updated)
    }

    func testPreviewStatusReportsFailure() {
        let clip = FakeClipboard()
        clip.shouldFail = true
        let preview = PreviewClipboard(image: makeSolidImage(width: 20, height: 20), scale: 1, clipboard: clip)
        XCTAssertThrowsError(try preview.update(annotations: []))
        XCTAssertEqual(preview.status, .failed)
        XCTAssertEqual(preview.refreshStatus(), .failed, "a failed copy is not reported as replaced")
    }

    func testClipboardOwnershipDefaultsToTrue() {
        final class Minimal: Clipboard {
            func copy(_ image: CGImage, scale: CGFloat) throws {}
            func clear() {}
        }
        XCTAssertTrue(Minimal().ownsContents)
    }

    // MARK: HUD content

    func testHUDContentForSavedOutput() {
        let url = URL(fileURLWithPath: "/tmp/S-Shot/Shot 1.png")
        let c = HUDContent.output(OutputResult(savedURL: url, copied: true))
        XCTAssertEqual(c.kind, .success)
        XCTAssertEqual(c.message, "已複製並儲存")
        XCTAssertEqual(c.detail, "Shot 1.png")
        XCTAssertEqual(c.thumbnailURL, url)
    }

    func testHUDContentForCopyOnlyHasNoThumbnail() {
        let c = HUDContent.output(OutputResult(savedURL: nil, copied: true))
        XCTAssertEqual(c.kind, .success)
        XCTAssertEqual(c.message, "已複製到剪貼簿")
        XCTAssertNil(c.detail)
        XCTAssertNil(c.thumbnailURL)
    }

    func testHUDKindSymbols() {
        XCTAssertEqual(HUDKind.success.symbolName, "checkmark.circle.fill")
        XCTAssertEqual(HUDKind.failure.symbolName, "xmark.octagon.fill")
        XCTAssertEqual(HUDKind.info.symbolName, "info.circle.fill")
    }

    // MARK: Hotkey display and menu key equivalents

    func testHotkeyDisplayString() {
        XCTAssertEqual(Hotkey(keyCode: 21, modifiers: [.option, .shift]).displayString, "⌥⇧4")
        XCTAssertEqual(Hotkey(keyCode: 0, modifiers: [.control, .command]).displayString, "⌃⌘A")
        XCTAssertEqual(Hotkey(keyCode: 122, modifiers: [.command]).displayString, "⌘F1")
        XCTAssertEqual(Hotkey(keyCode: 200, modifiers: [.command]).displayString, "⌘Key200")
    }

    func testHotkeyMenuKeyEquivalent() {
        XCTAssertEqual(Hotkey(keyCode: 21, modifiers: [.option, .shift]).menuKeyEquivalent, "4")
        XCTAssertEqual(Hotkey(keyCode: 0, modifiers: [.command]).menuKeyEquivalent, "a", "letters are lowercase; shift comes from the mask")
        XCTAssertEqual(Hotkey(keyCode: 122, modifiers: [.command]).menuKeyEquivalent, "\u{F704}") // NSF1FunctionKey
        XCTAssertEqual(Hotkey(keyCode: 109, modifiers: [.command]).menuKeyEquivalent, "\u{F70D}") // NSF10FunctionKey
        XCTAssertNil(Hotkey(keyCode: 200, modifiers: [.command]).menuKeyEquivalent)
    }

    // MARK: Status-bar menu

    func testCaptureMenuItemsUseCurrentHotkeys() {
        let hotkeys: [CaptureMode: Hotkey] = [.region: Hotkey(keyCode: 21, modifiers: [.option, .shift])]
        let items = CaptureMenu.items(hotkeys: hotkeys)
        XCTAssertEqual(items.map(\.mode), [.region, .fullScreen, .window])
        XCTAssertEqual(items.map(\.title), ["區域截圖", "全螢幕截圖", "視窗截圖"])
        XCTAssertEqual(items.map(\.symbolName), ["rectangle.dashed", "display", "macwindow"])
        XCTAssertEqual(items[0].hotkey, hotkeys[.region])
        XCTAssertNil(items[1].hotkey)
        XCTAssertNil(items[2].hotkey)
    }

    func testDelayOptions() {
        XCTAssertEqual(CaptureMenu.delaySeconds, [3, 5, 10])
        XCTAssertEqual(CaptureMenu.defaultDelay, 3)
        XCTAssertEqual(CaptureMenu.delayLabel(5), "5 秒")
    }
}
