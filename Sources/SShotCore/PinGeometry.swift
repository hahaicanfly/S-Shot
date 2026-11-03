import Foundation
import CoreGraphics

/// Size and zoom maths of a pinned image window (FR-54). The window is a plain frame; the image fills it.
public enum PinGeometry {
    public static let minScale: CGFloat = 0.1
    public static let maxScale: CGFloat = 8
    /// Share of the screen's visible area a freshly pinned image may take.
    static let initialScreenShare: CGFloat = 0.8

    /// Native point size (`pixels / backingScale`), shrunk to fit inside 80% of `visible` when larger.
    public static func initialSize(pixels: CGSize, backingScale: CGFloat, visible: CGSize) -> CGSize {
        let scale = max(backingScale, 1)
        let native = CGSize(width: pixels.width / scale, height: pixels.height / scale)
        guard native.width > 0, native.height > 0 else { return native }
        let fit = min(1, visible.width * initialScreenShare / native.width, visible.height * initialScreenShare / native.height)
        return CGSize(width: native.width * fit, height: native.height * fit)
    }

    public static func clampedScale(_ scale: CGFloat) -> CGFloat { min(maxScale, max(minScale, scale)) }

    /// `frame` zoomed by `factor` relative to `baseSize` (the size at 1x), within the allowed range, with
    /// the point under `anchor` (same coordinate space as `frame`) staying where it is.
    public static func zoomedFrame(_ frame: CGRect, factor: CGFloat, anchor: CGPoint, baseSize: CGSize) -> CGRect {
        guard frame.width > 0, frame.height > 0, baseSize.width > 0 else { return frame }
        let current = frame.width / baseSize.width
        let next = clampedScale(current * factor)
        let size = CGSize(width: baseSize.width * next, height: baseSize.height * next)
        let fx = (anchor.x - frame.minX) / frame.width
        let fy = (anchor.y - frame.minY) / frame.height
        return CGRect(x: anchor.x - fx * size.width, y: anchor.y - fy * size.height, width: size.width, height: size.height)
    }

    /// ⌘+ / ⌘-.
    public static func stepFactor(zoomIn: Bool) -> CGFloat { zoomIn ? 1.25 : 0.8 }

    /// Pinch: `magnification` is the event's delta (0.5 = 50% bigger).
    public static func factor(magnification: CGFloat) -> CGFloat { max(0.01, 1 + magnification) }

    /// Scroll wheel: 1% per point of vertical delta, symmetric for zooming back out.
    public static func factor(scrollDeltaY: CGFloat) -> CGFloat {
        scrollDeltaY >= 0 ? 1 + scrollDeltaY / 100 : 1 / (1 - scrollDeltaY / 100)
    }
}
