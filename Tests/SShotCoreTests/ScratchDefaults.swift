import XCTest

/// UserDefaults that never reaches cfprefsd, so tests leave no `sshot.tests.<UUID>.plist`
/// behind. (Removing a real suite's domain, even with its file, still left one empty plist per
/// suite because cfprefsd flushes asynchronously afterwards.) Covers the methods the stores use.
final class InMemoryDefaults: UserDefaults, @unchecked Sendable {
    private var storage: [String: Any] = [:]

    init() { super.init(suiteName: nil)! }

    override func object(forKey key: String) -> Any? { storage[key] }
    override func data(forKey key: String) -> Data? { storage[key] as? Data }
    override func set(_ value: Any?, forKey key: String) { storage[key] = value }
    override func removeObject(forKey key: String) { storage[key] = nil }
}

extension XCTestCase {
    func scratchDefaults() -> UserDefaults { InMemoryDefaults() }
}

func withScratchDefaults<T>(_ body: (UserDefaults) throws -> T) rethrows -> T {
    try body(InMemoryDefaults())
}
