import XCTest
@testable import SShotCore

// FR-23: the five most recent saved captures, newest first.
final class RecentCapturesTests: XCTestCase {
    private func url(_ n: Int) -> URL { URL(fileURLWithPath: "/shots/\(n).png") }

    func testNewestFirstCappedAtFive() {
        var r = RecentCaptures()
        (1...7).forEach { r.add(url($0)) }
        XCTAssertEqual(r.urls, [url(7), url(6), url(5), url(4), url(3)])
    }

    func testReAddingMovesToFrontWithoutDuplicate() {
        var r = RecentCaptures()
        [1, 2, 3].forEach { r.add(url($0)) }
        r.add(url(1))
        XCTAssertEqual(r.urls, [url(1), url(3), url(2)])
    }

    func testPruneDropsMissingFiles() {
        var r = RecentCaptures()
        [1, 2, 3].forEach { r.add(url($0)) }
        XCTAssertEqual(r.pruned { $0 != self.url(2) }.urls, [url(3), url(1)])
    }

    func testStoreRoundTripAndCorruptData() {
        let name = "sshot.tests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        let store = RecentCapturesStore(defaults: d)
        XCTAssertEqual(store.load(), RecentCaptures())
        var r = RecentCaptures(); r.add(url(1))
        store.save(r)
        XCTAssertEqual(store.load(), r)
        d.set(Data("x".utf8), forKey: "sshot.recents.v1")
        XCTAssertEqual(store.load(), RecentCaptures())
    }
}
