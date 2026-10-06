import Foundation
import CoreGraphics
import Vision

/// Recognizes text lines in an image (FR-21). Abstracted so the annotator flow can be tested with a fake.
public protocol TextRecognizer: Sendable {
    func recognize(_ image: CGImage) async throws -> [String]
}

/// On-device recognition with Vision (Traditional Chinese + English); no network access (NFR-3).
public struct VisionTextRecognizer: TextRecognizer {
    public static let languages = ["zh-Hant", "en-US"]
    public init() {}

    public func recognize(_ image: CGImage) async throws -> [String] {
        try await withCheckedThrowingContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.recognitionLanguages = Self.languages
                request.usesLanguageCorrection = true
                do {
                    try VNImageRequestHandler(cgImage: image).perform([request])
                    let lines = OCRText.readingOrder(request.results ?? [], box: \.boundingBox)
                        .compactMap { $0.topCandidates(1).first?.string }
                    cont.resume(returning: lines)
                } catch {
                    cont.resume(throwing: error)
                }
            }
        }
    }
}

public enum OCRText {
    /// The selected part of `image` (image pixels, top-left origin), or the whole image when the
    /// selection is missing or too small to be intentional.
    public static func region(of image: CGImage, selection: CGRect?) -> CGImage {
        guard let selection, SelectionGeometry.isValid(selection) else { return image }
        let area = SelectionGeometry.clipped(selection.integral, to: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return area.isEmpty ? image : image.cropping(to: area) ?? image
    }

    /// Top-to-bottom, then left-to-right. Boxes are Vision-normalized (origin bottom-left);
    /// lines whose vertical centres are within half a line height count as the same row.
    public static func readingOrder<T>(_ items: [T], box: (T) -> CGRect) -> [T] {
        items.sorted { a, b in
            let ra = box(a), rb = box(b)
            if abs(ra.midY - rb.midY) > min(ra.height, rb.height) / 2 { return ra.midY > rb.midY }
            return ra.minX < rb.minX
        }
    }

    /// Lines joined for the clipboard, dropping blank ones.
    public static func joined(_ lines: [String]) -> String {
        lines.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "\n")
    }
}
