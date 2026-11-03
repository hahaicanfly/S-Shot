import Foundation
import CoreGraphics

/// Region-selection preset (F-017, FR-61): free, a locked aspect ratio, or a fixed output size in pixels.
public enum SelectionPreset: Equatable, Hashable, Codable, Sendable {
    case freeform
    case ratio(Int, Int)
    case fixed(Int, Int)

    public static let builtInRatios: [SelectionPreset] = [.ratio(1, 1), .ratio(4, 3), .ratio(3, 2), .ratio(16, 9), .ratio(9, 16)]
    public static let builtInFixed: [SelectionPreset] = [.fixed(1280, 720), .fixed(1920, 1080), .fixed(1080, 1920)]

    /// Largest accepted ratio term or fixed pixel side.
    static let maxTerm = 20_000

    /// Width / height, nil when free.
    public var aspect: CGFloat? {
        switch self {
        case .freeform: nil
        case .ratio(let w, let h), .fixed(let w, let h): CGFloat(w) / CGFloat(h)
        }
    }

    /// Output pixel size for `.fixed`.
    public var fixedPixelSize: (width: Int, height: Int)? {
        if case .fixed(let w, let h) = self { (w, h) } else { nil }
    }

    public var isFreeform: Bool { self == .freeform }

    /// `.freeform` for values that cannot describe a rectangle (e.g. from damaged saved settings).
    public var sanitized: SelectionPreset {
        switch self {
        case .freeform: return .freeform
        case .ratio(let w, let h), .fixed(let w, let h):
            return (1...Self.maxTerm).contains(w) && (1...Self.maxTerm).contains(h) ? self : .freeform
        }
    }

    public var displayName: String {
        switch self {
        case .freeform: L10n.tr("selection.preset.freeform")
        case .ratio(let w, let h): "\(w):\(h)"
        case .fixed(let w, let h): "\(w) × \(h)"
        }
    }

    /// "W:H", "WxH" or "W×H" (whole numbers) as a ratio reduced by the common divisor; nil if unusable.
    public static func parseRatio(_ text: String) -> SelectionPreset? {
        let parts = text.split(omittingEmptySubsequences: false, whereSeparator: { ":x×X".contains($0) })
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, let w = Int(parts[0]), let h = Int(parts[1]),
              (1...maxTerm).contains(w), (1...maxTerm).contains(h) else { return nil }
        let d = gcd(w, h)
        return .ratio(w / d, h / d)
    }

    private static func gcd(_ a: Int, _ b: Int) -> Int { b == 0 ? a : gcd(b, a % b) }
}
