import XCTest
import CoreGraphics
import SShotCore
@testable import SShotRecordCore

/// F-013 v2: recording / GIF settings, stored apart from the screenshot settings (DEC-15/16).
final class RecordingSettingsTests: XCTestCase {
    /// Same in-memory stand-in as SShotCoreTests' ScratchDefaults (test targets cannot share files).
    private final class MemoryDefaults: UserDefaults, @unchecked Sendable {
        private var storage: [String: Any] = [:]
        init() { super.init(suiteName: nil)! }
        override func object(forKey key: String) -> Any? { storage[key] }
        override func data(forKey key: String) -> Data? { storage[key] as? Data }
        override func set(_ value: Any?, forKey key: String) { storage[key] = value }
        override func removeObject(forKey key: String) { storage[key] = nil }
    }

    private let optionShift5 = Hotkey(keyCode: 23, modifiers: [.option, .shift])

    // MARK: Defaults keep the pre-settings behaviour (DEC-16)

    func testDefaults() {
        let s = RecordingSettings()
        XCTAssertEqual(s.hotkey, optionShift5)
        XCTAssertTrue(s.showsCursor)
        XCTAssertFalse(s.showsClicks)
        XCTAssertEqual(s.frameRate, .fps60)
        XCTAssertTrue(s.showsFrame)
        XCTAssertEqual(s.gifRate, .fps10)
        XCTAssertEqual(s.gifScale, .oneX)
        XCTAssertTrue(s.gifLoops)
    }

    // MARK: Store

    func testEmptyStoreGivesDefaults() {
        XCTAssertEqual(RecordingSettingsStore(defaults: MemoryDefaults()).load(), RecordingSettings())
    }

    func testRoundTrip() {
        let store = RecordingSettingsStore(defaults: MemoryDefaults())
        var s = RecordingSettings()
        s.hotkey = Hotkey(keyCode: 15, modifiers: [.command, .option])
        s.showsCursor = false
        s.showsClicks = true
        s.frameRate = .fps30
        s.showsFrame = false
        s.gifRate = .fps50
        s.gifScale = .twoX
        s.gifLoops = false
        store.save(s)
        XCTAssertEqual(store.load(), s)
    }

    /// A cleared hotkey must stay cleared, not come back as ⌥⇧5.
    func testClearedHotkeyStaysCleared() {
        let store = RecordingSettingsStore(defaults: MemoryDefaults())
        var s = RecordingSettings()
        s.hotkey = nil
        store.save(s)
        XCTAssertNil(store.load().hotkey)
    }

    func testMissingFieldsTakeDefaults() throws {
        let defaults = MemoryDefaults()
        defaults.set(Data(#"{"showsClicks":true}"#.utf8), forKey: RecordingSettingsStore.key)
        let s = RecordingSettingsStore(defaults: defaults).load()
        XCTAssertTrue(s.showsClicks)
        XCTAssertEqual(s.hotkey, optionShift5)
        XCTAssertEqual(s.frameRate, .fps60)
    }

    func testCorruptDataGivesDefaults() {
        let defaults = MemoryDefaults()
        defaults.set(Data("not json".utf8), forKey: RecordingSettingsStore.key)
        XCTAssertEqual(RecordingSettingsStore(defaults: defaults).load(), RecordingSettings())
    }

    func testKeptApartFromScreenshotSettings() {
        XCTAssertEqual(RecordingSettingsStore.key, "sshot.recording.v1")
    }

    // MARK: Options

    func testFrameRates() {
        XCTAssertEqual(RecordingFrameRate.allCases.map(\.rawValue), [30, 60])
        XCTAssertEqual(RecordingFrameRate.allCases.map(\.title), ["30", "60"])
    }

    /// 2x = the recorded pixels on Retina; never upscaled on a 1x display.
    func testGIFScaleDivisor() {
        XCTAssertEqual(GIFScale.allCases.map(\.title), ["1x", "2x"])
        XCTAssertEqual(GIFScale.oneX.divisor(forRecordingScale: 2), 2)
        XCTAssertEqual(GIFScale.twoX.divisor(forRecordingScale: 2), 1)
        XCTAssertEqual(GIFScale.oneX.divisor(forRecordingScale: 1), 1)
        XCTAssertEqual(GIFScale.twoX.divisor(forRecordingScale: 1), 1)
    }

    // MARK: Hotkey conflicts

    func testRecordingHotkeyWarnings() {
        let captures: [CaptureMode: Hotkey] = [.region: Hotkey(keyCode: 21, modifiers: [.option, .shift])]
        XCTAssertNil(RecordingHotkeyConflicts.warning(recording: optionShift5, captures: captures))
        XCTAssertNil(RecordingHotkeyConflicts.warning(recording: nil, captures: captures))
        XCTAssertEqual(RecordingHotkeyConflicts.warning(recording: Hotkey(keyCode: 21, modifiers: [.option, .shift]), captures: captures),
                       "與截圖快捷鍵重複")
        XCTAssertEqual(RecordingHotkeyConflicts.warning(recording: Hotkey(keyCode: 23, modifiers: [.command, .shift]), captures: [:]),
                       "可能與 macOS 系統截圖快捷鍵衝突")
    }

    func testSystemShortcutWarningCanBeTurnedOff() {
        let cmdShift5 = Hotkey(keyCode: 23, modifiers: [.command, .shift])
        XCTAssertNil(RecordingHotkeyConflicts.warning(recording: cmdShift5, captures: [:], showsSystemWarnings: false))
        let optionShift4 = Hotkey(keyCode: 21, modifiers: [.option, .shift])
        XCTAssertEqual(RecordingHotkeyConflicts.warning(recording: optionShift4, captures: [.region: optionShift4],
                                                        showsSystemWarnings: false),
                       "與截圖快捷鍵重複", "duplicates still warn")
    }

    func testCaptureRowWarnsWhenItTakesTheRecordingHotkey() {
        XCTAssertEqual(RecordingHotkeyConflicts.captureWarning(optionShift5, recording: optionShift5), "與螢幕錄影快捷鍵重複")
        XCTAssertNil(RecordingHotkeyConflicts.captureWarning(optionShift5, recording: nil))
        XCTAssertNil(RecordingHotkeyConflicts.captureWarning(nil, recording: optionShift5))
        XCTAssertNil(RecordingHotkeyConflicts.captureWarning(Hotkey(keyCode: 21, modifiers: [.option, .shift]), recording: optionShift5))
    }
}
