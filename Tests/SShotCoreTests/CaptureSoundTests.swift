import XCTest
@testable import SShotCore

// FR-60: capture sound toggle, off by default, played for the capture only.
final class CaptureSoundTests: XCTestCase {
    func testFR60_onlyCapturePlays() {
        XCTAssertTrue(CaptureSoundPolicy.shouldPlay(for: .captured, enabled: true))
        for event in [CaptureEvent.copied, .pinned, .saved] {
            XCTAssertFalse(CaptureSoundPolicy.shouldPlay(for: event, enabled: true), "\(event)")
        }
    }

    func testFR60_disabledNeverPlays() {
        for event in CaptureEvent.allCases {
            XCTAssertFalse(CaptureSoundPolicy.shouldPlay(for: event, enabled: false), "\(event)")
        }
    }

    func testFR60_defaultIsOff() {
        XCTAssertFalse(Settings.defaults().playsCaptureSound)
    }

    func testFR60_settingsOldDataDefaults() throws {
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(Settings.defaults())) as? [String: Any])
        old["playsCaptureSound"] = nil
        let decoded = try JSONDecoder().decode(Settings.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertFalse(decoded.playsCaptureSound)
    }

    func testFR60_settingsRoundTrip() {
        let store = SettingsStore(defaults: scratchDefaults())
        var s = Settings.defaults()
        s.playsCaptureSound = true
        store.save(s)
        XCTAssertTrue(store.load().playsCaptureSound)
    }
}
