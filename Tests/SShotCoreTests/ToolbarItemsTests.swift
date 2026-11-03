import XCTest
import CoreGraphics
@testable import SShotCore

// FR-31: icon toolbar — every control has a symbol and a tooltip in the system language.
final class ToolbarItemsTests: XCTestCase {
    func testLanguageFollowsTheFirstPreferredLanguage() {
        XCTAssertEqual(ToolbarLanguage.current(preferred: ["zh-Hant-TW", "en-US"]), .chinese)
        XCTAssertEqual(ToolbarLanguage.current(preferred: ["zh-Hans"]), .chinese)
        XCTAssertEqual(ToolbarLanguage.current(preferred: ["en-US", "zh-Hant"]), .english)
        XCTAssertEqual(ToolbarLanguage.current(preferred: ["ja-JP"]), .english)
        XCTAssertEqual(ToolbarLanguage.current(preferred: []), .english)
    }

    // F-010 A: tools are grouped (freehand / shapes / marks / cleanup); the flat order follows the groups.
    func testEveryToolHasOneItemInToolbarOrder() {
        XCTAssertEqual(AnnotatorToolbar.toolGroups, [[.pen, .highlighter], [.arrow, .rectangle, .ellipse],
                                                     [.number, .text], [.redact, .spotlight, .eraser]])
        XCTAssertEqual(AnnotatorToolbar.tools.map(\.tool), AnnotatorToolbar.toolGroups.flatMap { $0 })
        XCTAssertEqual(AnnotatorToolbar.tools.count, AnnotationTool.allCases.count)
        XCTAssertEqual(Set(AnnotatorToolbar.tools.map(\.tool)), Set(AnnotationTool.allCases))
    }

    func testToolShortcutsShownAreTheKeysThatActuallySelectTheTool() {
        for entry in AnnotatorToolbar.tools {
            let key = try? XCTUnwrap(entry.item.shortcut, "\(entry.tool) has no shortcut")
            XCTAssertEqual(AnnotatorKeymap.command(characters: (key ?? "").lowercased(), modifiers: [], keyCode: 0),
                           .tool(entry.tool), "\(entry.tool)")
        }
        for (i, entry) in AnnotatorToolbar.lineWidths.enumerated() {
            XCTAssertEqual(AnnotatorKeymap.command(characters: entry.item.shortcut ?? "", modifiers: [], keyCode: 0),
                           .lineWidth(entry.width), "line width \(i)")
        }
    }

    func testOptionListsMatchTheModel() {
        XCTAssertEqual(AnnotatorToolbar.lineWidths.map(\.width), AnnotationStyle.allowedLineWidths)
        XCTAssertEqual(AnnotatorToolbar.textSizes.map(\.size), TextSize.allCases)
        XCTAssertEqual(AnnotatorToolbar.redactEffects.map(\.effect), RedactEffect.allCases)
    }

    func testTooltipsAreLocalisedAndCarryTheShortcut() {
        let ellipse = AnnotatorToolbar.item(for: .ellipse)
        XCTAssertEqual(ellipse.tooltip(.chinese), "橢圓 (E)")
        XCTAssertEqual(ellipse.tooltip(.english), "Ellipse (E)")
        XCTAssertEqual(AnnotatorToolbar.undo.tooltip(.english), "Undo (⌘Z)")
        XCTAssertEqual(AnnotatorToolbar.ocr.tooltip(.chinese), "擷取文字")
        XCTAssertEqual(AnnotatorToolbar.done.title(.english), "Done")
    }

    func testEveryControlHasASymbolAndBothLanguages() {
        let all = AnnotatorToolbar.tools.map(\.item) + AnnotatorToolbar.lineWidths.map(\.item)
            + AnnotatorToolbar.textSizes.map(\.item) + AnnotatorToolbar.redactEffects.map(\.item)
            + [AnnotatorToolbar.undo, AnnotatorToolbar.redo, AnnotatorToolbar.ocr, AnnotatorToolbar.cancel, AnnotatorToolbar.done,
               AnnotatorToolbar.customColor]
        for item in all {
            XCTAssertFalse(item.symbolName.isEmpty, item.en)
            XCTAssertFalse(item.zh.isEmpty, item.en)
            XCTAssertFalse(item.en.isEmpty, item.zh)
        }
        XCTAssertEqual(Set(all.map(\.en)).count, all.count, "English titles are unique")
    }

    // Review (2286f60): icon-only popups need a spoken name; mosaic must not reuse the redact tool icon.
    func testPopupsHaveNamesAndRedactIconsAreDistinct() {
        XCTAssertEqual(AnnotatorToolbar.lineWidthGroup.title(.english), "Line width")
        XCTAssertEqual(AnnotatorToolbar.textSizeGroup.title(.chinese), "字級")
        XCTAssertEqual(AnnotatorToolbar.redactEffectGroup.title(.english), "Redaction effect")
        XCTAssertNotEqual(AnnotatorToolbar.redactEffects[0].item.symbolName, AnnotatorToolbar.item(for: .redact).symbolName)
    }
}
