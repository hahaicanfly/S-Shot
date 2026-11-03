import Foundation
import CoreGraphics
import CoreImage

/// A change applied to the whole captured image before annotations are drawn (FR-57).
/// Kept in `AnnotationDocument`'s snapshots so it undoes and redoes together with annotation edits.
public enum ImageOperation: Equatable, Sendable {
    case invert

    /// Drops pairs that cancel out (two inversions in a row), so equal results have equal lists.
    static func simplified(_ ops: [ImageOperation]) -> [ImageOperation] {
        var out: [ImageOperation] = []
        for op in ops {
            if op == .invert, out.last == .invert { out.removeLast() } else { out.append(op) }
        }
        return out
    }
}

public enum ImageOperations {
    /// `image` with `ops` applied in order, at the same pixel size. An empty list returns `image` itself.
    public static func apply(_ ops: [ImageOperation], to image: CGImage) -> CGImage {
        ops.reduce(image) { result, op in
            switch op {
            case .invert: invert(result) ?? result
            }
        }
    }

    private static let ciContext = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])

    /// Inverts colour channels, keeping alpha. Colour management is off so the maths is on the stored values;
    /// CIColorInvert already handles premultiplied alpha (an extra un/premultiply pair corrupts translucent pixels).
    private static func invert(_ image: CGImage) -> CGImage? {
        let input = CIImage(cgImage: image, options: [.colorSpace: NSNull()])
        guard let filter = CIFilter(name: "CIColorInvert") else { return nil }
        filter.setValue(input, forKey: kCIInputImageKey)
        guard let output = filter.outputImage else { return nil }
        return ciContext.createCGImage(output, from: input.extent, format: .RGBA8, colorSpace: nil)
    }
}
