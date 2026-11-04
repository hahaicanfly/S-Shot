import Foundation
import CoreGraphics
@testable import SShotCore

/// Synthetic "long pages" for the scroll-capture tests (F-021, FR-71): text-like lines, coloured blocks
/// and short gradients on a lightly textured background, with no repeating period. Frames are crops of
/// a page, optionally with a fixed header, a scrollbar overlay that moves, noise, a different byte
/// layout or padded rows.
struct TestPage {
    let width: Int
    let height: Int
    /// RGB, 3 bytes per pixel, row 0 at the top.
    var rgb: [UInt8]

    func pixel(_ x: Int, _ y: Int) -> (UInt8, UInt8, UInt8) {
        let i = (y * width + x) * 3
        return (rgb[i], rgb[i + 1], rgb[i + 2])
    }
}

enum PixelLayout { case rgba, bgra }

struct Scrollbar {
    var width: Int
    var thumbHeight: Int = 60
}

enum ScrollTestPages {
    static func hash(_ x: Int, _ y: Int, _ seed: UInt32) -> UInt32 {
        var h = UInt32(truncatingIfNeeded: x) &* 73_856_093 ^ UInt32(truncatingIfNeeded: y) &* 19_349_663 ^ seed &* 83_492_791
        h ^= h >> 13
        h = h &* 0x5BD1_E995
        h ^= h >> 15
        return h
    }

    /// A page with something different on every row.
    static func page(width: Int, height: Int, seed: UInt32 = 1) -> TestPage {
        var rgb = [UInt8](repeating: 0, count: width * height * 3)
        for y in 0..<height {
            let line = y / 28, inLine = y % 28
            let block = (y / 640) % 5 == 2 && y % 640 < 140
            let gradient = (y / 900) % 4 == 1 && y % 900 < 60
            for x in 0..<width {
                let h = hash(x, y, seed)
                var r = 238 + Int(h & 15), g = r, b = r
                if block {
                    r = 60 + Int(hash(0, line, seed) % 120) + Int(h & 7); g = 120 + Int(h >> 8 & 15); b = 200 - Int(h >> 4 & 15)
                } else if gradient {
                    r = 255 - (y % 900) * 2 - Int(h & 7); g = 200 - Int(h >> 3 & 7); b = 140 + (y % 900)
                }
                // Glyph-like strokes: shape repeats within a line (like letters), different per line.
                if inLine >= 6, inLine < 20, x % 200 < 170 + Int(hash(line, 0, seed) % 30) {
                    let glyph = hash(x / 3, line * 7 + inLine / 2, seed)
                    if glyph % 5 < 2 { r = 30 + Int(glyph >> 8 & 31); g = r; b = r + 10 }
                }
                let i = (y * width + x) * 3
                rgb[i] = UInt8(clamping: r)
                rgb[i + 1] = UInt8(clamping: g)
                rgb[i + 2] = UInt8(clamping: b)
            }
        }
        return TestPage(width: width, height: height, rgb: rgb)
    }

    static func blank(width: Int, height: Int) -> TestPage {
        TestPage(width: width, height: height, rgb: [UInt8](repeating: 250, count: width * height * 3))
    }

    /// The same band of `period` rows over and over: any multiple of the period matches equally well.
    static func repeating(width: Int, height: Int, period: Int) -> TestPage {
        let band = page(width: width, height: period, seed: 7)
        var rgb = [UInt8](repeating: 0, count: width * height * 3)
        for y in 0..<height {
            let src = (y % period) * width * 3
            rgb.replaceSubrange((y * width * 3)..<((y + 1) * width * 3), with: band.rgb[src..<(src + width * 3)])
        }
        return TestPage(width: width, height: height, rgb: rgb)
    }

    /// The window showing `page` scrolled to `top`: rows `0..<header` stay at the page's top (a fixed
    /// header), the rest shows page rows `top + header ..< top + height`.
    static func frame(_ page: TestPage, top: Int, height: Int, header: Int = 0, scrollbar: Scrollbar? = nil,
                      noise: Int = 0, noiseSeed: UInt32 = 0, layout: PixelLayout = .bgra, padding: Int = 0,
                      space: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB)!) -> CGImage {
        let w = page.width
        let bpr = w * 4 + padding
        var bytes = [UInt8](repeating: 0, count: bpr * height)
        for y in 0..<height {
            let source = y < header ? y : top + y
            for x in 0..<w {
                var (r, g, b) = page.pixel(x, source)
                if let bar = scrollbar, x >= w - bar.width {
                    let travel = max(1, page.height - height)
                    let thumbTop = top * (height - bar.thumbHeight) / travel
                    let onThumb = y >= thumbTop && y < thumbTop + bar.thumbHeight
                    (r, g, b) = onThumb ? (90, 90, 96) : (226, 226, 230)
                }
                if noise > 0 {
                    func jitter(_ v: UInt8, _ k: Int) -> UInt8 {
                        let n = Int(hash(x * 3 + k, y, noiseSeed &+ 99) % UInt32(2 * noise + 1)) - noise
                        return UInt8(clamping: Int(v) + n)
                    }
                    (r, g, b) = (jitter(r, 0), jitter(g, 1), jitter(b, 2))
                }
                let i = y * bpr + x * 4
                switch layout {
                case .rgba: (bytes[i], bytes[i + 1], bytes[i + 2], bytes[i + 3]) = (r, g, b, 255)
                case .bgra: (bytes[i], bytes[i + 1], bytes[i + 2], bytes[i + 3]) = (b, g, r, 255)
                }
            }
        }
        let info: UInt32 = switch layout {
        case .rgba: CGImageAlphaInfo.premultipliedLast.rawValue
        case .bgra: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        return CGImage(width: w, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: bpr,
                       space: space, bitmapInfo: CGBitmapInfo(rawValue: info),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }

    /// RGBA bytes of `image` (sRGB, no conversion for sRGB input), row 0 at the top.
    static func rgba(_ image: CGImage) -> [UInt8] {
        var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let ctx = CGContext(data: &data, width: image.width, height: image.height, bitsPerComponent: 8,
                            bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setBlendMode(.copy)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return data
    }

    /// RGBA bytes of page rows `rows`, columns `0..<width`.
    static func rgba(_ page: TestPage, rows: Range<Int>, width: Int? = nil) -> [UInt8] {
        let w = width ?? page.width
        var out: [UInt8] = []
        out.reserveCapacity(rows.count * w * 4)
        for y in rows {
            for x in 0..<w {
                let (r, g, b) = page.pixel(x, y)
                out += [r, g, b, 255]
            }
        }
        return out
    }
}
