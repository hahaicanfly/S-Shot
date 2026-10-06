import XCTest
@testable import SShotCore

private final class Counter: @unchecked Sendable {
    var probes = 0
    var sleeps: [Duration] = []
}

// FR-6: detect a newly granted Screen Recording permission without relaunching.
final class PermissionWatcherTests: XCTestCase {
    func testReturnsTrueOnceProbeSucceeds() async {
        let c = Counter()
        let watcher = PermissionWatcher(probe: { c.probes += 1; return c.probes >= 3 },
                                        sleep: { c.sleeps.append($0) }, interval: .seconds(1), maxAttempts: 10)
        let granted = await watcher.waitForGrant()
        XCTAssertTrue(granted)
        XCTAssertEqual(c.probes, 3)
        XCTAssertEqual(c.sleeps, [.seconds(1), .seconds(1)])
    }

    func testGivesUpAfterMaxAttempts() async {
        let c = Counter()
        let watcher = PermissionWatcher(probe: { c.probes += 1; return false },
                                        sleep: { _ in }, interval: .seconds(1), maxAttempts: 4)
        let granted = await watcher.waitForGrant()
        XCTAssertFalse(granted)
        XCTAssertEqual(c.probes, 4)
    }

    func testStopsWhenSleepIsCancelled() async {
        let c = Counter()
        let watcher = PermissionWatcher(probe: { c.probes += 1; return false },
                                        sleep: { _ in throw CancellationError() }, interval: .seconds(1), maxAttempts: 10)
        let granted = await watcher.waitForGrant()
        XCTAssertFalse(granted)
        XCTAssertEqual(c.probes, 1)
    }
}
