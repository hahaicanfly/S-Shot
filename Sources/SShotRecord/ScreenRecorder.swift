import AVFoundation
import ScreenCaptureKit
import Synchronization
import SShotRecordCore

/// Records one target straight to MP4 (H.264) files with `SCRecordingOutput` (F-013 DEC-1/5).
/// S-Shot's own windows (frame, controls, cards, HUD) are left out of the recording (DEC-7).
/// Pausing (v3) ends the current segment file while the stream keeps running; resuming starts a
/// new one. Joining the segments is the caller's job (`ClipJoiner`).
@MainActor
public final class ScreenRecorder {
    public enum Failure: LocalizedError {
        case displayNotFound, timedOut, notRecording
        public var errorDescription: String? {
            switch self {
            case .displayNotFound: L10n.tr("error.recording.displayNotFound")
            case .timedOut: L10n.tr("error.recording.timedOut")
            case .notRecording: L10n.tr("error.recording.notRecording")
            }
        }
    }

    /// How long to wait for the recording output to confirm a start, or a finished file (finalizing a
    /// long recording can take a while).
    private static let startTimeout: Duration = .seconds(5)
    private static let finishTimeout: Duration = .seconds(30)

    /// The stream stopped on its own (e.g. the display went away); the file may still be usable.
    public var onUnexpectedStop: ((Error) -> Void)?

    private var stream: SCStream?
    private var streamEvents: StreamEvents?
    /// Which stream a stop callback belongs to, so a late one cannot end the next recording (review v3 W2).
    private var streamToken: UUID?
    /// The segment being written; nil while paused.
    private var segment: (output: SCRecordingOutput, events: RecordingEvents)?

    public init() {}

    /// Show S-Shot's own on-screen windows (frame, controls) before calling this, so they exist when
    /// the filter is made.
    public func start(_ target: RecordingTarget, to url: URL, settings: RecordingSettings) async throws {
        // All windows, not only on-screen ones: a menu-bar app with nothing else showing is missing from
        // the on-screen list, and then nothing of S-Shot was excluded (the red frame got recorded).
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let display = content.displays.first(where: { $0.displayID == target.displayID }) else {
            throw Failure.displayNotFound
        }
        let pid = ProcessInfo.processInfo.processIdentifier
        let filter = if let me = content.applications.first(where: { $0.processID == pid }) {
            SCContentFilter(display: display, excludingApplications: [me], exceptingWindows: [])
        } else {
            SCContentFilter(display: display,
                            excludingWindows: content.windows.filter { $0.owningApplication?.processID == pid })
        }
        let config = SCStreamConfiguration()
        config.sourceRect = target.sourceRect
        config.width = target.pixelWidth
        config.height = target.pixelHeight
        config.showsCursor = settings.showsCursor
        // Click circles are drawn only for BGRA output (SCStreamConfiguration.showMouseClicks).
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showMouseClicks = settings.showsClicks
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(settings.frameRate.rawValue))

        let token = UUID()
        let streamEvents = StreamEvents { [weak self] error in
            Task { @MainActor in
                guard let self, self.streamToken == token else { return }
                self.onUnexpectedStop?(error)
            }
        }
        let stream = SCStream(filter: filter, configuration: config, delegate: streamEvents)
        self.stream = stream
        self.streamEvents = streamEvents
        streamToken = token
        do {
            let events = try addSegment(to: url)
            try await stream.startCapture()
            try await Self.confirm(events, within: Self.startTimeout) { try await $0.started() }
        } catch {
            try? await stream.stopCapture()
            self.stream = nil
            self.streamEvents = nil
            streamToken = nil
            segment = nil
            throw error
        }
    }

    /// Ends the current segment file; the stream keeps running.
    public func pause() async throws {
        guard let stream, let (output, events) = segment else { return }
        // Cleared only once removed: if removal fails, stop() still waits for this file (review v3).
        try stream.removeRecordingOutput(output)
        segment = nil
        try await Self.confirm(events, within: Self.finishTimeout) { try await $0.finished() }
    }

    /// Starts a new segment file.
    public func resume(to url: URL) async throws {
        guard stream != nil, segment == nil else { return }
        let events = try addSegment(to: url)
        try await Self.confirm(events, within: Self.startTimeout) { try await $0.started() }
    }

    /// Stops the stream and waits until the current segment file (if not paused) is complete.
    public func stop() async throws {
        guard let stream else { return }
        let events = segment?.events
        self.stream = nil
        streamEvents = nil
        streamToken = nil
        segment = nil
        // Already stopped when the stream ended on its own; the file outcome below is what matters.
        try? await stream.stopCapture()
        if let events { try await Self.confirm(events, within: Self.finishTimeout) { try await $0.finished() } }
    }

    private func addSegment(to url: URL) throws -> RecordingEvents {
        guard let stream else { throw Failure.notRecording }
        let file = SCRecordingOutputConfiguration()
        file.outputURL = url
        file.outputFileType = .mp4
        file.videoCodecType = .h264
        let events = RecordingEvents()
        let output = SCRecordingOutput(configuration: file, delegate: events)
        try stream.addRecordingOutput(output)
        segment = (output, events)
        return events
    }

    /// Review W1: if ScreenCaptureKit never calls back (e.g. the stream died first), fail instead of
    /// leaving the session stuck in starting/stopping.
    private static func confirm(_ events: RecordingEvents, within limit: Duration,
                                _ wait: (RecordingEvents) async throws -> Void) async throws {
        let timeout = Task {
            try await Task.sleep(for: limit)
            events.fail(Failure.timedOut)
        }
        defer { timeout.cancel() }
        try await wait(events)
    }
}

/// Reports a stream that stops on its own (callbacks arrive on arbitrary queues).
private final class StreamEvents: NSObject, SCStreamDelegate, Sendable {
    private let onStop: @Sendable (any Error) -> Void

    init(onStop: @escaping @Sendable (any Error) -> Void) { self.onStop = onStop }

    func stream(_ stream: SCStream, didStopWithError error: any Error) { onStop(error) }
}

/// Bridges one segment's recording-output callbacks (arbitrary queues) to async waits.
private final class RecordingEvents: NSObject, SCRecordingOutputDelegate, Sendable {
    private enum Milestone { case started, finished }
    private struct State {
        var reached: Set<Milestone> = []
        var error: (any Error)?
        var waiters: [(Milestone, CheckedContinuation<Void, any Error>)] = []
    }

    private let state = Mutex(State())

    func started() async throws { try await wait(for: .started) }
    func finished() async throws { try await wait(for: .finished) }
    func fail(_ error: any Error) { settle(nil, error: error) }

    private func wait(for milestone: Milestone) async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, any Error>) in
            let outcome: Result<Void, any Error>? = state.withLock { s in
                if let error = s.error { return .failure(error) }
                if s.reached.contains(milestone) { return .success(()) }
                s.waiters.append((milestone, c))
                return nil
            }
            if let outcome { c.resume(with: outcome) }
        }
    }

    private func settle(_ milestone: Milestone?, error: (any Error)? = nil) {
        let ready = state.withLock { s -> [(CheckedContinuation<Void, any Error>, Result<Void, any Error>)] in
            if let error, s.error == nil { s.error = error }
            if let milestone { s.reached.insert(milestone) }
            var ready: [(CheckedContinuation<Void, any Error>, Result<Void, any Error>)] = []
            s.waiters.removeAll { m, c in
                if let e = s.error { ready.append((c, .failure(e))); return true }
                guard s.reached.contains(m) else { return false }
                ready.append((c, .success(())))
                return true
            }
            return ready
        }
        for (c, outcome) in ready { c.resume(with: outcome) }
    }

    func recordingOutputDidStartRecording(_ recordingOutput: SCRecordingOutput) { settle(.started) }
    func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) { settle(.finished) }
    func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: any Error) {
        settle(nil, error: error)
    }
}
