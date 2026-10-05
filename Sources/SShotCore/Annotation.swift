import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// MARK: - Model (FR-7, 8, 9)

public struct RGBAColor: Equatable, Codable, Sendable {
    public var red, green, blue, alpha: Double
    public init(red: Double, green: Double, blue: Double, alpha: Double) {
        self.red = red; self.green = green; self.blue = blue; self.alpha = alpha
    }
}

public struct AnnotationStyle: Equatable, Sendable {
    public var color: RGBAColor
    public var lineWidth: CGFloat
    public static let allowedLineWidths: [CGFloat] = [2, 4, 8]
    public static let `default` = AnnotationStyle(color: RGBAColor(red: 1, green: 0, blue: 0, alpha: 1), lineWidth: 4)
    public init(color: RGBAColor, lineWidth: CGFloat) { self.color = color; self.lineWidth = lineWidth }
}

public enum AnnotationTool: Sendable { case pen, arrow, rectangle }

/// Points are in image-pixel space, origin top-left. Pen uses all points; arrow/rectangle use first and last.
public struct Annotation: Equatable, Sendable {
    public var tool: AnnotationTool
    public var style: AnnotationStyle
    public var points: [CGPoint]
    public init(tool: AnnotationTool, style: AnnotationStyle, points: [CGPoint]) {
        self.tool = tool; self.style = style; self.points = points
    }
}

public struct AnnotationDocument: Sendable {
    public private(set) var annotations: [Annotation] = []
    private var redoStack: [Annotation] = []
    public init() {}

    public var canUndo: Bool { !annotations.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public mutating func add(_ a: Annotation) {
        annotations.append(a)
        redoStack.removeAll()
    }
    public mutating func undo() {
        if let last = annotations.popLast() { redoStack.append(last) }
    }
    public mutating func redo() {
        if let a = redoStack.popLast() { annotations.append(a) }
    }
}

public enum ArrowGeometry {
    /// The two barb end-points of an arrow head at `to`. `lineWidth` is in points; `scale` converts to pixels.
    public static func headPoints(from: CGPoint, to: CGPoint, lineWidth: CGFloat, scale: CGFloat = 1) -> (CGPoint, CGPoint) {
        let angle = atan2(to.y - from.y, to.x - from.x)
        let length = max(12, lineWidth * 4) * scale
        let spread = CGFloat.pi / 6
        func barb(_ sign: CGFloat) -> CGPoint {
            CGPoint(x: to.x - length * cos(angle + sign * spread), y: to.y - length * sin(angle + sign * spread))
        }
        return (barb(1), barb(-1))
    }
}

// MARK: - Rendering & encoding (FR-11, 14)

public enum AnnotationRenderer {
    /// Draws annotations over `base` at the base's native pixel size (no image scaling).
    /// Line widths are in points; `scale` (backing scale factor) converts them to pixels.
    public static func render(base: CGImage, annotations: [Annotation], scale: CGFloat = 1) -> CGImage {
        let w = base.width, h = base.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return base }
        ctx.draw(base, in: CGRect(x: 0, y: 0, width: w, height: h))
        // Flip to top-left origin for annotation coordinates.
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        draw(annotations, in: ctx, scale: scale)
        return ctx.makeImage() ?? base
    }

    /// Strokes annotations into `ctx`, whose user space must be image pixels with a top-left origin.
    public static func draw(_ annotations: [Annotation], in ctx: CGContext, scale: CGFloat = 1) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        for a in annotations {
            guard let first = a.points.first, let last = a.points.last else { continue }
            ctx.setStrokeColor(red: a.style.color.red, green: a.style.color.green, blue: a.style.color.blue, alpha: a.style.color.alpha)
            ctx.setLineWidth(a.style.lineWidth * scale)
            switch a.tool {
            case .pen:
                ctx.beginPath(); ctx.move(to: first)
                a.points.dropFirst().forEach { ctx.addLine(to: $0) }
                ctx.strokePath()
            case .rectangle:
                ctx.stroke(SelectionGeometry.normalizedRect(from: first, to: last))
            case .arrow:
                let (l, r) = ArrowGeometry.headPoints(from: first, to: last, lineWidth: a.style.lineWidth, scale: scale)
                ctx.beginPath(); ctx.move(to: first); ctx.addLine(to: last)
                ctx.move(to: l); ctx.addLine(to: last); ctx.addLine(to: r)
                ctx.strokePath()
            }
        }
    }
}

public enum ImageEncodingError: Error { case failed }

public enum ImageEncoder {
    public static func encode(_ image: CGImage, format: ImageFormat) throws -> Data {
        let data = NSMutableData()
        let type = (format == .png ? UTType.png : UTType.jpeg).identifier as CFString
        guard let dest = CGImageDestinationCreateWithData(data, type, 1, nil) else { throw ImageEncodingError.failed }
        let options: [CFString: Any] = format == .jpg ? [kCGImageDestinationLossyCompressionQuality: 0.9] : [:]
        CGImageDestinationAddImage(dest, image, options as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw ImageEncodingError.failed }
        return data as Data
    }
}
