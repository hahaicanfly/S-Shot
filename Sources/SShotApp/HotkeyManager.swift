import AppKit
import Carbon.HIToolbox
import SShotCore

private func hotKeyCallback(_ next: EventHandlerCallRef?, _ event: EventRef?, _ userData: UnsafeMutableRawPointer?) -> OSStatus {
    var id = EventHotKeyID()
    GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                      nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
    let value = id.id
    Task { @MainActor in HotkeyManager.shared.fire(value) }
    return noErr
}

/// Carbon-based global hotkeys (no accessibility permission required).
@MainActor
final class HotkeyManager {
    static let shared = HotkeyManager()
    private var refs: [EventHotKeyRef] = []
    private var handler: ((CaptureMode) -> Void)?
    private var current: [CaptureMode: Hotkey] = [:]
    private var installed = false

    private static let ids: [CaptureMode: UInt32] = [.region: 1, .fullScreen: 2, .window: 3]

    /// Returns the modes whose hotkey could not be registered (e.g. already taken by another app).
    @discardableResult
    func register(_ hotkeys: [CaptureMode: Hotkey], handler: @escaping (CaptureMode) -> Void) -> [CaptureMode] {
        var failed: [CaptureMode] = []
        self.handler = handler
        current = hotkeys
        if !installed {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), hotKeyCallback, 1, &spec, nil, nil)
            installed = true
        }
        unregisterAll()
        for (mode, key) in hotkeys {
            guard let idValue = Self.ids[mode] else { failed.append(mode); continue }
            var ref: EventHotKeyRef?
            let hkID = EventHotKeyID(signature: OSType(0x53534854), id: idValue) // 'SSHT'
            let status = RegisterEventHotKey(key.keyCode, Self.carbonModifiers(key.modifiers), hkID,
                                             GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref { refs.append(ref) } else { failed.append(mode) }
        }
        return failed
    }

    /// Releases every global hotkey so the settings recorder can capture any combination, including ours.
    func suspend() { unregisterAll() }

    /// Re-registers the last hotkeys passed to `register`.
    func resume() {
        guard let handler else { return }
        register(current, handler: handler)
    }

    private func unregisterAll() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs.removeAll()
    }

    fileprivate func fire(_ id: UInt32) {
        guard let mode = Self.ids.first(where: { $0.value == id })?.key else { return }
        handler?(mode)
    }

    nonisolated static func carbonModifiers(_ m: HotkeyModifiers) -> UInt32 {
        var r: UInt32 = 0
        if m.contains(.command) { r |= UInt32(cmdKey) }
        if m.contains(.shift) { r |= UInt32(shiftKey) }
        if m.contains(.option) { r |= UInt32(optionKey) }
        if m.contains(.control) { r |= UInt32(controlKey) }
        return r
    }
}
