import AppKit
import ScreenCaptureKit
import SShotCore

enum EngineError: Error { case displayNotFound, windowNotFound }

/// ScreenCaptureKit-backed engine (macOS 14+).
final class SCKEngine: CaptureEngine, Sendable {
    func hasPermission() -> Bool { CGPreflightScreenCaptureAccess() }

    func capture(mode: CaptureMode) async throws -> CGImage? {
        // Only Sendable values (display id, scale) leave the main actor; NSScreen stays on it.
        let (displayID, scale) = await MainActor.run { () -> (CGDirectDisplayID, CGFloat) in
            let screen = Self.screenUnderMouse()
            return (Self.displayID(of: screen), screen.backingScaleFactor)
        }

        switch mode {
        case .fullScreen:
            return try await captureDisplay(displayID, scale: scale)

        case .region:
            let result = await Self.pick(.region, displayID: displayID)
            guard case .region(let rect) = result else { return nil }
            try? await Task.sleep(nanoseconds: 150_000_000) // let the overlay disappear
            let full = try await captureDisplay(displayID, scale: scale)
            let px = SelectionGeometry.clipped(SelectionGeometry.pixelRect(for: rect, scale: scale),
                                               to: CGRect(x: 0, y: 0, width: full.width, height: full.height))
            return full.cropping(to: px)

        case .window:
            let result = await Self.pick(.window, displayID: displayID)
            guard case .window(let id) = result else { return nil }
            try? await Task.sleep(nanoseconds: 150_000_000)
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            guard let w = content.windows.first(where: { $0.windowID == id }) else { throw EngineError.windowNotFound }
            let cfg = SCStreamConfiguration()
            cfg.width = Int(w.frame.width * scale)
            cfg.height = Int(w.frame.height * scale)
            cfg.showsCursor = false
            return try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: w),
                                                              configuration: cfg)
        }
    }

    private func captureDisplay(_ id: CGDirectDisplayID, scale: CGFloat) async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == id }) else { throw EngineError.displayNotFound }
        let cfg = SCStreamConfiguration()
        cfg.width = Int(CGFloat(display.width) * scale)
        cfg.height = Int(CGFloat(display.height) * scale)
        cfg.showsCursor = false
        return try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: display, excludingWindows: []),
                                                          configuration: cfg)
    }

    @MainActor private static func pick(_ mode: CaptureMode, displayID: CGDirectDisplayID) async -> OverlayController.Result {
        let screen = NSScreen.screens.first { Self.displayID(of: $0) == displayID } ?? screenUnderMouse()
        return await OverlayController().run(mode: mode, on: screen)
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
struct SystemClipboard: Clipboard {
    struct WriteFailed: LocalizedError { var errorDescription: String? { "無法寫入剪貼簿" } }

    func copy(_ image: CGImage) throws {
        let data = try ImageEncoder.encode(image, format: .png)
        let pb = NSPasteboard.general
        pb.clearContents()
        guard pb.setData(data, forType: .png) else { throw WriteFailed() }
    }
}
