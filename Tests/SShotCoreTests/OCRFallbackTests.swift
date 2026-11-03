import XCTest
import CoreGraphics
@testable import SShotCore

// FR-59: OCR language order, timeout and accurate -> fast fallback.
final class OCRFallbackTests: XCTestCase {
    private struct Fake: TextRecognizer {
        enum Behavior { case lines([String]), fail, hang(seconds: Double) }
        let behavior: Behavior
        func recognize(_ image: CGImage) async throws -> [String] {
            switch behavior {
            case .lines(let l): return l
            case .fail: throw NSError(domain: "fake", code: 1)
            case .hang(let s): try await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000)); return ["late"]
            }
        }
    }
    private let img = makeSolidImage(width: 4, height: 4)
    private let supported = ["en-US", "zh-Hant", "zh-Hans", "ja-JP", "fr-FR"]

    func testFR59_languagesPutSystemBeforeEnglish() {
        XCTAssertEqual(OCRLanguages.order(preferred: ["ja-JP", "en-US"], supported: supported), ["ja-JP", "zh-Hant", "en-US"])
        XCTAssertEqual(OCRLanguages.order(preferred: ["zh-Hant-TW", "en-US"], supported: supported), ["zh-Hant", "en-US"])
        XCTAssertEqual(OCRLanguages.order(preferred: ["en-US", "fr-FR"], supported: supported), ["fr-FR", "zh-Hant", "en-US"])
    }

    func testFR59_unsupportedLanguageDropped() {
        XCTAssertEqual(OCRLanguages.order(preferred: ["xx-XX", "zh-Hans-CN"], supported: supported), ["zh-Hans", "zh-Hant", "en-US"])
    }

    func testFR59_emptyPreferredFallsBackToDefaults() {
        XCTAssertEqual(OCRLanguages.order(preferred: [], supported: supported), ["zh-Hant", "en-US"])
    }

    func testFR59_primaryTimeoutUsesFallback() async throws {
        let r = FallbackTextRecognizer(primary: Fake(behavior: .hang(seconds: 5)), fallback: Fake(behavior: .lines(["fast"])), timeout: 0.1)
        let lines = try await r.recognize(img)
        XCTAssertEqual(lines, ["fast"])
    }

    func testFR59_primaryErrorUsesFallback() async throws {
        let r = FallbackTextRecognizer(primary: Fake(behavior: .fail), fallback: Fake(behavior: .lines(["fast"])), timeout: 1)
        let lines = try await r.recognize(img)
        XCTAssertEqual(lines, ["fast"])
    }

    func testFR59_bothTimeOutThrowsTimedOut() async {
        let r = FallbackTextRecognizer(primary: Fake(behavior: .hang(seconds: 5)), fallback: Fake(behavior: .hang(seconds: 5)), timeout: 0.1)
        do { _ = try await r.recognize(img); XCTFail("expected timeout") }
        catch { XCTAssertEqual(error as? OCRError, .timedOut) }
    }

    func testFR59_bothFailThrowsFallbackError() async {
        let r = FallbackTextRecognizer(primary: Fake(behavior: .fail), fallback: Fake(behavior: .fail), timeout: 1)
        do { _ = try await r.recognize(img); XCTFail("expected error") }
        catch { XCTAssertEqual((error as NSError).domain, "fake") }
    }

    func testFR59_emptyResultIsNotRetried() async throws {
        let r = FallbackTextRecognizer(primary: Fake(behavior: .lines([])), fallback: Fake(behavior: .lines(["x"])), timeout: 1)
        let lines = try await r.recognize(img)
        XCTAssertEqual(lines, [])
    }

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var n = 0
        func hit() { lock.lock(); n += 1; lock.unlock() }
        var count: Int { lock.lock(); defer { lock.unlock() }; return n }
    }
    private struct Counting: TextRecognizer {
        let counter: Counter
        func recognize(_ image: CGImage) async throws -> [String] { counter.hit(); return ["fast"] }
    }

    func testFR59_cancellationDoesNotStartFallback() async {
        let counter = Counter()
        let r = FallbackTextRecognizer(primary: Fake(behavior: .hang(seconds: 5)), fallback: Counting(counter: counter), timeout: 10)
        let img = self.img
        let task = Task { try await r.recognize(img) }
        try? await Task.sleep(nanoseconds: 100_000_000)
        task.cancel()
        do { _ = try await task.value; XCTFail("expected cancellation") }
        catch { XCTAssertTrue(error is CancellationError, "\(error)") }
        XCTAssertEqual(counter.count, 0, "the fast pass must not run for a cancelled caller")
    }
}
