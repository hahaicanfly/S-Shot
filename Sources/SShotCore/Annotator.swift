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

/// Result of a mouse gesture on the annotation canvas.
public enum GestureOutcome: Equatable, Sendable {
    case none
    case add(Annotation)
    /// The canvas should show a text field here, then call `DrawingSession.textAnnotation`.
    case placeText(at: CGPoint)
    /// OCR region chosen (image pixels); tiny regions mean "whole image" (see `OCRText.region`).
    case recognizeText(CGRect)
}

/// Turns canvas mouse events (in image pixels) into annotations; holds the toolbar state.
public struct DrawingSession: Sendable {
    public var tool: AnnotationTool = .pen
    public var style: AnnotationStyle = .default
    public var textSize: TextSize = .medium
    public var redactEffect: RedactEffect = .mosaic
    /// While true, a drag selects an OCR region instead of drawing (FR-21).
    public var isSelectingText = false
    /// In-progress annotation for live preview.
    public private(set) var current: Annotation?
    /// In-progress OCR region for live preview.
    public private(set) var selection: CGRect?
    private var anchor: CGPoint?

    public init() {}

    public init(preferences p: AnnotationPreferences) {
        tool = p.tool; style = p.style; textSize = p.textSize; redactEffect = p.redactEffect
    }

    public var preferences: AnnotationPreferences {
        var p = AnnotationPreferences()
        p.tool = tool; p.style = style; p.textSize = textSize; p.redactEffect = redactEffect
        return p
    }

    public mutating func begin(at p: CGPoint, nextNumber: Int) -> GestureOutcome {
        anchor = p
        if isSelectingText {
            selection = CGRect(origin: p, size: .zero)
            return .none
        }
        switch tool {
        case .number:
            anchor = nil
            return .add(Annotation(tool: .number, style: style, points: [p], payload: .number(nextNumber)))
        case .text:
            anchor = nil
            return .placeText(at: p)
        case .redact:
            current = Annotation(tool: .redact, style: style, points: [p, p], payload: .redact(redactEffect))
        default:
            current = Annotation(tool: tool, style: style, points: [p, p])
        }
        return .none
    }

    public mutating func move(to p: CGPoint) {
        if isSelectingText, let anchor {
            selection = SelectionGeometry.normalizedRect(from: anchor, to: p)
            return
        }
        guard var a = current else { return }
        if a.tool == .pen || a.tool == .highlighter { a.points.append(p) } else { a.points = [a.points[0], p] }
        current = a
    }

    public mutating func end(at p: CGPoint) -> GestureOutcome {
        defer { anchor = nil }
        if isSelectingText, let anchor {
            isSelectingText = false
            selection = nil
            return .recognizeText(SelectionGeometry.normalizedRect(from: anchor, to: p))
        }
        guard current != nil else { return .none }
        move(to: p)
        let a = current!
        current = nil
        return Self.isMeaningful(a) ? .add(a) : .none
    }

    /// Leaves OCR selection mode, discarding any half-drawn region.
    public mutating func cancelSelection() {
        isSelectingText = false
        selection = nil
        anchor = nil
    }

    /// The annotation for text typed at `point`, or nil when the text is blank.
    public func textAnnotation(_ text: String, at point: CGPoint) -> Annotation? {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return Annotation(tool: .text, style: style, points: [point], payload: .text(text, textSize))
    }

    private static func isMeaningful(_ a: Annotation) -> Bool {
        guard let first = a.points.first, let last = a.points.last else { return false }
        switch a.tool {
        case .pen, .highlighter: return true
        case .redact: return SelectionGeometry.isValid(SelectionGeometry.normalizedRect(from: first, to: last))
        default: return first != last
        }
    }
}
