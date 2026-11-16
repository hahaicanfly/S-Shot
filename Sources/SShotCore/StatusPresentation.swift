import Foundation

// MARK: - Annotator window (F-010 B)

public enum AnnotatorStatus {
    /// Window title; the size is the output image in pixels.
    public static func title(pixelWidth: Int, pixelHeight: Int) -> String {
        L10n.tr("annotator.title", pixelWidth, pixelHeight)
    }

    /// Title for an opened image file (F-022 DEC-4): "photo.jpg — 1440 × 900".
    public static func title(fileName: String, pixelWidth: Int, pixelHeight: Int) -> String {
        L10n.tr("annotator.title.file", fileName, pixelWidth, pixelHeight)
    }
}

/// Left side of the annotator's status bar: where the preview clipboard stands.
public enum ClipboardStatus: Equatable, Sendable {
    /// The plain capture is on the clipboard.
    case copied
    /// The capture with its annotations is on the clipboard.
    case updated
    /// Something else was copied after us; the next edit takes the clipboard back.
    case replaced
    case failed

    public var text: String {
        switch self {
        case .copied: L10n.tr("clipboard.copied")
        case .updated: L10n.tr("clipboard.updated")
        case .replaced: L10n.tr("clipboard.replaced")
        case .failed: L10n.tr("clipboard.failed")
        }
    }

    public var symbolName: String { isWarning ? "exclamationmark.triangle.fill" : "doc.on.clipboard" }

    /// Shown in the warning colour.
    public var isWarning: Bool { self == .replaced || self == .failed }
}

// MARK: - HUD (F-010 D)

public enum HUDKind: Equatable, Sendable {
    case success, failure, info

    public var symbolName: String {
        switch self {
        case .success: "checkmark.circle.fill"
        case .failure: "xmark.octagon.fill"
        case .info: "info.circle.fill"
        }
    }
}

/// What a HUD toast shows. Only saved files get a thumbnail and file name.
public struct HUDContent: Equatable, Sendable {
    public let kind: HUDKind
    public let message: String
    public let detail: String?
    public let thumbnailURL: URL?

    public init(kind: HUDKind, message: String, detail: String? = nil, thumbnailURL: URL? = nil) {
        self.kind = kind; self.message = message; self.detail = detail; self.thumbnailURL = thumbnailURL
    }

    /// Confirmation after "Done" or "skip annotation" (FR-10).
    public static func output(_ result: OutputResult) -> HUDContent {
        HUDContent(kind: .success, message: result.message,
                   detail: result.savedURL?.lastPathComponent, thumbnailURL: result.savedURL)
    }
}

// MARK: - Status-bar menu (F-010 F)

extension Hotkey {
    private static let keyNames: [UInt32: String] = [
        0: "A", 11: "B", 8: "C", 2: "D", 14: "E", 3: "F", 5: "G", 4: "H", 34: "I", 38: "J", 40: "K", 37: "L", 46: "M",
        45: "N", 31: "O", 35: "P", 12: "Q", 15: "R", 1: "S", 17: "T", 32: "U", 9: "V", 13: "W", 7: "X", 16: "Y", 6: "Z",
        18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 22: "6", 26: "7", 28: "8", 25: "9", 29: "0",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10",
    ]

    /// e.g. "⌥⇧4", in the order macOS menus use.
    public var displayString: String {
        var s = ""
        if modifiers.contains(.control) { s += "⌃" }
        if modifiers.contains(.option) { s += "⌥" }
        if modifiers.contains(.shift) { s += "⇧" }
        if modifiers.contains(.command) { s += "⌘" }
        return s + (Self.keyNames[keyCode] ?? "Key\(keyCode)")
    }

    /// `NSMenuItem.keyEquivalent` for this key (modifiers go in the mask), or nil for unnamed keys.
    /// Letters are lowercase because an uppercase equivalent implies Shift.
    public var menuKeyEquivalent: String? {
        guard let name = Self.keyNames[keyCode] else { return nil }
        if name.count > 1, name.hasPrefix("F"), let n = Int(name.dropFirst()) {
            return String(UnicodeScalar(0xF704 + n - 1)!) // NSF1FunctionKey = 0xF704
        }
        return name.lowercased()
    }
}

/// One capture command in the status-bar menu, with the hotkey currently bound to it.
public struct CaptureMenuItem: Equatable, Sendable {
    public let mode: CaptureMode
    public let title: String
    public let symbolName: String
    public let hotkey: Hotkey?
}

public enum CaptureMenu {
    private static let entries: [(CaptureMode, String, String)] = [
        (.region, "menu.capture.region", "rectangle.dashed"),
        (.fullScreen, "menu.capture.fullScreen", "display"),
        (.window, "menu.capture.window", "macwindow"),
    ]

    public static func items(hotkeys: [CaptureMode: Hotkey]) -> [CaptureMenuItem] {
        entries.map { CaptureMenuItem(mode: $0.0, title: L10n.tr($0.1), symbolName: $0.2, hotkey: hotkeys[$0.0]) }
    }

    /// Delay choices for the "delayed capture" submenu (FR-26); the choice is not persisted.
    public static let delaySeconds = [3, 5, 10]
    public static let defaultDelay = 3

    public static func delayLabel(_ seconds: Int) -> String { L10n.tr("menu.delay.seconds", seconds) }
}
