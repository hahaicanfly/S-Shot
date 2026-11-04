import Foundation
import CoreGraphics

/// One captured frame of a scroll capture, prepared for matching (F-021, FR-71). The image is drawn
/// once into an 8-bit grey buffer of a known layout, so the matcher never reads the source's own row
/// stride or byte order. Sampled columns and row profiles are worked out here once, because each frame
/// is compared twice (as the current frame, then as the reference). The original image is kept for
/// stitching.
public struct ScrollFrame: @unchecked Sendable {
    public let image: CGImage
    public let width: Int
    public let height: Int
    /// Pixels per point; sets how wide a scrollbar may be.
    public let scale: CGFloat
    /// `width × height` grey levels, row 0 at the top.
    let gray: [UInt8]
    /// Columns left out at the right edge (a possible scrollbar).
    let scrollbarLimit: Int
    /// Grey levels of `sampleCount` columns spread over the compared width, `height × sampleCount`.
    let samples: [UInt8]
    let sampleCount: Int
    /// Per row: sum of the samples, and sum of the changes between neighbouring samples.
    let level: [Int]
    let texture: [Int]
    /// Per row: the samples span enough grey levels to say anything about a match.
    let informative: [Bool]

    public init?(image: CGImage, scale: CGFloat = 1) {
        let w = image.width, h = image.height
        guard w > 0, h > 0,
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return nil }
        ctx.interpolationQuality = .none
        ctx.setBlendMode(.copy)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let data = ctx.data else { return nil }
        let stride = ctx.bytesPerRow
        let src = data.assumingMemoryBound(to: UInt8.self)
        var gray = [UInt8](repeating: 0, count: w * h)
        gray.withUnsafeMutableBufferPointer { dst in
            for y in 0..<h { (dst.baseAddress! + y * w).update(from: src + y * stride, count: w) }
        }

        let limit = ScrollFrameMatcher.scrollbarLimit(width: w, scale: scale)
        let compared = w - limit
        let s = max(0, min(ScrollFrameMatcher.sampleColumns, compared))
        let columns = (0..<s).map { (2 * $0 + 1) * compared / (2 * s) }
        var samples = [UInt8](repeating: 0, count: h * s)
        var level = [Int](repeating: 0, count: h), texture = [Int](repeating: 0, count: h)
        var informative = [Bool](repeating: false, count: h)
        if s > 0 {
            columns.withUnsafeBufferPointer { cols in
                samples.withUnsafeMutableBufferPointer { out in
                    let col = cols.baseAddress!, o = out.baseAddress!
                    for y in 0..<h {
                        let row = src + y * stride, dst = o + y * s
                        var sum = 0, change = 0, lo = 255, hi = 0, previous = Int(row[col[0]])
                        for i in 0..<s {
                            let v = Int(row[col[i]])
                            dst[i] = UInt8(v)
                            sum += v
                            change += abs(v - previous)
                            previous = v
                            if v < lo { lo = v }
                            if v > hi { hi = v }
                        }
                        level[y] = sum
                        texture[y] = change
                        informative[y] = hi - lo >= ScrollFrameMatcher.flatRange
                    }
                }
            }
        }
        self.image = image
        self.width = w
        self.height = h
        self.scale = scale
        self.gray = gray
        self.scrollbarLimit = limit
        self.samples = samples
        self.sampleCount = s
        self.level = level
        self.texture = texture
        self.informative = informative
    }
}

/// How the current frame sits relative to the previous one.
public struct ScrollMatch: Equatable, Sendable {
    /// Rows the content moved up (scrolling down); negative when it moved down, 0 when it did not move.
    /// The current frame's row `y` shows what the previous frame showed at `y + shift`.
    public let shift: Int
    /// Rows at the top that stayed put while the content scrolled (a fixed header); 0 when not scrolled.
    public let headerRows: Int
    /// Columns at the right edge that changed on their own (a scrollbar); 0 when none was seen.
    public let scrollbarWidth: Int
    /// Share of the compared rows that matched, 0…1.
    public let confidence: Double
}

/// Finds the vertical shift between two frames of the same region (DEC-3 A): only the columns left of
/// a possible scrollbar and the rows below a fixed header are compared. Row profiles give candidate
/// shifts, which are then checked on sampled pixels. A blank frame, too little overlap, or two shifts
/// that fit about equally well give nil rather than a guess.
public enum ScrollFrameMatcher {
    /// Widest scrollbar looked for, in points.
    static let scrollbarPoints: CGFloat = 24
    /// Columns sampled across the compared width.
    static let sampleColumns = 192
    /// Mean grey difference per sampled pixel under which two rows count as the same (noise allowance).
    static let rowTolerance = 3
    /// A row whose samples span fewer grey levels carries no information for matching.
    static let flatRange = 8
    static let minimumInformativeRows = 8
    /// Share of compared rows that must match.
    static let minimumMatchShare = 0.85
    /// Another shift this close to the best one makes the match ambiguous.
    static let ambiguityMargin = 0.05
    static let candidateCount = 10
    /// Rows of the current frame used to rank candidate shifts and to screen them.
    static let probeRows = 160
    /// A pixel this far off in a column at the right edge marks that column as part of a scrollbar.
    static let scrollbarPixelDifference = 24

    /// Rows two frames must share for a shift to be trusted.
    public static func minimumOverlap(contentHeight: Int) -> Int {
        min(contentHeight, max(32, contentHeight / 10))
    }

    /// Pixels at the right edge left out of the comparison.
    public static func scrollbarLimit(width: Int, scale: CGFloat) -> Int {
        min(Int((scrollbarPoints * scale).rounded()), width / 4)
    }

    public static func match(previous p: ScrollFrame, current c: ScrollFrame) -> ScrollMatch? {
        guard p.width == c.width, p.height == c.height, p.sampleCount == c.sampleCount, c.sampleCount >= 4,
              c.height >= 2 * minimumOverlap(contentHeight: c.height) else { return nil }
        guard c.informative.lazy.filter({ $0 }).count >= minimumInformativeRows else { return nil } // blank
        return p.samples.withUnsafeBufferPointer { sp in
            c.samples.withUnsafeBufferPointer { sc in
                Comparison(p: p, c: c, sp: sp.baseAddress!, sc: sc.baseAddress!).run()
            }
        }
    }

    private struct Comparison {
        let p: ScrollFrame, c: ScrollFrame
        let sp: UnsafePointer<UInt8>, sc: UnsafePointer<UInt8>
        var s: Int { c.sampleCount }

        /// Sum of |previous row yp − current row yc| over the samples.
        func difference(current yc: Int, previous yp: Int) -> Int {
            let a = sc + yc * s, b = sp + yp * s
            var sum = 0
            for i in 0..<s { sum += abs(Int(a[i]) - Int(b[i])) }
            return sum
        }

        /// Current-frame rows that can be compared under shift `d`, given `header` fixed rows.
        func range(_ d: Int, header: Int) -> Range<Int> {
            d > 0 ? header..<(c.height - d) : (header - d)..<c.height
        }

        func run() -> ScrollMatch? {
            let h = c.height
            let tolerance = rowTolerance * s

            // Rows at the top that did not change: a fixed header, or no movement at all.
            var header = 0
            while header < h, difference(current: header, previous: header) <= tolerance { header += 1 }
            let contentHeight = h - header
            if header == h || contentHeight < 2 * minimumOverlap(contentHeight: h) {
                return ScrollMatch(shift: 0, headerRows: 0, scrollbarWidth: 0, confidence: 1)
            }
            let overlap = minimumOverlap(contentHeight: contentHeight)
            let rows = (header..<h).filter { c.informative[$0] }
            guard rows.count >= minimumInformativeRows else { return nil }
            let maxShift = contentHeight - overlap
            let step = max(1, rows.count / probeRows)
            let probe = Swift.stride(from: 0, to: rows.count, by: step).map { rows[$0] }

            let candidates = rank(probe: probe, header: header, maxShift: maxShift)
            // The profile minimum can sit one row off; check both neighbours too.
            let tried = Set(candidates.flatMap { [$0 - 1, $0, $0 + 1] }.filter { abs($0) <= maxShift })

            // Screen every candidate on the probe rows, then check the survivors on every informative row.
            let floor = minimumMatchShare - ambiguityMargin
            var scored: [(shift: Int, share: Double, error: Int)] = []
            for d in tried {
                let r = range(d, header: header)
                guard let quick = share(of: probe, in: r, shift: d, floor: floor, tolerance: tolerance), quick.share >= floor,
                      let full = share(of: rows, in: r, shift: d, floor: floor, tolerance: tolerance) else { continue }
                scored.append((d, full.share, full.error))
            }
            guard let best = scored.max(by: { $0.share != $1.share ? $0.share < $1.share : $0.error > $1.error }),
                  best.share >= minimumMatchShare else { return nil }
            if scored.contains(where: { abs($0.shift - best.shift) >= 2 && $0.share >= best.share - ambiguityMargin }) {
                return nil
            }
            guard best.shift != 0 else { return ScrollMatch(shift: 0, headerRows: 0, scrollbarWidth: 0, confidence: best.share) }
            return ScrollMatch(shift: best.shift, headerRows: header,
                               scrollbarWidth: scrollbarWidth(shift: best.shift, rows: range(best.shift, header: header)),
                               confidence: best.share)
        }

        /// Shifts whose row profiles fit best, at least two rows apart.
        func rank(probe: [Int], header: Int, maxShift: Int) -> [Int] {
            var costs: [(shift: Int, cost: Double)] = []
            costs.reserveCapacity(2 * maxShift + 1)
            p.level.withUnsafeBufferPointer { lp in p.texture.withUnsafeBufferPointer { tp in
                c.level.withUnsafeBufferPointer { lc in c.texture.withUnsafeBufferPointer { tc in
                    probe.withUnsafeBufferPointer { rows in
                        let lp = lp.baseAddress!, tp = tp.baseAddress!, lc = lc.baseAddress!, tc = tc.baseAddress!
                        for d in -maxShift...maxShift {
                            let r = range(d, header: header)
                            var sum = 0, n = 0
                            for y in rows where r.contains(y) {
                                sum += abs(lc[y] - lp[y + d]) + abs(tc[y] - tp[y + d])
                                n += 1
                            }
                            if n >= minimumInformativeRows / 2 { costs.append((d, Double(sum) / Double(n))) }
                        }
                    }
                } }
            } }
            costs.sort { $0.cost < $1.cost }
            var picked: [Int] = []
            for entry in costs where !picked.contains(where: { abs($0 - entry.shift) <= 1 }) {
                picked.append(entry.shift)
                if picked.count == candidateCount { break }
            }
            return picked
        }

        /// Share of `rows` (those inside `r`) that match under shift `d`; nil once it cannot reach `floor`.
        func share(of rows: [Int], in r: Range<Int>, shift d: Int, floor: Double, tolerance: Int) -> (share: Double, error: Int)? {
            var count = 0
            for y in rows where r.contains(y) { count += 1 }
            guard count >= minimumInformativeRows / 2 else { return nil }
            let allowed = count - Int((floor * Double(count)).rounded(.up))
            var misses = 0, error = 0
            for y in rows where r.contains(y) {
                let diff = difference(current: y, previous: y + d)
                error += diff
                if diff > tolerance {
                    misses += 1
                    if misses > allowed { return nil }
                }
            }
            return (Double(count - misses) / Double(count), error / count)
        }

        /// Columns at the right edge that do not follow the content: from the leftmost such column to the edge.
        func scrollbarWidth(shift d: Int, rows r: Range<Int>) -> Int {
            let w = c.width
            guard !r.isEmpty else { return 0 }
            let needed = max(2, r.count / 100)
            return p.gray.withUnsafeBufferPointer { pg in
                c.gray.withUnsafeBufferPointer { cg in
                    let pg = pg.baseAddress!, cg = cg.baseAddress!
                    for x in (w - c.scrollbarLimit)..<w {
                        var off = 0
                        for y in r where abs(Int(cg[y * w + x]) - Int(pg[(y + d) * w + x])) > scrollbarPixelDifference {
                            off += 1
                        }
                        if off >= needed { return w - x }
                    }
                    return 0
                }
            }
        }
    }
}
