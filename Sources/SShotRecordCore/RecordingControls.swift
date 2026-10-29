import Foundation
import CoreGraphics

/// Recorded time for the control bar: wall time since start, minus pauses (F-013 v3).
public struct RecordingClock: Sendable {
    private var startedAt: Date?
    private var pausedAt: Date?
    private var pausedTotal: TimeInterval = 0

    public init() {}

    public mutating func start(at date: Date) {
        startedAt = date
        pausedAt = nil
        pausedTotal = 0
    }

    public mutating func pause(at date: Date) {
        guard startedAt != nil, pausedAt == nil else { return }
        pausedAt = date
    }

    public mutating func resume(at date: Date) {
        guard let pausedAt else { return }
        pausedTotal += date.timeIntervalSince(pausedAt)
        self.pausedAt = nil
    }

    public func elapsed(at date: Date) -> TimeInterval {
        guard let startedAt else { return 0 }
        return max(0, (pausedAt ?? date).timeIntervalSince(startedAt) - pausedTotal)
    }
}

extension RecordingText {
    /// "● 00:12" while recording, "已暫停 00:12" while paused.
    public static func controlLabel(elapsed: TimeInterval, paused: Bool) -> String {
        L10n.tr(paused ? "controls.label.paused" : "controls.label.recording", duration(elapsed))
    }
}

/// Where the control bar goes, in global top-left points (v3): centred below the recorded region,
/// above it when there is no room, otherwise inside at the bottom of the screen.
public enum RecordingControlsLayout {
    /// Clears the red frame (drawn 5 pt outside the region) with some air.
    public static let gap: CGFloat = 13
    public static let insideMargin: CGFloat = 24
    public static let edgeMargin: CGFloat = 8

    /// `region` nil = full screen; `visible` = the screen's area outside the menu bar and Dock.
    public static func frame(barSize: CGSize, region: CGRect?, visible: CGRect) -> CGRect {
        let anchor = region ?? visible
        let below = anchor.maxY + gap
        let above = anchor.minY - gap - barSize.height
        let y: CGFloat
        if region != nil, below + barSize.height <= visible.maxY - edgeMargin {
            y = below
        } else if region != nil, above >= visible.minY + edgeMargin {
            y = above
        } else {
            y = visible.maxY - insideMargin - barSize.height
        }
        let x = min(max(anchor.midX - barSize.width / 2, visible.minX + edgeMargin),
                    visible.maxX - edgeMargin - barSize.width)
        return CGRect(origin: CGPoint(x: x, y: y), size: barSize)
    }
}
