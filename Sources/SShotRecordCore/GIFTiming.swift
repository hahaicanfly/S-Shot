import CoreGraphics

/// Frame rates offered by the GIF buttons in the recording editor (F-013 DEC-3).
public enum GIFFrameRate: Int, CaseIterable, Sendable {
    case fps10 = 10
    case fps20 = 20
    case fps50 = 50

    public static let `default`: GIFFrameRate = .fps10

    public var title: String { "\(rawValue)" }
    /// GIF stores delays in 1/100 s; every offered rate divides 100, so no drift builds up.
    public var centiseconds: Int { 100 / rawValue }
    public var delay: Double { Double(centiseconds) / 100 }
}

public enum GIFSchedule {
    /// Sample times for a clip of `duration` seconds: one per frame delay from 0, keeping a partial last frame.
    public static func frameTimes(duration: Double, rate: GIFFrameRate) -> [Double] {
        guard duration.isFinite, duration > 0 else { return [] }
        let count = max(1, Int((duration * Double(rate.rawValue) - 1e-9).rounded(.up)))
        // Integer centiseconds avoid accumulating float error over long clips.
        return (0..<count).map { Double($0 * rate.centiseconds) / 100 }
    }

    /// Sample times (absolute, in the clip) of a trimmed export: the whole-clip schedule of the range's
    /// length, shifted to the range start (F-020 FR-65). A full range gives exactly the untrimmed times.
    public static func frameTimes(range: TrimRange, rate: GIFFrameRate) -> [Double] {
        let times = frameTimes(duration: range.length, rate: rate)
        return range.start == 0 ? times : times.map { range.start + $0 }
    }

    /// GIF output size: 1x (points) of the recorded pixels (DEC-5), never below 1 × 1.
    public static func outputSize(pixelWidth: Int, pixelHeight: Int, scale: CGFloat) -> (width: Int, height: Int) {
        let s = scale.isFinite && scale > 0 ? scale : 1
        return (max(1, Int((CGFloat(pixelWidth) / s).rounded())), max(1, Int((CGFloat(pixelHeight) / s).rounded())))
    }
}
