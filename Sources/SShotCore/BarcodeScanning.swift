import Foundation
import CoreGraphics
@preconcurrency import Vision

/// One QR code found in an image. `box` is Vision-normalized (origin bottom-left).
public struct DetectedCode: Equatable, Sendable {
    public let payload: String
    public let box: CGRect
    public init(payload: String, box: CGRect) { self.payload = payload; self.box = box }
}

/// Finds QR codes in an image (FR-58). Abstracted so callers can be tested with a fake.
public protocol BarcodeScanner: Sendable {
    func scan(_ image: CGImage) async throws -> [DetectedCode]
}

/// On-device detection with Vision; no network access (NFR-3).
public struct VisionBarcodeScanner: BarcodeScanner {
    public init() {}

    public func scan(_ image: CGImage) async throws -> [DetectedCode] {
        try await withCheckedThrowingContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNDetectBarcodesRequest()
                request.symbologies = [.qr]
                do {
                    try VNImageRequestHandler(cgImage: image).perform([request])
                    let codes = (request.results ?? []).compactMap { r in
                        r.payloadStringValue.map { DetectedCode(payload: $0, box: r.boundingBox) }
                    }
                    cont.resume(returning: QRPayload.inReadingOrder(codes))
                } catch {
                    cont.resume(throwing: error)
                }
            }
        }
    }
}

/// What a QR payload is and how much of it to show (FR-58).
public enum QRPayload: Equatable, Sendable {
    /// An `http` / `https` address with a host: the only kind that may be offered for opening.
    case link(URL)
    /// Anything else: copy only.
    case text(String)

    public static func classify(_ raw: String) -> QRPayload {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasControl = trimmed.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
        guard !hasControl, let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", let host = url.host, !host.isEmpty else { return .text(raw) }
        return .link(url)
    }

    /// Top-to-bottom, then left-to-right.
    public static func inReadingOrder(_ codes: [DetectedCode]) -> [DetectedCode] {
        OCRText.readingOrder(codes, box: \.box)
    }

    /// `text` cut to `limit` characters plus an ellipsis; the full text stays copyable.
    public static func displayText(_ text: String, limit: Int = 300) -> String {
        text.count > limit ? String(text.prefix(limit)) + "…" : text
    }

    /// The one address the result window may offer to open: exactly one http(s) link among `codes`.
    public static func openableLink(in codes: [DetectedCode]) -> URL? {
        let links = codes.compactMap { code -> URL? in
            if case .link(let url) = classify(code.payload) { return url }
            return nil
        }
        return links.count == 1 ? links[0] : nil
    }

    /// Payloads, one per line, as copied to the clipboard.
    public static func joined(_ codes: [DetectedCode]) -> String {
        codes.map(\.payload).joined(separator: "\n")
    }
}
