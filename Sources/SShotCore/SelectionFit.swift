import Foundation
import CoreGraphics

/// Pure geometry for locked aspect ratios and fixed sizes (F-017, FR-61/62). Every result lies on the
/// output pixel grid (origin and size are whole multiples of 1/scale) so `RegionComposer` crops it
/// pixel for pixel (NFR-4).
///
/// Grid scale (DEC-7): the scale is decided first, from the displays the candidate rectangle covers
/// (`DisplayInfo.outputScale`), and the rectangle is then rounded to that grid. If the rounded
/// rectangle covers a display with a higher scale, the scale is raised and the rectangle rebuilt. The
/// scale only goes up, so this ends after at most `displays.count` rounds and cannot oscillate. A 1x
/// grid point is also a 2x grid point. Parts on lower-scale displays are resampled, as NFR-4 already allows.
public enum SelectionFit {
    private static let eps: CGFloat = 1e-6

    /// Output scale for a rectangle (1 when it covers no display).
    public static func scale(of rect: CGRect, in displays: [DisplayInfo]) -> CGFloat {
        DisplayInfo.outputScale(for: rect, in: displays) ?? 1
    }

    /// Runs `build` at the settled grid scale; `naive` is the unrounded candidate used to pick the first scale.
    static func settle(_ naive: CGRect, displays: [DisplayInfo], build: (CGFloat) -> CGRect) -> CGRect {
        var s = scale(of: naive, in: displays)
        var r = build(s)
        for _ in 0..<max(displays.count, 1) {
            let s2 = scale(of: r, in: displays)
            guard s2 > s else { break }
            s = s2
            r = build(s)
        }
        return r
    }

    private static func snap(_ v: CGFloat, _ s: CGFloat) -> CGFloat { (v * s).rounded() / s }
    private static func pixels(_ v: CGFloat, _ s: CGFloat) -> CGFloat { max(1, (v * s + eps).rounded(.down)) }

    // MARK: Drawing from a fixed corner

    /// Rectangle with a corner at `anchor`, extending toward `p`, locked to `aspect` (width / height).
    /// The larger of the two dragged sides decides; the result is shrunk to fit `bounds`.
    public static func ratioRect(anchor: CGPoint, toward p: CGPoint, aspect: CGFloat, bounds: CGRect,
                                 displays: [DisplayInfo]) -> CGRect {
        let sx: CGFloat = p.x >= anchor.x ? 1 : -1
        let sy: CGFloat = p.y >= anchor.y ? 1 : -1
        var w = abs(p.x - anchor.x), h = abs(p.y - anchor.y)
        if w < h * aspect { w = h * aspect }
        h = w / aspect
        let availW = sx > 0 ? bounds.maxX - anchor.x : anchor.x - bounds.minX
        let availH = sy > 0 ? bounds.maxY - anchor.y : anchor.y - bounds.minY
        let k = min(1, availW / max(w, eps), availH / max(h, eps))
        w *= k; h *= k
        let naive = CGRect(x: sx > 0 ? anchor.x : anchor.x - w, y: sy > 0 ? anchor.y : anchor.y - h, width: w, height: h)
        return settle(naive, displays: displays) { s in
            let a = CGPoint(x: snap(anchor.x, s), y: snap(anchor.y, s))
            let wp = pixels(w, s), hp = max(1, (wp / aspect + eps).rounded(.down))
            let pw = wp / s, ph = hp / s
            return CGRect(x: sx > 0 ? a.x : a.x - pw, y: sy > 0 ? a.y : a.y - ph, width: pw, height: ph)
        }
    }

    // MARK: Resizing by an edge

    /// Resizes `rect` by dragging an edge handle by `delta`; the opposite edge stays, the other axis
    /// grows around the centre. Corner handles are `ratioRect` from the opposite corner.
    public static func ratioEdge(_ handle: SelectionHandle, from rect: CGRect, delta d: CGPoint, aspect: CGFloat,
                                 bounds: CGRect, displays: [DisplayInfo]) -> CGRect {
        let horizontal = handle.isHorizontalEdge
        let fixed: CGFloat, moving: CGFloat
        switch handle {
        case .right: fixed = rect.minX; moving = rect.maxX + d.x
        case .left: fixed = rect.maxX; moving = rect.minX + d.x
        case .bottom: fixed = rect.minY; moving = rect.maxY + d.y
        default: fixed = rect.maxY; moving = rect.minY + d.y // .top
        }
        let sign: CGFloat = moving >= fixed ? 1 : -1
        var main = abs(moving - fixed)                 // size along the dragged axis
        let cross0 = horizontal ? rect.midY : rect.midX // centre of the other axis
        let crossHalf = horizontal ? min(cross0 - bounds.minY, bounds.maxY - cross0) : min(cross0 - bounds.minX, bounds.maxX - cross0)
        let availMain = horizontal ? (sign > 0 ? bounds.maxX - fixed : fixed - bounds.minX)
                                   : (sign > 0 ? bounds.maxY - fixed : fixed - bounds.minY)
        // cross size = main / aspect (horizontal) or main * aspect (vertical)
        let crossPerMain: CGFloat = horizontal ? 1 / aspect : aspect
        main = min(main, availMain, 2 * crossHalf / crossPerMain)
        main = max(main, 0)
        let cross = main * crossPerMain
        let naive = horizontal
            ? CGRect(x: sign > 0 ? fixed : fixed - main, y: cross0 - cross / 2, width: main, height: cross)
            : CGRect(x: cross0 - cross / 2, y: sign > 0 ? fixed : fixed - main, width: cross, height: main)
        return settle(naive, displays: displays) { s in
            let f = snap(fixed, s)
            let mp = pixels(main, s)
            let cp = max(1, (mp * crossPerMain + eps).rounded(.down))
            let pm = mp / s, pc = cp / s
            let c0 = snap(cross0 - pc / 2, s)
            let lo = horizontal ? bounds.minY : bounds.minX, hi = horizontal ? bounds.maxY : bounds.maxX
            let c = min(max(c0, lo), hi - pc)
            let m = sign > 0 ? f : f - pm
            return horizontal ? CGRect(x: m, y: c, width: pm, height: pc) : CGRect(x: c, y: m, width: pc, height: pm)
        }
    }

    // MARK: Re-fitting an existing rectangle

    /// `rect` re-shaped to `aspect` around its centre, keeping its width where it fits.
    public static func refit(_ rect: CGRect, aspect: CGFloat, bounds: CGRect, displays: [DisplayInfo]) -> CGRect {
        let halfW = min(rect.midX - bounds.minX, bounds.maxX - rect.midX)
        let halfH = min(rect.midY - bounds.minY, bounds.maxY - rect.midY)
        var w = rect.width
        w = min(w, 2 * halfW, 2 * halfH * aspect)
        let h = w / aspect
        return centred(width: w, height: h, around: CGPoint(x: rect.midX, y: rect.midY), bounds: bounds, displays: displays, aspect: aspect)
    }

    /// A rectangle of about `width` × `height` points around `centre`, aligned to the settled grid and
    /// kept inside `bounds`. `aspect` (when given) is applied to the pixel size from the width.
    static func centred(width: CGFloat, height: CGFloat, around centre: CGPoint, bounds: CGRect,
                        displays: [DisplayInfo], aspect: CGFloat?) -> CGRect {
        let naive = CGRect(x: centre.x - width / 2, y: centre.y - height / 2, width: width, height: height)
        return settle(naive, displays: displays) { s in
            let wp = pixels(width, s)
            let hp = aspect.map { max(1, (wp / $0 + eps).rounded(.down)) } ?? pixels(height, s)
            let pw = wp / s, ph = hp / s
            let x = min(max(snap(centre.x - pw / 2, s), bounds.minX), max(bounds.maxX - pw, bounds.minX))
            let y = min(max(snap(centre.y - ph / 2, s), bounds.minY), max(bounds.maxY - ph, bounds.minY))
            return CGRect(x: x, y: y, width: pw, height: ph)
        }
    }

    /// `rect` (same size) with its origin moved onto the grid and kept inside `bounds`.
    public static func movedAligned(_ rect: CGRect, bounds: CGRect, displays: [DisplayInfo]) -> CGRect {
        settle(rect, displays: displays) { s in
            let x = min(max(snap(rect.minX, s), bounds.minX), max(bounds.maxX - rect.width, bounds.minX))
            let y = min(max(snap(rect.minY, s), bounds.minY), max(bounds.maxY - rect.height, bounds.minY))
            return CGRect(x: x, y: y, width: rect.width, height: rect.height)
        }
    }

    // MARK: Exact pixel sizes (fixed presets and the width / height fields)

    /// A rectangle whose output size is exactly `width` x `height` pixels around `centre`, kept inside
    /// `bounds`. The point size depends on the scale (`pixels / scale`), and the scale depends on which
    /// displays the rectangle covers, so a candidate is only accepted when it is self-consistent: at scale
    /// `s` it covers displays whose highest scale is `s`. Candidates are tried for every display scale,
    /// centred (clamped to the screen) or, failing that, pushed inside the display under `centre`; the one
    /// that moves the centre least wins, ties go to the lower scale (DEC-7). A size larger than the
    /// screen is cut to fit, keeping the proportion. Sides are at least 4 pt.
    public static func pixelRect(width: Int, height: Int, around centre: CGPoint, bounds: CGRect,
                                 displays: [DisplayInfo]) -> CGRect {
        /// nil when `region` cannot hold the full size (only the whole screen may cut it down).
        func build(_ s: CGFloat, in region: CGRect, mayCut: Bool) -> CGRect? {
            var wp = CGFloat(max(width, 1)), hp = CGFloat(max(height, 1))
            let k = min(1, region.width * s / wp, region.height * s / hp)
            if k < 1 && !mayCut { return nil }
            wp = max((wp * k + eps).rounded(.down), (SelectionGeometry.minimumSide * s).rounded(.up))
            hp = max((hp * k + eps).rounded(.down), (SelectionGeometry.minimumSide * s).rounded(.up))
            let pw = wp / s, ph = hp / s
            let x = min(max(snap(centre.x - pw / 2, s), region.minX), max(region.maxX - pw, region.minX))
            let y = min(max(snap(centre.y - ph / 2, s), region.minY), max(region.maxY - ph, region.minY))
            return CGRect(x: x, y: y, width: pw, height: ph)
        }
        let home = DisplayInfo.containing(centre, in: displays)
        let scales = Set(displays.map(\.scale)).sorted()
        var best: (rect: CGRect, shift: CGFloat)?
        for s in scales {
            for (region, mayCut) in [(bounds, true), (home?.bounds ?? bounds, false)] {
                guard let r = build(s, in: region, mayCut: mayCut), scale(of: r, in: displays) == s else { continue }
                let shift = hypot(r.midX - centre.x, r.midY - centre.y)
                if best == nil || shift < best!.shift - 1e-9 { best = (r, shift) }
            }
        }
        return best?.rect ?? build(home?.scale ?? 1, in: bounds, mayCut: true)!
    }
}
