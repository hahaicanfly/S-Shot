import AppKit
import SShotCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let store = SettingsStore()
    private let recentsStore = RecentCapturesStore()
    private let recentsMenu = NSMenu()
    private let settingsWindow = SettingsWindowController()
    private var annotator: AnnotationWindowController?
    private var capturing = false
    private var captureItems: [CaptureMode: NSMenuItem] = [:]
    private let delayedItem = NSMenuItem(title: "延時截圖", action: nil, keyEquivalent: "")
    /// Seconds for "delayed capture"; not persisted, so every launch starts at the default.
    private var delay = CaptureMenu.defaultDelay
    private lazy var coordinator = CaptureCoordinator(
        engine: SCKEngine(includeWindowShadow: { SettingsStore().load().includeWindowShadow }), clipboard: SystemClipboard(), saver: ScreenshotSaver(), settings: { [store] in store.load() })

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "S-Shot")
        statusItem.menu = buildMenu()
        HotkeyManager.shared.handler = { [weak self] mode in self?.startCapture(mode) }
        HotkeyManager.shared.onFailure = { [weak self] failed in
            let names = failed.map { Self.modeName($0) }.joined(separator: "、")
            self?.showError("快捷鍵註冊失敗:\(names)。可能已被其他 App 或系統佔用,請到「設定」更換。")
        }
        HotkeyManager.shared.apply(store.load().hotkeys)
        refreshShortcuts(store.load().hotkeys)
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        for entry in CaptureMenu.items(hotkeys: [:]) {
            let item = NSMenuItem(title: entry.title, action: #selector(captureFromMenu(_:)), keyEquivalent: "")
            item.image = Self.menuImage(entry.symbolName)
            item.representedObject = entry.mode.rawValue
            captureItems[entry.mode] = item
            menu.addItem(item)
        }
        delayedItem.image = Self.menuImage("timer")
        delayedItem.submenu = buildDelayMenu()
        menu.addItem(delayedItem)
        updateDelayTitle()
        menu.addItem(.separator())
        let recents = NSMenuItem(title: "最近截圖", action: nil, keyEquivalent: "")
        recents.image = Self.menuImage("clock.arrow.circlepath")
        recentsMenu.delegate = self
        recents.submenu = recentsMenu
        menu.addItem(recents)
        menu.addItem(.separator())
        menu.addItem(withTitle: "設定…", action: #selector(openSettings), keyEquivalent: ",").image = Self.menuImage("gearshape")
        menu.addItem(.separator())
        menu.addItem(withTitle: "結束 S-Shot", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q").image = Self.menuImage("power")
        menu.items.forEach { $0.target = $0.action == #selector(NSApplication.terminate(_:)) ? NSApp : self }
        return menu
    }

    private static func menuImage(_ symbolName: String) -> NSImage? {
        NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)
    }

    /// Shows each capture command's current global hotkey on the right of its menu item.
    private func refreshShortcuts(_ hotkeys: [CaptureMode: Hotkey]) {
        for entry in CaptureMenu.items(hotkeys: hotkeys) {
            guard let item = captureItems[entry.mode] else { continue }
            item.keyEquivalent = entry.hotkey?.menuKeyEquivalent ?? ""
            item.keyEquivalentModifierMask = entry.hotkey.map { Self.modifierFlags($0.modifiers) } ?? []
        }
    }

    private static func modifierFlags(_ m: HotkeyModifiers) -> NSEvent.ModifierFlags {
        var f: NSEvent.ModifierFlags = []
        if m.contains(.command) { f.insert(.command) }
        if m.contains(.shift) { f.insert(.shift) }
        if m.contains(.option) { f.insert(.option) }
        if m.contains(.control) { f.insert(.control) }
        return f
    }

    @objc private func captureFromMenu(_ item: NSMenuItem) {
        guard let raw = item.representedObject as? String, let mode = CaptureMode(rawValue: raw) else { return }
        startCapture(mode)
    }

    /// FR-23: rebuilt each time it opens; entries whose file was deleted are dropped.
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === recentsMenu else { return }
        let recents = recentsStore.load().pruned { FileManager.default.fileExists(atPath: $0.path) }
        recentsStore.save(recents)
        menu.removeAllItems()
        if recents.urls.isEmpty {
            let empty = NSMenuItem(title: "(無)", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        }
        for url in recents.urls {
            let item = NSMenuItem(title: url.lastPathComponent, action: #selector(revealRecent(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = url
            menu.addItem(item)
        }
    }

    @objc private func revealRecent(_ item: NSMenuItem) {
        guard let url = item.representedObject as? URL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// FR-26: the delay is chosen at the top (kept for this run of the app only), then the mode.
    private func buildDelayMenu() -> NSMenu {
        let menu = NSMenu()
        let picker = NSSegmentedControl(labels: CaptureMenu.delaySeconds.map(CaptureMenu.delayLabel), trackingMode: .selectOne,
                                        target: self, action: #selector(delayChosen(_:)))
        picker.selectedSegment = CaptureMenu.delaySeconds.firstIndex(of: delay) ?? 0
        picker.controlSize = .small
        let container = NSView(frame: CGRect(x: 0, y: 0, width: picker.fittingSize.width + 28, height: picker.fittingSize.height + 8))
        picker.frame.origin = CGPoint(x: 14, y: 4)
        picker.frame.size = picker.fittingSize
        container.addSubview(picker)
        let pickerItem = NSMenuItem()
        pickerItem.view = container
        menu.addItem(pickerItem)
        menu.addItem(.separator())
        for entry in CaptureMenu.items(hotkeys: [:]) {
            let item = NSMenuItem(title: entry.title, action: #selector(delayedCapture(_:)), keyEquivalent: "")
            item.image = Self.menuImage(entry.symbolName)
            item.representedObject = entry.mode.rawValue
            item.target = self
            menu.addItem(item)
        }
        return menu
    }

    @objc private func delayChosen(_ picker: NSSegmentedControl) {
        delay = CaptureMenu.delaySeconds[picker.selectedSegment]
        updateDelayTitle()
    }

    private func updateDelayTitle() {
        delayedItem.title = "延時截圖(\(CaptureMenu.delayLabel(delay)))"
    }

    @objc private func delayedCapture(_ item: NSMenuItem) {
        guard let raw = item.representedObject as? String, let mode = CaptureMode(rawValue: raw) else { return }
        startCapture(mode, delay: delay)
    }

    private func showCountdown(_ n: Int?) {
        guard let button = statusItem.button else { return }
        if let n {
            button.image = nil
            button.title = "\(n)"
        } else {
            button.title = ""
            button.image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "S-Shot")
        }
    }

    private static func modeName(_ mode: CaptureMode) -> String {
        switch mode {
        case .region: "區域截圖"
        case .fullScreen: "全螢幕截圖"
        case .window: "視窗截圖"
        }
    }

    @objc private func openSettings() {
        settingsWindow.show(store: store) { [weak self] s in
            HotkeyManager.shared.apply(s.hotkeys)
            self?.refreshShortcuts(s.hotkeys)
        }
    }

    private func startCapture(_ mode: CaptureMode, delay: Int = 0) {
        guard !capturing, annotator == nil else { return }
        capturing = true
        Task { @MainActor in
            defer {
                capturing = false
                showCountdown(nil)
            }
            do {
                // Menu dismissal needs a beat before the screen is sampled.
                try? await Task.sleep(nanoseconds: 200_000_000)
                guard let captured = try await coordinator.capture(mode: mode, delay: delay, onTick: { [weak self] n in
                    self?.showCountdown(n > 0 ? n : nil) // 0 = done: restore the icon before capturing
                }) else { return }
                if store.load().skipAnnotation, outputDirectly(captured) { return }
                showAnnotator(captured.image, scale: captured.scale)
            } catch CaptureError.permissionDenied {
                _ = CGRequestScreenCaptureAccess()
                showPermissionAlert()
            } catch {
                showError("截圖失敗:\(error.localizedDescription)")
            }
        }
    }

    /// FR-25 "skip annotation". Returns false on failure so the caller opens the annotator to retry.
    private func outputDirectly(_ captured: CapturedImage) -> Bool {
        do {
            didOutput(try coordinator.makeOutputSession(image: captured.image, scale: captured.scale).complete(annotations: []))
            return true
        } catch {
            showError("輸出失敗,已開啟標註視窗以便重試:\(error.localizedDescription)")
            return false
        }
    }

    private func showAnnotator(_ image: CGImage, scale: CGFloat) {
        let session = coordinator.makeOutputSession(image: image, scale: scale)
        // The clipboard follows the annotator while it is open and is cleared when it closes.
        let preview = coordinator.makePreviewClipboard(image: image, scale: scale)
        syncPreview(preview, [])
        let controller = AnnotationWindowController(image: image, scale: scale,
                                                    preferences: store.load().annotation) { [weak self] annotations in
            guard let self else { return false }
            do {
                // "Done" only saves (per the output action); the clipboard is cleared on close.
                let result = try session.complete(annotations: annotations, copy: false)
                if result.savedURL != nil { self.didOutput(result) }
                return true
            } catch {
                self.showError("輸出失敗(視窗保留,重試只會補做失敗的步驟):\(error.localizedDescription)")
                return false
            }
        }
        controller.clipboardStatus = { preview.refreshStatus() }
        controller.onAnnotationsChange = { [weak self, weak controller] in
            self?.syncPreview(preview, $0)
            controller?.clipboardDidChange()
        }
        controller.onClose = { [weak self] in
            preview.release()
            self?.annotator = nil
        }
        controller.onPreferencesChange = { [store] p in
            var s = store.load()
            guard s.annotation != p else { return }
            s.annotation = p
            store.save(s)
        }
        annotator = controller
        controller.show()
    }

    private func syncPreview(_ preview: PreviewClipboard, _ annotations: [Annotation]) {
        do { try preview.update(annotations: annotations) } catch {
            HUD.shared.show("複製到剪貼簿失敗:\(error.localizedDescription)", kind: .failure)
        }
    }

    /// Records the file in "recent captures" (FR-23) and shows the confirmation HUD (FR-10).
    private func didOutput(_ result: OutputResult) {
        if let url = result.savedURL {
            var recents = recentsStore.load()
            recents.add(url)
            recentsStore.save(recents)
        }
        guard let url = result.savedURL else {
            HUD.shared.show(HUDContent.output(result))
            return
        }
        HUD.shared.show(HUDContent.output(result), actionTitle: "在 Finder 中顯示", duration: .seconds(5)) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    private var permissionWatch: Task<Void, Never>?

    private func showPermissionAlert() {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "需要「螢幕錄製」權限"
        a.informativeText = "請在 系統設定 > 隱私權與安全性 > 螢幕錄製 中允許 S-Shot。授權後 S-Shot 會自動偵測;若授權後仍無法截圖,請按「重新啟動 S-Shot」。"
        a.addButton(withTitle: "開啟系統設定")
        a.addButton(withTitle: "重新啟動 S-Shot")
        a.addButton(withTitle: "稍後")
        switch a.runModal() {
        case .alertFirstButtonReturn:
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                NSWorkspace.shared.open(url)
            }
            watchForPermission()
        case .alertSecondButtonReturn:
            relaunch()
        default:
            break
        }
    }

    /// FR-6: notice the grant without a relaunch when macOS allows it.
    private func watchForPermission() {
        permissionWatch?.cancel()
        permissionWatch = Task { @MainActor in
            let granted = await PermissionWatcher(probe: { CGPreflightScreenCaptureAccess() }).waitForGrant()
            if granted {
                HUD.shared.show("螢幕錄製權限已生效,可以開始截圖", kind: .success)
            } else if !Task.isCancelled {
                HUD.shared.show("尚未偵測到權限;若已授權,請重新啟動 S-Shot", actionTitle: "重新啟動", duration: .seconds(8)) {
                    self.relaunch()
                }
            }
        }
    }

    /// Starts a fresh copy after this one quits, so the new instance can claim the global hotkeys.
    private func relaunch() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundlePath] // path passed as $0, not interpolated
        do {
            try p.run()
            NSApp.terminate(nil)
        } catch {
            showError("無法重新啟動:\(error.localizedDescription)")
        }
    }

    private func showError(_ message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = message
        a.runModal()
    }
}
