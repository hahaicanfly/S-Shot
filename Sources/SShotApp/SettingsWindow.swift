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
                Text(title).frame(width: 130, alignment: .leading)
                Button(recording ? L10n.tr("hotkey.pressNew") : hotkey.map(\.displayString) ?? L10n.tr("hotkey.none")) { toggle() }
                    .frame(minWidth: 140)
                if hotkey != nil, !recording {
                    Button(L10n.tr("hotkey.clear")) { hotkey = nil }
                }
            }
            // F-010 E: on its own line so it is never truncated.
            if let warning {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange).font(.caption)
                    .padding(.leading, 138)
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
    /// F-014 DEC-1: the language chosen now, and the one this process started with.
    var language = LanguagePreference.current
    let launchLanguage: AppLanguage
    private let store: SettingsStore
    private let onChange: (SShotCore.Settings) -> Void
    let relaunch: () -> Void

    init(store: SettingsStore, launchLanguage: AppLanguage, onChange: @escaping (SShotCore.Settings) -> Void,
         relaunch: @escaping () -> Void) {
        self.store = store
        self.launchLanguage = launchLanguage
        self.onChange = onChange
        self.relaunch = relaunch
        settings = store.load()
    }

    /// A binding that saves on every change.
    func binding<T>(_ keyPath: WritableKeyPath<SShotCore.Settings, T>) -> Binding<T> {
        Binding(get: { self.settings[keyPath: keyPath] }, set: { self.settings[keyPath: keyPath] = $0; self.commit() })
    }

    func hotkey(_ mode: CaptureMode) -> Binding<Hotkey?> {
        Binding(get: { self.settings.hotkeys[mode] }, set: { self.settings.hotkeys[mode] = $0; self.commit() })
    }

    var languageBinding: Binding<AppLanguage> {
        Binding(get: { self.language }, set: { self.language = $0; LanguagePreference.set($0) })
    }

    func warning(_ mode: CaptureMode) -> String? {
        switch HotkeyConflicts.warning(for: mode, in: settings) {
        case .duplicate: L10n.tr("hotkey.warning.duplicate")
        case .duplicatesScrollCapture: L10n.tr("hotkey.warning.duplicateScroll")
        case .systemShortcut: L10n.tr("hotkey.warning.system")
        case nil: nil
        }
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
        latest.playsCaptureSound = settings.playsCaptureSound
        latest.appearance = settings.appearance
        latest.showsSystemShortcutWarnings = settings.showsSystemShortcutWarnings
        latest.snapsToEdges = settings.snapsToEdges
        latest.scrollCaptureHotkey = settings.scrollCaptureHotkey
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
            loginError = L10n.tr("settings.login.error", error.localizedDescription)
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

/// The app's own `AppleLanguages` (F-014 DEC-1). macOS reads it at launch, so a change shows after
/// a restart. Only this app's domain is read and written, never the global setting.
@MainActor
enum LanguagePreference {
    private static let key = "AppleLanguages"

    static var current: AppLanguage {
        let domain = Bundle.main.bundleIdentifier.flatMap { UserDefaults.standard.persistentDomain(forName: $0) }
        return AppLanguage(appleLanguages: domain?[key] as? [String])
    }

    static func set(_ language: AppLanguage) {
        if let value = language.appleLanguages {
            UserDefaults.standard.set(value, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}

extension AppAppearance {
    /// nil follows the system.
    var nsAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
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

/// Tab "一般": what Done does, skipping the annotator, launch at login, appearance, language.
struct GeneralSettingsView: View {
    let model: SettingsModel
    /// Sizing only: the login and language notes all shown, so the fixed window has room (F-014).
    var showsEveryNote = false

    var body: some View {
        Form {
            Picker(L10n.tr("settings.output"), selection: model.binding(\.outputAction)) {
                Text(L10n.tr("settings.output.copyAndSave")).tag(OutputAction.copyAndSave)
                Text(L10n.tr("settings.output.copyOnly")).tag(OutputAction.copyOnly)
                Text(L10n.tr("settings.output.saveOnly")).tag(OutputAction.saveOnly)
            }.pickerStyle(.segmented)
            Toggle(L10n.tr("settings.skipAnnotation"), isOn: model.binding(\.skipAnnotation))
            Toggle(L10n.tr("settings.launchAtLogin"),
                   isOn: Binding(get: { model.loginStatus == .enabled || model.loginStatus == .requiresApproval },
                                 set: { model.setLaunchAtLogin($0) }))
            if showsEveryNote || model.loginStatus == .requiresApproval {
                HStack {
                    Text(L10n.tr("settings.login.approval")).font(.caption).foregroundStyle(.orange)
                    Button(L10n.tr("settings.login.open")) { SMAppService.openSystemSettingsLoginItems() }
                }
            }
            if let error = showsEveryNote ? L10n.tr("settings.login.error", "—") : model.loginError {
                Text(error).font(.caption).foregroundStyle(.red)
            }
            Picker(L10n.tr("settings.appearance"), selection: model.binding(\.appearance)) {
                Text(L10n.tr("settings.appearance.system")).tag(AppAppearance.system)
                Text(L10n.tr("settings.appearance.light")).tag(AppAppearance.light)
                Text(L10n.tr("settings.appearance.dark")).tag(AppAppearance.dark)
            }.pickerStyle(.segmented)
            Picker(L10n.tr("settings.language"), selection: model.languageBinding) {
                Text(L10n.tr("settings.language.system")).tag(AppLanguage.system)
                Text(L10n.tr("settings.language.zhHant")).tag(AppLanguage.traditionalChinese)
                Text(L10n.tr("settings.language.en")).tag(AppLanguage.english)
            }.fixedSize()
            if showsEveryNote || model.language != model.launchLanguage {
                HStack {
                    Text(L10n.tr("settings.language.restartNote")).font(.caption).foregroundStyle(.secondary)
                    Button(L10n.tr("settings.language.restart")) { model.relaunch() }
                }
            }
        }
        .settingsPage()
    }
}

/// Tab "截圖": image format, save folder, window shadow.
struct CaptureSettingsView: View {
    let model: SettingsModel

    var body: some View {
        Form {
            Picker(L10n.tr("settings.format"), selection: model.binding(\.format)) {
                Text("PNG").tag(ImageFormat.png)
                Text("JPG").tag(ImageFormat.jpg)
            }.pickerStyle(.segmented)
            HStack {
                Text(L10n.tr("settings.saveFolder"))
                Text(model.settings.saveDirectory.path).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                Button(L10n.tr("settings.saveFolder.choose")) { model.chooseFolder() }
            }
            Toggle(L10n.tr("settings.windowShadow"), isOn: model.binding(\.includeWindowShadow))
            Toggle(L10n.tr("settings.snapToEdges"), isOn: model.binding(\.snapsToEdges))
            Toggle(L10n.tr("settings.captureSound"), isOn: model.binding(\.playsCaptureSound))
        }
        .settingsPage()
    }
}

/// Tab "快捷鍵": the three capture hotkeys, the scroll capture one (F-021) and the recording one
/// (F-013 v2), with conflict warnings both ways.
struct HotkeySettingsView: View {
    let model: SettingsModel
    let recording: RecordingSettingsModel
    /// Sizing only: every row shows a warning, so the fixed window has room for them (F-014).
    var showsEveryWarning = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            HotkeyRow(title: L10n.tr("hotkey.region"), hotkey: model.hotkey(.region), warning: warning(.region))
            HotkeyRow(title: L10n.tr("hotkey.fullScreen"), hotkey: model.hotkey(.fullScreen), warning: warning(.fullScreen))
            HotkeyRow(title: L10n.tr("hotkey.window"), hotkey: model.hotkey(.window), warning: warning(.window))
            HotkeyRow(title: L10n.tr("hotkey.scroll"), hotkey: model.binding(\.scrollCaptureHotkey),
                      warning: showsEveryWarning ? Self.widestWarning : scrollWarning)
            HotkeyRow(title: L10n.tr("hotkey.recording"), hotkey: recording.binding(\.hotkey),
                      warning: showsEveryWarning ? Self.widestWarning : recordingWarning)
            HStack {
                Toggle(L10n.tr("hotkey.showSystemWarnings"), isOn: model.binding(\.showsSystemShortcutWarnings))
                Spacer()
                Button(L10n.tr("hotkey.restoreDefaults")) {
                    model.settings.hotkeys = SShotCore.Settings.defaults().hotkeys
                    model.settings.scrollCaptureHotkey = SShotCore.Settings.defaults().scrollCaptureHotkey
                    model.commit()
                    recording.settings.hotkey = RecordingSettings.defaultHotkey
                    recording.commit()
                }
            }
        }
        .settingsPage()
    }

    private func warning(_ mode: CaptureMode) -> String? {
        if showsEveryWarning { return Self.widestWarning }
        return model.warning(mode)
            ?? RecordingHotkeyConflicts.captureWarning(model.settings.hotkeys[mode], recording: recording.settings.hotkey)
    }

    private var scrollWarning: String? {
        switch ScrollHotkeyConflicts.warning(in: model.settings, recording: recording.settings.hotkey) {
        case .duplicateCapture: L10n.tr("hotkey.warning.sameAsScreenshot")
        case .duplicateRecording: L10n.tr("hotkey.warning.sameAsRecording")
        case .systemShortcut: L10n.tr("hotkey.warning.system")
        case nil: nil
        }
    }

    private var recordingWarning: String? {
        RecordingHotkeyConflicts.warning(recording: recording.settings.hotkey, captures: model.settings.hotkeys,
                                         showsSystemWarnings: model.settings.showsSystemShortcutWarnings)
            ?? (ScrollHotkeyConflicts.isScrollHotkey(recording.settings.hotkey, in: model.settings)
                ? L10n.tr("hotkey.warning.duplicateScroll") : nil)
    }

    /// Sizing only: the widest warning any row can show, so the fixed window fits every one (F-014).
    private static let widestWarning: String = {
        let font = NSFont.preferredFont(forTextStyle: .caption1)
        return ["hotkey.warning.system", "hotkey.warning.duplicate", "hotkey.warning.duplicateScroll",
                "hotkey.warning.sameAsScreenshot", "hotkey.warning.sameAsRecording"]
            .map { L10n.tr($0) }
            .max { ($0 as NSString).size(withAttributes: [.font: font]).width
                < ($1 as NSString).size(withAttributes: [.font: font]).width } ?? ""
    }()
}

/// Tab "錄影": how recordings are made and how GIFs are written (F-013 v2).
struct RecordingSettingsView: View {
    let model: RecordingSettingsModel

    var body: some View {
        Form {
            Section(L10n.tr("settings.recording")) {
                Toggle(L10n.tr("settings.recording.cursor"), isOn: model.binding(\.showsCursor))
                Toggle(L10n.tr("settings.recording.clicks"), isOn: model.binding(\.showsClicks))
                Picker(L10n.tr("settings.recording.frameRate"), selection: model.binding(\.frameRate)) {
                    ForEach(RecordingFrameRate.allCases, id: \.self) { Text("\($0.title) fps").tag($0) }
                }.pickerStyle(.segmented)
                Toggle(L10n.tr("settings.recording.frame"), isOn: model.binding(\.showsFrame))
            }
            Section("GIF") {
                Picker(L10n.tr("settings.gif.rate"), selection: model.binding(\.gifRate)) {
                    ForEach(GIFFrameRate.allCases, id: \.self) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented)
                Picker(L10n.tr("settings.gif.size"), selection: model.binding(\.gifScale)) {
                    ForEach(GIFScale.allCases, id: \.self) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented)
                Toggle(L10n.tr("settings.gif.loop"), isOn: model.binding(\.gifLoops))
            }
        }
        .settingsPage()
    }
}

private extension View {
    /// Same width on every tab, content at the top of the fixed-size window (F-014).
    func settingsPage() -> some View {
        padding(Theme.Spacing.l * 1.25).frame(width: 560).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// Toolbar-style tabs (F-010 E). F-014: one fixed size for every tab and a fixed window title.
final class SettingsTabsController: NSTabViewController {
    /// Sizes every tab to the largest page. `extraPages` are measured but not shown (e.g. a page
    /// with every warning visible). Measured once: the language cannot change while running.
    func fixSize(extraPages: [NSView]) {
        let hosts = tabViewItems.compactMap { $0.viewController as? NSHostingController<AnyView> }
        let sizes = hosts.map(\.view.fittingSize) + extraPages.map(\.fittingSize)
        let size = CGSize(width: sizes.map(\.width).max() ?? 0, height: sizes.map(\.height).max() ?? 0)
        for host in hosts {
            host.sizingOptions = [] // keep the tab view from resizing the window to each page
            host.preferredContentSize = size
        }
        view.window?.setContentSize(size)
    }
}

@MainActor
final class SettingsWindowController {
    private var window: NSWindow?

    func show(store: SettingsStore, recordingStore: RecordingSettingsStore, launchLanguage: AppLanguage,
              onChange: @escaping (SShotCore.Settings) -> Void,
              onRecordingChange: @escaping (RecordingSettings) -> Void,
              relaunch: @escaping () -> Void) {
        if window == nil {
            let model = SettingsModel(store: store, launchLanguage: launchLanguage, onChange: onChange, relaunch: relaunch)
            let recording = RecordingSettingsModel(store: recordingStore, onChange: onRecordingChange)
            let tabs = SettingsTabsController()
            tabs.tabStyle = .toolbar
            tabs.canPropagateSelectedChildViewControllerTitle = false // otherwise the title is "Untitled"
            for (title, symbol, page) in [
                (L10n.tr("settings.tab.general"), "gearshape", AnyView(GeneralSettingsView(model: model))),
                (L10n.tr("settings.tab.capture"), "camera", AnyView(CaptureSettingsView(model: model))),
                (L10n.tr("settings.tab.recording"), "record.circle", AnyView(RecordingSettingsView(model: recording))),
                (L10n.tr("settings.tab.hotkeys"), "keyboard", AnyView(HotkeySettingsView(model: model, recording: recording))),
            ] {
                let item = NSTabViewItem(viewController: NSHostingController(rootView: page))
                item.label = title
                item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
                tabs.addTabViewItem(item)
            }
            let w = NSWindow(contentViewController: tabs)
            w.styleMask = [.titled, .closable]
            w.toolbarStyle = .preference
            w.title = L10n.tr("settings.window.title")
            w.isReleasedWhenClosed = false
            // Backstop for HotkeyRow.onDisappear: closing mid-recording must not leave hotkeys suspended.
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { _ in
                MainActor.assumeIsolated { HotkeyManager.shared.resume() }
            }
            window = w
            let worstCase = NSHostingView(rootView: HotkeySettingsView(model: model, recording: recording,
                                                                       showsEveryWarning: true))
            let fullGeneral = NSHostingView(rootView: GeneralSettingsView(model: model, showsEveryNote: true))
            tabs.fixSize(extraPages: [worstCase, fullGeneral])
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.center()
        window?.makeKeyAndOrderFront(nil)
    }
}
