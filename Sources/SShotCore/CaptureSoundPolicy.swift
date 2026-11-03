import Foundation

/// What just happened to a capture; only the capture itself makes a sound (FR-60).
public enum CaptureEvent: CaseIterable, Sendable {
    case captured, copied, pinned, saved
}

public enum CaptureSoundPolicy {
    /// Copying, pinning and saving a capture later must never replay the shutter.
    public static func shouldPlay(for event: CaptureEvent, enabled: Bool) -> Bool {
        enabled && event == .captured
    }
}
