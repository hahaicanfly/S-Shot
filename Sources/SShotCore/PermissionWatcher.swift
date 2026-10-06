import Foundation

/// Polls a permission probe until it succeeds, gives up, or is cancelled (FR-6).
public struct PermissionWatcher: Sendable {
    private let probe: @Sendable () -> Bool
    private let sleep: @Sendable (Duration) async throws -> Void
    private let interval: Duration
    private let maxAttempts: Int

    public init(probe: @escaping @Sendable () -> Bool,
                sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
                interval: Duration = .seconds(1), maxAttempts: Int = 120) {
        self.probe = probe; self.sleep = sleep; self.interval = interval; self.maxAttempts = maxAttempts
    }

    /// True as soon as the probe succeeds; false after `maxAttempts` probes or on cancellation.
    public func waitForGrant() async -> Bool {
        for attempt in 1...max(1, maxAttempts) {
            if probe() { return true }
            guard attempt < maxAttempts else { break }
            do { try await sleep(interval) } catch { return false }
        }
        return false
    }
}
