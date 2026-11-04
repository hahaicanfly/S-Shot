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

/// What "Done" produces (FR-25).
public enum OutputAction: String, Codable, CaseIterable, Sendable {
    case copyAndSave, copyOnly, saveOnly
    public var copies: Bool { self != .saveOnly }
    public var saves: Bool { self != .copyOnly }
}

/// Last-used annotation tool and style, restored when the annotator opens (FR-8).
public struct AnnotationPreferences: Equatable, Codable, Sendable {
    public var tool: AnnotationTool = .pen
    public var style: AnnotationStyle = .default
    public var textSize: TextSize = .medium
    public var redactEffect: RedactEffect = .mosaic
    public init() {}

    /// Replaces values that the UI cannot represent (e.g. a line width not offered any more).
    public func sanitized() -> AnnotationPreferences {
        var p = self
        if !AnnotationStyle.allowedLineWidths.contains(p.style.lineWidth) { p.style.lineWidth = AnnotationStyle.default.lineWidth }
        return p
    }
}

public struct Settings: Equatable, Codable, Sendable {
    public var format: ImageFormat
    public var saveDirectory: URL
    public var hotkeys: [CaptureMode: Hotkey]
    public var annotation = AnnotationPreferences()
    public var outputAction = OutputAction.copyAndSave
    /// Output immediately after capture without opening the annotator (FR-25).
    public var skipAnnotation = false
    /// Include the window's drop shadow in window captures (FR-24).
    public var includeWindowShadow = false
    /// Light / dark for the whole app (F-014).
    public var appearance = AppAppearance.system
    /// Off hides "may conflict with the macOS screenshot shortcut"; duplicates still warn (F-014).
    public var showsSystemShortcutWarnings = true
    /// Snap region edges to edges of the frozen screen; Option pauses it (F-017, FR-63).
    public var snapsToEdges = true
    /// The region preset chosen last, restored for the next screenshot; recording never uses it (F-017, FR-61).
    public var lastSelectionPreset = SelectionPreset.freeform
    /// Shutter sound when a capture succeeds; off by default so an update does not suddenly make noise (F-015 DEC-3).
    public var playsCaptureSound = false
    /// Starts a scroll capture, and finishes one in progress; unset by default (F-021 DEC-1, FR-69).
    public var scrollCaptureHotkey: Hotkey?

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
                // .window: unassigned by default; ⌥⇧5 is taken by screen recording (F-013).
            ])
    }
}

extension Settings {
    private enum CodingKeys: String, CodingKey { case format, saveDirectory, hotkeys, annotation, outputAction, skipAnnotation, includeWindowShadow,
                                           appearance, showsSystemShortcutWarnings, snapsToEdges, lastSelectionPreset,
                                           playsCaptureSound, scrollCaptureHotkey }

    /// Fields added after v1 are optional on decode so older saved settings keep the user's choices.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        format = try c.decode(ImageFormat.self, forKey: .format)
        saveDirectory = try c.decode(URL.self, forKey: .saveDirectory)
        hotkeys = try c.decode([CaptureMode: Hotkey].self, forKey: .hotkeys)
        annotation = (try? c.decodeIfPresent(AnnotationPreferences.self, forKey: .annotation))?.sanitized()
            ?? AnnotationPreferences()
        outputAction = (try? c.decodeIfPresent(OutputAction.self, forKey: .outputAction)) ?? .copyAndSave
        skipAnnotation = (try? c.decodeIfPresent(Bool.self, forKey: .skipAnnotation)) ?? false
        includeWindowShadow = (try? c.decodeIfPresent(Bool.self, forKey: .includeWindowShadow)) ?? false
        appearance = (try? c.decodeIfPresent(AppAppearance.self, forKey: .appearance)) ?? .system
        showsSystemShortcutWarnings = (try? c.decodeIfPresent(Bool.self, forKey: .showsSystemShortcutWarnings)) ?? true
        snapsToEdges = (try? c.decodeIfPresent(Bool.self, forKey: .snapsToEdges)) ?? true
        lastSelectionPreset = ((try? c.decodeIfPresent(SelectionPreset.self, forKey: .lastSelectionPreset)) ?? .freeform).sanitized
        playsCaptureSound = (try? c.decodeIfPresent(Bool.self, forKey: .playsCaptureSound)) ?? false
        scrollCaptureHotkey = (try? c.decodeIfPresent(Hotkey.self, forKey: .scrollCaptureHotkey)) ?? nil
    }
}

/// F-014. `system` follows the macOS setting.
public enum AppAppearance: String, CaseIterable, Codable, Sendable {
    case system, light, dark
}

/// UI language (F-014). Kept as the app's own `AppleLanguages` default, which macOS reads at launch,
/// so a change shows after a restart; `system` removes it and the system language applies.
public enum AppLanguage: String, CaseIterable, Sendable {
    case system
    case traditionalChinese = "zh-Hant"
    case english = "en"

    public var appleLanguages: [String]? { self == .system ? nil : [rawValue] }

    /// The choice an app-level `AppleLanguages` value stands for. One set elsewhere (System Settings
    /// can set it per app) to a language S-Shot does not have reads as `system`.
    public init(appleLanguages: [String]?) {
        let first = appleLanguages?.first ?? ""
        self = first.hasPrefix("zh-Hant") ? .traditionalChinese : first.hasPrefix("en") ? .english : .system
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

    /// ⌥⇧5 is taken by screen recording (FR-5, F-013).
    public static func isReserved(_ h: Hotkey) -> Bool {
        h.modifiers == [.option, .shift] && h.keyCode == 23
    }

    public enum Warning: Equatable, Sendable { case duplicate, duplicatesScrollCapture, systemShortcut }

    /// What to show under a capture hotkey row; a duplicate is reported even with system warnings off.
    public static func warning(for mode: CaptureMode, in settings: Settings) -> Warning? {
        guard let h = settings.hotkeys[mode] else { return nil }
        if duplicates(in: settings).contains(mode) { return .duplicate }
        if h == settings.scrollCaptureHotkey { return .duplicatesScrollCapture } // F-021
        if settings.showsSystemShortcutWarnings, isSystemShortcut(h) { return .systemShortcut }
        return nil
    }

    /// Modes whose hotkey is shared with another mode.
    public static func duplicates(in settings: Settings) -> [CaptureMode] {
        settings.hotkeys.filter { a in
            settings.hotkeys.contains { $0.key != a.key && $0.value == a.value }
        }.map(\.key)
    }
}
