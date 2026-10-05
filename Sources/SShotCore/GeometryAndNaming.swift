import Foundation
import CoreGraphics

public enum ImageFormat: String, Codable, Sendable {
    case png
    case jpg

    public var fileExtension: String { rawValue }
}

public enum SelectionGeometry {
    public static let minimumSide: CGFloat = 4

    /// Normalized rect for a drag in any direction (FR-1).
    public static func normalizedRect(from a: CGPoint, to b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    /// Selections smaller than 4pt on either side are treated as cancel (FR-1).
    public static func isValid(_ rect: CGRect) -> Bool {
        rect.width >= minimumSide && rect.height >= minimumSide
    }

    /// Converts a point rect to whole-pixel rect, expanding outward so nothing is lost (FR-14).
    public static func pixelRect(for rect: CGRect, scale: CGFloat) -> CGRect {
        let minX = (rect.minX * scale).rounded(.down)
        let minY = (rect.minY * scale).rounded(.down)
        let maxX = (rect.maxX * scale).rounded(.up)
        let maxY = (rect.maxY * scale).rounded(.up)
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    public static func clipped(_ rect: CGRect, to bounds: CGRect) -> CGRect {
        rect.intersection(bounds)
    }

    /// Whole-pixel size for a point size, rounded up so no edge pixel is lost.
    public static func pixelSize(for size: CGSize, scale: CGFloat) -> (width: Int, height: Int) {
        (Int((size.width * scale).rounded(.up)), Int((size.height * scale).rounded(.up)))
    }

    /// The display that contains most of `rect` (same coordinate space as the bounds), or nil if none overlap.
    public static func display(for rect: CGRect, in displays: [(id: UInt32, bounds: CGRect)]) -> UInt32? {
        func area(_ r: CGRect) -> CGFloat { r.isNull ? 0 : r.width * r.height }
        let best = displays.max { area($0.bounds.intersection(rect)) < area($1.bounds.intersection(rect)) }
        guard let best, area(best.bounds.intersection(rect)) > 0 else { return nil }
        return best.id
    }
}

public enum FileNamer {
    /// `S-Shot yyyy-MM-dd HH.mm.ss.<ext>` with ` (n)` suffix on collision (FR-13).
    public static func fileName(date: Date, format: ImageFormat, existing: Set<String>,
                                timeZone: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let stem = "S-Shot \(f.string(from: date))"
        let ext = format.fileExtension
        var candidate = "\(stem).\(ext)"
        var n = 2
        while existing.contains(candidate) {
            candidate = "\(stem) (\(n)).\(ext)"
            n += 1
        }
        return candidate
    }
}
