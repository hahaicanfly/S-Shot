import Foundation
import CoreGraphics

// MARK: - Pending captures (F-011)

/// A capture waiting on its preview card for Edit, Save or discard.
public struct PendingCapture: Sendable {
    public let id: Int
    public let captured: CapturedImage
    /// Its annotation window is open; Save and discard wait until it closes.
    public fileprivate(set) var isEditing = false

    public var image: CGImage { captured.image }
    public var scale: CGFloat { captured.scale }
}

/// The captures shown as preview cards, newest first. Ids are never reused, so a stale id from a
/// closed card can never act on a newer one.
public struct CaptureQueue: Sendable {
    public private(set) var items: [PendingCapture] = []
    private var nextID = 1

    public init() {}

    public var isEmpty: Bool { items.isEmpty }
    public var count: Int { items.count }

    @discardableResult
    public mutating func add(_ captured: CapturedImage) -> Int {
        let id = nextID
        nextID += 1
        items.insert(PendingCapture(id: id, captured: captured), at: 0)
        return id
    }

    public func item(_ id: Int) -> PendingCapture? { items.first { $0.id == id } }

    @discardableResult
    public mutating func remove(_ id: Int) -> PendingCapture? {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return nil }
        return items.remove(at: i)
    }

    /// False when the card is unknown or already has an editor open.
    @discardableResult
    public mutating func beginEditing(_ id: Int) -> Bool {
        guard let i = items.firstIndex(where: { $0.id == id }), !items[i].isEditing else { return false }
        items[i].isEditing = true
        return true
    }

    public mutating func endEditing(_ id: Int) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].isEditing = false
    }

    /// Save and ✕ are disabled while the card's editor is open (its Done would race them).
    public func canSaveOrDiscard(_ id: Int) -> Bool { item(id).map { !$0.isEditing } ?? false }
}

// MARK: - Card stack layout (F-011 DEC-7/8)

/// Frames inside the card panel (AppKit coordinates: origin bottom-left), newest card first.
public struct CardStackFrames: Equatable, Sendable {
    public let panelSize: CGSize
    public let frames: [CGRect]
    /// Height of all cards; larger than `panelSize.height` when the expanded list scrolls.
    public let contentHeight: CGFloat
    public var scrolls: Bool { contentHeight > panelSize.height }
}

public enum CardStackLayout {
    public static let cardWidth: CGFloat = 200
    public static let minCardHeight: CGFloat = 100
    public static let maxCardHeight: CGFloat = 160
    public static let collapsedOffset: CGFloat = 6
    public static let collapsedLayers = 3
    public static let gap: CGFloat = 8
    /// Distance from the visible frame's bottom-right corner.
    public static let margin: CGFloat = 16
    /// Hover delays: expand only after a short rest, collapse a little after leaving.
    public static let expandDelay: Duration = .milliseconds(150)
    public static let collapseDelay: Duration = .milliseconds(500)

    /// Fixed width; the height follows the image within the limits.
    public static func cardSize(forImage size: CGSize) -> CGSize {
        guard size.width > 0, size.height > 0 else { return CGSize(width: cardWidth, height: minCardHeight) }
        let h = min(max(cardWidth * size.height / size.width, minCardHeight), maxCardHeight)
        return CGSize(width: cardWidth, height: h)
    }

    /// The whole image, centred and uncropped, inside a card of `card` size.
    public static func thumbnailRect(forImage size: CGSize, in card: CGSize) -> CGRect {
        guard size.width > 0, size.height > 0 else { return CGRect(origin: .zero, size: card) }
        let s = min(card.width / size.width, card.height / size.height)
        let fit = CGSize(width: size.width * s, height: size.height * s)
        return CGRect(x: (card.width - fit.width) / 2, y: (card.height - fit.height) / 2, width: fit.width, height: fit.height)
    }

    /// Up to three layers, older ones peeking out up and to the left; all use the top card's size.
    public static func collapsed(sizes: [CGSize]) -> CardStackFrames {
        guard let top = sizes.first else { return CardStackFrames(panelSize: .zero, frames: [], contentHeight: 0) }
        let layers = min(sizes.count, collapsedLayers)
        let spread = collapsedOffset * CGFloat(layers - 1)
        let frames = (0..<layers).map { i in
            CGRect(origin: CGPoint(x: spread - collapsedOffset * CGFloat(i), y: collapsedOffset * CGFloat(i)), size: top)
        }
        let panel = CGSize(width: top.width + spread, height: top.height + spread)
        return CardStackFrames(panelSize: panel, frames: frames, contentHeight: panel.height)
    }

    /// One column growing upwards; the newest card keeps its place at the bottom.
    public static func expanded(sizes: [CGSize], maxHeight: CGFloat) -> CardStackFrames {
        guard !sizes.isEmpty else { return CardStackFrames(panelSize: .zero, frames: [], contentHeight: 0) }
        var y: CGFloat = 0
        let frames = sizes.map { size in
            defer { y += size.height + gap }
            return CGRect(origin: CGPoint(x: 0, y: y), size: size)
        }
        let content = y - gap
        let width = sizes.map(\.width).max()!
        return CardStackFrames(panelSize: CGSize(width: width, height: min(content, maxHeight)), frames: frames, contentHeight: content)
    }

    /// Bottom-right of the visible frame (AppKit screen coordinates).
    public static func panelOrigin(size: CGSize, visibleFrame: CGRect) -> CGPoint {
        CGPoint(x: visibleFrame.maxX - margin - size.width, y: visibleFrame.minY + margin)
    }

    public static func maxExpandedHeight(visibleFrame: CGRect) -> CGFloat {
        visibleFrame.height - 2 * margin
    }
}

// MARK: - Thumbnails

public enum ImageThumbnail {
    /// A copy whose longer side is at most `maxPixels` (never upscaled), so cards don't draw full captures.
    public static func make(_ image: CGImage, maxPixels: Int) -> CGImage? {
        let longer = max(image.width, image.height)
        guard longer > maxPixels else { return image }
        let s = CGFloat(maxPixels) / CGFloat(longer)
        let w = max(1, Int((CGFloat(image.width) * s).rounded())), h = max(1, Int((CGFloat(image.height) * s).rounded()))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: rgbSpace(of: image),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    /// The image's own space when it is RGB (keeps P3 captures faithful), otherwise sRGB: an RGBA
    /// context cannot be made in a grey or CMYK space.
    private static func rgbSpace(of image: CGImage) -> CGColorSpace {
        if let space = image.colorSpace, space.model == .rgb { return space }
        return CGColorSpace(name: CGColorSpace.sRGB)!
    }
}

// MARK: - Quitting with pending captures (F-011 DEC-4)

public struct QuitPrompt: Equatable, Sendable {
    public enum Choice: Equatable, Sendable { case saveAllAndQuit, quit, cancel }

    public let message: String
    public let informative = "直接結束的話,未儲存的截圖(包括編輯中的標註)會遺失。"
    public let buttons = ["全部儲存後結束", "直接結束", "取消"]

    /// nil when there is nothing to lose.
    public static func make(pending: Int) -> QuitPrompt? {
        pending > 0 ? QuitPrompt(message: "還有 \(pending) 張截圖尚未處理") : nil
    }

    public static func choice(forButtonIndex i: Int) -> Choice {
        switch i {
        case 0: .saveAllAndQuit
        case 1: .quit
        default: .cancel
        }
    }
}
