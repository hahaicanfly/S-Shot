import Foundation
import CoreGraphics

// MARK: - Pending captures (F-011)

/// A capture waiting on its preview card for Edit, Save or discard.
public struct PendingCapture: Sendable {
    public let id: Int
    public let captured: CapturedImage
    public let capturedAt: Date
    /// File name of an opened image (F-022); nil for screenshots. Opened images never touch the clipboard.
    public let sourceName: String?
    /// Its annotation window is open; Save and discard wait until it closes.
    public fileprivate(set) var isEditing = false

    public var image: CGImage { captured.image }
    public var scale: CGFloat { captured.scale }

    /// "14:32:07 · 1440 × 900": capture time and output pixels, shown on expanded cards (F-012 DEC-3).
    public func infoText(timeZone: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        f.dateFormat = "HH:mm:ss"
        return "\(f.string(from: capturedAt)) · \(image.width) × \(image.height)"
    }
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
    public mutating func add(_ captured: CapturedImage, sourceName: String? = nil, at date: Date = Date()) -> Int {
        let id = nextID
        nextID += 1
        items.insert(PendingCapture(id: id, captured: captured, capturedAt: date, sourceName: sourceName), at: 0)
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

    /// Cards that "save all" / "discard all" act on, newest first: editing cards are skipped (F-012 DEC-2).
    public var batchIDs: [Int] { items.filter { !$0.isEditing }.map(\.id) }
}

// MARK: - Batch actions on the expanded list (F-012)

public struct BatchBarState: Equatable, Sendable {
    public let saveTitle: String
    public let discardTitle: String
    /// False when every card is being edited.
    public let isEnabled: Bool
    /// "Discard all" waits for its second press (shown in the warning colour).
    public let isConfirming: Bool
}

public enum BatchBar {
    /// `count` is the number of cards the batch acts on (`CaptureQueue.batchIDs`).
    public static func state(count: Int, confirmingDiscard: Bool) -> BatchBarState {
        let confirming = confirmingDiscard && count > 0
        return BatchBarState(saveTitle: L10n.tr("cards.batch.saveAll", count),
                             discardTitle: confirming ? L10n.tr("cards.batch.confirmDiscard", count)
                                                      : L10n.tr("cards.batch.discardAll"),
                             isEnabled: count > 0, isConfirming: confirming)
    }
}

/// DEC-1: "discard all" acts only on a second press within `timeout`; no dialog, no undo.
public struct DiscardConfirmation: Sendable {
    public enum Outcome: Equatable, Sendable { case armed, confirmed }
    public static let timeout: TimeInterval = 3

    private var armedAt: Date?

    public init() {}

    public func isArmed(at now: Date) -> Bool {
        armedAt.map { now.timeIntervalSince($0) < Self.timeout } ?? false
    }

    @discardableResult
    public mutating func press(at now: Date) -> Outcome {
        if isArmed(at: now) {
            armedAt = nil
            return .confirmed
        }
        armedAt = now
        return .armed
    }

    /// Timed out in the UI, or the list collapsed.
    public mutating func reset() { armedAt = nil }
}

public enum BatchSaveSummary {
    /// `saved` newest first; `unsaved` counts the batch cards left behind after `error` stopped the run.
    public static func content(saved: [URL], unsaved: Int, error: String?) -> HUDContent {
        content(saved: saved, unsaved: unsaved, error: error, in: .module)
    }

    static func content(saved: [URL], unsaved: Int, error: String?, in bundle: Bundle) -> HUDContent {
        guard let error else {
            return HUDContent(kind: .success, message: L10n.plural("cards.batchSaved", saved.count, in: bundle),
                              thumbnailURL: saved.first)
        }
        let message = saved.isEmpty
            ? L10n.text("cards.batchSaveFailed", in: bundle, [unsaved])
            : L10n.text("cards.batchPartial", in: bundle, [saved.count, unsaved])
        return HUDContent(kind: .failure, message: message, detail: error)
    }
}

// MARK: - Card stack layout (F-011 DEC-7/8)

/// Frames inside the card panel (AppKit coordinates: origin bottom-left), newest card first.
public struct CardStackFrames: Equatable, Sendable {
    public let panelSize: CGSize
    /// Card frames inside the (scrolling) list.
    public let frames: [CGRect]
    /// Height of all cards; larger than `listHeight` when the expanded list scrolls.
    public let contentHeight: CGFloat
    /// The batch header above the list, in panel coordinates; expanded only (F-012).
    public let header: CGRect?
    /// Visible height of the list below the header. Stored, not derived from `panelSize`, so float
    /// rounding cannot make a list that fits look like it scrolls (F-012 review S1).
    public let listHeight: CGFloat
    public var scrolls: Bool { contentHeight > listHeight }

    public init(panelSize: CGSize, frames: [CGRect], contentHeight: CGFloat, header: CGRect? = nil, listHeight: CGFloat? = nil) {
        self.panelSize = panelSize
        self.frames = frames
        self.contentHeight = contentHeight
        self.header = header
        self.listHeight = listHeight ?? panelSize.height
    }
}

public enum CardStackLayout {
    public static let cardWidth: CGFloat = 200
    public static let minCardHeight: CGFloat = 100
    public static let maxCardHeight: CGFloat = 160
    public static let collapsedOffset: CGFloat = 6
    public static let collapsedLayers = 3
    public static let gap: CGFloat = 8
    /// Expanded only: the batch header and the "time · size" row under each thumbnail (F-012).
    public static let headerHeight: CGFloat = 28
    public static let infoHeight: CGFloat = 18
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

    /// The whole image, centred and uncropped, inside a card of `card` size above `bottom` points
    /// kept for the info row.
    public static func thumbnailRect(forImage size: CGSize, in card: CGSize, reservingBottom bottom: CGFloat = 0) -> CGRect {
        let area = CGSize(width: card.width, height: max(card.height - bottom, 0))
        guard size.width > 0, size.height > 0 else { return CGRect(origin: CGPoint(x: 0, y: bottom), size: area) }
        let s = min(area.width / size.width, area.height / size.height)
        let fit = CGSize(width: size.width * s, height: size.height * s)
        return CGRect(x: (area.width - fit.width) / 2, y: bottom + (area.height - fit.height) / 2,
                      width: fit.width, height: fit.height)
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

    /// One column growing upwards; the newest card keeps its place at the bottom. Each card gains an
    /// info row, and the batch header stays fixed above the list, which scrolls when it is too tall.
    public static func expanded(sizes: [CGSize], maxHeight: CGFloat) -> CardStackFrames {
        guard !sizes.isEmpty else { return CardStackFrames(panelSize: .zero, frames: [], contentHeight: 0) }
        var y: CGFloat = 0
        let frames = sizes.map { size in
            let card = CGSize(width: size.width, height: size.height + infoHeight)
            defer { y += card.height + gap }
            return CGRect(origin: CGPoint(x: 0, y: y), size: card)
        }
        let content = y - gap
        let width = sizes.map(\.width).max()!
        let list = min(content, maxHeight - headerHeight - gap)
        return CardStackFrames(panelSize: CGSize(width: width, height: list + gap + headerHeight), frames: frames,
                               contentHeight: content,
                               header: CGRect(x: 0, y: list + gap, width: width, height: headerHeight), listHeight: list)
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
    public let informative = L10n.tr("quit.informative.screenshots")
    public let buttons = [L10n.tr("quit.button.saveAllAndQuit"), L10n.tr("quit.button.quit"), L10n.tr("quit.button.cancel")]

    /// nil when there is nothing to lose.
    public static func make(pending: Int) -> QuitPrompt? {
        make(pending: pending, in: .module)
    }

    static func make(pending: Int, in bundle: Bundle) -> QuitPrompt? {
        pending > 0 ? QuitPrompt(message: L10n.plural("quit.message", pending, in: bundle)) : nil
    }

    public static func choice(forButtonIndex i: Int) -> Choice {
        switch i {
        case 0: .saveAllAndQuit
        case 1: .quit
        default: .cancel
        }
    }
}
