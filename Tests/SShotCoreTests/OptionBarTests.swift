import XCTest
@testable import SShotCore

/// F-010 A: the context options row under the toolbar.
final class OptionBarTests: XCTestCase {
    private let rect = Annotation(tool: .rectangle, style: .default, points: [CGPoint(x: 1, y: 1), CGPoint(x: 9, y: 9)])

    func testOptionsFollowTheCurrentTool() {
        for tool: AnnotationTool in [.pen, .highlighter, .arrow, .rectangle, .ellipse, .number] {
            let s = OptionBar.state(tool: tool, selected: nil, language: .chinese)
            XCTAssertEqual(s.options, [.color, .lineWidth], "\(tool)")
            XCTAssertNil(s.hint, "\(tool)")
            XCTAssertEqual(s.label, AnnotatorToolbar.item(for: tool).zh)
        }
        XCTAssertEqual(OptionBar.state(tool: .text, selected: nil, language: .chinese).options, [.color, .textSize])
        XCTAssertEqual(OptionBar.state(tool: .redact, selected: nil, language: .chinese).options, [.redactEffect],
                       "redaction has no colour")
    }

    func testEraserShowsAHintInsteadOfOptions() {
        let s = OptionBar.state(tool: .eraser, selected: nil, language: .chinese)
        XCTAssertEqual(s.options, [])
        XCTAssertEqual(s.label, "橡皮擦")
        XCTAssertEqual(s.hint, "拖過標註即可擦除")
        XCTAssertEqual(OptionBar.state(tool: .eraser, selected: nil, language: .english).hint, "Drag over annotations to erase")
    }

    func testSelectionWinsOverTheTool() {
        let s = OptionBar.state(tool: .text, selected: .rectangle, language: .chinese)
        XCTAssertEqual(s.label, "已選取:矩形")
        XCTAssertEqual(s.options, [.color, .lineWidth])
        XCTAssertEqual(OptionBar.state(tool: .pen, selected: .redact, language: .english).label, "Selected: Redact")
        XCTAssertEqual(OptionBar.state(tool: .pen, selected: .redact, language: .english).options, [.redactEffect])
    }

    func testTextRecognitionModes() {
        let selecting = OptionBar.state(tool: .pen, selected: nil, mode: .selectingText, language: .chinese)
        XCTAssertEqual(selecting.label, "擷取文字")
        XCTAssertEqual(selecting.options, [])
        XCTAssertEqual(selecting.hint, "拖曳框選範圍・Enter 辨識整張・Esc 取消")
        let recognizing = OptionBar.state(tool: .pen, selected: .rectangle, mode: .recognizingText, language: .english)
        XCTAssertEqual(recognizing.label, "Copy Text (OCR)")
        XCTAssertEqual(recognizing.options, [])
        XCTAssertEqual(recognizing.hint, "Recognizing…")
    }

    func testSelectedAnnotationKindIgnoresStaleIndex() {
        XCTAssertEqual(OptionBar.selectedKind(index: 0, in: [rect]), .rectangle)
        XCTAssertNil(OptionBar.selectedKind(index: 3, in: [rect]))
        XCTAssertNil(OptionBar.selectedKind(index: nil, in: [rect]))
    }

    func testSwatchMatchesOnlyPresetColours() {
        XCTAssertEqual(AnnotationStyle.presetIndex(of: AnnotationStyle.presetColors[4]), 4)
        XCTAssertNil(AnnotationStyle.presetIndex(of: RGBAColor(red: 0.3, green: 0.3, blue: 0.3, alpha: 1)))
    }

    func testCustomColourItem() {
        XCTAssertEqual(AnnotatorToolbar.customColor.symbolName, "plus")
        XCTAssertEqual(AnnotatorToolbar.customColor.title(.chinese), "自訂顏色")
    }
}
