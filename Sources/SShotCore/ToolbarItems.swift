import Foundation
import CoreGraphics

// MARK: - Icon toolbar (FR-31)

/// Language of the annotation toolbar, which keeps its own zh/en pairs. By default it is the
/// language the rest of the app's text was looked up in (F-014 DEC-7), so the two never differ.
public enum ToolbarLanguage: Equatable, Sendable {
    case chinese, english

    public static func current() -> ToolbarLanguage { current(preferred: Bundle.module.preferredLocalizations) }

    public static func current(preferred: [String]) -> ToolbarLanguage {
        preferred.first?.lowercased().hasPrefix("zh") == true ? .chinese : .english
    }
}

/// One toolbar control: an SF Symbol plus a name in both languages and its key, if any.
public struct ToolbarItem: Equatable, Sendable {
    public let symbolName: String
    public let zh: String
    public let en: String
    public let shortcut: String?

    public init(symbolName: String, zh: String, en: String, shortcut: String? = nil) {
        self.symbolName = symbolName; self.zh = zh; self.en = en; self.shortcut = shortcut
    }

    public func title(_ language: ToolbarLanguage) -> String { language == .chinese ? zh : en }

    /// e.g. "橢圓 (E)" / "Ellipse (E)".
    public func tooltip(_ language: ToolbarLanguage) -> String {
        shortcut.map { "\(title(language)) (\($0))" } ?? title(language)
    }
}

/// What the annotation window's toolbar shows, in order. Tool shortcuts come from
/// `AnnotatorKeymap`, so a tooltip can never advertise a key that does something else.
public enum AnnotatorToolbar {
    /// Shown as separate segmented controls (F-010 A): freehand, shapes, marks, cleanup.
    public static let toolGroups: [[AnnotationTool]] = [[.pen, .highlighter], [.arrow, .rectangle, .ellipse],
                                                        [.number, .text], [.redact, .spotlight, .eraser]]

    private static let toolItems: [AnnotationTool: ToolbarItem] = Dictionary(uniqueKeysWithValues: [
        (AnnotationTool.pen, "scribble.variable", "畫筆", "Pen"),
        (.arrow, "arrow.up.right", "箭頭", "Arrow"),
        (.rectangle, "rectangle", "矩形", "Rectangle"),
        (.ellipse, "oval", "橢圓", "Ellipse"),
        (.highlighter, "highlighter", "螢光筆", "Highlighter"),
        (.number, "1.circle", "編號", "Number"),
        (.text, "textformat", "文字", "Text"),
        (.redact, "checkerboard.rectangle", "遮蔽", "Redact"),
        (.spotlight, "flashlight.on.fill", "聚光燈", "Spotlight"),
        (.eraser, "eraser", "橡皮擦", "Eraser"),
    ].map { tool, symbol, zh, en in
        (tool, ToolbarItem(symbolName: symbol, zh: zh, en: en, shortcut: AnnotatorKeymap.key(for: tool)))
    })

    public static let tools: [(tool: AnnotationTool, item: ToolbarItem)] =
        toolGroups.flatMap { $0 }.map { ($0, toolItems[$0]!) }

    public static func item(for tool: AnnotationTool) -> ToolbarItem {
        tools.first { $0.tool == tool }!.item
    }

    /// Drawn as lines of each thickness by the app; the symbol is the fallback.
    public static let lineWidths: [(width: CGFloat, item: ToolbarItem)] =
        AnnotationStyle.allowedLineWidths.enumerated().map { i, w in
            (w, ToolbarItem(symbolName: "lineweight", zh: "線寬 \(Int(w)) pt", en: "Line width \(Int(w)) pt", shortcut: "\(i + 1)"))
        }

    /// One symbol shown at three sizes by the app.
    public static let textSizes: [(size: TextSize, item: ToolbarItem)] = [
        (.small, ToolbarItem(symbolName: "textformat.size", zh: "小字", en: "Small text")),
        (.medium, ToolbarItem(symbolName: "textformat.size", zh: "中字", en: "Medium text")),
        (.large, ToolbarItem(symbolName: "textformat.size", zh: "大字", en: "Large text")),
    ]

    public static let redactEffects: [(effect: RedactEffect, item: ToolbarItem)] = [
        (.mosaic, ToolbarItem(symbolName: "square.grid.3x3.fill", zh: "馬賽克", en: "Mosaic")), // distinct from the redact tool
        (.blur, ToolbarItem(symbolName: "drop.halffull", zh: "模糊", en: "Blur")),
        (.solid, ToolbarItem(symbolName: "rectangle.fill", zh: "純色", en: "Solid")),
    ]

    /// Spoken names of the icon-only popups themselves (their items carry their own names).
    public static let lineWidthGroup = ToolbarItem(symbolName: "lineweight", zh: "線寬", en: "Line width")
    public static let textSizeGroup = ToolbarItem(symbolName: "textformat.size", zh: "字級", en: "Text size")
    public static let redactEffectGroup = ToolbarItem(symbolName: "square.grid.3x3.fill", zh: "遮蔽效果", en: "Redaction effect")

    public static let undo = ToolbarItem(symbolName: "arrow.uturn.backward", zh: "撤銷", en: "Undo", shortcut: "⌘Z")
    public static let redo = ToolbarItem(symbolName: "arrow.uturn.forward", zh: "重做", en: "Redo", shortcut: "⇧⌘Z")
    public static let invert = ToolbarItem(symbolName: "circle.lefthalf.filled", zh: "反相", en: "Invert Colors")
    public static let pin = ToolbarItem(symbolName: "pin", zh: "釘選到螢幕", en: "Pin to Screen")
    public static let ocr = ToolbarItem(symbolName: "text.viewfinder", zh: "擷取文字", en: "Copy Text (OCR)")
    public static let cancel = ToolbarItem(symbolName: "xmark", zh: "取消", en: "Cancel", shortcut: "Esc")
    public static let done = ToolbarItem(symbolName: "checkmark", zh: "完成", en: "Done", shortcut: "Enter")
    public static let customColor = ToolbarItem(symbolName: "plus", zh: "自訂顏色", en: "Custom Color")
}

// MARK: - Context options row (F-010 A)

public enum ToolOption: Hashable, Sendable {
    case color, lineWidth, textSize, redactEffect
}

/// What the row under the toolbar shows: whom the options apply to, which options, or a hint instead.
public struct OptionBarState: Equatable, Sendable {
    public let label: String
    public let options: [ToolOption]
    public let hint: String?
}

public enum OptionBar {
    public enum Mode: Sendable { case editing, selectingText, recognizingText }

    /// Options of the selected annotation when there is one, otherwise of the current tool.
    public static func state(tool: AnnotationTool, selected: AnnotationTool?, mode: Mode = .editing,
                             language: ToolbarLanguage) -> OptionBarState {
        let zh = language == .chinese
        let ocr = AnnotatorToolbar.ocr.title(language)
        switch mode {
        case .selectingText:
            return OptionBarState(label: ocr, options: [],
                                  hint: zh ? "拖曳框選範圍・Enter 辨識整張・Esc 取消" : "Drag to select · Enter for whole image · Esc to cancel")
        case .recognizingText:
            return OptionBarState(label: ocr, options: [], hint: zh ? "辨識中…" : "Recognizing…")
        case .editing:
            break
        }
        let kind = selected ?? tool
        let name = AnnotatorToolbar.item(for: kind).title(language)
        let label = selected == nil ? name : (zh ? "已選取:\(name)" : "Selected: \(name)")
        switch kind {
        case .text: return OptionBarState(label: label, options: [.color, .textSize], hint: nil)
        case .redact: return OptionBarState(label: label, options: [.redactEffect], hint: nil)
        case .spotlight: return OptionBarState(label: label, options: [], hint: nil)
        case .eraser: return OptionBarState(label: label, options: [], hint: zh ? "拖過標註即可擦除" : "Drag over annotations to erase")
        default: return OptionBarState(label: label, options: [.color, .lineWidth], hint: nil)
        }
    }

    /// The tool of the selected annotation; nil when nothing (or a stale index) is selected.
    public static func selectedKind(index: Int?, in annotations: [Annotation]) -> AnnotationTool? {
        index.flatMap { annotations.indices.contains($0) ? annotations[$0].tool : nil }
    }
}
