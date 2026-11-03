import Foundation
import CoreGraphics

/// A display in global coordinates (top-left origin, points), as `CGDisplayBounds` reports them.
public struct DisplayInfo: Equatable, Sendable {
    public let id: UInt32
    public let bounds: CGRect
    public let scale: CGFloat
    public init(id: UInt32, bounds: CGRect, scale: CGFloat) { self.id = id; self.bounds = bounds; self.scale = scale }

    public static func containing(_ p: CGPoint, in displays: [DisplayInfo]) -> DisplayInfo? {
        displays.first { $0.bounds.contains(p) }
    }

    /// Output scale for a region: the highest scale among the displays it covers, so no detail is lost.
    static func outputScale(for rect: CGRect, in displays: [DisplayInfo]) -> CGFloat? {
        displays.filter { $0.bounds.intersects(rect) }.map(\.scale).max()
    }
}

/// An on-screen window in global coordinates; lists are ordered front to back.
public struct WindowInfo: Equatable, Sendable {
    public let id: UInt32
    public let bounds: CGRect
    public init(id: UInt32, bounds: CGRect) { self.id = id; self.bounds = bounds }
}

public enum SelectionResult: Equatable, Sendable {
    case region(CGRect)
    case window(UInt32)
    case cancelled
}

/// One of the eight grips around an adjustable region (F-010 C).
public enum SelectionHandle: CaseIterable, Sendable {
    case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left

    func point(in r: CGRect) -> CGPoint {
        switch self {
        case .topLeft: CGPoint(x: r.minX, y: r.minY)
        case .top: CGPoint(x: r.midX, y: r.minY)
        case .topRight: CGPoint(x: r.maxX, y: r.minY)
        case .right: CGPoint(x: r.maxX, y: r.midY)
        case .bottomRight: CGPoint(x: r.maxX, y: r.maxY)
        case .bottom: CGPoint(x: r.midX, y: r.maxY)
        case .bottomLeft: CGPoint(x: r.minX, y: r.maxY)
        case .left: CGPoint(x: r.minX, y: r.midY)
        }
    }

    /// Edges and corners resize along one or both axes.
    /// The handle across the rectangle from this one.
    var opposite: SelectionHandle {
        switch self {
        case .topLeft: .bottomRight
        case .top: .bottom
        case .topRight: .bottomLeft
        case .right: .left
        case .bottomRight: .topLeft
        case .bottom: .top
        case .bottomLeft: .topRight
        case .left: .right
        }
    }

    public var isCorner: Bool { [.topLeft, .topRight, .bottomRight, .bottomLeft].contains(self) }
    public var isHorizontalEdge: Bool { self == .left || self == .right }
}

/// Optional selection features (F-017). Off by default so every other caller (e.g. screen recording)
/// keeps the plain behaviour; only the screenshot region overlay turns them on.
public struct SelectionFeatures: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    /// Ratio / fixed-size presets and the width / height fields (FR-61, FR-62).
    public static let presets = SelectionFeatures(rawValue: 1)
    /// Snapping to edges of the frozen image (FR-63).
    public static let edgeSnap = SelectionFeatures(rawValue: 2)
}

public enum SelectionHit: Equatable, Sendable {
    case handle(SelectionHandle)
    case inside
    case outside
}

/// Overlay selection logic (FR-1, FR-3, FR-22, FR-27). Every overlay window feeds global points
/// into one shared machine and draws from its state; no AppKit here. In region mode a finished drag
/// stays adjustable (handles, move, re-drag) until Enter, a double-click inside or `confirm()` (F-010 C).
public struct SelectionStateMachine: Sendable {
    public let mode: CaptureMode
    public let displays: [DisplayInfo]
    public let windows: [WindowInfo]
    public let features: SelectionFeatures
    /// The active preset; always `.freeform` unless `features` has `.presets` (F-017).
    public private(set) var preset = SelectionPreset.freeform
    public private(set) var dragRect: CGRect?
    public private(set) var hovered: WindowInfo?
    public private(set) var pointer: CGPoint?
    /// True once a region has been drawn and not yet confirmed.
    public private(set) var isAdjusting = false
    private var gesture: Gesture?
    private var snapper: EdgeSnapper?
    /// True while the user holds Option: no snapping (FR-63). Changing it re-applies the current drag.
    public var bypassSnap = false {
        didSet { if oldValue != bypassSnap, gesture != nil, let p = pointer { mouseDragged(to: p) } }
    }
    /// Global x / y the active edge snapped to, for the overlay's guide lines; nil when not snapped.
    public private(set) var snapGuideX: CGFloat?
    public private(set) var snapGuideY: CGFloat?
    /// The adjustable region before the current gesture, restored when the gesture yields nothing usable.
    private var previous: CGRect?
    private static let escapeKeyCode: UInt16 = 53
    private static let returnKeyCodes: Set<UInt16> = [36, 76]
    /// Handles are drawn 8pt wide but grabbed within 14pt.
    public static let handleHitSize: CGFloat = 14

    private enum Gesture: Sendable {
        case draw(anchor: CGPoint)
        case resize(SelectionHandle, from: CGRect, start: CGPoint)
        case move(from: CGRect, start: CGPoint)
    }

    public init(mode: CaptureMode, displays: [DisplayInfo], windows: [WindowInfo] = [], features: SelectionFeatures = []) {
        self.mode = mode; self.displays = displays; self.windows = windows; self.features = features
    }

    /// Chooses a preset (FR-61). Ignored without `.presets`. An existing adjustable region is re-fitted to it.
    public mutating func setPreset(_ new: SelectionPreset) {
        guard features.contains(.presets), mode == .region else { return }
        preset = new.sanitized
        guard isAdjusting, gesture == nil, let r = dragRect else { return }
        if let size = preset.fixedPixelSize {
            dragRect = SelectionFit.pixelRect(width: size.width, height: size.height, around: CGPoint(x: r.midX, y: r.midY),
                                              bounds: screenBounds, displays: displays)
        } else if let aspect = preset.aspect {
            dragRect = SelectionFit.refit(r, aspect: aspect, bounds: screenBounds, displays: displays)
        }
    }

    /// Gives the machine the frozen images' edge indexes (built off the main thread); snapping starts now.
    public mutating func attachEdgeIndexes(_ indexes: [UInt32: EdgeIndex]) {
        guard features.contains(.edgeSnap), mode == .region else { return }
        let s = EdgeSnapper(displays: displays, indexes: indexes)
        snapper = s.isEmpty ? nil : s
    }

    public var isSnappingAvailable: Bool { snapper != nil }

    private var activeSnapper: EdgeSnapper? { bypassSnap || !features.contains(.edgeSnap) ? nil : snapper }

    /// `p` with the axes in `axes` moved onto a nearby edge. `spanX` / `spanY` are the stretches the
    /// selection covers on each axis, so only edges running along that side count.
    private mutating func snapped(_ p: CGPoint, movesX: Bool, movesY: Bool, spanX: ClosedRange<CGFloat>,
                                  spanY: ClosedRange<CGFloat>) -> CGPoint {
        guard let sn = activeSnapper else { return p }
        var q = p
        if movesX, let x = sn.snapX(p.x, spanY: spanY) { q.x = x; snapGuideX = x }
        if movesY {
            let sx = movesX ? min(spanX.lowerBound, q.x)...max(spanX.upperBound, q.x) : spanX
            if let y = sn.snapY(p.y, spanX: sx) { q.y = y; snapGuideY = y }
        }
        return q
    }

    private static func range(_ a: CGFloat, _ b: CGFloat) -> ClosedRange<CGFloat> { min(a, b)...max(a, b) }

    /// Output size of the region in whole pixels (what `RegionComposer` produces), nil without a region.
    public var pixelSize: (width: Int, height: Int)? {
        guard let r = dragRect, let scale = DisplayInfo.outputScale(for: r, in: displays) else { return nil }
        let grid = SelectionGeometry.pixelRect(for: r, scale: scale)
        return (Int(grid.width), Int(grid.height))
    }

    /// The width / height fields (FR-62): resizes the adjustable region around its centre to the given
    /// output pixels. With a ratio lock the other side follows; otherwise the other side is kept.
    /// Editing under a fixed size leaves that preset (the size is no longer fixed). Returns false when
    /// there is no adjustable region or the values are unusable.
    @discardableResult
    public mutating func setPixelSize(width: Int? = nil, height: Int? = nil) -> Bool {
        guard features.contains(.presets), mode == .region, isAdjusting, gesture == nil, let r = dragRect,
              let current = pixelSize else { return false }
        guard (width ?? 1) > 0, (height ?? 1) > 0 else { return false }
        var w = width ?? current.width, h = height ?? current.height
        if case .fixed = preset { preset = .freeform }
        if let aspect = lockedAspect {
            if width != nil { h = max(1, Int((CGFloat(w) / aspect + 1e-6).rounded(.down))) }
            else if height != nil { w = max(1, Int((CGFloat(h) * aspect + 1e-6).rounded(.down))) }
        }
        dragRect = SelectionFit.pixelRect(width: w, height: h, around: CGPoint(x: r.midX, y: r.midY),
                                          bounds: screenBounds, displays: displays)
        return true
    }

    /// "Keep this proportion": locks the current region's pixel proportion as a custom ratio.
    public mutating func lockCurrentRatio() {
        guard features.contains(.presets), isAdjusting, let size = pixelSize,
              let ratio = SelectionPreset.parseRatio("\(size.width):\(size.height)") else { return }
        preset = ratio.sanitized
    }

    /// The fixed-size rectangle centred on `p`, when the preset is a fixed resolution.
    private func placedFixedRect(around p: CGPoint) -> CGRect? {
        guard let size = preset.fixedPixelSize else { return nil }
        return SelectionFit.pixelRect(width: size.width, height: size.height, around: p, bounds: screenBounds, displays: displays)
    }

    /// The locked width / height for the current preset, nil when free.
    private var lockedAspect: CGFloat? {
        if case .ratio = preset { return preset.aspect }
        return nil
    }

    public mutating func mouseMoved(to p: CGPoint) {
        pointer = p
        if mode == .window { hovered = windows.first { $0.bounds.contains(p) } }
    }

    /// What is under `p` while adjusting; nil when there is no adjustable region.
    public func hitTest(_ p: CGPoint) -> SelectionHit? {
        guard isAdjusting, let r = dragRect else { return nil }
        let half = Self.handleHitSize / 2
        // A fixed size has nothing to resize.
        if preset.fixedPixelSize == nil, let h = SelectionHandle.allCases.first(where: { h in
            let c = h.point(in: r)
            return abs(p.x - c.x) <= half && abs(p.y - c.y) <= half
        }) { return .handle(h) }
        return r.contains(p) ? .inside : .outside
    }

    @discardableResult
    public mutating func mouseDown(at p: CGPoint, clickCount: Int = 1) -> SelectionResult? {
        pointer = p
        if mode == .window {
            hovered = windows.first { $0.bounds.contains(p) }
            return hovered.map { .window($0.id) } ?? .cancelled
        }
        if let r = dragRect, let hit = hitTest(p) {
            switch hit {
            case .handle(let h):
                gesture = .resize(h, from: r, start: p)
                return nil
            case .inside:
                if clickCount >= 2 { return .region(r) }
                gesture = .move(from: r, start: p)
                return nil
            case .outside:
                previous = r
                isAdjusting = false
            }
        }
        gesture = .draw(anchor: p)
        dragRect = placedFixedRect(around: p) ?? CGRect(origin: p, size: .zero)
        return nil
    }

    public mutating func mouseDragged(to p: CGPoint) {
        pointer = p
        guard mode == .region, let gesture else { return }
        snapGuideX = nil; snapGuideY = nil
        switch gesture {
        case .draw(let anchor):
            if let fixed = placedFixedRect(around: p) {
                dragRect = fixed // a fixed size follows the pointer; the anchor does not matter
            } else {
                let q = snapped(p, movesX: true, movesY: true, spanX: Self.range(anchor.x, p.x), spanY: Self.range(anchor.y, p.y))
                if let aspect = lockedAspect {
                    dragRect = SelectionFit.ratioRect(anchor: anchor, toward: q, aspect: aspect, bounds: screenBounds, displays: displays)
                } else {
                    dragRect = SelectionGeometry.normalizedRect(from: anchor, to: q)
                }
            }
        case .resize(let h, let from, let start):
            var d = CGPoint(x: p.x - start.x, y: p.y - start.y)
            if activeSnapper != nil {
                let grip = h.point(in: from)
                let movesX = h != .top && h != .bottom, movesY = h != .left && h != .right
                let opposite = h.opposite.point(in: from)
                let q = snapped(CGPoint(x: grip.x + d.x, y: grip.y + d.y), movesX: movesX, movesY: movesY,
                                spanX: h.isCorner || h.isHorizontalEdge ? Self.range(opposite.x, grip.x) : from.minX...from.maxX,
                                spanY: h.isCorner || !h.isHorizontalEdge ? Self.range(opposite.y, grip.y) : from.minY...from.maxY)
                d = CGPoint(x: movesX ? q.x - grip.x : d.x, y: movesY ? q.y - grip.y : d.y)
            }
            if let aspect = lockedAspect {
                if h.isCorner {
                    let anchor = h.opposite.point(in: from)
                    let moving = h.point(in: from)
                    dragRect = SelectionFit.ratioRect(anchor: anchor, toward: CGPoint(x: moving.x + d.x, y: moving.y + d.y),
                                                      aspect: aspect, bounds: screenBounds, displays: displays)
                } else {
                    dragRect = SelectionFit.ratioEdge(h, from: from, delta: d, aspect: aspect, bounds: screenBounds, displays: displays)
                }
            } else {
                dragRect = Self.resized(from, handle: h, by: d).intersection(screenBounds)
            }
        case .move(let from, let start):
            var shift = CGPoint(x: p.x - start.x, y: p.y - start.y)
            if let sn = activeSnapper {
                shift = movedShift(from, by: shift, with: sn)
            }
            let moved = Self.kept(from.offsetBy(dx: shift.x, dy: shift.y), in: screenBounds)
            dragRect = preset.isFreeform ? moved : SelectionFit.movedAligned(moved, bounds: screenBounds, displays: displays)
        }
    }

    /// Moves the whole rectangle so the nearest of its left / right and top / bottom edges lands on an edge.
    private mutating func movedShift(_ from: CGRect, by shift: CGPoint, with sn: EdgeSnapper) -> CGPoint {
        let r = from.offsetBy(dx: shift.x, dy: shift.y)
        var out = shift
        let spanY = r.minY...r.maxY, spanX = r.minX...r.maxX
        let xs = [r.minX, r.maxX].compactMap { x in sn.snapX(x, spanY: spanY).map { (adjust: $0 - x, edge: $0) } }
        if let best = xs.min(by: { abs($0.adjust) < abs($1.adjust) }) { out.x += best.adjust; snapGuideX = best.edge }
        let ys = [r.minY, r.maxY].compactMap { y in sn.snapY(y, spanX: spanX).map { (adjust: $0 - y, edge: $0) } }
        if let best = ys.min(by: { abs($0.adjust) < abs($1.adjust) }) { out.y += best.adjust; snapGuideY = best.edge }
        return out
    }

    /// nil when no drag was in progress (e.g. the mouse went down before the overlay appeared),
    /// or when the region stays adjustable. `.cancelled` only for a too-small first drag.
    public mutating func mouseUp(at p: CGPoint) -> SelectionResult? {
        guard mode == .region, let gesture else { return nil }
        mouseDragged(to: p)
        self.gesture = nil
        snapGuideX = nil; snapGuideY = nil
        let valid = dragRect.map(SelectionGeometry.isValid) ?? false
        switch gesture {
        case .draw:
            if valid {
                previous = nil
            } else if let previous { // a stray click outside keeps the earlier region
                dragRect = previous
                self.previous = nil
            } else {
                dragRect = nil
                return .cancelled
            }
        case .resize(_, let from, _), .move(let from, _):
            if !valid { dragRect = from }
        }
        isAdjusting = true
        return nil
    }

    public func keyDown(keyCode: UInt16) -> SelectionResult? {
        if keyCode == Self.escapeKeyCode { return .cancelled }
        if Self.returnKeyCodes.contains(keyCode) { return confirm() }
        return nil
    }

    /// The hint bar's "Capture" button; nil until there is an adjustable region.
    public func confirm() -> SelectionResult? {
        guard isAdjusting, gesture == nil, let r = dragRect else { return nil }
        return .region(r)
    }

    public func rightMouseDown() -> SelectionResult { .cancelled }

    /// "W × H" in output pixels while dragging (FR-22).
    public var sizeLabel: String? {
        pixelSize.map { "\($0.width) × \($0.height)" } // same snapping as RegionComposer
    }

    /// Text for the overlay's hint bar.
    public var hint: String {
        if mode == .window { return L10n.tr("overlay.hint.window") }
        if isAdjusting { return L10n.tr(snapper != nil && features.contains(.edgeSnap) ? "overlay.hint.adjustSnap" : "overlay.hint.adjust") }
        return L10n.tr("overlay.hint.select")
    }

    /// Pointer position in global points for the magnifier, e.g. "812, 344".
    public var pointerLabel: String? {
        pointer.map { "\(Int($0.x.rounded(.down))), \(Int($0.y.rounded(.down)))" }
    }

    /// Bounding box of all displays; adjusted regions stay inside it.
    private var screenBounds: CGRect { displays.map(\.bounds).reduce(CGRect.null) { $0.union($1) } }

    private static func resized(_ r: CGRect, handle h: SelectionHandle, by d: CGPoint) -> CGRect {
        var (minX, minY, maxX, maxY) = (r.minX, r.minY, r.maxX, r.maxY)
        switch h {
        case .topLeft: minX += d.x; minY += d.y
        case .top: minY += d.y
        case .topRight: maxX += d.x; minY += d.y
        case .right: maxX += d.x
        case .bottomRight: maxX += d.x; maxY += d.y
        case .bottom: maxY += d.y
        case .bottomLeft: minX += d.x; maxY += d.y
        case .left: minX += d.x
        }
        return SelectionGeometry.normalizedRect(from: CGPoint(x: minX, y: minY), to: CGPoint(x: maxX, y: maxY))
    }

    /// `r` shifted (not shrunk) so it lies inside `bounds`.
    private static func kept(_ r: CGRect, in bounds: CGRect) -> CGRect {
        var r = r
        r.origin.x = min(max(r.minX, bounds.minX), bounds.maxX - r.width)
        r.origin.y = min(max(r.minY, bounds.minY), bounds.maxY - r.height)
        return r
    }
}

/// The magnifier's colour code (F-010 C).
public enum PixelColor {
    /// "#RRGGBB" of the pixel at (x, y), top-left origin, converted to sRGB; nil outside the image.
    public static func hex(in image: CGImage, x: Int, y: Int) -> String? {
        guard (0..<image.width).contains(x), (0..<image.height).contains(y),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        let drawn: Bool = pixel.withUnsafeMutableBytes { buffer in
            guard let ctx = CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            // Place the wanted pixel on the context's only pixel (CG origin is bottom-left).
            ctx.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
            return true
        }
        guard drawn else { return nil }
        return String(format: "#%02X%02X%02X", pixel[0], pixel[1], pixel[2])
    }
}

/// Builds the final image of a global region from per-display captures (FR-27).
public enum RegionComposer {
    /// `images` are full-display captures at each display's scale. Areas covered by no display are black.
    public static func compose(_ selection: CGRect, displays: [DisplayInfo], images: [UInt32: CGImage]) -> CapturedImage? {
        guard let scale = DisplayInfo.outputScale(for: selection, in: displays) else { return nil }
        // Snap outward to the output pixel grid first. Selections from a trackpad have fractional
        // point coordinates; without snapping, the source crop (whole pixels) and the destination
        // (fractional) differ slightly and the whole image is resampled, which blurs it.
        let grid = SelectionGeometry.pixelRect(for: selection, scale: scale)
        let rect = CGRect(x: grid.minX / scale, y: grid.minY / scale, width: grid.width / scale, height: grid.height / scale)
        let size = (width: Int(grid.width), height: Int(grid.height))
        guard size.width > 0, size.height > 0,
              let ctx = CGContext(data: nil, width: size.width, height: size.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: size.width, height: size.height))
        ctx.interpolationQuality = .high
        for d in displays {
            let part = d.bounds.intersection(rect)
            guard !part.isNull, !part.isEmpty, let image = images[d.id] else { continue }
            // Source: the part in this display's own pixels.
            let local = part.offsetBy(dx: -d.bounds.minX, dy: -d.bounds.minY)
            let src = SelectionGeometry.clipped(SelectionGeometry.pixelRect(for: local, scale: d.scale),
                                                to: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            guard let crop = image.cropping(to: src) else { continue }
            // Destination: the part in output pixels, flipped to CoreGraphics' bottom-left origin.
            let dst = part.offsetBy(dx: -rect.minX, dy: -rect.minY)
            ctx.draw(crop, in: CGRect(x: dst.minX * scale, y: CGFloat(size.height) - dst.maxY * scale,
                                      width: dst.width * scale, height: dst.height * scale))
        }
        return ctx.makeImage().map { CapturedImage(image: $0, scale: scale) }
    }
}
