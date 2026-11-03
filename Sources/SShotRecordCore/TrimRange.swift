import Foundation

/// The part of a recording that is kept when it is exported (F-020 FR-64).
/// Values are seconds on a 1/600 s grid (divisible by the common frame rates), clamped to the clip,
/// and never shorter than `minLength` unless the whole clip is shorter than that.
public struct TrimRange: Equatable, Sendable {
    /// Shortest range the editor allows (DEC-6).
    public static let minLength = 0.2
    /// Cut points snap to multiples of 1/`grid` s.
    public static let grid = 600.0

    public let duration: Double
    public let start: Double
    public let end: Double

    public var length: Double { end - start }
    /// True when nothing is cut, so exports can take the untrimmed path.
    public var isFull: Bool { start <= 0 && end >= duration }

    /// The whole clip. A non-finite or negative `duration` gives an empty range.
    public init(duration: Double) {
        let d = duration.isFinite && duration > 0 ? duration : 0
        self.duration = d
        start = 0
        end = d
    }

    /// Normalises the cut points: non-finite values fall back to the clip's ends, both are clamped into
    /// the clip and snapped to the grid, reversed or too-close points are pushed apart to `minLength`.
    public init(duration: Double, start: Double, end: Double) {
        let d = duration.isFinite && duration > 0 ? duration : 0
        self.duration = d
        guard d >= Self.minLength else {
            self.start = 0
            self.end = d
            return
        }
        var s = min(max(start.isFinite ? start : 0, 0), d)
        var e = min(max(end.isFinite ? end : d, 0), d)
        s = (s * Self.grid).rounded() / Self.grid
        e = (e * Self.grid).rounded() / Self.grid
        // Less than a grid step from an end of the clip counts as that end.
        if s < 0.5 / Self.grid { s = 0 }
        if d - e < 0.5 / Self.grid { e = d }
        if e < s + Self.minLength {
            e = (s + Self.minLength) * Self.grid
            e = e.rounded(.up) / Self.grid
            if e > d {
                e = d
                s = ((d - Self.minLength) * Self.grid).rounded(.down) / Self.grid
            }
        }
        self.start = s
        self.end = min(e, d)
    }

    /// Moves the start; it stops `minLength` before the end.
    public func settingStart(_ value: Double) -> TrimRange {
        guard value.isFinite else { return self }
        return TrimRange(duration: duration, start: min(value, end - Self.minLength), end: end)
    }

    /// Moves the end; it stops `minLength` after the start.
    public func settingEnd(_ value: Double) -> TrimRange {
        guard value.isFinite else { return self }
        return TrimRange(duration: duration, start: start, end: max(value, start + Self.minLength))
    }

    public func reset() -> TrimRange { TrimRange(duration: duration) }

    /// A playback position limited to the range.
    public func clamp(_ time: Double) -> Double { min(max(time, start), end) }

    /// `m:ss.f` with one decimal, for the start, end and length shown in the editor.
    public static func timeText(_ seconds: Double) -> String {
        let tenths = seconds.isFinite && seconds > 0 ? Int((seconds * 10).rounded()) : 0
        return String(format: "%d:%02d.%d", tenths / 600, (tenths % 600) / 10, tenths % 10)
    }
}
