import AppKit
import ScreenCaptureKit
import SShotCore

enum EngineError: Error { case displayNotFound, windowNotFound, regionOutsideDisplays }

/// Frames captured just before region selection, shown frozen under the overlay and cropped afterwards.
private actor FrozenFrames {
    private var displays: [DisplayInfo] = []
    private var images: [UInt32: CGImage] = [:]
    func store(_ displays: [DisplayInfo], _ images: [UInt32: CGImage]) { self.displays = displays; self.images = images }
    func take() -> ([DisplayInfo], [UInt32: CGImage]) {
        defer { displays = []; images = [:] }
        return (displays, images)
    }
}

/// ScreenCaptureKit-backed engine (macOS 14+). Decisions about what to capture live in SShotCore
/// (`SelectionStateMachine`, `RegionComposer`, `CaptureCoordinator`); this is the system adapter.
final class SCKEngine: CaptureEngine, Sendable {
    private let frozen = FrozenFrames()
    private let includeWindowShadow: @Sendable () -> Bool

    init(includeWindowShadow: @escaping @Sendable () -> Bool = { false }) {
        self.includeWindowShadow = includeWindowShadow
    }

    func hasPermission() -> Bool { CGPreflightScreenCaptureAccess() }

    func select(mode: CaptureMode) async throws -> CaptureTarget? {
        switch mode {
        case .fullScreen:
            return .display(await MainActor.run { Self.displayID(of: Self.screenUnderMouse()) })
        case .region:
            // DEC-1: freeze first so the magnifier and cross-display composition use what the user sees.
            let displays = await MainActor.run { Self.displays() }
            let images = try await captureDisplays(displays)
            await frozen.store(displays, images)
            // F-017: presets and edge snapping belong to screenshots only; recording opens its own overlay without them.
            let settings = SettingsStore().load()
            let features: SelectionFeatures = settings.snapsToEdges ? [.presets, .edgeSnap] : [.presets]
            let result = await OverlayController.run(
                mode: .region, displays: displays, frozen: images, features: features, preset: settings.lastSelectionPreset,
                onPresetChange: { preset in
                    let store = SettingsStore()
                    var latest = store.load()
                    latest.lastSelectionPreset = preset
                    store.save(latest)
                })
            guard case .region(let rect) = result else { _ = await frozen.take(); return nil }
            return .region(rect)
        case .window:
            let (displays, windows) = await MainActor.run { (Self.displays(), OverlayController.visibleWindows()) }
            guard case .window(let id) = await OverlayController.run(mode: .window, displays: displays, windows: windows)
            else { return nil }
            return .window(id)
        }
    }

    func discardSelection() async { _ = await frozen.take() }

    func capture(_ target: CaptureTarget, fresh: Bool) async throws -> CapturedImage? {
        switch target {
        case .display(let id):
            let display = await MainActor.run { Self.displays() }.first { $0.id == id }
            guard let display else { throw EngineError.displayNotFound }
            return CapturedImage(image: try await captureDisplay(id, scale: display.scale), scale: display.scale)

        case .region(let rect):
            var (displays, images) = await frozen.take()
            if fresh || images.isEmpty {
                displays = await MainActor.run { Self.displays() }.filter { $0.bounds.intersects(rect) }
                images = try await captureDisplays(displays)
            }
            guard let out = RegionComposer.compose(rect, displays: displays, images: images) else {
                throw EngineError.regionOutsideDisplays
            }
            return out

        case .window(let id):
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            guard let w = content.windows.first(where: { $0.windowID == id }) else { throw EngineError.windowNotFound }
            // Use the scale of the display holding most of the window, not the one under the mouse.
            let displays = await MainActor.run { Self.displays() }
            let windowDisplay = SelectionGeometry.display(for: w.frame, in: displays.map { (id: $0.id, bounds: $0.bounds) })
            let scale = displays.first { $0.id == windowDisplay }?.scale ?? displays.map(\.scale).max() ?? 2
            // FR-24: with the shadow, the filter's content rect (window + shadow) sets the output size.
            let shadow = includeWindowShadow()
            let filter = SCContentFilter(desktopIndependentWindow: w)
            let size = SelectionGeometry.pixelSize(for: shadow ? filter.contentRect.size : w.frame.size, scale: scale)
            let cfg = SCStreamConfiguration()
            cfg.width = size.width
            cfg.height = size.height
            cfg.showsCursor = false
            cfg.ignoreShadowsSingleWindow = !shadow
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
            return CapturedImage(image: image, scale: scale)
        }
    }

    private func captureDisplays(_ displays: [DisplayInfo]) async throws -> [UInt32: CGImage] {
        var images: [UInt32: CGImage] = [:]
        for d in displays { images[d.id] = try await captureDisplay(d.id, scale: d.scale) }
        return images
    }

    private func captureDisplay(_ id: CGDirectDisplayID, scale: CGFloat) async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == id }) else { throw EngineError.displayNotFound }
        // F-011: S-Shot's own preview cards never end up in a capture (or in the frozen frame).
        let excludedIDs = await MainActor.run { CaptureExclusions.windowIDs }
        let excluded = content.windows.filter { excludedIDs.contains($0.windowID) }
        let size = SelectionGeometry.pixelSize(for: CGSize(width: display.width, height: display.height), scale: scale)
        let cfg = SCStreamConfiguration()
        cfg.width = size.width
        cfg.height = size.height
        cfg.showsCursor = false
        return try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: display, excludingWindows: excluded),
                                                          configuration: cfg)
    }

    /// All displays in global top-left coordinates with their backing scale.
    @MainActor static func displays() -> [DisplayInfo] {
        NSScreen.screens.map { s in
            let id = displayID(of: s)
            return DisplayInfo(id: id, bounds: CGDisplayBounds(id), scale: s.backingScaleFactor)
        }
    }

    @MainActor static func screenUnderMouse() -> NSScreen {
        let p = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    @MainActor static func displayID(of screen: NSScreen) -> CGDirectDisplayID {
        screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as! CGDirectDisplayID
    }
}

/// Writes the finished image to the system pasteboard as PNG (full pixel size).
final class SystemClipboard: Clipboard {
    struct WriteFailed: LocalizedError { var errorDescription: String? { L10n.tr("error.clipboardWrite") } }
    /// Pasteboard change count right after our last write; nil when we don't own the contents.
    private var ownedChangeCount: Int?

    func copy(_ image: CGImage, scale: CGFloat) throws {
        let data = try ImageEncoder.encode(image, format: .png, scale: scale)
        let pb = NSPasteboard.general
        pb.clearContents()
        guard pb.setData(data, forType: .png) else { throw WriteFailed() }
        ownedChangeCount = pb.changeCount
    }

    var ownsContents: Bool { ownedChangeCount == NSPasteboard.general.changeCount }
    var changeToken: Int { NSPasteboard.general.changeCount }
}
