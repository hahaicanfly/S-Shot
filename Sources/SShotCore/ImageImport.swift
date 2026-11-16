import Foundation
import CoreGraphics
import ImageIO

// MARK: - Opening an existing image file (F-022)

public enum ImageImportError: Error, Equatable {
    /// Not an image ImageIO can decode: empty, text, missing or corrupt.
    case unreadable
    /// Over the DEC-5 limits; decided from the header, before any pixel is decoded.
    case tooLarge(pixelWidth: Int, pixelHeight: Int)
}

/// Reads an image file into a `CapturedImage`. The file is only ever read (`CGImageSource`);
/// nothing here writes, moves or deletes it.
public enum ImageImport {
    public static let maxSide = 30_000
    public static let maxPixels = 160_000_000

    /// DEC-3: 144 ± 1 DPI is a 2x capture, 216 ± 1 is 3x; anything else (none, 72, a 300 DPI photo) is 1x.
    /// PNG stores pixels per metre, so 144 DPI reads back as about 143.99, hence the tolerance.
    public static func scale(dpiWidth: Double?, dpiHeight: Double?) -> CGFloat {
        guard let w = dpiWidth, let h = dpiHeight else { return 1 }
        for (dpi, scale) in [(144.0, CGFloat(2)), (216.0, CGFloat(3))]
        where abs(w - dpi) <= 1 && abs(h - dpi) <= 1 { return scale }
        return 1
    }

    /// DEC-5: each side at most `maxSide` and the total at most `maxPixels`.
    public static func fits(pixelWidth: Int, pixelHeight: Int) -> Bool {
        guard pixelWidth > 0, pixelHeight > 0 else { return false }
        return pixelWidth <= maxSide && pixelHeight <= maxSide && pixelWidth * pixelHeight <= maxPixels
    }

    /// 8-bit RGB with an alpha layout the annotator's RGBA contexts accept is returned as is;
    /// everything else (grayscale, CMYK, 16-bit, float) is redrawn into 8-bit premultiplied sRGB.
    /// An RGBA context cannot use a gray or CMYK colour space directly (see `CaptureCards.swift`).
    public static func normalized(_ image: CGImage) -> CGImage? {
        let usable: [CGImageAlphaInfo] = [.premultipliedFirst, .premultipliedLast, .noneSkipFirst, .noneSkipLast]
        if image.colorSpace?.model == .rgb, image.bitsPerComponent == 8, image.bitsPerPixel == 32,
           usable.contains(image.alphaInfo), !image.bitmapInfo.contains(.floatComponents) {
            return image
        }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return ctx.makeImage()
    }

    /// First frame, EXIF orientation applied, 8-bit RGB, scale from the file's DPI.
    public static func load(_ url: URL) throws -> CapturedImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0,
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let height = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              width > 0, height > 0 else { throw ImageImportError.unreadable }
        guard fits(pixelWidth: width, pixelHeight: height) else {
            throw ImageImportError.tooLarge(pixelWidth: width, pixelHeight: height)
        }

        let orientation = (props[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        let decoded: CGImage?
        if orientation == 1 {
            decoded = CGImageSourceCreateImageAtIndex(source, 0, nil)
        } else {
            // A thumbnail request is the one ImageIO call that applies the orientation; asking for
            // the full side length (and never the embedded thumbnail) yields the whole image.
            decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: max(width, height),
            ] as CFDictionary)
        }
        guard let decoded, let image = normalized(decoded) else { throw ImageImportError.unreadable }

        let dpiW = (props[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue
        let dpiH = (props[kCGImagePropertyDPIHeight] as? NSNumber)?.doubleValue
        return CapturedImage(image: image, scale: scale(dpiWidth: dpiW, dpiHeight: dpiH))
    }
}
