import XCTest
@testable import SShotCore

final class FakeHotkeyBackend: HotkeyBackend {
    var registered: [UInt32: Hotkey] = [:]
    var taken: Set<Hotkey> = []
    var registerCalls = 0
    func register(_ hotkey: Hotkey, id: UInt32) -> Bool {
        registerCalls += 1
        guard !taken.contains(hotkey) else { return false }
        registered[id] = hotkey
        return true
    }
    func unregister(id: UInt32) { registered[id] = nil }
}

private let optShift: HotkeyModifiers = [.option, .shift]

// FR-5: global hotkey registration logic, independent of Carbon.
final class HotkeyRegistryTests: XCTestCase {
    func testAppliesEachAssignedHotkey() {
        let backend = FakeHotkeyBackend()
        let registry = HotkeyRegistry(backend: backend)
        let failed = registry.apply(Settings.defaults().hotkeys)
        XCTAssertTrue(failed.isEmpty)
        XCTAssertEqual(Set(backend.registered.values), [Hotkey(keyCode: 20, modifiers: optShift), Hotkey(keyCode: 21, modifiers: optShift)])
    }

    func testReportsFailuresInModeOrder() {
        let backend = FakeHotkeyBackend()
        backend.taken = [Hotkey(keyCode: 20, modifiers: optShift), Hotkey(keyCode: 21, modifiers: optShift)]
        let failed = HotkeyRegistry(backend: backend).apply(Settings.defaults().hotkeys)
        XCTAssertEqual(failed, [.region, .fullScreen])
    }

    func testReapplyReleasesRemovedHotkeys() {
        let backend = FakeHotkeyBackend()
        let registry = HotkeyRegistry(backend: backend)
        registry.apply([.region: Hotkey(keyCode: 21, modifiers: optShift), .window: Hotkey(keyCode: 1, modifiers: optShift)])
        registry.apply([.region: Hotkey(keyCode: 21, modifiers: optShift)])
        XCTAssertEqual(Array(backend.registered.values), [Hotkey(keyCode: 21, modifiers: optShift)])
    }

    func testModeLookupByID() {
        let backend = FakeHotkeyBackend()
        let registry = HotkeyRegistry(backend: backend)
        registry.apply([.window: Hotkey(keyCode: 1, modifiers: optShift)])
        let id = try! XCTUnwrap(backend.registered.first?.key)
        XCTAssertEqual(registry.mode(forID: id), .window)
        XCTAssertNil(registry.mode(forID: 999))
    }

    // Review F-007 S6: recording a shortcut needs every global hotkey released, then restored.
    func testSuspendReleasesAndResumeRestores() {
        let backend = FakeHotkeyBackend()
        let registry = HotkeyRegistry(backend: backend)
        registry.apply(Settings.defaults().hotkeys)
        registry.suspend()
        XCTAssertTrue(backend.registered.isEmpty)
        XCTAssertTrue(registry.resume().isEmpty)
        XCTAssertEqual(backend.registered.count, 2)
    }

    func testApplyWhileSuspendedDefersRegistration() {
        let backend = FakeHotkeyBackend()
        let registry = HotkeyRegistry(backend: backend)
        registry.suspend()
        registry.apply([.window: Hotkey(keyCode: 1, modifiers: optShift)])
        XCTAssertTrue(backend.registered.isEmpty)
        registry.resume()
        XCTAssertEqual(Array(backend.registered.values), [Hotkey(keyCode: 1, modifiers: optShift)])
    }

    func testResumeWithoutSuspendIsNoop() {
        let backend = FakeHotkeyBackend()
        let registry = HotkeyRegistry(backend: backend)
        registry.apply(Settings.defaults().hotkeys)
        let calls = backend.registerCalls
        registry.resume()
        XCTAssertEqual(backend.registerCalls, calls)
    }
}
