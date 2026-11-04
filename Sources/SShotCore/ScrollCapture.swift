import Foundation
import CoreGraphics

// F-021 phase 1: scroll capture. Everything here is plain logic; the stream of frames, the panel and
// the flow live in the app. Tunable numbers are collected in `ScrollCaptureLimits` and `ScrollRegion`.

/// Numbers that bound a scroll capture (FR-72, DEC-5, DEC-6).
public enum ScrollCaptureLimits {
    /// Tallest long image, in pixels; reaching it finishes the capture.
    public static let maxHeight = 30_000
    /// Shortest time between two frames (at most 20 per second); a frame is taken only after the last
    /// one was handled, so a slow frame never piles up.
    public static let frameInterval: Duration = .milliseconds(50)
}

/// What one scroll capture covers: a rect on a single display, on that display's pixel grid.
public struct ScrollTarget: Equatable, Sendable {
    public let displayID: UInt32
    public let scale: CGFloat
    /// Global top-left points, snapped outward to the display's pixels (as a region screenshot is).
    public let rect: CGRect
    /// Display-local pixels, top-left origin: the crop of a full-display capture.
    public let pixelRect: CGRect
    public var pixelWidth: Int { Int(pixelRect.width) }
    public var pixelHeight: Int { Int(pixelRect.height) }
}

public enum ScrollRegion {
    /// DEC-9: smaller selections cannot be matched reliably and are cancelled with a notice.
    public static let minimumPixelWidth = 64
    public static let minimumPixelHeight = 120

    /// `rect` is in global top-left points, as the overlay returns it. The display is chosen as for a
    /// region recording (FR-41: the one holding the centre, else the one overlapping most) and the rect
    /// is clipped to it; the pixels are those a region screenshot of the same rect has (outward, not even).
    public static func target(for rect: CGRect, in displays: [DisplayInfo]) -> ScrollTarget? {
        let centre = CGPoint(x: rect.midX, y: rect.midY)
        let byOverlap = SelectionGeometry.display(for: rect, in: displays.map { (id: $0.id, bounds: $0.bounds) })
        guard let display = DisplayInfo.containing(centre, in: displays) ?? displays.first(where: { $0.id == byOverlap })
        else { return nil }
        let clipped = rect.intersection(display.bounds)
        guard !clipped.isNull, SelectionGeometry.isValid(clipped) else { return nil }
        let s = display.scale
        let local = clipped.offsetBy(dx: -display.bounds.minX, dy: -display.bounds.minY)
        let pixels = SelectionGeometry.pixelRect(for: local, scale: s)
            .intersection(CGRect(x: 0, y: 0, width: (display.bounds.width * s).rounded(.up),
                                 height: (display.bounds.height * s).rounded(.up)))
        guard !pixels.isNull, pixels.width >= 1, pixels.height >= 1 else { return nil }
        let points = CGRect(x: pixels.minX / s + display.bounds.minX, y: pixels.minY / s + display.bounds.minY,
                            width: pixels.width / s, height: pixels.height / s)
        return ScrollTarget(displayID: display.id, scale: s, rect: points, pixelRect: pixels)
    }

    public static func isLargeEnough(_ target: ScrollTarget) -> Bool {
        target.pixelWidth >= minimumPixelWidth && target.pixelHeight >= minimumPixelHeight
    }
}

/// Warnings for the scroll capture hotkey row (FR-69, same rules as FR-5). The recording hotkey is
/// passed in: SShotCore does not know the recording settings.
public enum ScrollHotkeyConflicts {
    public enum Warning: Equatable, Sendable { case duplicateCapture, duplicateRecording, systemShortcut }

    public static func warning(in settings: Settings, recording: Hotkey?) -> Warning? {
        guard let h = settings.scrollCaptureHotkey else { return nil }
        if settings.hotkeys.values.contains(h) { return .duplicateCapture }
        if h == recording { return .duplicateRecording }
        if settings.showsSystemShortcutWarnings, HotkeyConflicts.isSystemShortcut(h) { return .systemShortcut }
        return nil
    }

    /// Whether another row's hotkey (a capture or the recording one) is also the scroll capture hotkey.
    public static func isScrollHotkey(_ hotkey: Hotkey?, in settings: Settings) -> Bool {
        guard let hotkey else { return false }
        return hotkey == settings.scrollCaptureHotkey
    }
}

public enum ScrollCapturePhase: Equatable, Sendable { case idle, selecting, capturing, finishing }

/// The ways a scroll capture ends; each goes through the app's one end function.
public enum ScrollCaptureEnd: Equatable, Sendable, CaseIterable {
    case completed, cancelled, failed, reachedLimit, permissionRevoked
}

/// What the app must do after the scroll capture hotkey or menu item.
public enum ScrollCaptureCommand: Equatable, Sendable { case none, beginSelection, finish }

/// One scroll capture at a time (FR-69, FR-70, FR-72): idle → selecting → capturing → finishing → idle.
public struct ScrollCaptureSession: Sendable {
    public private(set) var phase: ScrollCapturePhase = .idle

    public init() {}

    /// Screenshots, recording and another scroll capture wait while this is not idle.
    public var isBusy: Bool { phase != .idle }

    /// The hotkey or menu item. `othersBusy`: a selection overlay is showing or a recording is on.
    /// While selecting the overlay owns the keyboard and the hotkey does nothing (as recording DEC-14).
    public mutating func toggle(othersBusy: Bool = false) -> ScrollCaptureCommand {
        switch phase {
        case .idle:
            guard !othersBusy else { return .none }
            phase = .selecting
            return .beginSelection
        case .capturing: return .finish
        case .selecting, .finishing: return .none
        }
    }

    /// The overlay closed. True when capturing should start.
    public mutating func selectionEnded(selected: Bool) -> Bool {
        guard phase == .selecting else { return false }
        phase = selected ? .capturing : .idle
        return selected
    }

    /// Done, the hotkey again, or the height limit. False unless capturing.
    public mutating func beginFinishing() -> Bool {
        guard phase == .capturing else { return false }
        phase = .finishing
        return true
    }

    /// Finished, cancelled or failed, from any phase.
    public mutating func end(_ reason: ScrollCaptureEnd) {
        phase = .idle
    }
}

/// Registers the scroll capture hotkey and, only while capturing, a temporary Esc without modifiers
/// (DEC-2 A: the panel never takes focus, so Esc reaches S-Shot only as a global hotkey). The Esc
/// registration follows the session phase through `sync`, so every way a capture ends releases it.
/// Suspend / resume mirror `HotkeyRegistry` for the shortcut recorder in Settings.
public final class ScrollHotkeyBook {
    /// Capture modes use 1…3 and recording 100 (HotkeyManager).
    public static let hotkeyID: UInt32 = 101
    public static let escapeID: UInt32 = 102
    public static let escape = Hotkey(keyCode: 53, modifiers: [])

    public enum Action: Equatable, Sendable {
        /// Start a scroll capture, or finish the one in progress.
        case toggle
        /// Esc while capturing.
        case cancel
    }

    private let backend: HotkeyBackend
    public private(set) var hotkey: Hotkey?
    public private(set) var isSuspended = false
    private var hotkeyRegistered = false
    private var escapeRegistered = false
    private var wantsEscape = false
    /// Whether a failure on `resume()` is news: it worked before, or it changed while suspended.
    private var needsNotice = false

    public init(backend: HotkeyBackend) { self.backend = backend }

    /// Registers `hotkey` (nil clears it). False when it could not be registered. While suspended it is
    /// only remembered and registered on `resume()`.
    @discardableResult
    public func apply(_ hotkey: Hotkey?) -> Bool {
        self.hotkey = hotkey
        if isSuspended {
            needsNotice = true
            return true
        }
        return registerHotkey()
    }

    /// Call after every session change. False when Esc was wanted but could not be registered (the
    /// panel's Cancel still works).
    @discardableResult
    public func sync(_ phase: ScrollCapturePhase) -> Bool {
        wantsEscape = phase == .capturing
        guard !isSuspended else { return true }
        return syncEscape()
    }

    public func suspend() {
        guard !isSuspended else { return }
        isSuspended = true
        needsNotice = hotkeyRegistered
        backend.unregister(id: Self.hotkeyID)
        hotkeyRegistered = false
        backend.unregister(id: Self.escapeID)
        escapeRegistered = false
    }

    /// False only when the hotkey failed to come back and that is news (reported once).
    @discardableResult
    public func resume() -> Bool {
        guard isSuspended else { return true }
        isSuspended = false
        let notice = needsNotice
        needsNotice = false
        let ok = registerHotkey()
        syncEscape()
        return ok || !notice
    }

    public func action(forID id: UInt32) -> Action? {
        switch id {
        case Self.hotkeyID where hotkeyRegistered: .toggle
        case Self.escapeID where escapeRegistered: .cancel
        default: nil
        }
    }

    private func registerHotkey() -> Bool {
        backend.unregister(id: Self.hotkeyID)
        hotkeyRegistered = hotkey.map { backend.register($0, id: Self.hotkeyID) } ?? false
        return hotkey == nil || hotkeyRegistered
    }

    @discardableResult
    private func syncEscape() -> Bool {
        if wantsEscape, !escapeRegistered {
            escapeRegistered = backend.register(Self.escape, id: Self.escapeID)
            return escapeRegistered
        }
        if !wantsEscape, escapeRegistered {
            backend.unregister(id: Self.escapeID)
            escapeRegistered = false
        }
        return true
    }
}
