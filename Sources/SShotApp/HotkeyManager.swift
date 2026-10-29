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

/// Carbon adapter (no accessibility permission required). All bookkeeping lives in `HotkeyRegistry`.
final class CarbonHotkeyBackend: HotkeyBackend {
    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var installed = false

    func register(_ hotkey: Hotkey, id: UInt32) -> Bool {
        installHandlerIfNeeded()
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: OSType(0x53534854), id: id) // 'SSHT'
        let status = RegisterEventHotKey(hotkey.keyCode, Self.carbonModifiers(hotkey.modifiers), hkID,
                                         GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return false }
        refs[id] = ref
        return true
    }

    func unregister(id: UInt32) {
        if let ref = refs.removeValue(forKey: id) { UnregisterEventHotKey(ref) }
    }

    private func installHandlerIfNeeded() {
        guard !installed else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), hotKeyCallback, 1, &spec, nil, nil)
        installed = true
    }

    static func carbonModifiers(_ m: HotkeyModifiers) -> UInt32 {
        var r: UInt32 = 0
        if m.contains(.command) { r |= UInt32(cmdKey) }
        if m.contains(.shift) { r |= UInt32(shiftKey) }
        if m.contains(.option) { r |= UInt32(optionKey) }
        if m.contains(.control) { r |= UInt32(controlKey) }
        return r
    }
}

/// App-wide entry point: owns the registry and routes fired hotkeys to the capture handler.
@MainActor
final class HotkeyManager {
    static let shared = HotkeyManager()
    private let backend = CarbonHotkeyBackend()
    private lazy var registry = HotkeyRegistry(backend: backend)
    var handler: ((CaptureMode) -> Void)?
    /// ⌥⇧5 starts/stops screen recording (F-013 DEC-6); fixed, outside the capture hotkey settings.
    var recordingHandler: (() -> Void)?
    /// ⌥⇧5 could not be registered (at launch, or when Settings hands the hotkeys back).
    var onRecordingUnavailable: (() -> Void)?
    private static let recordingID: UInt32 = 100 // capture modes use 1…3 (HotkeyRegistry.id(for:))
    static let recordingHotkey = Hotkey(keyCode: 23, modifiers: [.option, .shift])

    /// False when ⌥⇧5 is taken (by another app, or by a capture mode set to it in Settings).
    @discardableResult
    func registerRecording() -> Bool {
        backend.unregister(id: Self.recordingID)
        return backend.register(Self.recordingHotkey, id: Self.recordingID)
    }
    /// Called with the modes that failed to register, both on `apply` and when recording ends (`resume`).
    var onFailure: (([CaptureMode]) -> Void)?

    func apply(_ hotkeys: [CaptureMode: Hotkey]) { report(registry.apply(hotkeys)) }
    /// The shortcut recorder in Settings must be able to receive ⌥⇧5 too (review W2).
    func suspend() {
        registry.suspend()
        backend.unregister(id: Self.recordingID)
    }

    func resume() {
        report(registry.resume())
        if !registerRecording() { onRecordingUnavailable?() }
    }

    private func report(_ failed: [CaptureMode]) {
        if !failed.isEmpty { onFailure?(failed) }
    }

    fileprivate func fire(_ id: UInt32) {
        if id == Self.recordingID { recordingHandler?(); return }
        guard let mode = registry.mode(forID: id) else { return }
        handler?(mode)
    }
}
