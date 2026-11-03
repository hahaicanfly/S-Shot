import Foundation
import CoreGraphics
@preconcurrency import Vision

/// Recognizes text lines in an image (FR-21). Abstracted so the annotator flow can be tested with a fake.
public protocol TextRecognizer: Sendable {
    func recognize(_ image: CGImage) async throws -> [String]
}

public enum OCRError: Error, Equatable, Sendable { case timedOut }

/// Which languages Vision should try, in order (FR-59). The system's languages come before English so
/// mixed CJK / English lines favour the user's own language; Traditional Chinese and English are always tried.
public enum OCRLanguages {
    public static func order(preferred: [String], supported: [String]) -> [String] {
        var system: [String] = []
        for tag in preferred {
            guard let id = resolve(tag, supported: supported), !id.hasPrefix("en"), !system.contains(id) else { continue }
            system.append(id)
        }
        var out = system
        if !out.contains("zh-Hant") { out.append("zh-Hant") }
        out.append("en-US")
        return out
    }

    /// Maps a system language tag (`zh-Hant-TW`, `ja-JP`) to a Vision identifier, or nil when unsupported.
    private static func resolve(_ tag: String, supported: [String]) -> String? {
        let lower = tag.lowercased()
        if lower.hasPrefix("zh") {
            let traditional = lower.contains("hant") || ["zh-tw", "zh-hk", "zh-mo"].contains { lower.hasPrefix($0) }
            let id = traditional ? "zh-Hant" : "zh-Hans"
            return supported.contains(id) ? id : nil
        }
        if let exact = supported.first(where: { $0.lowercased() == lower }) { return exact }
        let language = lower.split(separator: "-").first.map(String.init) ?? lower
        return supported.first { $0.lowercased().split(separator: "-").first.map(String.init) == language }
    }
}

/// On-device recognition with Vision; no network access (NFR-3).
public struct VisionTextRecognizer: TextRecognizer {
    public enum Level: Sendable { case accurate, fast }
    public let level: Level
    public init(level: Level = .accurate) { self.level = level }

    /// Languages for this system (FR-59).
    static func languages() -> [String] {
        let probe = VNRecognizeTextRequest()
        probe.recognitionLevel = .accurate
        let supported = (try? probe.supportedRecognitionLanguages()) ?? []
        return OCRLanguages.order(preferred: Locale.preferredLanguages, supported: supported)
    }

    public func recognize(_ image: CGImage) async throws -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = level == .accurate ? .accurate : .fast
        request.recognitionLanguages = Self.languages()
        request.usesLanguageCorrection = level == .accurate
        let box = RequestBox(request)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { cont in
                DispatchQueue.global(qos: .userInitiated).async {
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
        } onCancel: { box.request.cancel() }
    }

    private final class RequestBox: @unchecked Sendable {
        let request: VNRequest
        init(_ r: VNRequest) { request = r }
    }
}

/// Runs `primary` (accurate) with a timeout and falls back to `fallback` (fast) when it times out or fails (FR-59).
/// An empty result is a valid answer and is not retried.
public struct FallbackTextRecognizer: TextRecognizer {
    public let primary: TextRecognizer
    public let fallback: TextRecognizer
    public let timeout: TimeInterval
    public init(primary: TextRecognizer, fallback: TextRecognizer, timeout: TimeInterval = 10) {
        self.primary = primary; self.fallback = fallback; self.timeout = timeout
    }

    /// accurate first, then fast, 10 s each.
    public static func standard() -> FallbackTextRecognizer {
        FallbackTextRecognizer(primary: VisionTextRecognizer(level: .accurate), fallback: VisionTextRecognizer(level: .fast))
    }

    public func recognize(_ image: CGImage) async throws -> [String] {
        do {
            return try await Self.race(primary, image, timeout)
        } catch {
            // A cancelled caller wants to stop, not to start the fast pass.
            if error is CancellationError || Task.isCancelled { throw error }
            return try await Self.race(fallback, image, timeout)
        }
    }

    /// Returns whichever finishes first: the recognizer or the timer. The loser is cancelled but never awaited,
    /// so a recognizer that ignores cancellation cannot hold the caller past the timeout. Cancelling the caller
    /// cancels both and throws `CancellationError`.
    private static func race(_ r: TextRecognizer, _ image: CGImage, _ seconds: TimeInterval) async throws -> [String] {
        let once = Once()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { cont in
                once.set(cont)
                let work = Task {
                    do { once.finish(.success(try await r.recognize(image))) } catch { once.finish(.failure(error)) }
                }
                let timer = Task {
                    try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                    guard !Task.isCancelled else { return }
                    once.finish(.failure(OCRError.timedOut))
                }
                once.setTasks(work: work, timer: timer)
            }
        } onCancel: {
            once.finish(.failure(CancellationError()))
        }
    }

    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var cont: CheckedContinuation<[String], Error>?
        private var work: Task<Void, Never>?
        private var timer: Task<Void, Never>?
        private var done = false
        /// A result that arrived (e.g. cancellation) before the continuation existed.
        private var early: Result<[String], Error>?
        func set(_ c: CheckedContinuation<[String], Error>) {
            lock.lock()
            if let early { lock.unlock(); c.resume(with: early); return }
            cont = c
            lock.unlock()
        }
        func setTasks(work: Task<Void, Never>, timer: Task<Void, Never>) {
            lock.lock()
            self.work = work; self.timer = timer
            let finished = done
            lock.unlock()
            if finished { work.cancel(); timer.cancel() }
        }
        /// The first result wins; the other task is cancelled so a finished recognition does not leave the 10 s timer sleeping.
        @discardableResult func finish(_ result: Result<[String], Error>) -> Bool {
            lock.lock()
            if done { lock.unlock(); return false }
            done = true
            let c = cont, w = work, t = timer
            cont = nil
            if c == nil { early = result }
            lock.unlock()
            w?.cancel(); t?.cancel()
            c?.resume(with: result)
            return true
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
