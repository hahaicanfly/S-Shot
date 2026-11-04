import XCTest
@testable import SShotCore

/// F-014: language, appearance and the system-shortcut warning switch.
final class AppPreferencesTests: XCTestCase {
    func testLanguageMapsToTheAppsOwnAppleLanguages() {
        XCTAssertNil(AppLanguage.system.appleLanguages)
        XCTAssertEqual(AppLanguage.traditionalChinese.appleLanguages, ["zh-Hant"])
        XCTAssertEqual(AppLanguage.english.appleLanguages, ["en"])
    }

    func testLanguageReadsBackFromAppleLanguages() {
        XCTAssertEqual(AppLanguage(appleLanguages: nil), .system)
        XCTAssertEqual(AppLanguage(appleLanguages: []), .system)
        XCTAssertEqual(AppLanguage(appleLanguages: ["zh-Hant"]), .traditionalChinese)
        XCTAssertEqual(AppLanguage(appleLanguages: ["zh-Hant-TW"]), .traditionalChinese)
        XCTAssertEqual(AppLanguage(appleLanguages: ["en"]), .english)
        XCTAssertEqual(AppLanguage(appleLanguages: ["en-GB"]), .english)
        // Set elsewhere (System Settings > Language & Region > Applications) to a language S-Shot lacks.
        XCTAssertEqual(AppLanguage(appleLanguages: ["ja"]), .system)
        for language in AppLanguage.allCases {
            XCTAssertEqual(AppLanguage(appleLanguages: language.appleLanguages), language)
        }
    }

    func testDefaultsFollowTheSystemAndShowWarnings() {
        let s = Settings.defaults()
        XCTAssertEqual(s.appearance, .system)
        XCTAssertTrue(s.showsSystemShortcutWarnings)
    }

    func testRoundTripKeepsAppearanceAndWarningSwitch() {
        let store = SettingsStore(defaults: scratchDefaults())
        var s = Settings.defaults()
        s.appearance = .dark
        s.showsSystemShortcutWarnings = false
        store.save(s)
        XCTAssertEqual(store.load(), s)
    }

    func testSettingsSavedBeforeF014TakeTheNewDefaults() throws {
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(Settings.defaults())) as? [String: Any])
        old["appearance"] = nil
        old["showsSystemShortcutWarnings"] = nil
        let decoded = try JSONDecoder().decode(Settings.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertEqual(decoded.appearance, .system)
        XCTAssertTrue(decoded.showsSystemShortcutWarnings)
    }

    func testSelectionDefaultsAndRoundTrip() {
        let s = Settings.defaults()
        XCTAssertTrue(s.snapsToEdges)
        XCTAssertEqual(s.lastSelectionPreset, .freeform)
        let store = SettingsStore(defaults: scratchDefaults())
        var t = s
        t.snapsToEdges = false
        t.lastSelectionPreset = .fixed(1920, 1080)
        store.save(t)
        XCTAssertEqual(store.load(), t)
    }

    /// F-017 rollback: data saved before (or by an older build without) the selection fields still loads.
    func testSettingsSavedBeforeF017TakeTheSelectionDefaults() throws {
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(Settings.defaults())) as? [String: Any])
        old["snapsToEdges"] = nil
        old["lastSelectionPreset"] = nil
        let decoded = try JSONDecoder().decode(Settings.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertTrue(decoded.snapsToEdges)
        XCTAssertEqual(decoded.lastSelectionPreset, .freeform)
    }

    func testDamagedPresetFallsBackToFreeform() throws {
        var obj = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(Settings.defaults())) as? [String: Any])
        obj["lastSelectionPreset"] = "garbage"
        XCTAssertEqual(try JSONDecoder().decode(Settings.self, from: JSONSerialization.data(withJSONObject: obj)).lastSelectionPreset, .freeform)
        obj["lastSelectionPreset"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(SelectionPreset.ratio(0, 9)))
        XCTAssertEqual(try JSONDecoder().decode(Settings.self, from: JSONSerialization.data(withJSONObject: obj)).lastSelectionPreset, .freeform)
    }

    func testCaptureWarnings() {
        var s = Settings.defaults()
        s.hotkeys = [.region: Hotkey(keyCode: 21, modifiers: [.command, .shift]),   // ⌘⇧4, the system's
                     .fullScreen: Hotkey(keyCode: 20, modifiers: [.option, .shift]),
                     .window: Hotkey(keyCode: 20, modifiers: [.option, .shift])]    // same as full screen
        XCTAssertEqual(HotkeyConflicts.warning(for: .region, in: s), .systemShortcut)
        XCTAssertEqual(HotkeyConflicts.warning(for: .fullScreen, in: s), .duplicate)
        XCTAssertEqual(HotkeyConflicts.warning(for: .window, in: s), .duplicate)

        s.showsSystemShortcutWarnings = false
        XCTAssertNil(HotkeyConflicts.warning(for: .region, in: s))
        XCTAssertEqual(HotkeyConflicts.warning(for: .fullScreen, in: s), .duplicate, "duplicates still warn")
    }

    func testDuplicateWinsOverSystemShortcut() {
        var s = Settings.defaults()
        let cmdShift3 = Hotkey(keyCode: 20, modifiers: [.command, .shift])
        s.hotkeys = [.region: cmdShift3, .fullScreen: cmdShift3]
        XCTAssertEqual(HotkeyConflicts.warning(for: .region, in: s), .duplicate)
        XCTAssertNil(HotkeyConflicts.warning(for: .window, in: s), "unassigned")
    }

    // F-021 (FR-69): the scroll capture hotkey is optional and unset by default.
    func testScrollCaptureHotkeyDefaultsToUnsetAndRoundTrips() {
        XCTAssertNil(Settings.defaults().scrollCaptureHotkey)
        let store = SettingsStore(defaults: scratchDefaults())
        var s = Settings.defaults()
        s.scrollCaptureHotkey = Hotkey(keyCode: 1, modifiers: [.control, .shift])
        store.save(s)
        XCTAssertEqual(store.load(), s)
        s.scrollCaptureHotkey = nil
        store.save(s)
        XCTAssertNil(store.load().scrollCaptureHotkey)
    }

    func testSettingsSavedBeforeF021HaveNoScrollCaptureHotkey() throws {
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(Settings.defaults())) as? [String: Any])
        old["scrollCaptureHotkey"] = nil
        let decoded = try JSONDecoder().decode(Settings.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertNil(decoded.scrollCaptureHotkey)
        XCTAssertEqual(decoded.hotkeys, Settings.defaults().hotkeys)
        old["scrollCaptureHotkey"] = "garbage"
        XCTAssertNil(try JSONDecoder().decode(Settings.self, from: JSONSerialization.data(withJSONObject: old)).scrollCaptureHotkey)
    }
}
