import AVFoundation
import SShotCore

/// The shutter sound (FR-60). Everything audio happens on one background queue: the AppKit convenience sound class can freeze the app
/// when the output device is slow to wake (Bluetooth, HDMI), so the main thread never touches the player.
final class CaptureSound: @unchecked Sendable {
    private let queue = DispatchQueue(label: "app.sshot.capture-sound", qos: .userInitiated)
    private var player: AVAudioPlayer? // only touched on `queue`
    private var loadFailed = false

    /// Loads and primes the player ahead of the first capture (call when the setting is, or becomes, on).
    func prepare(enabled: Bool) {
        guard enabled else { return }
        queue.async { _ = self.readyPlayer() }
    }

    /// Plays the sound for a successful capture when enabled. Copying, pinning and saving never call this.
    func captured(enabled: Bool) {
        guard CaptureSoundPolicy.shouldPlay(for: .captured, enabled: enabled) else { return }
        queue.async {
            guard let player = self.readyPlayer() else { return }
            player.currentTime = 0
            player.play()
        }
    }

    private func readyPlayer() -> AVAudioPlayer? {
        if let player { return player }
        guard !loadFailed else { return nil }
        guard let url = Bundle.module.url(forResource: "capture-shutter", withExtension: "wav"),
              let loaded = try? AVAudioPlayer(contentsOf: url) else {
            loadFailed = true // a missing or unreadable sound stays silent; the capture itself is unaffected
            return nil
        }
        loaded.prepareToPlay()
        player = loaded
        return loaded
    }
}
