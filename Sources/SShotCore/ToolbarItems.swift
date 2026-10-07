import Foundation
import CoreGraphics

// MARK: - Icon toolbar (FR-31)

/// Language of toolbar tooltips: Chinese when the user's first preferred language is Chinese,
/// English otherwise. Only the annotation toolbar is localised this way.
public enum ToolbarLanguage: Equatable, Sendable {
    case chinese, english

    public static func current(preferred: [String] = Locale.preferredLanguages) -> ToolbarLanguage {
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
    public static let tools: [(tool: AnnotationTool, item: ToolbarItem)] = [
        (.pen, "scribble.variable", "畫筆", "Pen"),
        (.arrow, "arrow.up.right", "箭頭", "Arrow"),
        (.rectangle, "rectangle", "矩形", "Rectangle"),
        (.ellipse, "oval", "橢圓", "Ellipse"),
        (.highlighter, "highlighter", "螢光筆", "Highlighter"),
        (.number, "1.circle", "編號", "Number"),
        (.text, "textformat", "文字", "Text"),
        (.redact, "checkerboard.rectangle", "遮蔽", "Redact"),
        (.eraser, "eraser", "橡皮擦", "Eraser"),
    ].map { tool, symbol, zh, en in
        (tool, ToolbarItem(symbolName: symbol, zh: zh, en: en, shortcut: AnnotatorKeymap.key(for: tool)))
    }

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
    ]

    /// Spoken names of the icon-only popups themselves (their items carry their own names).
    public static let lineWidthGroup = ToolbarItem(symbolName: "lineweight", zh: "線寬", en: "Line width")
    public static let textSizeGroup = ToolbarItem(symbolName: "textformat.size", zh: "字級", en: "Text size")
    public static let redactEffectGroup = ToolbarItem(symbolName: "square.grid.3x3.fill", zh: "遮蔽效果", en: "Redaction effect")

    public static let undo = ToolbarItem(symbolName: "arrow.uturn.backward", zh: "撤銷", en: "Undo", shortcut: "⌘Z")
    public static let redo = ToolbarItem(symbolName: "arrow.uturn.forward", zh: "重做", en: "Redo", shortcut: "⇧⌘Z")
    public static let ocr = ToolbarItem(symbolName: "text.viewfinder", zh: "擷取文字", en: "Copy Text (OCR)")
    public static let cancel = ToolbarItem(symbolName: "xmark", zh: "取消", en: "Cancel", shortcut: "Esc")
    public static let done = ToolbarItem(symbolName: "checkmark", zh: "完成", en: "Done", shortcut: "Enter")
}
