import XCTest
import CoreGraphics
@testable import SShotCore

// FR-19 (+ FR-9, FR-10, FR-20): annotator key handling lives in Core, the window only forwards keys.
final class AnnotatorKeymapTests: XCTestCase {
    private func cmd(_ chars: String, _ mods: HotkeyModifiers = [], keyCode: UInt16 = 0) -> AnnotatorCommand? {
        AnnotatorKeymap.command(characters: chars, modifiers: mods, keyCode: keyCode)
    }

    func testToolLetters() {
        let expected: [String: AnnotationTool] = ["p": .pen, "a": .arrow, "r": .rectangle, "e": .ellipse,
                                                  "h": .highlighter, "t": .text, "m": .redact, "n": .number]
        for (key, tool) in expected {
            XCTAssertEqual(cmd(key), .tool(tool), key)
            XCTAssertEqual(cmd(key.uppercased()), .tool(tool), "caps lock / shift should not matter")
        }
    }

    func testLineWidthDigits() {
        XCTAssertEqual(cmd("1"), .lineWidth(2))
        XCTAssertEqual(cmd("2"), .lineWidth(4))
        XCTAssertEqual(cmd("3"), .lineWidth(8))
        XCTAssertNil(cmd("4"))
    }

    func testCommandShortcuts() {
        XCTAssertEqual(cmd("z", [.command]), .undo)
        XCTAssertEqual(cmd("z", [.command, .shift]), .redo)
        XCTAssertEqual(cmd("=", [.command]), .zoomIn)
        XCTAssertEqual(cmd("+", [.command, .shift]), .zoomIn)
        XCTAssertEqual(cmd("-", [.command]), .zoomOut)
        XCTAssertEqual(cmd("0", [.command]), .zoomToFit)
        XCTAssertEqual(cmd("", keyCode: 53), .cancel)
    }

    // FR-29: Delete / forward-delete remove the selected annotation; modified deletes are left alone.
    func testDeleteKeysDeleteTheSelection() {
        XCTAssertEqual(cmd("\u{7F}", keyCode: 51), .delete)
        XCTAssertEqual(cmd("\u{F728}", keyCode: 117), .delete)
        XCTAssertNil(cmd("\u{7F}", [.command], keyCode: 51))
        XCTAssertNil(cmd("\u{7F}", [.option], keyCode: 51))
    }

    func testModifiedLettersAreNotTools() {
        XCTAssertNil(cmd("p", [.command]))
        XCTAssertNil(cmd("p", [.option]))
        XCTAssertNil(cmd("p", [.control]))
        XCTAssertNil(cmd("q")) // unmapped letter ("x" became the eraser)
    }
}

// FR-20
final class ZoomTests: XCTestCase {
    func testStepsInAndOut() {
        XCTAssertEqual(Zoom.zoomIn(from: 1), 1.5)
        XCTAssertEqual(Zoom.zoomOut(from: 1), 0.75)
        XCTAssertEqual(Zoom.zoomIn(from: 1.2), 1.5, "off-step values snap to the next step")
        XCTAssertEqual(Zoom.zoomOut(from: 1.2), 1)
        XCTAssertEqual(Zoom.zoomIn(from: 8), 8)
        XCTAssertEqual(Zoom.zoomOut(from: 0.25), 0.25)
    }

    func testFitNeverEnlarges() {
        XCTAssertEqual(Zoom.fit(content: CGSize(width: 2000, height: 1000), in: CGSize(width: 1000, height: 800)), 0.5)
        XCTAssertEqual(Zoom.fit(content: CGSize(width: 200, height: 100), in: CGSize(width: 1000, height: 800)), 1)
        XCTAssertEqual(Zoom.fit(content: .zero, in: CGSize(width: 1000, height: 800)), 1)
    }
}

// FR-8: presets and remembered annotation style.
final class AnnotationPreferencesTests: XCTestCase {
    private func freshDefaults() -> UserDefaults {
        let name = "sshot.tests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    func testPresetsStartWithDefaultRed() {
        XCTAssertEqual(AnnotationStyle.presetColors.first, AnnotationStyle.default.color)
        XCTAssertGreaterThanOrEqual(AnnotationStyle.presetColors.count, 5)
    }

    func testDefaults() {
        let p = Settings.defaults().annotation
        XCTAssertEqual(p.tool, .pen)
        XCTAssertEqual(p.style, .default)
        XCTAssertEqual(p.textSize, .medium)
        XCTAssertEqual(p.redactEffect, .mosaic)
    }

    func testRoundTrip() {
        let store = SettingsStore(defaults: freshDefaults())
        var s = store.load()
        s.annotation.tool = .redact
        s.annotation.style = AnnotationStyle(color: AnnotationStyle.presetColors[2], lineWidth: 8)
        s.annotation.textSize = .large
        s.annotation.redactEffect = .blur
        store.save(s)
        XCTAssertEqual(store.load().annotation, s.annotation)
    }

    // Settings saved by v1 (no annotation field) must keep the user's other choices.
    func testLegacySettingsStillLoad() throws {
        struct LegacySettings: Codable { var format: ImageFormat; var saveDirectory: URL; var hotkeys: [CaptureMode: Hotkey] }
        let legacy = LegacySettings(format: .jpg, saveDirectory: URL(fileURLWithPath: "/tmp/old"),
                                    hotkeys: [.region: Hotkey(keyCode: 1, modifiers: [.control])])
        let d = freshDefaults()
        d.set(try JSONEncoder().encode(legacy), forKey: "sshot.settings.v1")
        let s = SettingsStore(defaults: d).load()
        XCTAssertEqual(s.format, .jpg)
        XCTAssertEqual(s.hotkeys, legacy.hotkeys)
        XCTAssertEqual(s.annotation, Settings.defaults().annotation)
        XCTAssertEqual(s.outputAction, .copyAndSave)
        XCTAssertFalse(s.skipAnnotation)
        XCTAssertFalse(s.includeWindowShadow)
    }

    func testEraserAsLastToolSurvivesARoundTrip() throws {
        var p = AnnotationPreferences()
        p.tool = .eraser
        let decoded = try JSONDecoder().decode(AnnotationPreferences.self, from: JSONEncoder().encode(p))
        XCTAssertEqual(decoded.tool, .eraser)
    }

    func testInvalidStoredLineWidthFallsBack() {
        var p = AnnotationPreferences()
        p.style.lineWidth = 5
        XCTAssertEqual(p.sanitized().style.lineWidth, 4)
    }
}
