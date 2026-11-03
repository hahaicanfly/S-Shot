import Foundation
import CoreGraphics
import ImageIO
import CoreText
import CoreImage
import UniformTypeIdentifiers

// MARK: - Model (FR-7, 8, 9)

public struct RGBAColor: Equatable, Codable, Sendable {
    public var red, green, blue, alpha: Double
    public init(red: Double, green: Double, blue: Double, alpha: Double) {
        self.red = red; self.green = green; self.blue = blue; self.alpha = alpha
    }
}

public struct AnnotationStyle: Equatable, Codable, Sendable {
    public var color: RGBAColor
    public var lineWidth: CGFloat
    public static let allowedLineWidths: [CGFloat] = [2, 4, 8]
    public static let `default` = AnnotationStyle(color: RGBAColor(red: 1, green: 0, blue: 0, alpha: 1), lineWidth: 4)
    /// One-click colours in the toolbar (FR-8); the first is the default.
    public static let presetColors: [RGBAColor] = [
        RGBAColor(red: 1, green: 0, blue: 0, alpha: 1),          // red
        RGBAColor(red: 1, green: 0.58, blue: 0, alpha: 1),       // orange
        RGBAColor(red: 1, green: 0.84, blue: 0, alpha: 1),       // yellow
        RGBAColor(red: 0.2, green: 0.78, blue: 0.35, alpha: 1),  // green
        RGBAColor(red: 0, green: 0.48, blue: 1, alpha: 1),       // blue
        RGBAColor(red: 0, green: 0, blue: 0, alpha: 1),          // black
        RGBAColor(red: 1, green: 1, blue: 1, alpha: 1),          // white
    ]
    public init(color: RGBAColor, lineWidth: CGFloat) { self.color = color; self.lineWidth = lineWidth }

    /// The swatch to mark as selected; nil for a custom colour.
    public static func presetIndex(of color: RGBAColor) -> Int? { presetColors.firstIndex(of: color) }
}

public enum AnnotationTool: String, Codable, CaseIterable, Sendable {
    case pen, arrow, rectangle, ellipse, highlighter, number, text, redact
    /// Keeps its rectangle bright and dims the rest of the image (FR-55); all of them form one dim layer.
    case spotlight
    /// Removes whole annotations it touches; never stored in a document.
    case eraser
}

/// How a redaction hides what is underneath (FR-18).
public enum RedactEffect: String, Codable, CaseIterable, Sendable { case mosaic, blur, solid }

/// Text annotation sizes in points (FR-17).
public enum TextSize: String, Codable, CaseIterable, Sendable {
    case small, medium, large
    public var points: CGFloat {
        switch self {
        case .small: 14
        case .medium: 20
        case .large: 32
        }
    }
}

/// Tool-specific data carried by an annotation.
public enum AnnotationPayload: Equatable, Sendable {
    case none
    case number(Int)
    case text(String, TextSize)
    case redact(RedactEffect)
}

/// Points are in image-pixel space, origin top-left. Pen/highlighter use all points;
/// arrow/rectangle/ellipse use first and last; number uses the first point as its centre;
/// text uses the first point as the top-left of its first line.
public struct Annotation: Equatable, Sendable {
    public var tool: AnnotationTool
    public var style: AnnotationStyle
    public var points: [CGPoint]
    public var payload: AnnotationPayload
    public init(tool: AnnotationTool, style: AnnotationStyle, points: [CGPoint], payload: AnnotationPayload = .none) {
        self.tool = tool; self.style = style; self.points = points; self.payload = payload
    }
}

/// Snapshot history (F-009 DEC-1): every step stores the whole list, so add, move, resize,
/// restyle and delete all undo the same way. F-015 adds whole-image operations (invert) to the same
/// snapshot, so annotations and image changes share one undo / redo timeline.
public struct AnnotationDocument: Sendable {
    public private(set) var annotations: [Annotation] = []
    /// Whole-image operations applied to the base image before any annotation is drawn (FR-57), oldest first.
    public private(set) var imageOperations: [ImageOperation] = []
    private struct Snapshot: Sendable {
        var annotations: [Annotation]
        var imageOperations: [ImageOperation]
    }
    private var undoStack: [Snapshot] = []
    private var redoStack: [Snapshot] = []
    public init() {}

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    private var current: Snapshot { Snapshot(annotations: annotations, imageOperations: imageOperations) }

    public mutating func add(_ a: Annotation) {
        commit(annotations + [a])
    }
    /// Ignored when `index` is out of range or nothing would change.
    public mutating func replace(at index: Int, with a: Annotation) {
        guard annotations.indices.contains(index), annotations[index] != a else { return }
        var next = annotations
        next[index] = a
        commit(next)
    }
    public mutating func remove(at index: Int) {
        guard annotations.indices.contains(index) else { return }
        var next = annotations
        next.remove(at: index)
        commit(next)
    }
    /// Removes several annotations as one step (eraser); ignored when none of the indices is valid.
    public mutating func remove(at indices: [Int]) {
        let drop = Set(indices.filter { annotations.indices.contains($0) })
        guard !drop.isEmpty else { return }
        commit(annotations.enumerated().filter { !drop.contains($0.offset) }.map(\.element))
    }
    /// Applies a whole-image operation as one undoable step (FR-57). Applying `invert` twice cancels out
    /// (the pair is dropped from the list), so equal results compare equal.
    public mutating func apply(_ op: ImageOperation) {
        undoStack.append(current)
        redoStack.removeAll()
        imageOperations.append(op)
        imageOperations = ImageOperation.simplified(imageOperations)
    }
    public mutating func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(current)
        annotations = previous.annotations
        imageOperations = previous.imageOperations
    }
    public mutating func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(current)
        annotations = next.annotations
        imageOperations = next.imageOperations
    }

    private mutating func commit(_ next: [Annotation]) {
        undoStack.append(current)
        annotations = next
        redoStack.removeAll()
    }

    /// Number for the next marker: one past the highest placed marker (FR-16).
    public var nextNumber: Int {
        annotations.compactMap { if case .number(let n) = $0.payload { n } else { nil } }.max().map { $0 + 1 } ?? 1
    }
}

public enum NumberMarker {
    /// Disc radius in pixels; grows with the chosen line width.
    public static func radius(lineWidth: CGFloat, scale: CGFloat) -> CGFloat { (8 + lineWidth * 2) * scale }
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
    public static func render(base original: CGImage, annotations: [Annotation], imageOperations: [ImageOperation] = [],
                              scale: CGFloat = 1) -> CGImage {
        let base = ImageOperations.apply(imageOperations, to: original)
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

    /// Highlighter strokes are this many times wider than the chosen line width, at this opacity.
    public static let highlighterWidthFactor: CGFloat = 4
    public static let highlighterAlpha: CGFloat = 0.35

    /// Strokes annotations into `ctx`, whose user space must be image pixels with a top-left origin.
    public static func draw(_ annotations: [Annotation], in ctx: CGContext, scale: CGFloat = 1) {
        var spotlightsDrawn = false
        for a in annotations {
            if a.tool == .spotlight {
                // FR-55: one dim layer for all spotlights, placed where the first one sits in the list.
                guard !spotlightsDrawn else { continue }
                spotlightsDrawn = true
                ctx.saveGState()
                SpotlightLayer.draw(rects: annotations.filter { $0.tool == .spotlight }.compactMap(SpotlightLayer.rect(of:)), in: ctx)
                ctx.restoreGState()
                continue
            }
            ctx.saveGState()
            draw(a, in: ctx, scale: scale)
            ctx.restoreGState()
        }
    }

    private static func draw(_ a: Annotation, in ctx: CGContext, scale: CGFloat) {
        guard let first = a.points.first, let last = a.points.last else { return }
        let c = a.style.color
        let color = CGColor(srgbRed: c.red, green: c.green, blue: c.blue, alpha: c.alpha)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setStrokeColor(color)
        ctx.setLineWidth(a.style.lineWidth * scale)
        switch a.tool {
        case .pen:
            strokePolyline(a.points, in: ctx)
        case .highlighter:
            ctx.setBlendMode(.multiply)
            ctx.setStrokeColor(color.copy(alpha: highlighterAlpha) ?? color)
            ctx.setLineCap(.butt)
            ctx.setLineWidth(a.style.lineWidth * highlighterWidthFactor * scale)
            strokePolyline(a.points, in: ctx)
        case .rectangle:
            ctx.stroke(SelectionGeometry.normalizedRect(from: first, to: last))
        case .ellipse:
            ctx.strokeEllipse(in: SelectionGeometry.normalizedRect(from: first, to: last))
        case .arrow:
            let (l, r) = ArrowGeometry.headPoints(from: first, to: last, lineWidth: a.style.lineWidth, scale: scale)
            ctx.beginPath(); ctx.move(to: first); ctx.addLine(to: last)
            ctx.move(to: l); ctx.addLine(to: last); ctx.addLine(to: r)
            ctx.strokePath()
        case .number:
            guard case .number(let n) = a.payload else { return }
            let r = NumberMarker.radius(lineWidth: a.style.lineWidth, scale: scale)
            ctx.setFillColor(color)
            ctx.fillEllipse(in: CGRect(x: first.x - r, y: first.y - r, width: 2 * r, height: 2 * r))
            TextDrawing.drawCentered("\(n)", at: first, fontSize: r * 1.1, color: CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1), in: ctx)
        case .redact:
            guard case .redact(let effect) = a.payload else { return }
            Redaction.apply(effect, to: SelectionGeometry.normalizedRect(from: first, to: last), in: ctx, scale: scale)
        case .text:
            guard case .text(let text, let size) = a.payload else { return }
            TextDrawing.drawBlock(text, topLeft: first, fontSize: size.points * scale, color: color, in: ctx)
        case .eraser, .spotlight:
            break
        }
    }

    private static func strokePolyline(_ points: [CGPoint], in ctx: CGContext) {
        guard let first = points.first else { return }
        ctx.beginPath(); ctx.move(to: first)
        points.dropFirst().forEach { ctx.addLine(to: $0) }
        ctx.strokePath()
    }
}

/// The dim layer of spotlight annotations (FR-55).
public enum SpotlightLayer {
    /// How dark the area outside every spotlight becomes.
    public static let dimAlpha: CGFloat = 0.55

    static func rect(of a: Annotation) -> CGRect? {
        guard let first = a.points.first, let last = a.points.last else { return nil }
        return SelectionGeometry.normalizedRect(from: first, to: last)
    }

    /// Dims the whole context except the union of `rects`. Even-odd clipping would re-dim where rectangles
    /// overlap, so the dim is drawn in a transparency layer and the rectangles are cleared out of it.
    static func draw(rects: [CGRect], in ctx: CGContext) {
        guard !rects.isEmpty else { return }
        let bounds = ctx.boundingBoxOfClipPath
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: dimAlpha))
        ctx.fill(bounds)
        ctx.setBlendMode(.clear)
        for r in rects { ctx.fill(r) }
        ctx.endTransparencyLayer()
    }
}

/// Mosaic / blur over a rectangle of what has been drawn so far (FR-18).
public enum Redaction {
    public static func mosaicBlock(scale: CGFloat) -> CGFloat { 12 * scale }
    static func blurSigma(scale: CGFloat) -> CGFloat { 8 * scale }

    /// Needs a bitmap context (it reads back the pixels). Contexts that cannot be read back,
    /// such as a live view, get a dashed outline as a placeholder instead.
    static func apply(_ effect: RedactEffect, to rect: CGRect, in ctx: CGContext, scale: CGFloat) {
        if effect == .solid { // FR-56: opaque black, needs no read-back
            ctx.saveGState()
            ctx.setBlendMode(.normal)
            ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
            ctx.fill(rect.integral)
            ctx.restoreGState()
            return
        }
        guard let source = ctx.makeImage() else { return outline(rect, in: ctx, scale: scale) }
        let area = rect.integral.intersection(CGRect(x: 0, y: 0, width: source.width, height: source.height))
        guard !area.isEmpty, let crop = source.cropping(to: area) else { return }
        let hidden: CGImage? = switch effect {
        case .mosaic: pixelate(crop, block: mosaicBlock(scale: scale))
        case .blur: blur(crop, sigma: blurSigma(scale: scale))
        case .solid: nil
        }
        guard let hidden else { return }
        // User space is flipped (top-left origin); flip locally so the image is drawn upright.
        ctx.saveGState()
        ctx.translateBy(x: 0, y: area.minY + area.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.interpolationQuality = .none
        ctx.setBlendMode(.copy)
        ctx.draw(hidden, in: area)
        ctx.restoreGState()
    }

    /// Reduces to ⌈w/block⌉×⌈h/block⌉ by stretching the whole region over the small bitmap (so a
    /// partial last block averages real pixels, never transparent padding), then scales back up.
    private static func pixelate(_ image: CGImage, block: CGFloat) -> CGImage? {
        let w = max(1, Int((CGFloat(image.width) / block).rounded(.up)))
        let h = max(1, Int((CGFloat(image.height) / block).rounded(.up)))
        guard let small = bitmap(width: w, height: h) else { return nil }
        small.interpolationQuality = .medium
        small.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let reduced = small.makeImage(), let big = bitmap(width: image.width, height: image.height) else { return nil }
        big.interpolationQuality = .none
        big.draw(reduced, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return big.makeImage()
    }

    private static func bitmap(width: Int, height: Int) -> CGContext? {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    /// Shared: creating a CIContext per blur is expensive and it is safe to reuse across threads.
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    private static func blur(_ image: CGImage, sigma: CGFloat) -> CGImage? {
        let input = CIImage(cgImage: image)
        let output = input.clampedToExtent().applyingGaussianBlur(sigma: sigma).cropped(to: input.extent)
        return ciContext.createCGImage(output, from: input.extent)
    }

    private static func outline(_ rect: CGRect, in ctx: CGContext, scale: CGFloat) {
        ctx.setStrokeColor(CGColor(gray: 0.5, alpha: 1))
        ctx.setLineWidth(1 * scale)
        ctx.setLineDash(phase: 0, lengths: [4 * scale, 4 * scale])
        ctx.stroke(rect)
    }
}

/// CoreText helpers for contexts whose user space has a top-left origin (y grows downward).
enum TextDrawing {
    static func line(_ text: String, fontSize: CGFloat, color: CGColor) -> CTLine {
        let font = CTFontCreateUIFontForLanguage(.system, fontSize, nil) ?? CTFontCreateWithName("Helvetica" as CFString, fontSize, nil)
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        ]
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
    }

    /// Draws `line` with its baseline at `baseline`, un-flipping locally so glyphs are upright.
    static func draw(_ line: CTLine, baseline: CGPoint, in ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: baseline.x, y: baseline.y)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    static func lineHeight(fontSize: CGFloat) -> CGFloat { fontSize * 1.25 }

    /// Multi-line text whose first line's top edge sits at `topLeft`.
    static func drawBlock(_ text: String, topLeft: CGPoint, fontSize: CGFloat, color: CGColor, in ctx: CGContext) {
        for (i, s) in text.components(separatedBy: "\n").enumerated() {
            let l = line(s, fontSize: fontSize, color: color)
            var ascent: CGFloat = 0
            CTLineGetTypographicBounds(l, &ascent, nil, nil)
            draw(l, baseline: CGPoint(x: topLeft.x, y: topLeft.y + ascent + CGFloat(i) * lineHeight(fontSize: fontSize)), in: ctx)
        }
    }

    /// The area `drawBlock` covers, from typographic metrics (used for hit testing and the selection frame).
    static func blockFrame(_ text: String, topLeft: CGPoint, fontSize: CGFloat) -> CGRect {
        let lines = text.components(separatedBy: "\n")
        var width: CGFloat = 0, ascent: CGFloat = 0, descent: CGFloat = 0
        for s in lines {
            var a: CGFloat = 0, d: CGFloat = 0
            width = max(width, CGFloat(CTLineGetTypographicBounds(line(s, fontSize: fontSize, color: CGColor(gray: 0, alpha: 1)), &a, &d, nil)))
            ascent = max(ascent, a); descent = max(descent, d)
        }
        let height = ascent + CGFloat(lines.count - 1) * lineHeight(fontSize: fontSize) + descent
        return CGRect(x: topLeft.x, y: topLeft.y, width: width, height: height)
    }

    static func drawCentered(_ text: String, at center: CGPoint, fontSize: CGFloat, color: CGColor, in ctx: CGContext) {
        let l = line(text, fontSize: fontSize, color: color)
        // Image bounds are offset by the context's text position, which is not part of the saved
        // graphics state and is left advanced by the previous CTLineDraw.
        ctx.textPosition = .zero
        let bounds = CTLineGetImageBounds(l, ctx)
        draw(l, baseline: CGPoint(x: center.x - bounds.midX, y: center.y + bounds.midY), in: ctx)
    }
}

public enum ImageEncodingError: Error { case failed }

public enum ImageEncoder {
    /// `scale` (pixels per point) is recorded as DPI = 72 × scale, as macOS screenshots do, so a
    /// Retina capture opens at its on-screen size instead of twice as large.
    public static func encode(_ image: CGImage, format: ImageFormat, scale: CGFloat = 1) throws -> Data {
        let data = NSMutableData()
        let type = (format == .png ? UTType.png : UTType.jpeg).identifier as CFString
        guard let dest = CGImageDestinationCreateWithData(data, type, 1, nil) else { throw ImageEncodingError.failed }
        let dpi = 72 * Double(max(scale, 1))
        var options: [CFString: Any] = [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi]
        if format == .jpg { options[kCGImageDestinationLossyCompressionQuality] = 0.9 }
        CGImageDestinationAddImage(dest, image, options as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw ImageEncodingError.failed }
        return data as Data
    }
}
