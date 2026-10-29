import AppKit
import SwiftUI
import ServiceManagement
import SShotCore
import SShotRecordCore

struct HotkeyRow: View {
    let title: String
    @Binding var hotkey: Hotkey?
    let warning: String?
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).frame(width: 90, alignment: .leading)
                Button(recording ? "請按下新快捷鍵…" : hotkey.map(\.displayString) ?? "未設定") { toggle() }
                    .frame(minWidth: 140)
                if hotkey != nil, !recording {
                    Button("清除") { hotkey = nil }
                }
            }
            // F-010 E: on its own line so it is never truncated.
            if let warning {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange).font(.caption)
                    .padding(.leading, 98)
            }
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

/// State shared by the screenshot settings tabs, so a tab never saves another tab's stale copy.
@MainActor @Observable
final class SettingsModel {
    var settings: SShotCore.Settings
    var loginStatus = SMAppService.mainApp.status
    var loginError: String?
    private let store: SettingsStore
    private let onChange: (SShotCore.Settings) -> Void

    init(store: SettingsStore, onChange: @escaping (SShotCore.Settings) -> Void) {
        self.store = store
        self.onChange = onChange
        settings = store.load()
    }

    /// A binding that saves on every change.
    func binding<T>(_ keyPath: WritableKeyPath<SShotCore.Settings, T>) -> Binding<T> {
        Binding(get: { self.settings[keyPath: keyPath] }, set: { self.settings[keyPath: keyPath] = $0; self.commit() })
    }

    func hotkey(_ mode: CaptureMode) -> Binding<Hotkey?> {
        Binding(get: { self.settings.hotkeys[mode] }, set: { self.settings.hotkeys[mode] = $0; self.commit() })
    }

    func warning(_ mode: CaptureMode) -> String? {
        if HotkeyConflicts.duplicates(in: settings).contains(mode) { return "與其他截圖快捷鍵重複" }
        if let h = settings.hotkeys[mode], HotkeyConflicts.isSystemShortcut(h) { return "可能與 macOS 系統截圖快捷鍵衝突" }
        return nil
    }

    /// Saves only the fields these pages edit, so values written elsewhere (e.g. the annotator's
    /// remembered style) are not overwritten by this page's stale copy.
    func commit() {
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

    /// FR-28. The system owns this state (SMAppService), so nothing is stored in Settings and
    /// there is no logic to move into SShotCore; the toggle reflects and changes the system state.
    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = "無法變更開機啟動:\(error.localizedDescription)"
        }
        loginStatus = SMAppService.mainApp.status
    }

    func chooseFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.canCreateDirectories = true
        if p.runModal() == .OK, let url = p.url { settings.saveDirectory = url; commit() }
    }
}

/// Recording and GIF settings (F-013 v2), stored apart from the screenshot settings (DEC-15).
@MainActor @Observable
final class RecordingSettingsModel {
    var settings: RecordingSettings
    private let store: RecordingSettingsStore
    private let onChange: (RecordingSettings) -> Void

    init(store: RecordingSettingsStore, onChange: @escaping (RecordingSettings) -> Void) {
        self.store = store
        self.onChange = onChange
        settings = store.load()
    }

    /// A binding that saves on every change; only this tab writes these settings.
    func binding<T>(_ keyPath: WritableKeyPath<RecordingSettings, T>) -> Binding<T> {
        Binding(get: { self.settings[keyPath: keyPath] }, set: { self.settings[keyPath: keyPath] = $0; self.commit() })
    }

    func commit() {
        store.save(settings)
        onChange(settings)
    }
}

/// Tab "一般": what Done does, skipping the annotator, launch at login.
struct GeneralSettingsView: View {
    let model: SettingsModel

    var body: some View {
        Form {
            Picker("完成後", selection: model.binding(\.outputAction)) {
                Text("複製並儲存").tag(OutputAction.copyAndSave)
                Text("只複製").tag(OutputAction.copyOnly)
                Text("只儲存").tag(OutputAction.saveOnly)
            }.pickerStyle(.segmented)
            Toggle("截圖後跳過標註,直接輸出", isOn: model.binding(\.skipAnnotation))
            Toggle("開機時自動啟動", isOn: Binding(get: { model.loginStatus == .enabled || model.loginStatus == .requiresApproval },
                                             set: { model.setLaunchAtLogin($0) }))
            if model.loginStatus == .requiresApproval {
                HStack {
                    Text("需在「系統設定 > 一般 > 登入項目」中允許").font(.caption).foregroundStyle(.orange)
                    Button("開啟") { SMAppService.openSystemSettingsLoginItems() }
                }
            }
            if let error = model.loginError { Text(error).font(.caption).foregroundStyle(.red) }
        }
        .settingsPage()
    }
}

/// Tab "截圖": image format, save folder, window shadow.
struct CaptureSettingsView: View {
    let model: SettingsModel

    var body: some View {
        Form {
            Picker("圖片格式", selection: model.binding(\.format)) {
                Text("PNG").tag(ImageFormat.png)
                Text("JPG").tag(ImageFormat.jpg)
            }.pickerStyle(.segmented)
            HStack {
                Text("存檔資料夾")
                Text(model.settings.saveDirectory.path).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                Button("選擇…") { model.chooseFolder() }
            }
            Toggle("視窗截圖包含陰影", isOn: model.binding(\.includeWindowShadow))
        }
        .settingsPage()
    }
}

/// Tab "快捷鍵": the three capture hotkeys and the recording one (F-013 v2), with conflict warnings.
struct HotkeySettingsView: View {
    let model: SettingsModel
    let recording: RecordingSettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            HotkeyRow(title: "區域截圖", hotkey: model.hotkey(.region), warning: warning(.region))
            HotkeyRow(title: "全螢幕截圖", hotkey: model.hotkey(.fullScreen), warning: warning(.fullScreen))
            HotkeyRow(title: "視窗截圖", hotkey: model.hotkey(.window), warning: warning(.window))
            HotkeyRow(title: "螢幕錄影", hotkey: recording.binding(\.hotkey),
                      warning: RecordingHotkeyConflicts.warning(recording: recording.settings.hotkey,
                                                                captures: model.settings.hotkeys))
            HStack {
                Spacer()
                Button("恢復預設快捷鍵") {
                    model.settings.hotkeys = SShotCore.Settings.defaults().hotkeys
                    model.commit()
                    recording.settings.hotkey = RecordingSettings.defaultHotkey
                    recording.commit()
                }
            }
        }
        .settingsPage()
    }

    private func warning(_ mode: CaptureMode) -> String? {
        model.warning(mode)
            ?? RecordingHotkeyConflicts.captureWarning(model.settings.hotkeys[mode], recording: recording.settings.hotkey)
    }
}

/// Tab "錄影": how recordings are made and how GIFs are written (F-013 v2).
struct RecordingSettingsView: View {
    let model: RecordingSettingsModel

    var body: some View {
        Form {
            Section("錄影") {
                Toggle("顯示滑鼠游標", isOn: model.binding(\.showsCursor))
                Toggle("點擊時標示", isOn: model.binding(\.showsClicks))
                Picker("影格率", selection: model.binding(\.frameRate)) {
                    ForEach(RecordingFrameRate.allCases, id: \.self) { Text("\($0.title) fps").tag($0) }
                }.pickerStyle(.segmented)
                Toggle("錄影時顯示紅框", isOn: model.binding(\.showsFrame))
            }
            Section("GIF") {
                Picker("預設 fps", selection: model.binding(\.gifRate)) {
                    ForEach(GIFFrameRate.allCases, id: \.self) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented)
                Picker("輸出尺寸", selection: model.binding(\.gifScale)) {
                    ForEach(GIFScale.allCases, id: \.self) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented)
                Toggle("循環播放", isOn: model.binding(\.gifLoops))
            }
        }
        .settingsPage()
    }
}

private extension View {
    /// Same width on every tab; height follows the content.
    func settingsPage() -> some View {
        padding(Theme.Spacing.l * 1.25).frame(width: 520).fixedSize(horizontal: false, vertical: true)
    }
}

/// Toolbar-style tabs (F-010 E); the window resizes to each tab's content.
final class SettingsTabsController: NSTabViewController {
    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        fitWindow()
    }

    func fitWindow() {
        guard let window = view.window, let content = tabView.selectedTabViewItem?.viewController?.view else { return }
        let size = content.fittingSize
        var frame = window.frameRect(forContentRect: CGRect(origin: .zero, size: size))
        frame.origin = CGPoint(x: window.frame.minX, y: window.frame.maxY - frame.height) // keep the top edge
        window.setFrame(frame, display: true, animate: window.isVisible)
    }
}

@MainActor
final class SettingsWindowController {
    private var window: NSWindow?

    func show(store: SettingsStore, recordingStore: RecordingSettingsStore,
              onChange: @escaping (SShotCore.Settings) -> Void,
              onRecordingChange: @escaping (RecordingSettings) -> Void) {
        if window == nil {
            let model = SettingsModel(store: store, onChange: onChange)
            let recording = RecordingSettingsModel(store: recordingStore, onChange: onRecordingChange)
            let tabs = SettingsTabsController()
            tabs.tabStyle = .toolbar
            for (title, symbol, page) in [("一般", "gearshape", AnyView(GeneralSettingsView(model: model))),
                                          ("截圖", "camera", AnyView(CaptureSettingsView(model: model))),
                                          ("錄影", "record.circle", AnyView(RecordingSettingsView(model: recording))),
                                          ("快捷鍵", "keyboard", AnyView(HotkeySettingsView(model: model, recording: recording)))] {
                let item = NSTabViewItem(viewController: NSHostingController(rootView: page))
                item.label = title
                item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
                tabs.addTabViewItem(item)
            }
            let w = NSWindow(contentViewController: tabs)
            w.styleMask = [.titled, .closable]
            w.toolbarStyle = .preference
            w.isReleasedWhenClosed = false
            // Backstop for HotkeyRow.onDisappear: closing mid-recording must not leave hotkeys suspended.
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { _ in
                MainActor.assumeIsolated { HotkeyManager.shared.resume() }
            }
            window = w
            tabs.fitWindow() // size to the first tab
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.center()
        window?.makeKeyAndOrderFront(nil)
    }
}
