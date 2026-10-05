import AppKit
import CoreGraphics
import SShotCore

/// Full-screen transparent overlay used for region selection (FR-1) and window picking (FR-3).
@MainActor
final class OverlayController {
    enum Result { case region(CGRect), window(CGWindowID), cancelled }

    struct WindowInfo { let id: CGWindowID; let bounds: CGRect } // bounds in global top-left coordinates

    private var window: OverlayWindow?

    func run(mode: CaptureMode, on screen: NSScreen) async -> Result {
        await withCheckedContinuation { cont in
            let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as! CGDirectDisplayID
            let origin = CGDisplayBounds(displayID).origin
            let view = OverlayView(frame: CGRect(origin: .zero, size: screen.frame.size))
            view.mode = mode
            view.screenOrigin = origin
            view.windows = mode == .window ? Self.visibleWindows() : []
            let w = OverlayWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.level = .screenSaver
            w.isOpaque = false
            w.backgroundColor = .clear
            w.hasShadow = false
            w.acceptsMouseMovedEvents = true
            w.contentView = view
            w.setFrame(screen.frame, display: true)
            self.window = w
            view.onFinish = { [weak self] result in
                self?.window?.orderOut(nil)
                self?.window = nil
                NSCursor.arrow.set()
                cont.resume(returning: result)
            }
            NSApp.activate(ignoringOtherApps: true)
            w.makeKeyAndOrderFront(nil)
            w.makeFirstResponder(view)
        }
    }

    static func visibleWindows() -> [WindowInfo] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let me = getpid()
        return list.compactMap { d in
            guard (d[kCGWindowLayer as String] as? Int) == 0,
                  (d[kCGWindowOwnerPID as String] as? Int32) != me,
                  (d[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let id = d[kCGWindowNumber as String] as? CGWindowID,
                  let dict = d[kCGWindowBounds as String] as? NSDictionary,
                  let b = CGRect(dictionaryRepresentation: dict as CFDictionary),
                  b.width >= 50, b.height >= 30 else { return nil }
            return WindowInfo(id: id, bounds: b)
        }
    }
}

final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

final class OverlayView: NSView {
    var mode: CaptureMode = .region
    var screenOrigin: CGPoint = .zero
    var windows: [OverlayController.WindowInfo] = []
    var onFinish: ((OverlayController.Result) -> Void)?

    private var start: CGPoint?
    private var current: CGPoint?
    private var hovered: OverlayController.WindowInfo?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    private func point(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onFinish?(.cancelled) } else { super.keyDown(with: event) }
    }

    override func mouseMoved(with event: NSEvent) {
        guard mode == .window else { return }
        let p = point(event)
        let global = CGPoint(x: p.x + screenOrigin.x, y: p.y + screenOrigin.y)
        hovered = windows.first { $0.bounds.contains(global) }
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        if mode == .window {
            if let h = hovered { onFinish?(.window(h.id)) } else { onFinish?(.cancelled) }
            return
        }
        start = point(event); current = start
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard mode == .region else { return }
        current = point(event)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard mode == .region, let s = start else { return }
        let rect = SelectionGeometry.normalizedRect(from: s, to: point(event))
        if SelectionGeometry.isValid(rect) { onFinish?(.region(rect)) } else { onFinish?(.cancelled) }
    }

    override func rightMouseDown(with event: NSEvent) { onFinish?(.cancelled) }

    override func draw(_ dirtyRect: NSRect) {
        var highlight: CGRect?
        if mode == .region, let s = start, let c = current { highlight = SelectionGeometry.normalizedRect(from: s, to: c) }
        if mode == .window, let h = hovered {
            highlight = CGRect(x: h.bounds.minX - screenOrigin.x, y: h.bounds.minY - screenOrigin.y,
                               width: h.bounds.width, height: h.bounds.height)
        }
        let dim = NSBezierPath(rect: bounds)
        if let r = highlight { dim.append(NSBezierPath(rect: r)); dim.windingRule = .evenOdd }
        NSColor.black.withAlphaComponent(0.3).setFill()
        dim.fill()
        if let r = highlight {
            (mode == .window ? NSColor.systemBlue : NSColor.white).setStroke()
            let border = NSBezierPath(rect: r); border.lineWidth = 1.5; border.stroke()
            if mode == .window { NSColor.systemBlue.withAlphaComponent(0.15).setFill(); NSBezierPath(rect: r).fill() }
        }
    }
}
