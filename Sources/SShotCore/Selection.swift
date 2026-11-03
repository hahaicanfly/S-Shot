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
        switch gesture {
        case .draw(let anchor):
            if let fixed = placedFixedRect(around: p) {
                dragRect = fixed // a fixed size follows the pointer; the anchor does not matter
            } else if let aspect = lockedAspect {
                dragRect = SelectionFit.ratioRect(anchor: anchor, toward: p, aspect: aspect, bounds: screenBounds, displays: displays)
            } else {
                dragRect = SelectionGeometry.normalizedRect(from: anchor, to: p)
            }
        case .resize(let h, let from, let start):
            let d = CGPoint(x: p.x - start.x, y: p.y - start.y)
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
            let moved = Self.kept(from.offsetBy(dx: p.x - start.x, dy: p.y - start.y), in: screenBounds)
            dragRect = preset.isFreeform ? moved : SelectionFit.movedAligned(moved, bounds: screenBounds, displays: displays)
        }
    }

    /// nil when no drag was in progress (e.g. the mouse went down before the overlay appeared),
    /// or when the region stays adjustable. `.cancelled` only for a too-small first drag.
    public mutating func mouseUp(at p: CGPoint) -> SelectionResult? {
        guard mode == .region, let gesture else { return nil }
        mouseDragged(to: p)
        self.gesture = nil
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
        return L10n.tr(isAdjusting ? "overlay.hint.adjust" : "overlay.hint.select")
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
