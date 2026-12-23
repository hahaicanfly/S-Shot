import AppKit
import SShotCore
import SShotRecordCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let store = SettingsStore()
    /// F-014: macOS applies the language choice at launch, so this is the language in use.
    private let launchLanguage = LanguagePreference.current
    private let recentsStore = RecentCapturesStore()
    private let recentsMenu = NSMenu()
    private let settingsWindow = SettingsWindowController()
    private let updateChecker = UpdateCheckController()
    private let checkForUpdatesItem = NSMenuItem(title: L10n.tr("menu.checkForUpdates"), action: nil, keyEquivalent: "")
    /// Captures waiting on their preview cards, and the annotation window of each card being edited (F-011).
    private var queue = CaptureQueue()
    private var editors: [Int: AnnotationWindowController] = [:]
    /// Where the next opened image's window goes, so several do not stack (F-022).
    private var openCascade = NSPoint.zero
    /// Files Finder handed over before launch finished; opened once the menu and cards exist (F-022 DEC-6).
    private var launchFinished = false
    private var queuedOpenURLs: [URL] = []
    private var pins: [PinWindowController] = []
    private let captureSound = CaptureSound()
    private let cards = CardStackController()
    private var capturing = false
    private var captureItems: [CaptureMode: NSMenuItem] = [:]
    private let delayedItem = NSMenuItem(title: L10n.tr("menu.delayedCapture"), action: nil, keyEquivalent: "")
    /// Seconds for "delayed capture"; not persisted, so every launch starts at the default.
    private var delay = CaptureMenu.defaultDelay
    /// Screen recording lives in its own flow (F-013 DEC-4); its cards join this stack.
    private let recordingStore = RecordingSettingsStore()
    private lazy var recording = RecordingController(settings: { [store] in store.load() },
                                                     recordingSettings: { [recordingStore] in recordingStore.load() })
    private let recordRegionItem = NSMenuItem(title: L10n.tr("menu.record.region"), action: nil, keyEquivalent: "")
    private let recordFullScreenItem = NSMenuItem(title: L10n.tr("menu.record.fullScreen"), action: nil, keyEquivalent: "")
    private let pauseRecordingItem = NSMenuItem(title: L10n.tr("menu.record.pause"), action: nil, keyEquivalent: "")
    /// Scroll capture (F-021): its own flow; the finished image goes out like a screenshot (FR-73).
    private let scroll = ScrollCaptureController()
    private let scrollItem = NSMenuItem(title: L10n.tr("menu.capture.scroll"), action: nil, keyEquivalent: "")
    /// The scroll capture hotkey last applied, so a failure is reported only when it changed.
    private var appliedScrollHotkey: Hotkey?
    private lazy var coordinator = CaptureCoordinator(
        engine: SCKEngine(includeWindowShadow: { SettingsStore().load().includeWindowShadow }), clipboard: SystemClipboard(), saver: ScreenshotSaver(), settings: { [store] in store.load() })

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = store.load().appearance.nsAppearance
        captureSound.prepare(enabled: store.load().playsCaptureSound)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "S-Shot")
        statusItem.menu = buildMenu()
        HotkeyManager.shared.handler = { [weak self] mode in self?.startCapture(mode) }
        HotkeyManager.shared.onFailure = { [weak self] failed in
            let names = failed.map { Self.modeName($0) }.joined(separator: L10n.tr("list.joiner"))
            self?.showError(L10n.tr("error.hotkeyRegistration", names))
        }
        HotkeyManager.shared.apply(store.load().hotkeys)
        refreshShortcuts(store.load().hotkeys)
        cards.onEdit = { [weak self] id in self?.editCard(id) }
        cards.onSave = { [weak self] id in self?.saveCard(id) }
        cards.onDiscard = { [weak self] id in self?.discardCard(id) }
        cards.onPin = { [weak self] id in self?.pinCard(id) }
        cards.onSaveAll = { [weak self] in self?.saveAllCards() }
        cards.onDiscardAll = { [weak self] in self?.discardAllCards() }
        setUpRecording()
        setUpScrollCapture()
        updateChecker.onCheckingChange = { [weak self] checking in
            self?.checkForUpdatesItem.isEnabled = !checking
        }
        RecordingController.cleanStaleTempFiles(saveDirectory: store.load().saveDirectory)
        launchFinished = true
        if !queuedOpenURLs.isEmpty { openImages(queuedOpenURLs) }
        queuedOpenURLs = []
    }

    /// Finder "Open With" and drops on the Dock icon (F-022). May arrive before `applicationDidFinishLaunching`.
    func application(_ application: NSApplication, open urls: [URL]) {
        if launchFinished { openImages(urls) } else { queuedOpenURLs += urls }
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for entry in CaptureMenu.items(hotkeys: [:]) {
            let item = NSMenuItem(title: entry.title, action: #selector(captureFromMenu(_:)), keyEquivalent: "")
            item.image = Self.menuImage(entry.symbolName)
            item.representedObject = entry.mode.rawValue
            captureItems[entry.mode] = item
            menu.addItem(item)
        }
        scrollItem.action = #selector(scrollCaptureFromMenu)
        scrollItem.image = Self.menuImage("scroll")
        menu.addItem(scrollItem)
        delayedItem.image = Self.menuImage("timer")
        delayedItem.submenu = buildDelayMenu()
        menu.addItem(delayedItem)
        updateDelayTitle()
        let openItem = NSMenuItem(title: L10n.tr("menu.openImage"), action: #selector(openImageFromMenu), keyEquivalent: "o")
        openItem.image = Self.menuImage("photo.on.rectangle")
        menu.addItem(openItem)
        menu.addItem(.separator())
        recordRegionItem.action = #selector(recordRegionFromMenu)
        recordRegionItem.image = Self.menuImage("record.circle")
        menu.addItem(recordRegionItem)
        pauseRecordingItem.action = #selector(pauseRecordingFromMenu)
        pauseRecordingItem.isHidden = true
        menu.addItem(pauseRecordingItem)
        recordFullScreenItem.action = #selector(recordFullScreenFromMenu)
        recordFullScreenItem.image = Self.menuImage("menubar.dock.rectangle")
        menu.addItem(recordFullScreenItem)
        menu.addItem(.separator())
        let recents = NSMenuItem(title: L10n.tr("menu.recents"), action: nil, keyEquivalent: "")
        recents.image = Self.menuImage("clock.arrow.circlepath")
        recentsMenu.delegate = self
        recents.submenu = recentsMenu
        menu.addItem(recents)
        menu.addItem(.separator())
        menu.addItem(withTitle: L10n.tr("menu.settings"), action: #selector(openSettings), keyEquivalent: ",").image = Self.menuImage("gearshape")
        checkForUpdatesItem.action = #selector(checkForUpdatesFromMenu)
        checkForUpdatesItem.image = Self.menuImage("arrow.triangle.2.circlepath")
        menu.addItem(checkForUpdatesItem)
        menu.addItem(.separator())
        menu.addItem(withTitle: L10n.tr("menu.quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q").image = Self.menuImage("power")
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
            let empty = NSMenuItem(title: L10n.tr("menu.recents.empty"), action: nil, keyEquivalent: "")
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
        delayedItem.title = L10n.tr("menu.delayedCapture.withDelay", CaptureMenu.delayLabel(delay))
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
            restoreStatusIcon()
        }
    }

    /// Camera, or the red stop sign while recording (review W3: a delayed capture's countdown ends here too).
    private func restoreStatusIcon() {
        let active = recording.isActive
        statusItem.button?.image = NSImage(systemSymbolName: active ? "stop.circle.fill" : "camera.viewfinder",
                                           accessibilityDescription: active ? L10n.tr("status.accessibility.recording") : "S-Shot")
        statusItem.button?.contentTintColor = active ? .systemRed : nil
    }

    private static func modeName(_ mode: CaptureMode) -> String {
        switch mode {
        case .region: L10n.tr("mode.region")
        case .fullScreen: L10n.tr("mode.fullScreen")
        case .window: L10n.tr("mode.window")
        }
    }

    @objc private func openImageFromMenu() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.begin { [weak self] response in
            guard response == .OK else { return }
            self?.openImages(panel.urls)
        }
    }

    @objc private func checkForUpdatesFromMenu() {
        updateChecker.checkForUpdates()
    }

    @objc private func openSettings() {
        settingsWindow.show(store: store, recordingStore: recordingStore, launchLanguage: launchLanguage,
                            onChange: { [weak self] s in
            NSApp.appearance = s.appearance.nsAppearance
            self?.captureSound.prepare(enabled: s.playsCaptureSound)
            HotkeyManager.shared.apply(s.hotkeys)
            self?.refreshShortcuts(s.hotkeys)
            // A capture hotkey may have freed (or taken) the recording one.
            self?.applyRecordingHotkey(notify: false)
            // ... and the scroll capture one; its own change is reported (F-021).
            self?.applyScrollHotkey(s.scrollCaptureHotkey, notify: s.scrollCaptureHotkey != self?.appliedScrollHotkey)
        }, onRecordingChange: { [weak self] _ in
            self?.applyRecordingHotkey(notify: true)
            guard let self else { return }
            self.applyScrollHotkey(self.store.load().scrollCaptureHotkey, notify: false)
        }, relaunch: { [weak self] in self?.relaunch() })
    }

    /// Only one selection overlay at a time; open annotation windows no longer block capturing (F-011).
    private func startCapture(_ mode: CaptureMode, delay: Int = 0) {
        guard !capturing, !recording.isSelecting, !scroll.isBusy else { return }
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
                deliver(captured)
            } catch CaptureError.permissionDenied {
                _ = CGRequestScreenCaptureAccess()
                showPermissionAlert()
            } catch {
                showError(L10n.tr("error.captureFailed", error.localizedDescription))
            }
        }
    }

    /// A finished capture goes out: shutter sound (FR-60), then straight to output when the annotator is
    /// skipped (FR-25), otherwise a preview card and the clipboard (FR-36, FR-38). Scroll captures use it too (FR-73).
    private func deliver(_ captured: CapturedImage) {
        captureSound.captured(enabled: store.load().playsCaptureSound)
        if store.load().skipAnnotation, outputDirectly(captured) { return }
        addCard(captured)
    }

    /// FR-25 "skip annotation". Returns false on failure so the caller keeps the capture as a card.
    private func outputDirectly(_ captured: CapturedImage) -> Bool {
        do {
            didOutput(try coordinator.makeOutputSession(image: captured.image, scale: captured.scale).complete(annotations: []))
            return true
        } catch {
            showError(L10n.tr("error.outputFailedKept", error.localizedDescription))
            return false
        }
    }

    // MARK: Preview cards (F-011)

    /// DEC-1: the new capture goes to the clipboard at once; DEC-7: the stack moves to the capture's screen.
    private func addCard(_ captured: CapturedImage) {
        queue.add(captured)
        do { try coordinator.copy(captured) } catch {
            HUD.shared.show(L10n.tr("error.copyFailed", error.localizedDescription), kind: .failure)
        }
        refreshCards(on: SCKEngine.screenUnderMouse())
    }

    // MARK: Opening image files (F-022)

    /// Each file becomes a card with its annotation window open (DEC-1). The original is only read, in
    /// the background; no sound, no skip-annotation and no clipboard copy (DEC-2), unlike `deliver`.
    func openImages(_ urls: [URL]) {
        let files = urls.filter(\.isFileURL)
        guard !files.isEmpty else { return }
        NSApp.activate(ignoringOtherApps: true)
        if editors.isEmpty { openCascade = .zero }
        Task { [weak self] in
            var failures: [String] = []
            for url in files {
                let name = url.lastPathComponent
                let result = await Task.detached { Result { try ImageImport.load(url) } }.value
                guard let self else { return }
                switch result {
                case .success(let captured):
                    self.editCapture(self.queue.add(captured, sourceName: name))
                case .failure(ImageImportError.tooLarge(let w, let h)):
                    failures.append(L10n.tr("hud.open.tooLarge", name, w, h))
                case .failure:
                    failures.append(L10n.tr("hud.open.unreadable", name))
                }
            }
            if !failures.isEmpty {
                HUD.shared.show(HUDContent(kind: .failure, message: L10n.tr("hud.open.failed", failures.count),
                                           detail: failures.joined(separator: L10n.tr("list.joiner"))),
                                duration: .seconds(6))
            }
        }
    }

    private func refreshCards(on screen: NSScreen? = nil) {
        let shots = queue.items.map { item in
            (date: item.capturedAt,
             model: CardModel(id: .capture(item.id), imageSize: CGSize(width: item.image.width, height: item.image.height),
                              thumbnail: thumbnails[item.id], isEditing: item.isEditing, info: item.infoText()))
        }
        // Stable sort: screenshots and recordings interleave by time, newest first (F-013).
        let all = (shots + recording.cardModels()).enumerated()
            .sorted { $0.element.date != $1.element.date ? $0.element.date > $1.element.date : $0.offset < $1.offset }
        cards.update(all.map(\.element.model), on: screen)
        thumbnails = thumbnails.filter { id, _ in queue.item(id) != nil }
        for item in queue.items where thumbnails[item.id] == nil { makeThumbnail(item) }
    }

    /// Cards draw a downscaled copy, made off the main thread (DEC-8).
    private var thumbnails: [Int: CGImage] = [:]
    private var thumbnailsInFlight: Set<Int> = []
    private func makeThumbnail(_ item: PendingCapture) {
        guard thumbnailsInFlight.insert(item.id).inserted else { return }
        let image = item.image
        Task { @MainActor in
            let thumb = await Task.detached(priority: .userInitiated) { ImageThumbnail.make(image, maxPixels: 400) }.value
            thumbnailsInFlight.remove(item.id)
            guard queue.item(item.id) != nil else { return }
            thumbnails[item.id] = thumb ?? image // never retry a failed thumbnail (review W2)
            refreshCards()
        }
    }

    // MARK: Pinned images (F-015)

    private func pinCard(_ card: CardID) {
        guard case .capture(let id) = card, let item = queue.item(id) else { return }
        pin(item.captured)
    }

    private func pin(_ captured: CapturedImage) {
        let controller = PinWindowController(captured: captured, index: pins.count, onCopy: { [weak self] image in
            guard let self else { return }
            do {
                try self.coordinator.copy(image)
                HUD.shared.show(L10n.tr("pin.copied"), kind: .success)
            } catch {
                HUD.shared.show(L10n.tr("error.copyFailed", error.localizedDescription), kind: .failure)
            }
        }, onSave: { [weak self] image in
            guard let self else { return }
            do {
                let url = try self.coordinator.save(image)
                self.didOutput(OutputResult(savedURL: url, copied: false))
            } catch {
                HUD.shared.show(L10n.tr("error.saveFailed", error.localizedDescription), kind: .failure)
            }
        })
        controller.onClose = { [weak self] closed in self?.pins.removeAll { $0 === closed } }
        pins.append(controller)
        controller.show()
    }

    private func editCard(_ card: CardID) {
        switch card {
        case .capture(let id): editCapture(id)
        case .recording(let id): recording.edit(id)
        }
    }

    private func saveCard(_ card: CardID) {
        switch card {
        case .capture(let id): saveCapture(id)
        case .recording(let id):
            guard recording.canSaveOrDiscard(id) else { return }
            do {
                let url = try recording.save(id)
                refreshCards()
                recordingSaved(url)
            } catch {
                HUD.shared.show(L10n.tr("error.saveFailed", error.localizedDescription), kind: .failure)
            }
        }
    }

    private func discardCard(_ card: CardID) {
        switch card {
        case .capture(let id): discardCapture(id)
        case .recording(let id):
            guard recording.canSaveOrDiscard(id) else { return }
            recording.discard(id)
            refreshCards()
        }
    }

    private func editCapture(_ id: Int) {
        if let editor = editors[id] { return editor.focus() }
        guard let item = queue.item(id), queue.beginEditing(id) else { return }
        showAnnotator(for: item)
        refreshCards()
    }

    /// DEC-5: always saves, then the card goes away; on failure the card stays for another try.
    private func saveCapture(_ id: Int) {
        guard queue.canSaveOrDiscard(id), let item = queue.item(id) else { return }
        do {
            let url = try coordinator.save(item.captured)
            queue.remove(id)
            refreshCards()
            didOutput(OutputResult(savedURL: url, copied: false))
        } catch {
            HUD.shared.show(L10n.tr("error.saveFailed", error.localizedDescription), kind: .failure)
        }
    }

    private func discardCapture(_ id: Int) {
        guard queue.canSaveOrDiscard(id) else { return }
        queue.remove(id)
        refreshCards()
    }

    /// F-012: saves every card not being edited, newest first; stops at the first failure and keeps the rest.
    /// F-013 DEC-12: recording cards are included and saved as MP4.
    private func saveAllCards() {
        let shotIDs = Set(queue.batchIDs), clipIDs = Set(recording.queue.batchIDs)
        let batch = cards.order.filter {
            switch $0 {
            case .capture(let id): shotIDs.contains(id)
            case .recording(let id): clipIDs.contains(id)
            }
        }
        var savedShots: [URL] = [], savedClips: [URL] = []
        var failure: String?
        for card in batch {
            do {
                switch card {
                case .capture(let id):
                    guard let item = queue.item(id) else { continue }
                    let url = try coordinator.save(item.captured)
                    queue.remove(id)
                    savedShots.append(url)
                    addRecent(url)
                case .recording(let id):
                    let url = try recording.save(id)
                    savedClips.append(url)
                    addRecent(url)
                }
            } catch {
                failure = error.localizedDescription
                break
            }
        }
        refreshCards()
        let saved = savedShots + savedClips
        let content = MixedCards.batchSummary(savedShots: savedShots, savedClips: savedClips,
                                              unsaved: batch.count - saved.count, hasRecordings: !clipIDs.isEmpty,
                                              error: failure)
        guard !saved.isEmpty else { return HUD.shared.show(content) }
        HUD.shared.show(content, actionTitle: L10n.tr("hud.showInFinder"), duration: .seconds(5)) {
            NSWorkspace.shared.activateFileViewerSelecting(saved)
        }
    }

    /// F-012 DEC-1/2: reached only after the in-place confirmation; editing cards stay.
    private func discardAllCards() {
        for id in queue.batchIDs { queue.remove(id) }
        for id in recording.queue.batchIDs { recording.discard(id) }
        refreshCards()
    }

    /// DEC-3: Done outputs per the after-Done action and removes the card; Cancel keeps the card.
    private func showAnnotator(for item: PendingCapture) {
        let (id, image, scale) = (item.id, item.image, item.scale)
        let session = coordinator.makeOutputSession(image: image, scale: scale)
        // The clipboard follows this annotator while it is open; closing leaves it as it is (DEC-1).
        // An opened image file never touches it until Done (F-022 DEC-2), also after Cancel and Edit again.
        let preview = item.sourceName == nil ? coordinator.makePreviewClipboard(image: image, scale: scale) : nil
        if let preview { syncPreview(preview, EditState(annotations: [], imageOperations: [])) }
        let title = item.sourceName.map { AnnotatorStatus.title(fileName: $0, pixelWidth: image.width, pixelHeight: image.height) }
        let controller = AnnotationWindowController(image: image, scale: scale, preferences: store.load().annotation,
                                                    title: title) { [weak self] edits in
            guard let self else { return false }
            do {
                // The clipboard usually holds the result already; copy again only if a newer capture,
                // another editor or another app has replaced it since (review W1).
                let result = try session.complete(annotations: edits.annotations, imageOperations: edits.imageOperations,
                                                  copy: preview.map { !$0.ownsClipboard } ?? true)
                if result.savedURL != nil || result.copied { self.didOutput(result) }
                self.queue.remove(id)
                return true
            } catch {
                self.showError(L10n.tr("error.outputFailedWindowKept", error.localizedDescription))
                return false
            }
        }
        if let preview { controller.clipboardStatus = { preview.refreshStatus() } }
        controller.onPin = { [weak self] image in self?.pin(CapturedImage(image: image, scale: scale)) }
        if let preview {
            controller.onAnnotationsChange = { [weak self, weak controller] in
                self?.syncPreview(preview, $0)
                controller?.clipboardDidChange()
            }
        }
        controller.onClose = { [weak self] in
            preview?.release()
            guard let self else { return }
            self.editors[id] = nil
            self.queue.endEditing(id)
            self.refreshCards()
        }
        controller.onPreferencesChange = { [store] p in
            var s = store.load()
            guard s.annotation != p else { return }
            s.annotation = p
            store.save(s)
        }
        editors[id] = controller
        if item.sourceName != nil { openCascade = controller.cascade(from: openCascade) }
        controller.show()
    }

    // MARK: Quit (F-011 DEC-4)

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if recording.isActive {
            showError(L10n.tr("error.recordingBlocksQuit"))
            return .terminateCancel
        }
        guard let prompt = MixedCards.quitPrompt(shots: queue.count, clips: recording.queue.count) else { return .terminateNow }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = prompt.message
        alert.informativeText = prompt.informative
        prompt.buttons.forEach { alert.addButton(withTitle: $0) }
        let index = alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        switch QuitPrompt.choice(forButtonIndex: index) {
        case .quit: return .terminateNow
        case .cancel: return .terminateCancel
        case .saveAllAndQuit: return saveAll() ? .terminateNow : .terminateCancel
        }
    }

    /// Saves every card, with the annotations of open editors; stops at the first failure.
    private func saveAll() -> Bool {
        for item in queue.items {
            do {
                let edits = editors[item.id]?.commitEdits()
                let url = try coordinator.save(item.captured, annotations: edits?.annotations ?? [],
                                               imageOperations: edits?.imageOperations ?? [])
                addRecent(url)
                queue.remove(item.id)
                // If a later save fails and quitting is cancelled, this editor's Done must not save again.
                editors[item.id]?.dismiss()
            } catch {
                refreshCards()
                showError(L10n.tr("error.saveFailedQuitCancelled", error.localizedDescription))
                return false
            }
        }
        // Recordings being edited are saved too; their editors close (F-013 DEC-12).
        for item in recording.queue.items {
            do {
                addRecent(try recording.save(item.id))
            } catch {
                refreshCards()
                showError(L10n.tr("error.saveFailedQuitCancelled", error.localizedDescription))
                return false
            }
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        recording.removeTemporaryFiles()
    }

    // MARK: Screen recording (F-013)

    private func setUpRecording() {
        recording.onCardsChange = { [weak self] screen in self?.refreshCards(on: screen) }
        recording.onActiveChange = { [weak self] active in self?.showRecording(active) }
        recording.onPausedChange = { [weak self] paused in self?.showRecordingPaused(paused) }
        recording.onSaved = { [weak self] url in self?.recordingSaved(url) }
        recording.onError = { HUD.shared.show($0, kind: .failure) }
        recording.onPermissionDenied = { [weak self] in
            _ = CGRequestScreenCaptureAccess()
            self?.showPermissionAlert()
        }
        HotkeyManager.shared.recordingHandler = { [weak self] in self?.toggleRecording() }
        HotkeyManager.shared.onRecordingUnavailable = { [weak self] in self?.recordingHotkeyUnavailable() }
        applyRecordingHotkey(notify: true)
    }

    /// Registers the recording hotkey from Settings and shows it on the menu item (v2).
    private func applyRecordingHotkey(notify: Bool) {
        let hotkey = recordingStore.load().hotkey
        recordRegionItem.keyEquivalent = hotkey?.menuKeyEquivalent ?? ""
        recordRegionItem.keyEquivalentModifierMask = hotkey.map { Self.modifierFlags($0.modifiers) } ?? []
        if !HotkeyManager.shared.applyRecording(hotkey), notify { recordingHotkeyUnavailable() }
    }

    private func recordingHotkeyUnavailable() {
        let keys = recordingStore.load().hotkey?.displayString ?? ""
        HUD.shared.show(L10n.tr("hud.recordingHotkeyUnavailable", keys),
                        kind: .failure, duration: .seconds(6))
    }

    private func toggleRecording() {
        // Starting waits for a screenshot overlay or a scroll capture to finish; stopping never waits.
        guard recording.isActive || (!capturing && !scroll.isBusy) else { return }
        recording.toggle()
    }

    @objc private func recordRegionFromMenu() { toggleRecording() }

    @objc private func pauseRecordingFromMenu() { recording.togglePause() }

    private func showRecordingPaused(_ paused: Bool) {
        pauseRecordingItem.title = L10n.tr(paused ? "menu.record.resume" : "menu.record.pause")
        pauseRecordingItem.image = Self.menuImage(paused ? "play.circle" : "pause.circle")
    }

    @objc private func recordFullScreenFromMenu() {
        guard !capturing, !scroll.isBusy else { return }
        if recording.isActive { return recording.toggle() }
        recording.recordFullScreen()
    }

    /// While recording the menu-bar icon turns into a red stop sign and the first item stops it.
    private func showRecording(_ active: Bool) {
        if statusItem.button?.title.isEmpty ?? true { restoreStatusIcon() } // a countdown keeps its number
        recordRegionItem.title = L10n.tr(active ? "menu.record.stop" : "menu.record.region")
        recordRegionItem.image = Self.menuImage(active ? "stop.circle" : "record.circle")
        recordFullScreenItem.isHidden = active
        pauseRecordingItem.isHidden = !active
        showRecordingPaused(false)
    }

    private func recordingSaved(_ url: URL) {
        addRecent(url)
        HUD.shared.show(HUDContent(kind: .success, message: L10n.tr("hud.saved"), detail: url.lastPathComponent),
                        actionTitle: L10n.tr("hud.showInFinder"), duration: .seconds(5)) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    // MARK: Scroll capture (F-021)

    private func setUpScrollCapture() {
        scroll.onCaptured = { [weak self] captured in self?.deliver(captured) }
        scroll.onPermissionDenied = { [weak self] in
            _ = CGRequestScreenCaptureAccess()
            self?.showPermissionAlert()
        }
        scroll.onPhaseChange = { phase in
            if !HotkeyManager.shared.syncScroll(phase) {
                HUD.shared.show(L10n.tr("hud.scroll.escapeUnavailable"), kind: .info, duration: .seconds(5))
            }
        }
        HotkeyManager.shared.scrollHandler = { [weak self] action in
            switch action {
            case .toggle: self?.toggleScrollCapture()
            case .cancel: self?.scroll.cancel()
            }
        }
        HotkeyManager.shared.onScrollUnavailable = { [weak self] in self?.scrollHotkeyUnavailable() }
        applyScrollHotkey(store.load().scrollCaptureHotkey, notify: true)
    }

    /// Registers the scroll capture hotkey and shows it on the menu item (FR-69, FR-5 failure notice).
    private func applyScrollHotkey(_ hotkey: Hotkey?, notify: Bool) {
        appliedScrollHotkey = hotkey
        scrollItem.keyEquivalent = hotkey?.menuKeyEquivalent ?? ""
        scrollItem.keyEquivalentModifierMask = hotkey.map { Self.modifierFlags($0.modifiers) } ?? []
        if !HotkeyManager.shared.applyScroll(hotkey), notify { scrollHotkeyUnavailable() }
    }

    private func scrollHotkeyUnavailable() {
        let keys = store.load().scrollCaptureHotkey?.displayString ?? ""
        HUD.shared.show(L10n.tr("hud.scrollHotkeyUnavailable", keys), kind: .failure, duration: .seconds(6))
    }

    /// Starts a scroll capture, or finishes the one in progress. Not while a screenshot overlay is up or a
    /// recording is selecting or running (FR-69).
    private func toggleScrollCapture() {
        scroll.toggle(othersBusy: capturing || recording.isSelecting || recording.isActive)
    }

    @objc private func scrollCaptureFromMenu() { toggleScrollCapture() }

    private func syncPreview(_ preview: PreviewClipboard, _ edits: EditState) {
        do { try preview.update(annotations: edits.annotations, imageOperations: edits.imageOperations) } catch {
            HUD.shared.show(L10n.tr("error.copyFailed", error.localizedDescription), kind: .failure)
        }
    }

    /// Records the file in "recent captures" (FR-23) and shows the confirmation HUD (FR-10).
    private func didOutput(_ result: OutputResult) {
        guard let url = result.savedURL else {
            HUD.shared.show(HUDContent.output(result))
            return
        }
        addRecent(url)
        HUD.shared.show(HUDContent.output(result), actionTitle: L10n.tr("hud.showInFinder"), duration: .seconds(5)) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    private func addRecent(_ url: URL) {
        var recents = recentsStore.load()
        recents.add(url)
        recentsStore.save(recents)
    }

    private var permissionWatch: Task<Void, Never>?

    private func showPermissionAlert() {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = L10n.tr("permission.title")
        a.informativeText = L10n.tr("permission.body")
        a.addButton(withTitle: L10n.tr("permission.openSettings"))
        a.addButton(withTitle: L10n.tr("permission.restart"))
        a.addButton(withTitle: L10n.tr("permission.later"))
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
                HUD.shared.show(L10n.tr("permission.granted"), kind: .success)
            } else if !Task.isCancelled {
                HUD.shared.show(L10n.tr("permission.notDetected"), actionTitle: L10n.tr("hud.restart"), duration: .seconds(8)) {
                    self.relaunch()
                }
            }
        }
    }

    /// Starts a fresh copy after this one quits, so the new instance can claim the global hotkeys.
    /// The helper waits for this process to exit, however long the quit prompt stays open (F-014
    /// review W4); path and pid are passed as $0 / $1, not interpolated.
    private func relaunch() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$0\"",
                       Bundle.main.bundlePath, String(ProcessInfo.processInfo.processIdentifier)]
        do {
            try p.run()
        } catch {
            showError(L10n.tr("error.restartFailed", error.localizedDescription))
            return
        }
        NSApp.terminate(nil)
        p.terminate() // still running: quitting was cancelled, so no restart later
    }

    private func showError(_ message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = message
        a.runModal()
    }
}
