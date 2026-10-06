import Foundation
import CoreGraphics

/// What a key press in the annotation window means (FR-9, FR-10, FR-19, FR-20).
public enum AnnotatorCommand: Equatable, Sendable {
    case tool(AnnotationTool)
    case lineWidth(CGFloat)
    case undo, redo, zoomIn, zoomOut, zoomToFit, cancel
}

public enum AnnotatorKeymap {
    private static let tools: [String: AnnotationTool] = [
        "p": .pen, "a": .arrow, "r": .rectangle, "e": .ellipse,
        "h": .highlighter, "t": .text, "m": .redact, "n": .number,
    ]
    private static let escapeKeyCode: UInt16 = 53

    /// `characters` is the event's charactersIgnoringModifiers. Returns nil for keys the window should not handle.
    public static func command(characters: String, modifiers: HotkeyModifiers, keyCode: UInt16) -> AnnotatorCommand? {
        if keyCode == escapeKeyCode { return .cancel }
        let key = characters.lowercased()
        if modifiers.contains(.command) {
            guard !modifiers.contains(.option), !modifiers.contains(.control) else { return nil }
            switch key {
            case "z": return modifiers.contains(.shift) ? .redo : .undo
            case "=", "+": return .zoomIn
            case "-": return .zoomOut
            case "0": return .zoomToFit
            default: return nil
            }
        }
        guard modifiers.subtracting(.shift).isEmpty else { return nil }
        if let tool = tools[key] { return .tool(tool) }
        if let digit = Int(key), (1...AnnotationStyle.allowedLineWidths.count).contains(digit) {
            return .lineWidth(AnnotationStyle.allowedLineWidths[digit - 1])
        }
        return nil
    }
}

/// Annotation-window magnification steps (FR-20).
public enum Zoom {
    public static let steps: [CGFloat] = [0.25, 0.5, 0.75, 1, 1.5, 2, 3, 4, 6, 8]

    public static func zoomIn(from current: CGFloat) -> CGFloat {
        steps.first { $0 > current + 0.001 } ?? steps.last!
    }

    public static func zoomOut(from current: CGFloat) -> CGFloat {
        steps.last { $0 < current - 0.001 } ?? steps.first!
    }

    /// Largest magnification (≤ 1) at which `content` fits inside `viewport`.
    public static func fit(content: CGSize, in viewport: CGSize) -> CGFloat {
        guard content.width > 0, content.height > 0 else { return 1 }
        return min(1, viewport.width / content.width, viewport.height / content.height)
    }
}
