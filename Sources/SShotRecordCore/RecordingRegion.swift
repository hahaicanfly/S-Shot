import CoreGraphics
import SShotCore

/// What one recording covers: a single display and a rect on it.
public struct RecordingTarget: Equatable, Sendable {
    public let displayID: UInt32
    /// Display-local points, top-left origin (ScreenCaptureKit `sourceRect`).
    public let sourceRect: CGRect
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let scale: CGFloat
}

public enum RecordingRegion {
    public static func fullDisplay(_ display: DisplayInfo) -> RecordingTarget {
        target(local: CGRect(origin: .zero, size: display.bounds.size), on: display)
    }

    /// `rect` is in global top-left coordinates (as the overlay returns it). A stream records one display
    /// (DEC-6), so the region is clipped to the display holding its centre, or the one it overlaps most.
    /// Nil when nothing usable is left.
    public static func target(for rect: CGRect, in displays: [DisplayInfo]) -> RecordingTarget? {
        let centre = CGPoint(x: rect.midX, y: rect.midY)
        let byOverlap = SelectionGeometry.display(for: rect, in: displays.map { (id: $0.id, bounds: $0.bounds) })
        guard let display = DisplayInfo.containing(centre, in: displays) ?? displays.first(where: { $0.id == byOverlap })
        else { return nil }
        let clipped = rect.intersection(display.bounds)
        guard !clipped.isNull, SelectionGeometry.isValid(clipped) else { return nil }
        return target(local: clipped.offsetBy(dx: -display.bounds.minX, dy: -display.bounds.minY), on: display)
    }

    /// H.264 needs even dimensions: round the pixel size down to even and shrink the rect to match.
    private static func target(local: CGRect, on display: DisplayInfo) -> RecordingTarget {
        func even(_ points: CGFloat) -> Int { Int((points * display.scale).rounded(.down)) & ~1 }
        let w = even(local.width), h = even(local.height)
        let size = CGSize(width: CGFloat(w) / display.scale, height: CGFloat(h) / display.scale)
        return RecordingTarget(displayID: display.id, sourceRect: CGRect(origin: local.origin, size: size),
                               pixelWidth: w, pixelHeight: h, scale: display.scale)
    }
}
