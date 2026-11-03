import Foundation

/// Folds identical consecutive GIF frames into one frame with a longer delay (F-020 FR-68).
/// The sampling schedule is unchanged; only the number of written frames drops, and the sum of the
/// delays always equals frame count × delay, so the clip's timing (FR-46, FR-47) is preserved.
public struct GIFRunBuilder: Sendable {
    /// GIF stores a delay in a 16-bit number of centiseconds.
    public static let maxCentiseconds = 65_535

    private let step: Int
    private var open = 0

    public init(centisecondsPerFrame: Int) { step = max(1, centisecondsPerFrame) }

    /// Adds the next sampled frame. Returns the delay of the earlier run that this frame closes, when it
    /// starts a new one (the first frame, a different frame, or a run that would pass the GIF limit).
    public mutating func add(identicalToPrevious: Bool) -> Int? {
        if open > 0, identicalToPrevious, open + step <= Self.maxCentiseconds {
            open += step
            return nil
        }
        let closed = open > 0 ? open : nil
        open = step
        return closed
    }

    /// The delay of the run still open after the last frame.
    public mutating func finish() -> Int? {
        defer { open = 0 }
        return open > 0 ? open : nil
    }
}

public enum GIFDelayMerger {
    /// Delays (centiseconds) of the frames to write. `identicalToPrevious[i]` says sample i equals sample i-1.
    public static func merge(identicalToPrevious: [Bool], centisecondsPerFrame: Int) -> [Int] {
        var builder = GIFRunBuilder(centisecondsPerFrame: centisecondsPerFrame)
        var runs = identicalToPrevious.compactMap { builder.add(identicalToPrevious: $0) }
        if let last = builder.finish() { runs.append(last) }
        return runs
    }
}
