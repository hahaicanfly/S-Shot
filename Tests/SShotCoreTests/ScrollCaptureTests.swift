import XCTest
import CoreGraphics
@testable import SShotCore

// FR-69 / FR-70 / FR-72: region, minimum size, hotkey conflicts, hotkey bookkeeping and the session.
final class ScrollCaptureTests: XCTestCase {
    private let left = DisplayInfo(id: 1, bounds: CGRect(x: 0, y: 0, width: 1440, height: 900), scale: 2)
    private let right = DisplayInfo(id: 2, bounds: CGRect(x: 1440, y: 0, width: 1920, height: 1080), scale: 1)

    // MARK: Region (FR-70)

    /// The size and placement a region screenshot of `rect` on one display would have.
    private func composed(_ rect: CGRect, on display: DisplayInfo) -> CapturedImage? {
        let ctx = CGContext(data: nil, width: Int(display.bounds.width * display.scale), height: Int(display.bounds.height * display.scale),
                            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return RegionComposer.compose(rect, displays: [display], images: [display.id: ctx.makeImage()!])
    }

    func testFR70_regionOnARetinaDisplayMatchesTheRegionScreenshot() throws {
        let rect = CGRect(x: 100.25, y: 50.7, width: 300.4, height: 200.1)
        let t = try XCTUnwrap(ScrollRegion.target(for: rect, in: [left, right]))
        let shot = try XCTUnwrap(composed(rect, on: left))
        XCTAssertEqual(t.displayID, 1)
        XCTAssertEqual(t.scale, 2)
        XCTAssertEqual(t.pixelWidth, shot.image.width)
        XCTAssertEqual(t.pixelHeight, shot.image.height)
        XCTAssertEqual(t.pixelRect, SelectionGeometry.pixelRect(for: rect, scale: 2))
        XCTAssertEqual(t.rect, CGRect(x: 100, y: 50.5, width: 301, height: 200.5), "snapped outward to the pixel grid")
        XCTAssertEqual(t.pixelWidth, 602, "not rounded to even")
        XCTAssertEqual(t.pixelHeight, 401)
    }

    func testFR70_regionOnA1xDisplayIsDisplayLocalInPixels() throws {
        let rect = CGRect(x: 1540.6, y: 100.2, width: 400.5, height: 299.3)
        let t = try XCTUnwrap(ScrollRegion.target(for: rect, in: [left, right]))
        let shot = try XCTUnwrap(composed(rect, on: right))
        XCTAssertEqual(t.displayID, 2)
        XCTAssertEqual(t.scale, 1)
        XCTAssertEqual(t.pixelRect, CGRect(x: 100, y: 100, width: 402, height: 300))
        XCTAssertEqual(t.pixelWidth, shot.image.width)
        XCTAssertEqual(t.pixelHeight, shot.image.height)
        XCTAssertEqual(t.rect, CGRect(x: 1540, y: 100, width: 402, height: 300))
    }

    func testFR70_crossDisplayRegionIsClippedToTheDisplayHoldingItsCentre() throws {
        let t = try XCTUnwrap(ScrollRegion.target(for: CGRect(x: 1300, y: 0, width: 400, height: 200), in: [left, right]))
        XCTAssertEqual(t.displayID, 2)
        XCTAssertEqual(t.rect, CGRect(x: 1440, y: 0, width: 260, height: 200))
        XCTAssertEqual(t.pixelRect, CGRect(x: 0, y: 0, width: 260, height: 200))
    }

    func testFR70_centreOffEveryDisplayFallsBackToLargestOverlap() throws {
        let t = try XCTUnwrap(ScrollRegion.target(for: CGRect(x: 1200, y: 800, width: 400, height: 400), in: [left, right]))
        XCTAssertEqual(t.displayID, 2) // 160 × 280 on the right vs 240 × 100 on the left
    }

    func testFR70_regionOutsideEveryDisplayOrTooThinIsRejected() {
        XCTAssertNil(ScrollRegion.target(for: CGRect(x: 5000, y: 0, width: 100, height: 100), in: [left, right]))
        XCTAssertNil(ScrollRegion.target(for: CGRect(x: 1438, y: 0, width: 3, height: 500), in: [left, right]))
    }

    func testFR70_minimumSizeForMatching() throws {
        let ok = try XCTUnwrap(ScrollRegion.target(for: CGRect(x: 10, y: 10, width: 32, height: 60), in: [left]))
        XCTAssertEqual(ok.pixelWidth, 64)
        XCTAssertEqual(ok.pixelHeight, 120)
        XCTAssertTrue(ScrollRegion.isLargeEnough(ok))
        let short = try XCTUnwrap(ScrollRegion.target(for: CGRect(x: 10, y: 10, width: 300, height: 59.5), in: [left]))
        XCTAssertFalse(ScrollRegion.isLargeEnough(short))
        let narrow = try XCTUnwrap(ScrollRegion.target(for: CGRect(x: 1500, y: 10, width: 63, height: 300), in: [right]))
        XCTAssertFalse(ScrollRegion.isLargeEnough(narrow))
    }

    // MARK: Settings (FR-69)

    private let scroll = Hotkey(keyCode: 1, modifiers: [.option, .shift]) // ⌥⇧S
    private let recording = Hotkey(keyCode: 23, modifiers: [.option, .shift])

    func testFR69_conflictsWithCaptureRecordingAndSystemShortcuts() {
        var s = Settings.defaults()
        XCTAssertNil(ScrollHotkeyConflicts.warning(in: s, recording: recording), "unassigned")
        s.scrollCaptureHotkey = scroll
        XCTAssertNil(ScrollHotkeyConflicts.warning(in: s, recording: recording))
        s.scrollCaptureHotkey = s.hotkeys[.region]
        XCTAssertEqual(ScrollHotkeyConflicts.warning(in: s, recording: recording), .duplicateCapture)
        s.scrollCaptureHotkey = recording
        XCTAssertEqual(ScrollHotkeyConflicts.warning(in: s, recording: recording), .duplicateRecording)
        XCTAssertNil(ScrollHotkeyConflicts.warning(in: s, recording: nil), "recording hotkey cleared")
        s.scrollCaptureHotkey = Hotkey(keyCode: 22, modifiers: [.command, .shift]) // ⌘⇧6
        XCTAssertEqual(ScrollHotkeyConflicts.warning(in: s, recording: recording), .systemShortcut)
        s.showsSystemShortcutWarnings = false
        XCTAssertNil(ScrollHotkeyConflicts.warning(in: s, recording: recording), "FR-53 switch")
        s.scrollCaptureHotkey = s.hotkeys[.fullScreen]
        XCTAssertEqual(ScrollHotkeyConflicts.warning(in: s, recording: recording), .duplicateCapture, "duplicates still warn")
    }

    func testFR69_captureAndRecordingRowsWarnAboutTheScrollHotkey() {
        var s = Settings.defaults()
        s.scrollCaptureHotkey = s.hotkeys[.region]
        XCTAssertEqual(HotkeyConflicts.warning(for: .region, in: s), .duplicatesScrollCapture)
        XCTAssertNil(HotkeyConflicts.warning(for: .fullScreen, in: s))
        s.hotkeys[.window] = s.hotkeys[.region]
        XCTAssertEqual(HotkeyConflicts.warning(for: .region, in: s), .duplicate, "a capture duplicate comes first")
        XCTAssertTrue(ScrollHotkeyConflicts.isScrollHotkey(s.hotkeys[.region], in: s))
        XCTAssertFalse(ScrollHotkeyConflicts.isScrollHotkey(recording, in: s))
        XCTAssertFalse(ScrollHotkeyConflicts.isScrollHotkey(nil, in: s))
        s.scrollCaptureHotkey = nil
        XCTAssertFalse(ScrollHotkeyConflicts.isScrollHotkey(nil, in: s), "nil never equals an unset hotkey")
    }

    // MARK: Hotkey bookkeeping (FR-70, DEC-2)

    private func capturing(_ book: ScrollHotkeyBook, _ session: inout ScrollCaptureSession) {
        XCTAssertEqual(session.toggle(), .beginSelection)
        book.sync(session.phase)
        XCTAssertTrue(session.selectionEnded(selected: true))
        book.sync(session.phase)
    }

    func testFR70_escapeIsRegisteredOnlyWhileCapturing() {
        let backend = FakeHotkeyBackend()
        let book = ScrollHotkeyBook(backend: backend)
        XCTAssertTrue(book.apply(scroll))
        XCTAssertEqual(backend.registered, [ScrollHotkeyBook.hotkeyID: scroll])
        var session = ScrollCaptureSession()
        XCTAssertEqual(session.toggle(), .beginSelection)
        book.sync(session.phase)
        XCTAssertNil(backend.registered[ScrollHotkeyBook.escapeID], "the overlay handles Esc while selecting")
        XCTAssertTrue(session.selectionEnded(selected: true))
        XCTAssertTrue(book.sync(session.phase))
        XCTAssertEqual(backend.registered[ScrollHotkeyBook.escapeID], ScrollHotkeyBook.escape)
        XCTAssertEqual(ScrollHotkeyBook.escape, Hotkey(keyCode: 53, modifiers: []))
        XCTAssertEqual(book.action(forID: ScrollHotkeyBook.escapeID), .cancel)
        XCTAssertEqual(book.action(forID: ScrollHotkeyBook.hotkeyID), .toggle)
        XCTAssertNil(book.action(forID: 1))
    }

    func testFR72_everyWayOutReleasesEscape() {
        for end in ScrollCaptureEnd.allCases {
            let backend = FakeHotkeyBackend()
            let book = ScrollHotkeyBook(backend: backend)
            book.apply(scroll)
            var session = ScrollCaptureSession()
            capturing(book, &session)
            if end == .completed || end == .reachedLimit { XCTAssertTrue(session.beginFinishing()) }
            session.end(end)
            book.sync(session.phase)
            XCTAssertEqual(session.phase, .idle, "\(end)")
            XCTAssertNil(backend.registered[ScrollHotkeyBook.escapeID], "\(end) leaves Esc registered")
            XCTAssertEqual(backend.registered[ScrollHotkeyBook.hotkeyID], scroll, "\(end) keeps the scroll hotkey")
            XCTAssertNil(book.action(forID: ScrollHotkeyBook.escapeID), "\(end)")
        }
    }

    func testFR70_cancelledSelectionNeverRegistersEscape() {
        let backend = FakeHotkeyBackend()
        let book = ScrollHotkeyBook(backend: backend)
        var session = ScrollCaptureSession()
        XCTAssertEqual(session.toggle(), .beginSelection)
        book.sync(session.phase)
        XCTAssertFalse(session.selectionEnded(selected: false))
        book.sync(session.phase)
        XCTAssertEqual(session.phase, .idle)
        XCTAssertTrue(backend.registered.isEmpty)
    }

    func testFR70_finishingReleasesEscape() {
        let backend = FakeHotkeyBackend()
        let book = ScrollHotkeyBook(backend: backend)
        var session = ScrollCaptureSession()
        capturing(book, &session)
        XCTAssertTrue(session.beginFinishing())
        book.sync(session.phase)
        XCTAssertNil(backend.registered[ScrollHotkeyBook.escapeID])
    }

    func testFR70_suspendAndResumeKeepBothInStep() {
        let backend = FakeHotkeyBackend()
        let book = ScrollHotkeyBook(backend: backend)
        book.apply(scroll)
        var session = ScrollCaptureSession()
        capturing(book, &session)
        book.suspend()
        XCTAssertTrue(backend.registered.isEmpty, "the shortcut recorder must be able to take Esc and our hotkey")
        book.sync(session.phase) // still capturing: nothing is registered while suspended
        XCTAssertTrue(backend.registered.isEmpty)
        XCTAssertTrue(book.resume())
        XCTAssertEqual(backend.registered, [ScrollHotkeyBook.hotkeyID: scroll, ScrollHotkeyBook.escapeID: ScrollHotkeyBook.escape])

        // Ended while suspended: Esc does not come back.
        book.suspend()
        session.end(.cancelled)
        book.sync(session.phase)
        XCTAssertTrue(book.resume())
        XCTAssertEqual(backend.registered, [ScrollHotkeyBook.hotkeyID: scroll])

        // Changed while suspended: registered on resume.
        book.suspend()
        let other = Hotkey(keyCode: 2, modifiers: [.control, .option])
        XCTAssertTrue(book.apply(other))
        XCTAssertTrue(backend.registered.isEmpty)
        XCTAssertTrue(book.resume())
        XCTAssertEqual(backend.registered, [ScrollHotkeyBook.hotkeyID: other])
        XCTAssertTrue(book.resume(), "resume without suspend does nothing")
    }

    func testFR69_registrationFailuresAreReported() {
        let backend = FakeHotkeyBackend()
        backend.taken = [scroll, ScrollHotkeyBook.escape]
        let book = ScrollHotkeyBook(backend: backend)
        XCTAssertFalse(book.apply(scroll))
        XCTAssertTrue(book.apply(nil), "clearing always works")
        XCTAssertFalse(book.apply(scroll))
        var session = ScrollCaptureSession()
        XCTAssertEqual(session.toggle(), .beginSelection)
        XCTAssertTrue(session.selectionEnded(selected: true))
        XCTAssertFalse(book.sync(session.phase), "Esc taken: Cancel in the panel still works")

        // A hotkey that worked before suspend but not after is news; one that never worked is not.
        let later = FakeHotkeyBackend()
        let book2 = ScrollHotkeyBook(backend: later)
        XCTAssertTrue(book2.apply(scroll))
        book2.suspend()
        later.taken = [scroll]
        XCTAssertFalse(book2.resume())
        book2.suspend()
        XCTAssertTrue(book2.resume(), "already reported")
    }

    func testFR69_clearingUnregisters() {
        let backend = FakeHotkeyBackend()
        let book = ScrollHotkeyBook(backend: backend)
        book.apply(scroll)
        book.apply(nil)
        XCTAssertTrue(backend.registered.isEmpty)
        XCTAssertNil(book.action(forID: ScrollHotkeyBook.hotkeyID))
    }

    // MARK: Session (FR-69, FR-70, FR-72)

    func testFR69_cannotStartWhileSomethingElseIsBusy() {
        var session = ScrollCaptureSession()
        XCTAssertEqual(session.toggle(othersBusy: true), .none)
        XCTAssertEqual(session.phase, .idle)
        XCTAssertEqual(session.toggle(othersBusy: false), .beginSelection)
    }

    func testFR69_busyWhileSelectingCapturingAndFinishing() {
        var session = ScrollCaptureSession()
        XCTAssertFalse(session.isBusy)
        _ = session.toggle()
        XCTAssertTrue(session.isBusy, "selecting blocks screenshots and recording")
        XCTAssertEqual(session.toggle(), .none, "the hotkey does nothing while selecting (as recording DEC-14)")
        XCTAssertEqual(session.phase, .selecting)
        XCTAssertTrue(session.selectionEnded(selected: true))
        XCTAssertTrue(session.isBusy)
        XCTAssertEqual(session.toggle(), .finish, "pressing it again while capturing finishes")
        XCTAssertTrue(session.beginFinishing())
        XCTAssertTrue(session.isBusy)
        XCTAssertEqual(session.toggle(), .none)
        XCTAssertFalse(session.beginFinishing())
        session.end(.completed)
        XCTAssertFalse(session.isBusy)
    }

    func testFR72_neverStuck() {
        for end in ScrollCaptureEnd.allCases {
            for phase in 0..<3 {
                var session = ScrollCaptureSession()
                _ = session.toggle()
                if phase >= 1 { _ = session.selectionEnded(selected: true) }
                if phase >= 2 { _ = session.beginFinishing() }
                session.end(end)
                XCTAssertEqual(session.phase, .idle, "\(end) from phase \(phase)")
                XCTAssertEqual(session.toggle(), .beginSelection, "\(end): a new capture can start")
            }
        }
    }

    func testFR72_selectionEndedOutsideSelectingIsIgnored() {
        var session = ScrollCaptureSession()
        XCTAssertFalse(session.selectionEnded(selected: true))
        XCTAssertEqual(session.phase, .idle)
    }

    func testFR72_limitsAreCentral() {
        XCTAssertEqual(ScrollCaptureLimits.maxHeight, 30_000)
        XCTAssertEqual(ScrollCaptureLimits.frameInterval, .milliseconds(50))
        XCTAssertEqual(ScrollRegion.minimumPixelWidth, 64)
        XCTAssertEqual(ScrollRegion.minimumPixelHeight, 120)
    }
}
