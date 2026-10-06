import Foundation
import CoreGraphics

public enum CaptureMode: String, Codable, CaseIterable, Sendable {
    case region, fullScreen, window
}

public struct HotkeyModifiers: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }
    public static let command = HotkeyModifiers(rawValue: 1)
    public static let shift = HotkeyModifiers(rawValue: 2)
    public static let option = HotkeyModifiers(rawValue: 4)
    public static let control = HotkeyModifiers(rawValue: 8)
}

public struct Hotkey: Codable, Hashable, Sendable {
    public var keyCode: UInt32
    public var modifiers: HotkeyModifiers
    public init(keyCode: UInt32, modifiers: HotkeyModifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }
}

public struct Settings: Equatable, Codable, Sendable {
    public var format: ImageFormat
    public var saveDirectory: URL
    public var hotkeys: [CaptureMode: Hotkey]

    public static func defaults() -> Settings {
        let pictures = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Pictures")
        let os: HotkeyModifiers = [.option, .shift]
        return Settings(
            format: .png,
            saveDirectory: pictures.appendingPathComponent("S-Shot"),
            hotkeys: [
                .fullScreen: Hotkey(keyCode: 20, modifiers: os), // ⌥⇧3
                .region: Hotkey(keyCode: 21, modifiers: os),     // ⌥⇧4
                // .window: unassigned by default; ⌥⇧5 is reserved for screen recording.
            ])
    }
}

/// UserDefaults-backed persistence (FR-15).
public struct SettingsStore {
    private static let key = "sshot.settings.v1"
    private let defaults: UserDefaults
    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public func load() -> Settings {
        guard let data = defaults.data(forKey: Self.key),
              let s = try? JSONDecoder().decode(Settings.self, from: data) else { return .defaults() }
        return s
    }

    public func save(_ settings: Settings) {
        if let data = try? JSONEncoder().encode(settings) { defaults.set(data, forKey: Self.key) }
    }
}

public enum HotkeyConflicts {
    private static let systemKeyCodes: Set<UInt32> = [20, 21, 23, 22] // ⌘⇧3 / 4 / 5 / 6

    /// macOS built-in screenshot shortcuts (FR-5).
    public static func isSystemShortcut(_ h: Hotkey) -> Bool {
        h.modifiers == [.command, .shift] && systemKeyCodes.contains(h.keyCode)
    }

    /// ⌥⇧5 is reserved for future screen recording (FR-5).
    public static func isReserved(_ h: Hotkey) -> Bool {
        h.modifiers == [.option, .shift] && h.keyCode == 23
    }

    /// Modes whose hotkey is shared with another mode.
    public static func duplicates(in settings: Settings) -> [CaptureMode] {
        settings.hotkeys.filter { a in
            settings.hotkeys.contains { $0.key != a.key && $0.value == a.value }
        }.map(\.key)
    }
}
