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

/// Overlay selection logic (FR-1, FR-3, FR-22, FR-27). Every overlay window feeds global points
/// into one shared machine and draws from its state; no AppKit here.
public struct SelectionStateMachine: Sendable {
    public let mode: CaptureMode
    public let displays: [DisplayInfo]
    public let windows: [WindowInfo]
    public private(set) var dragRect: CGRect?
    public private(set) var hovered: WindowInfo?
    public private(set) var pointer: CGPoint?
    private var anchor: CGPoint?
    private static let escapeKeyCode: UInt16 = 53

    public init(mode: CaptureMode, displays: [DisplayInfo], windows: [WindowInfo] = []) {
        self.mode = mode; self.displays = displays; self.windows = windows
    }

    public mutating func mouseMoved(to p: CGPoint) {
        pointer = p
        if mode == .window { hovered = windows.first { $0.bounds.contains(p) } }
    }

    @discardableResult
    public mutating func mouseDown(at p: CGPoint) -> SelectionResult? {
        pointer = p
        if mode == .window {
            hovered = windows.first { $0.bounds.contains(p) }
            return hovered.map { .window($0.id) } ?? .cancelled
        }
        anchor = p
        dragRect = CGRect(origin: p, size: .zero)
        return nil
    }

    public mutating func mouseDragged(to p: CGPoint) {
        pointer = p
        guard mode == .region, let anchor else { return }
        dragRect = SelectionGeometry.normalizedRect(from: anchor, to: p)
    }

    /// nil when no drag was in progress (e.g. the mouse went down before the overlay appeared).
    public mutating func mouseUp(at p: CGPoint) -> SelectionResult? {
        guard mode == .region, let anchor else { return nil }
        let rect = SelectionGeometry.normalizedRect(from: anchor, to: p)
        self.anchor = nil
        return SelectionGeometry.isValid(rect) ? .region(rect) : .cancelled
    }

    public func keyDown(keyCode: UInt16) -> SelectionResult? {
        keyCode == Self.escapeKeyCode ? .cancelled : nil
    }

    public func rightMouseDown() -> SelectionResult { .cancelled }

    /// "W × H" in output pixels while dragging (FR-22).
    public var sizeLabel: String? {
        guard let r = dragRect, let scale = DisplayInfo.outputScale(for: r, in: displays) else { return nil }
        let grid = SelectionGeometry.pixelRect(for: r, scale: scale) // same snapping as RegionComposer
        return "\(Int(grid.width)) × \(Int(grid.height))"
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
