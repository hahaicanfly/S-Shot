import Foundation
import CoreGraphics

/// Edge-strength index of one frozen display image (F-017, FR-63). Built once, off the main thread,
/// then queried while the user drags: a query looks only a few pixels around the dragged edge and only
/// along the stretch the selection spans, so it snaps to edges that really run along that side.
///
/// Positions are between-pixel boundaries: vertical boundary `b` (1...width-1) lies between pixel
/// columns `b-1` and `b`; horizontal boundary `b` between rows `b-1` and `b`.
public final class EdgeIndex: @unchecked Sendable {
    public let width: Int
    public let height: Int
    /// `vertical[y * width + b]`: difference between pixels (b-1, y) and (b, y), 0...255.
    private let vertical: [UInt8]
    /// `horizontal[b * width + x]`: difference between pixels (x, b-1) and (x, b), 0...255.
    private let horizontal: [UInt8]

    /// A pixel difference at or above this counts as "on the edge".
    static let strongDifference: Int = 40
    /// Mean difference along the span an edge needs to qualify.
    static let minimumMean: Double = 24
    /// Fraction of the span that must be on the edge, so one noisy pixel or a short line does not count.
    static let minimumSupport: Double = 0.6
    /// Rows converted to RGBA at a time: about 1.3 MB for a 5K-wide image, never the whole image.
    static let chunkRows = 64

    /// Builds the index; nil for images under 2 x 2 or when `isCancelled` turns true (checked between
    /// chunks, so cancelling takes effect within one chunk).
    public init?(image: CGImage, isCancelled: () -> Bool = { false }) {
        let w = image.width, h = image.height
        guard w >= 2, h >= 2, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var vertical = [UInt8](repeating: 0, count: w * h)
        var horizontal = [UInt8](repeating: 0, count: w * h)
        var buffer = [UInt8](repeating: 0, count: w * 4 * (Self.chunkRows + 1))
        var cancelled = false
        var y0 = 0
        while y0 < h {
            if isCancelled() { cancelled = true; break }
            let y1 = min(y0 + Self.chunkRows, h)
            let top = max(y0 - 1, 0)           // one extra row above, for the horizontal differences
            let rows = y1 - top
            guard let crop = image.cropping(to: CGRect(x: 0, y: top, width: w, height: rows)) else { return nil }
            let drawn: Bool = buffer.withUnsafeMutableBytes { raw in
                guard let ctx = CGContext(data: raw.baseAddress, width: w, height: rows, bitsPerComponent: 8, bytesPerRow: w * 4,
                                          space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
                ctx.interpolationQuality = .none
                ctx.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: rows))
                return true
            }
            guard drawn else { return nil }
            buffer.withUnsafeBufferPointer { px in
                vertical.withUnsafeMutableBufferPointer { v in
                    horizontal.withUnsafeMutableBufferPointer { hz in
                        for y in y0..<y1 {
                            let row = (y - top) * w * 4
                            for x in 1..<w {
                                v[y * w + x] = Self.difference(px, row + (x - 1) * 4, row + x * 4)
                            }
                            if y >= 1 {
                                let above = row - w * 4
                                for x in 0..<w {
                                    hz[y * w + x] = Self.difference(px, above + x * 4, row + x * 4)
                                }
                            }
                        }
                    }
                }
            }
            y0 = y1
        }
        if cancelled { return nil }
        self.width = w; self.height = h
        self.vertical = vertical; self.horizontal = horizontal
    }

    /// Mean absolute channel difference of two RGBA pixels at byte offsets `a` and `b`.
    @inline(__always)
    private static func difference(_ px: UnsafeBufferPointer<UInt8>, _ a: Int, _ b: Int) -> UInt8 {
        let d = abs(Int(px[a]) - Int(px[b])) + abs(Int(px[a + 1]) - Int(px[b + 1])) + abs(Int(px[a + 2]) - Int(px[b + 2]))
        return UInt8(d / 3)
    }

    /// The vertical boundary near `x` (in pixels) with the strongest edge along rows `span`, or nil.
    /// Looks at boundaries within `radius` pixels of `x`; ties go to the nearest.
    public func snapColumn(near x: Int, span: Range<Int>, radius: Int) -> Int? {
        let rows = span.clamped(to: 0..<height)
        guard !rows.isEmpty, radius >= 0 else { return nil }
        return best(near: x, limit: 1..<width, radius: radius, count: rows.count) { b in
            var sum = 0, strong = 0
            for y in rows {
                let d = Int(vertical[y * width + b])
                sum += d
                if d >= Self.strongDifference { strong += 1 }
            }
            return (sum, strong)
        }
    }

    /// The horizontal boundary near `y` with the strongest edge along columns `span`, or nil.
    public func snapRow(near y: Int, span: Range<Int>, radius: Int) -> Int? {
        let cols = span.clamped(to: 0..<width)
        guard !cols.isEmpty, radius >= 0 else { return nil }
        return best(near: y, limit: 1..<height, radius: radius, count: cols.count) { b in
            var sum = 0, strong = 0
            let base = b * width
            for x in cols {
                let d = Int(horizontal[base + x])
                sum += d
                if d >= Self.strongDifference { strong += 1 }
            }
            return (sum, strong)
        }
    }

    private func best(near centre: Int, limit: Range<Int>, radius: Int, count: Int,
                      score: (Int) -> (sum: Int, strong: Int)) -> Int? {
        var bestBoundary: Int?
        var bestMean = 0.0
        let lo = max(centre - radius, limit.lowerBound), hi = min(centre + radius, limit.upperBound - 1)
        guard lo <= hi else { return nil }
        for b in lo...hi {
            let (sum, strong) = score(b)
            let mean = Double(sum) / Double(count)
            guard mean >= Self.minimumMean, Double(strong) / Double(count) >= Self.minimumSupport else { continue }
            if bestBoundary == nil || mean > bestMean + 1e-9
                || (abs(mean - bestMean) <= 1e-9 && abs(b - centre) < abs(bestBoundary! - centre)) {
                bestBoundary = b; bestMean = mean
            }
        }
        return bestBoundary
    }
}
