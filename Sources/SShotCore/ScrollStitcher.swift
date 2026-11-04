import Foundation
import CoreGraphics

/// Builds the long image of a scroll capture (F-021, FR-71 / FR-72). The first frame goes in whole;
/// each later frame is matched against the last frame that was stitched, and only rows that scrolled
/// into view at the bottom are added. Only the image and that one reference frame are kept.
///
/// The buffer is one context sized to the height limit, allocated once; macOS only commits the pages
/// that are written, so a short capture costs what it uses.
public final class ScrollStitcher {
    public enum Outcome: Equatable, Sendable {
        /// New rows were added at the bottom.
        case added(rows: Int)
        /// No movement, or the content moved down (scrolling up): nothing added (DEC-7).
        case unchanged
        /// The frame could not be placed; nothing added until a frame matches the reference again.
        case lost
        /// The height limit was reached (rows up to the limit were added); later frames are ignored.
        case reachedLimit
    }

    public let width: Int
    public let maxHeight: Int
    /// Rows stitched so far.
    public private(set) var height: Int
    /// The widest scrollbar seen; left out of the image (FR-71).
    public private(set) var scrollbarWidth = 0
    public var isFull: Bool { height >= maxHeight }

    private var context: CGContext?
    private var reference: ScrollFrame

    /// nil when no buffer could be made (e.g. not enough memory).
    public init?(first: ScrollFrame, maxHeight: Int) {
        let space = first.image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil }
            ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard maxHeight > 0,
              let context = CGContext(data: nil, width: first.width, height: maxHeight, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        context.interpolationQuality = .none
        context.setBlendMode(.copy)
        self.context = context
        width = first.width
        self.maxHeight = maxHeight
        height = 0
        reference = first
        append(first.image, rows: 0..<min(first.height, maxHeight))
    }

    public func add(_ frame: ScrollFrame) -> Outcome {
        guard !isFull, context != nil else { return .reachedLimit }
        guard let match = ScrollFrameMatcher.match(previous: reference, current: frame) else { return .lost }
        guard match.shift > 0 else { return .unchanged }
        scrollbarWidth = max(scrollbarWidth, match.scrollbarWidth)
        let rows = min(match.shift, maxHeight - height)
        append(frame.image, rows: (frame.height - match.shift)..<(frame.height - match.shift + rows))
        reference = frame
        return isFull ? .reachedLimit : .added(rows: rows)
    }

    /// The stitched image, without the scrollbar columns. The stitcher lets go of its buffer here (so
    /// the image does not need a copy of it); later calls to `add` report `.reachedLimit`.
    public func makeImage() -> CGImage? {
        guard let context, let full = context.makeImage() else { return nil }
        self.context = nil
        let keep = CGRect(x: 0, y: 0, width: max(1, width - scrollbarWidth), height: height)
        return keep.width == CGFloat(full.width) && keep.height == CGFloat(full.height) ? full : full.cropping(to: keep)
    }

    /// Draws `rows` of `image` (top-left row numbers) below what is there.
    private func append(_ image: CGImage, rows: Range<Int>) {
        guard let context, !rows.isEmpty,
              let part = image.cropping(to: CGRect(x: 0, y: rows.lowerBound, width: image.width, height: rows.count))
        else { return }
        // Context space has its origin at the bottom; row `height` from the top starts at maxHeight - height.
        context.draw(part, in: CGRect(x: 0, y: maxHeight - height - rows.count, width: image.width, height: rows.count))
        height += rows.count
    }
}
