import Foundation
import CoreGraphics

/// What a key press in the annotation window means (FR-9, FR-10, FR-19, FR-20, FR-29).
public enum AnnotatorCommand: Equatable, Sendable {
    case tool(AnnotationTool)
    case lineWidth(CGFloat)
    case undo, redo, zoomIn, zoomOut, zoomToFit, cancel, delete
}

public enum AnnotatorKeymap {
    private static let tools: [String: AnnotationTool] = [
        "p": .pen, "a": .arrow, "r": .rectangle, "e": .ellipse,
        "h": .highlighter, "t": .text, "m": .redact, "n": .number, "x": .eraser, "s": .spotlight,
    ]
    private static let escapeKeyCode: UInt16 = 53
    /// Backspace and forward delete.
    private static let deleteKeyCodes: Set<UInt16> = [51, 117]

    /// The single-letter key that selects `tool`, uppercased for display (FR-31 tooltips).
    public static func key(for tool: AnnotationTool) -> String? {
        tools.first { $0.value == tool }?.key.uppercased()
    }

    /// `characters` is the event's charactersIgnoringModifiers. Returns nil for keys the window should not handle.
    public static func command(characters: String, modifiers: HotkeyModifiers, keyCode: UInt16) -> AnnotatorCommand? {
        if keyCode == escapeKeyCode { return .cancel }
        if deleteKeyCodes.contains(keyCode) { return modifiers.isEmpty ? .delete : nil }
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

    /// e.g. "67%" for the annotator's status bar.
    public static func percentText(_ magnification: CGFloat) -> String {
        "\(Int((magnification * 100).rounded()))%"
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
    /// An existing annotation was moved, resized, restyled or re-edited (FR-29).
    case replace(Int, Annotation)
    case remove(Int)
    /// Annotations swept by the eraser, ascending; applied as one undo step.
    case removeAll([Int])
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
    /// Backing scale of the image; sizes grab distances (FR-29).
    public var scale: CGFloat = 1
    /// The annotation picked for editing (FR-29); new annotations are not auto-selected (F-009 DEC-3).
    public private(set) var selectedIndex: Int?
    /// Live preview of the annotation being moved or resized; the canvas hides `editingIndex` meanwhile.
    public private(set) var editPreview: Annotation?
    public var editingIndex: Int? { editPreview == nil ? nil : edit?.index }
    /// Indices the eraser has touched during the current drag; the canvas hides them meanwhile.
    public private(set) var erasing: Set<Int> = []
    private var anchor: CGPoint?
    private var edit: Edit?
    private var eraser: (annotations: [Annotation], last: CGPoint)?

    private struct Edit {
        enum Kind { case move(from: CGPoint), handle(AnnotationHandle) }
        let index: Int
        let original: Annotation
        let kind: Kind
    }

    public init() {}

    public init(preferences p: AnnotationPreferences) {
        tool = p.tool; style = p.style; textSize = p.textSize; redactEffect = p.redactEffect
    }

    public var preferences: AnnotationPreferences {
        var p = AnnotationPreferences()
        p.tool = tool; p.style = style; p.textSize = textSize; p.redactEffect = redactEffect
        return p
    }

    /// Pressing on an existing annotation edits it (priority: a handle of the selection, the
    /// selection itself, the topmost hit); anywhere else draws with the current tool (F-009 DEC-3).
    public mutating func begin(at p: CGPoint, nextNumber: Int, annotations: [Annotation] = []) -> GestureOutcome {
        anchor = p
        if isSelectingText {
            selection = CGRect(origin: p, size: .zero)
            return .none
        }
        if tool == .eraser {
            anchor = nil
            selectedIndex = nil
            eraser = (annotations, p)
            erasing = []
            sweepEraser(to: p)
            return .none
        }
        if let i = selectedIndex, annotations.indices.contains(i) {
            if let h = AnnotationGeometry.handle(of: annotations[i], at: p, scale: scale) {
                return startEdit(i, annotations[i], .handle(h))
            }
            if AnnotationGeometry.hits(annotations[i], at: p, scale: scale) {
                return startEdit(i, annotations[i], .move(from: p))
            }
        }
        if let i = AnnotationGeometry.topmost(in: annotations, at: p, scale: scale) {
            selectedIndex = i
            return startEdit(i, annotations[i], .move(from: p))
        }
        selectedIndex = nil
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

    /// Adds every annotation hit between the last eraser point and `p`, sampled finely enough
    /// that a fast drag does not jump over thin strokes.
    private mutating func sweepEraser(to p: CGPoint) {
        guard let (annotations, last) = eraser else { return }
        let step = max(1, 3 * scale)
        let samples = max(1, Int((hypot(p.x - last.x, p.y - last.y) / step).rounded(.up)))
        for k in 0...samples {
            let t = CGFloat(k) / CGFloat(samples)
            let q = CGPoint(x: last.x + (p.x - last.x) * t, y: last.y + (p.y - last.y) * t)
            for i in annotations.indices where !erasing.contains(i) && AnnotationGeometry.hits(annotations[i], at: q, scale: scale) {
                erasing.insert(i)
            }
        }
        eraser = (annotations, p)
    }

    private mutating func startEdit(_ index: Int, _ a: Annotation, _ kind: Edit.Kind) -> GestureOutcome {
        anchor = nil
        edit = Edit(index: index, original: a, kind: kind)
        return .none
    }

    public mutating func move(to p: CGPoint) {
        if eraser != nil { return sweepEraser(to: p) }
        if let edit {
            switch edit.kind {
            case .move(let from):
                guard editPreview != nil || p != from else { return } // a click only selects
                editPreview = AnnotationGeometry.translated(edit.original, by: CGVector(dx: p.x - from.x, dy: p.y - from.y))
            case .handle(let h):
                editPreview = AnnotationGeometry.resized(edit.original, handle: h, to: p)
            }
            return
        }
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
        if eraser != nil {
            sweepEraser(to: p)
            defer { eraser = nil; erasing = [] }
            return erasing.isEmpty ? .none : .removeAll(erasing.sorted())
        }
        if let e = edit {
            move(to: p)
            defer { edit = nil; editPreview = nil }
            guard let a = editPreview, a != e.original, Self.isMeaningful(a) else { return .none }
            return .replace(e.index, a)
        }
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

    /// Call after the document changes outside a gesture (undo/redo): the same index may now name a
    /// different annotation, so the selection and any drag in progress are dropped.
    public mutating func documentDidChange() {
        eraser = nil
        erasing = []
        selectedIndex = nil
        edit = nil
        editPreview = nil
    }

    /// Picking a tool means "draw next", so the selection is dropped.
    public mutating func selectTool(_ t: AnnotationTool) {
        tool = t
        selectedIndex = nil
    }

    /// Drops the selection; false when there was none (so Esc can fall through to closing).
    @discardableResult
    public mutating func clearSelection() -> Bool {
        defer { selectedIndex = nil }
        return selectedIndex != nil
    }

    public mutating func deleteSelection() -> GestureOutcome {
        guard let i = selectedIndex else { return .none }
        selectedIndex = nil
        return .remove(i)
    }

    /// Makes `change` the default for new annotations and applies it to the selection, if it fits.
    public mutating func apply(_ change: StyleChange, annotations: [Annotation]) -> GestureOutcome {
        switch change {
        case .color(let c): style.color = c
        case .lineWidth(let w): style.lineWidth = w
        case .textSize(let s): textSize = s
        case .redactEffect(let e): redactEffect = e
        }
        guard let i = selectedIndex, annotations.indices.contains(i),
              let a = AnnotationGeometry.restyled(annotations[i], change) else { return .none }
        return .replace(i, a)
    }

    public func hover(at p: CGPoint, annotations: [Annotation]) -> HoverTarget {
        if tool == .eraser {
            return AnnotationGeometry.topmost(in: annotations, at: p, scale: scale) == nil ? .none : .erase
        }
        if let i = selectedIndex, annotations.indices.contains(i),
           let h = AnnotationGeometry.handle(of: annotations[i], at: p, scale: scale) { return .handle(h) }
        return AnnotationGeometry.topmost(in: annotations, at: p, scale: scale) == nil ? .none : .body
    }

    /// Index of the text annotation a double-click at `p` should re-open, if the topmost hit is text.
    public func textEditTarget(at p: CGPoint, annotations: [Annotation]) -> Int? {
        guard let i = AnnotationGeometry.topmost(in: annotations, at: p, scale: scale),
              annotations[i].tool == .text else { return nil }
        return i
    }

    /// Result of re-editing text annotation `index`: replaced, removed when blank, or nothing when unchanged.
    public func editedText(_ text: String, replacing index: Int, in annotations: [Annotation]) -> GestureOutcome {
        guard annotations.indices.contains(index), case .text(let old, let size) = annotations[index].payload else { return .none }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .remove(index) }
        guard text != old else { return .none }
        var a = annotations[index]
        a.payload = .text(text, size)
        return .replace(index, a)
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
        case .number, .text: return true // a single point by design (manual #42: moves were dropped)
        case .eraser: return false
        case .redact, .spotlight: return SelectionGeometry.isValid(SelectionGeometry.normalizedRect(from: first, to: last))
        default: return first != last
        }
    }
}
