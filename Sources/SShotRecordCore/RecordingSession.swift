public enum RecordingPhase: Equatable, Sendable { case idle, selecting, starting, recording, paused, stopping }

/// What the app must do after a toggle.
public enum RecordingCommand: Equatable, Sendable { case none, beginSelection, stop }

/// ⌥⇧5 / menu state for one recording at a time (F-013).
public struct RecordingSession: Sendable {
    public private(set) var phase: RecordingPhase = .idle
    /// Stop pressed before the stream had started; honoured as soon as it does.
    private var stopRequested = false

    public init() {}

    public var canStart: Bool { phase == .idle }
    /// Something is (about to be) recorded: show the stop state in the menu bar.
    public var isActive: Bool { [.starting, .recording, .paused, .stopping].contains(phase) }
    public var isPaused: Bool { phase == .paused }

    /// The recording hotkey: start a region recording, or stop (also while paused). While selecting the overlay owns the keyboard and Esc
    /// cancels; the hotkey does nothing then (DEC-14).
    public mutating func toggle() -> RecordingCommand {
        switch phase {
        case .idle: phase = .selecting; return .beginSelection
        case .selecting: return .none
        case .starting: stopRequested = true; return .none
        case .recording, .paused: phase = .stopping; return .stop
        case .stopping: return .none
        }
    }

    /// v3: the control bar's pause button. False unless recording.
    public mutating func pause() -> Bool {
        guard phase == .recording else { return false }
        phase = .paused
        return true
    }

    public mutating func resume() -> Bool {
        guard phase == .paused else { return false }
        phase = .recording
        return true
    }

    /// Full-screen recording skips the selection. False if busy.
    public mutating func startWithoutSelection() -> Bool {
        guard phase == .idle else { return false }
        phase = .starting
        return true
    }

    /// The overlay closed. True when the recording should start.
    public mutating func selectionEnded(selected: Bool) -> Bool {
        guard phase == .selecting else { return false }
        phase = selected ? .starting : .idle
        return selected
    }

    /// The stream is running. Returns `.stop` if stop was pressed meanwhile.
    public mutating func didStart() -> RecordingCommand {
        guard phase == .starting else { return .none }
        if stopRequested {
            stopRequested = false
            phase = .stopping
            return .stop
        }
        phase = .recording
        return .none
    }

    /// Finished or failed, from any phase.
    public mutating func didEnd() {
        phase = .idle
        stopRequested = false
    }
}
