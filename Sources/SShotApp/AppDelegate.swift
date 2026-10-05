import AppKit
import SShotCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let store = SettingsStore()
    private let settingsWindow = SettingsWindowController()
    private var annotator: AnnotationWindowController?
    private var capturing = false
    private lazy var coordinator = CaptureCoordinator(
        engine: SCKEngine(), clipboard: SystemClipboard(), saver: ScreenshotSaver(), settings: { [store] in store.load() })

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "S-Shot")
        statusItem.menu = buildMenu()
        registerHotkeys(store.load())
    }


    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: "區域截圖", action: #selector(region), keyEquivalent: "")
        menu.addItem(withTitle: "全螢幕截圖", action: #selector(fullScreen), keyEquivalent: "")
        menu.addItem(withTitle: "視窗截圖", action: #selector(window), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "設定…", action: #selector(openSettings), keyEquivalent: ",")
        menu.addItem(.separator())
        menu.addItem(withTitle: "結束 S-Shot", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.items.forEach { $0.target = $0.action == #selector(NSApplication.terminate(_:)) ? NSApp : self }
        return menu
    }

    private func registerHotkeys(_ s: Settings) {
        let failed = HotkeyManager.shared.register(s.hotkeys) { [weak self] mode in
            Task { @MainActor in self?.startCapture(mode) }
        }
        if !failed.isEmpty {
            let names = failed.map { Self.modeName($0) }.joined(separator: "、")
            showError("快捷鍵註冊失敗:\(names)。可能已被其他 App 或系統佔用,請到「設定」更換。")
        }
    }

    private static func modeName(_ mode: CaptureMode) -> String {
        switch mode {
        case .region: "區域截圖"
        case .fullScreen: "全螢幕截圖"
        case .window: "視窗截圖"
        }
    }

    @objc private func region() { startCapture(.region) }
    @objc private func fullScreen() { startCapture(.fullScreen) }
    @objc private func window() { startCapture(.window) }
    @objc private func openSettings() {
        settingsWindow.show(store: store) { [weak self] s in self?.registerHotkeys(s) }
    }

    private func startCapture(_ mode: CaptureMode) {
        guard !capturing, annotator == nil else { return }
        capturing = true
        // Same screen the engine samples, read before the capture so the scale matches the image.
        let scale = SCKEngine.screenUnderMouse().backingScaleFactor
        Task { @MainActor in
            defer { capturing = false }
            do {
                // Menu dismissal needs a beat before the screen is sampled.
                try? await Task.sleep(nanoseconds: 200_000_000)
                guard let image = try await coordinator.capture(mode: mode) else { return }
                showAnnotator(image, scale: scale)
            } catch CaptureError.permissionDenied {
                _ = CGRequestScreenCaptureAccess()
                showPermissionAlert()
            } catch {
                showError("截圖失敗:\(error.localizedDescription)")
            }
        }
    }

    private func showAnnotator(_ image: CGImage, scale: CGFloat) {
        let controller = AnnotationWindowController(image: image, scale: scale) { [weak self] annotations in
            guard let self else { return false }
            do {
                _ = try self.coordinator.complete(image: image, annotations: annotations, scale: scale)
                return true
            } catch {
                self.showError("輸出失敗(視窗保留,可重試):\(error.localizedDescription)")
                return false
            }
        }
        controller.onClose = { [weak self] in self?.annotator = nil }
        annotator = controller
        controller.show()
    }

    private func showPermissionAlert() {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "需要「螢幕錄製」權限"
        a.informativeText = "請在 系統設定 > 隱私權與安全性 > 螢幕錄製 中允許 S-Shot,授權後請重新開啟 App。"
        a.addButton(withTitle: "開啟系統設定")
        a.addButton(withTitle: "稍後")
        if a.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    private func showError(_ message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = message
        a.runModal()
    }
}
