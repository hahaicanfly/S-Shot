import Foundation
import CoreGraphics

// MARK: - Editing placed annotations (FR-29)

/// A draggable control point: a corner of a box-shaped annotation (0 top-left, 1 top-right,
/// 2 bottom-right, 3 bottom-left) or an end of an arrow.
public enum AnnotationHandle: Equatable, Sendable {
    case corner(Int)
    case start, end
}

public struct HandlePoint: Equatable, Sendable {
    public var handle: AnnotationHandle
    public var point: CGPoint
}

/// What the pointer is over, for cursor feedback.
public enum HoverTarget: Equatable, Sendable {
    case none, body
    /// The eraser is over something it would remove.
    case erase
    case handle(AnnotationHandle)
}

/// A toolbar change that can be applied to the selected annotation.
public enum StyleChange: Equatable, Sendable {
    case color(RGBAColor)
    case lineWidth(CGFloat)
    case textSize(TextSize)
    case redactEffect(RedactEffect)
}

/// Hit testing, control points and transforms, all in image pixels (top-left origin).
public enum AnnotationGeometry {
    /// Grab distance from a stroke, in pixels: at least 6 points, wider for thick lines.
    static func tolerance(_ a: Annotation, scale: CGFloat) -> CGFloat {
        let half = a.tool == .highlighter ? a.style.lineWidth * AnnotationRenderer.highlighterWidthFactor / 2 : a.style.lineWidth / 2
        return max(6, half + 4) * scale
    }

    /// Radius around a control point that grabs it, in pixels.
    public static func handleRadius(scale: CGFloat) -> CGFloat { 6 * scale }

    /// F-009 DEC-2: rectangles and ellipses are grabbed by their outline only, so their interior
    /// stays free for drawing; redactions, numbers and text anywhere inside; lines near the stroke.
    public static func hits(_ a: Annotation, at p: CGPoint, scale: CGFloat) -> Bool {
        guard let first = a.points.first, let last = a.points.last else { return false }
        let tol = tolerance(a, scale: scale)
        switch a.tool {
        case .rectangle:
            let r = SelectionGeometry.normalizedRect(from: first, to: last)
            return r.insetBy(dx: -tol, dy: -tol).contains(p) && !r.insetBy(dx: tol, dy: tol).contains(p)
        case .ellipse:
            let r = SelectionGeometry.normalizedRect(from: first, to: last)
            let rx = r.width / 2, ry = r.height / 2
            guard min(rx, ry) > tol else { return r.insetBy(dx: -tol, dy: -tol).contains(p) }
            // Distance along the ray from the centre: the curve crosses it at |p - c| / d.
            let d = hypot((p.x - r.midX) / rx, (p.y - r.midY) / ry)
            guard d > 0 else { return false }
            return abs(d - 1) * hypot(p.x - r.midX, p.y - r.midY) / d <= tol
        case .redact, .spotlight, .number, .text:
            return frame(of: a, scale: scale).insetBy(dx: -scale, dy: -scale).contains(p)
        case .arrow:
            return distance(from: p, toSegment: first, last) <= tol
        case .eraser:
            return false
        case .pen, .highlighter:
            guard a.points.count > 1 else { return hypot(p.x - first.x, p.y - first.y) <= tol }
            return zip(a.points, a.points.dropFirst()).contains { distance(from: p, toSegment: $0, $1) <= tol }
        }
    }

    /// Index of the last-drawn (topmost) annotation under `p`.
    public static func topmost(in annotations: [Annotation], at p: CGPoint, scale: CGFloat) -> Int? {
        annotations.indices.last { hits(annotations[$0], at: p, scale: scale) }
    }

    /// Bounds of what is drawn, for the selection frame.
    public static func frame(of a: Annotation, scale: CGFloat) -> CGRect {
        guard let first = a.points.first, let last = a.points.last else { return .null }
        switch a.tool {
        case .rectangle, .ellipse, .redact, .spotlight:
            return SelectionGeometry.normalizedRect(from: first, to: last)
        case .number:
            let r = NumberMarker.radius(lineWidth: a.style.lineWidth, scale: scale)
            return CGRect(x: first.x - r, y: first.y - r, width: 2 * r, height: 2 * r)
        case .text:
            guard case .text(let text, let size) = a.payload else { return .null }
            return TextDrawing.blockFrame(text, topLeft: first, fontSize: size.points * scale)
        case .eraser:
            return .null
        case .arrow, .pen, .highlighter:
            let xs = a.points.map(\.x), ys = a.points.map(\.y)
            return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
        }
    }

    /// Corners for boxes (rectangle, ellipse, redaction), ends for arrows; nothing for the rest.
    public static func handles(of a: Annotation) -> [HandlePoint] {
        guard let first = a.points.first, let last = a.points.last else { return [] }
        switch a.tool {
        case .rectangle, .ellipse, .redact, .spotlight:
            let r = SelectionGeometry.normalizedRect(from: first, to: last)
            return corners(of: r).enumerated().map { HandlePoint(handle: .corner($0), point: $1) }
        case .arrow:
            return [HandlePoint(handle: .start, point: first), HandlePoint(handle: .end, point: last)]
        default:
            return []
        }
    }

    public static func handle(of a: Annotation, at p: CGPoint, scale: CGFloat) -> AnnotationHandle? {
        let r = handleRadius(scale: scale)
        return handles(of: a).first { hypot(p.x - $0.point.x, p.y - $0.point.y) <= r }?.handle
    }

    public static func translated(_ a: Annotation, by v: CGVector) -> Annotation {
        var out = a
        out.points = a.points.map { CGPoint(x: $0.x + v.dx, y: $0.y + v.dy) }
        return out
    }

    /// Moves one control point. A corner drag keeps the opposite corner fixed (it may flip past it).
    public static func resized(_ a: Annotation, handle: AnnotationHandle, to p: CGPoint) -> Annotation {
        guard let first = a.points.first, let last = a.points.last else { return a }
        var out = a
        switch handle {
        case .corner(let i):
            let c = corners(of: SelectionGeometry.normalizedRect(from: first, to: last))
            guard c.indices.contains(i) else { return a }
            out.points = [c[(i + 2) % 4], p]
        case .start:
            out.points = [p, last]
        case .end:
            out.points = [first, p]
        }
        return out
    }

    /// `a` with the change applied, or nil when it does not apply to this tool or changes nothing.
    public static func restyled(_ a: Annotation, _ change: StyleChange) -> Annotation? {
        var out = a
        switch (change, a.tool, a.payload) {
        case (.color(let c), let tool, _) where tool != .redact && tool != .spotlight:
            out.style.color = c
        case (.lineWidth(let w), let tool, _) where tool != .redact && tool != .spotlight && tool != .text:
            out.style.lineWidth = w
        case (.textSize(let s), .text, .text(let text, _)):
            out.payload = .text(text, s)
        case (.redactEffect(let e), .redact, _):
            out.payload = .redact(e)
        default:
            return nil
        }
        return out == a ? nil : out
    }

    private static func corners(of r: CGRect) -> [CGPoint] {
        [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
         CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)]
    }

    static func distance(from p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }
}
