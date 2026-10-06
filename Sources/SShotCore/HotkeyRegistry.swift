import Foundation

/// The OS-specific part of global hotkeys (Carbon in the app); everything else lives in `HotkeyRegistry`.
public protocol HotkeyBackend: AnyObject {
    /// Returns false when the combination could not be registered (e.g. taken by another app).
    func register(_ hotkey: Hotkey, id: UInt32) -> Bool
    func unregister(id: UInt32)
}

/// Which hotkeys are registered, failure reporting and suspend/resume (FR-5).
public final class HotkeyRegistry {
    private let backend: HotkeyBackend
    private var desired: [CaptureMode: Hotkey] = [:]
    private var active: Set<UInt32> = []
    public private(set) var isSuspended = false

    public init(backend: HotkeyBackend) { self.backend = backend }

    public static func id(for mode: CaptureMode) -> UInt32 {
        UInt32(CaptureMode.allCases.firstIndex(of: mode)! + 1)
    }

    public func mode(forID id: UInt32) -> CaptureMode? {
        CaptureMode.allCases.first { Self.id(for: $0) == id && desired[$0] != nil }
    }

    /// Replaces the registered set; returns modes that failed, in `CaptureMode.allCases` order.
    /// While suspended the set is remembered and registered on `resume()`.
    @discardableResult
    public func apply(_ hotkeys: [CaptureMode: Hotkey]) -> [CaptureMode] {
        desired = hotkeys
        return isSuspended ? [] : registerDesired()
    }

    /// Releases every hotkey so a shortcut recorder can capture any combination, including ours.
    public func suspend() {
        isSuspended = true
        releaseAll()
    }

    @discardableResult
    public func resume() -> [CaptureMode] {
        guard isSuspended else { return [] }
        isSuspended = false
        return registerDesired()
    }

    private func registerDesired() -> [CaptureMode] {
        releaseAll()
        var failed: [CaptureMode] = []
        for mode in CaptureMode.allCases {
            guard let hotkey = desired[mode] else { continue }
            let id = Self.id(for: mode)
            if backend.register(hotkey, id: id) { active.insert(id) } else { failed.append(mode) }
        }
        return failed
    }

    private func releaseAll() {
        active.forEach(backend.unregister(id:))
        active.removeAll()
    }
}
