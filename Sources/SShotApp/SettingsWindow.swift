import AppKit
import SwiftUI
import ServiceManagement
import SShotCore

struct HotkeyRow: View {
    let title: String
    @Binding var hotkey: Hotkey?
    let warning: String?
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        HStack {
            Text(title).frame(width: 90, alignment: .leading)
            Button(recording ? "請按下新快捷鍵…" : hotkey.map(\.displayString) ?? "未設定") { toggle() }
                .frame(minWidth: 140)
            if hotkey != nil, !recording {
                Button("清除") { hotkey = nil }
            }
            if let warning { Text(warning).foregroundStyle(.orange).font(.caption) }
        }
        .onDisappear { if recording { stop() } } // never leave hotkeys suspended
    }

    private func toggle() {
        if recording { stop(); return }
        recording = true
        HotkeyManager.shared.suspend()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            if e.keyCode == 53 { stop(); return nil }
            var m: HotkeyModifiers = []
            if e.modifierFlags.contains(.command) { m.insert(.command) }
            if e.modifierFlags.contains(.shift) { m.insert(.shift) }
            if e.modifierFlags.contains(.option) { m.insert(.option) }
            if e.modifierFlags.contains(.control) { m.insert(.control) }
            guard !m.isEmpty else { return nil }
            hotkey = Hotkey(keyCode: UInt32(e.keyCode), modifiers: m)
            stop()
            return nil
        }
    }

    private func stop() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        HotkeyManager.shared.resume()
    }
}

struct SettingsView: View {
    @State private var settings: SShotCore.Settings
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var loginError: String?
    let store: SettingsStore
    let onChange: (SShotCore.Settings) -> Void

    init(store: SettingsStore, onChange: @escaping (SShotCore.Settings) -> Void) {
        self.store = store
        self.onChange = onChange
        _settings = State(initialValue: store.load())
    }

    private func binding(_ mode: CaptureMode) -> Binding<Hotkey?> {
        Binding(get: { settings.hotkeys[mode] }, set: { settings.hotkeys[mode] = $0; commit() })
    }

    private func warning(_ mode: CaptureMode) -> String? {
        if HotkeyConflicts.duplicates(in: settings).contains(mode) { return "與其他截圖快捷鍵重複" }
        if let h = settings.hotkeys[mode], HotkeyConflicts.isSystemShortcut(h) { return "可能與 macOS 系統截圖快捷鍵衝突" }
        if let h = settings.hotkeys[mode], HotkeyConflicts.isReserved(h) { return "⌥⇧5 保留給未來的螢幕錄影" }
        return nil
    }

    /// Saves only the fields this page edits, so values written elsewhere (e.g. the annotator's
    /// remembered style) are not overwritten by this page's stale copy.
    private func commit() {
        var latest = store.load()
        latest.format = settings.format
        latest.saveDirectory = settings.saveDirectory
        latest.hotkeys = settings.hotkeys
        latest.outputAction = settings.outputAction
        latest.skipAnnotation = settings.skipAnnotation
        latest.includeWindowShadow = settings.includeWindowShadow
        store.save(latest)
        onChange(latest)
    }

    var body: some View {
        Form {
            Picker("圖片格式", selection: Binding(get: { settings.format }, set: { settings.format = $0; commit() })) {
                Text("PNG").tag(ImageFormat.png)
                Text("JPG").tag(ImageFormat.jpg)
            }.pickerStyle(.segmented)
            HStack {
                Text("存檔資料夾")
                Text(settings.saveDirectory.path).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                Button("選擇…") { chooseFolder() }
            }
            Picker("完成後", selection: Binding(get: { settings.outputAction }, set: { settings.outputAction = $0; commit() })) {
                Text("複製並儲存").tag(OutputAction.copyAndSave)
                Text("只複製").tag(OutputAction.copyOnly)
                Text("只儲存").tag(OutputAction.saveOnly)
            }.pickerStyle(.segmented)
            Toggle("截圖後跳過標註,直接輸出", isOn: Binding(get: { settings.skipAnnotation },
                                                       set: { settings.skipAnnotation = $0; commit() }))
            Toggle("視窗截圖包含陰影", isOn: Binding(get: { settings.includeWindowShadow },
                                                 set: { settings.includeWindowShadow = $0; commit() }))
            loginItemRow
            Divider()
            HotkeyRow(title: "區域截圖", hotkey: binding(.region), warning: warning(.region))
            HotkeyRow(title: "全螢幕截圖", hotkey: binding(.fullScreen), warning: warning(.fullScreen))
            HotkeyRow(title: "視窗截圖", hotkey: binding(.window), warning: warning(.window))
            Button("恢復預設快捷鍵") {
                settings.hotkeys = SShotCore.Settings.defaults().hotkeys
                commit()
            }
        }
        .padding(20)
        .frame(width: 520)
    }

    /// FR-28. The system owns this state (SMAppService), so nothing is stored in Settings and
    /// there is no logic to move into SShotCore; the toggle reflects and changes the system state.
    @ViewBuilder private var loginItemRow: some View {
        Toggle("開機時自動啟動", isOn: Binding(get: { loginStatus == .enabled || loginStatus == .requiresApproval },
                                         set: { setLaunchAtLogin($0) }))
        if loginStatus == .requiresApproval {
            HStack {
                Text("需在「系統設定 > 一般 > 登入項目」中允許").font(.caption).foregroundStyle(.orange)
                Button("開啟") { SMAppService.openSystemSettingsLoginItems() }
            }
        }
        if let loginError { Text(loginError).font(.caption).foregroundStyle(.red) }
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = "無法變更開機啟動:\(error.localizedDescription)"
        }
        loginStatus = SMAppService.mainApp.status
    }

    private func chooseFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.canCreateDirectories = true
        if p.runModal() == .OK, let url = p.url { settings.saveDirectory = url; commit() }
    }
}

@MainActor
final class SettingsWindowController {
    private var window: NSWindow?

    func show(store: SettingsStore, onChange: @escaping (SShotCore.Settings) -> Void) {
        if window == nil {
            let host = NSHostingController(rootView: SettingsView(store: store, onChange: onChange))
            let w = NSWindow(contentViewController: host)
            w.title = "S-Shot 設定"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            // Backstop for HotkeyRow.onDisappear: closing mid-recording must not leave hotkeys suspended.
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { _ in
                MainActor.assumeIsolated { HotkeyManager.shared.resume() }
            }
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.center()
        window?.makeKeyAndOrderFront(nil)
    }
}
