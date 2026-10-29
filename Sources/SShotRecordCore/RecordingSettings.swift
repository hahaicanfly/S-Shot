import Foundation
import CoreGraphics
import SShotCore

public enum RecordingFrameRate: Int, CaseIterable, Codable, Sendable {
    case fps30 = 30
    case fps60 = 60

    public var title: String { "\(rawValue)" }
}

/// GIF output size (v2). 1x = points; 2x = twice that, capped at the recorded pixels, so a
/// recording from a 1x display is never upscaled.
public enum GIFScale: String, CaseIterable, Codable, Sendable {
    case oneX
    case twoX

    public var title: String { self == .oneX ? "1x" : "2x" }

    /// What to divide the recorded pixel size by.
    public func divisor(forRecordingScale scale: CGFloat) -> CGFloat {
        self == .oneX ? scale : max(1, scale / 2)
    }
}

extension GIFFrameRate: Codable {}

/// The "錄影" settings tab and the recording hotkey (F-013 v2, DEC-15). Kept apart from the
/// screenshot `Settings`; the defaults are the behaviour before these settings existed (DEC-16).
public struct RecordingSettings: Codable, Equatable, Sendable {
    public static let defaultHotkey = Hotkey(keyCode: 23, modifiers: [.option, .shift]) // ⌥⇧5

    /// nil = cleared; recording then starts from the menu only.
    public var hotkey: Hotkey? = Self.defaultHotkey
    public var showsCursor = true
    public var showsClicks = false
    public var frameRate: RecordingFrameRate = .fps60
    /// The red frame around the region while recording.
    public var showsFrame = true
    /// Preselected in the editor; each export can still pick another.
    public var gifRate: GIFFrameRate = .default
    public var gifScale: GIFScale = .oneX
    /// Off = play once (no loop count written).
    public var gifLoops = true

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case hotkey, showsCursor, showsClicks, frameRate, showsFrame, gifRate, gifScale, gifLoops
    }

    /// Missing fields take their defaults; a stored null hotkey stays cleared.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = RecordingSettings()
        hotkey = c.contains(.hotkey) ? try c.decodeIfPresent(Hotkey.self, forKey: .hotkey) : d.hotkey
        showsCursor = try c.decodeIfPresent(Bool.self, forKey: .showsCursor) ?? d.showsCursor
        showsClicks = try c.decodeIfPresent(Bool.self, forKey: .showsClicks) ?? d.showsClicks
        frameRate = try c.decodeIfPresent(RecordingFrameRate.self, forKey: .frameRate) ?? d.frameRate
        showsFrame = try c.decodeIfPresent(Bool.self, forKey: .showsFrame) ?? d.showsFrame
        gifRate = try c.decodeIfPresent(GIFFrameRate.self, forKey: .gifRate) ?? d.gifRate
        gifScale = try c.decodeIfPresent(GIFScale.self, forKey: .gifScale) ?? d.gifScale
        gifLoops = try c.decodeIfPresent(Bool.self, forKey: .gifLoops) ?? d.gifLoops
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(hotkey, forKey: .hotkey) // explicit null when cleared
        try c.encode(showsCursor, forKey: .showsCursor)
        try c.encode(showsClicks, forKey: .showsClicks)
        try c.encode(frameRate, forKey: .frameRate)
        try c.encode(showsFrame, forKey: .showsFrame)
        try c.encode(gifRate, forKey: .gifRate)
        try c.encode(gifScale, forKey: .gifScale)
        try c.encode(gifLoops, forKey: .gifLoops)
    }
}

public struct RecordingSettingsStore {
    public static let key = "sshot.recording.v1"
    private let defaults: UserDefaults
    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public func load() -> RecordingSettings {
        guard let data = defaults.data(forKey: Self.key),
              let s = try? JSONDecoder().decode(RecordingSettings.self, from: data) else { return RecordingSettings() }
        return s
    }

    public func save(_ settings: RecordingSettings) {
        if let data = try? JSONEncoder().encode(settings) { defaults.set(data, forKey: Self.key) }
    }
}

/// Warnings for the recording hotkey row, and the extra one for a capture row that takes it.
public enum RecordingHotkeyConflicts {
    public static func warning(recording: Hotkey?, captures: [CaptureMode: Hotkey],
                               showsSystemWarnings: Bool = true) -> String? {
        guard let h = recording else { return nil }
        if captures.values.contains(h) { return L10n.tr("hotkeys.duplicateCapture") }
        if showsSystemWarnings, HotkeyConflicts.isSystemShortcut(h) { return L10n.tr("hotkeys.systemConflict") }
        return nil
    }

    public static func captureWarning(_ hotkey: Hotkey?, recording: Hotkey?) -> String? {
        guard let hotkey, hotkey == recording else { return nil }
        return L10n.tr("hotkeys.duplicateRecording")
    }
}
