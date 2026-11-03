import XCTest
import SShotRecordCore
@testable import SShotRecord

/// F-020 FR-67: launch cleanup deletes only S-Shot's own stale temporary files.
final class RecordingTempCleanerTests: XCTestCase {
    private var root: URL!
    private var folder: URL!
    private var outside: URL!
    private let fm = FileManager.default
    private let uuid = "0F8B6E58-1C2D-4E7A-9B3F-5A6D7C8E9F01"
    private let now = Date()

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("temp-cleaner-\(UUID().uuidString)")
        folder = root.appendingPathComponent("scan")
        outside = root.appendingPathComponent("outside")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try fm.createDirectory(at: outside, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? fm.removeItem(at: root)
    }

    @discardableResult
    private func make(_ name: String, in dir: URL? = nil, age: TimeInterval = 7200, text: String = "data") throws -> URL {
        let url = (dir ?? folder).appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        try fm.setAttributes([.modificationDate: now.addingTimeInterval(-age)], ofItemAtPath: url.path)
        return url
    }

    private func exists(_ url: URL) -> Bool { fm.fileExists(atPath: url.path) }

    private func clean(_ kind: TempDirectoryKind = .appTemp) -> [String] {
        RecordingTempCleaner.run(scanning: [(folder, kind)], now: now).map(\.lastPathComponent).sorted()
    }

    func testDeletesStaleRecordingTempFilesOnly() throws {
        let mp4 = try make("S-Shot-\(uuid).mp4")
        let gif = try make("S-Shot-\(uuid.replacingOccurrences(of: "01", with: "02")).gif")
        let fresh = try make("S-Shot-1F8B6E58-1C2D-4E7A-9B3F-5A6D7C8E9F01.mp4", age: 60)
        let unknown = try make("S-Shot-notes.mp4")
        let lookAlike = try make("S-Shot-\(uuid).mp4.bak")
        let other = try make("holiday.mp4")
        XCTAssertEqual(clean().count, 2)
        XCTAssertFalse(exists(mp4))
        XCTAssertFalse(exists(gif))
        for kept in [fresh, unknown, lookAlike, other] { XCTAssertTrue(exists(kept), kept.lastPathComponent) }
    }

    func testSaveFolderOnlyLosesStalePartialFiles() throws {
        let partial = try make(".S-Shot-\(uuid).partial")
        let recording = try make("S-Shot-\(uuid).mp4")
        let saved = try make("S-Shot 2026-11-03 at 10.00.00.mp4")
        XCTAssertEqual(clean(.saveFolder), [partial.lastPathComponent])
        XCTAssertFalse(exists(partial))
        XCTAssertTrue(exists(recording))
        XCTAssertTrue(exists(saved))
    }

    func testSymbolicLinkToAFileIsNeitherDeletedNorFollowed() throws {
        let target = try make("precious.mp4", in: outside, text: "precious")
        let link = folder.appendingPathComponent("S-Shot-\(uuid).mp4")
        try fm.createSymbolicLink(at: link, withDestinationURL: target)
        XCTAssertEqual(clean(), [])
        XCTAssertNotNil(try? fm.destinationOfSymbolicLink(atPath: link.path), "the link itself is still there")
        XCTAssertEqual(try String(contentsOf: target, encoding: .utf8), "precious")
    }

    func testSymbolicLinkToADirectoryIsNeitherDeletedNorFollowed() throws {
        let inner = try make("S-Shot-\(uuid).mp4", in: outside, text: "inside")
        let link = folder.appendingPathComponent("S-Shot-2F8B6E58-1C2D-4E7A-9B3F-5A6D7C8E9F01.gif")
        try fm.createSymbolicLink(at: link, withDestinationURL: outside)
        XCTAssertEqual(clean(), [])
        XCTAssertNotNil(try? fm.destinationOfSymbolicLink(atPath: link.path))
        XCTAssertTrue(exists(inner), "the folder behind the link was not walked")
        // A stale-named file inside the linked folder is outside the scan and stays too.
        XCTAssertEqual(try String(contentsOf: inner, encoding: .utf8), "inside")
    }

    func testFoldersWithMatchingNamesAndTheirContentsStay() throws {
        let dir = folder.appendingPathComponent("S-Shot-\(uuid).mp4")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let inner = try make("S-Shot-3F8B6E58-1C2D-4E7A-9B3F-5A6D7C8E9F01.mp4", in: dir)
        XCTAssertEqual(clean(), [])
        XCTAssertTrue(exists(dir))
        XCTAssertTrue(exists(inner), "not recursive")
    }

    func testOnlyTheListedDirectoriesAreScanned() throws {
        let elsewhere = try make("S-Shot-\(uuid).mp4", in: outside)
        XCTAssertEqual(clean(), [])
        XCTAssertTrue(exists(elsewhere))
    }

    func testMissingDirectoryIsIgnored() {
        let gone = root.appendingPathComponent("nope")
        XCTAssertEqual(RecordingTempCleaner.run(scanning: [(gone, .appTemp)], now: now), [])
    }

    func testEmptyScanListDoesNothing() throws {
        let stale = try make("S-Shot-\(uuid).mp4")
        XCTAssertEqual(RecordingTempCleaner.run(scanning: [], now: now), [])
        XCTAssertTrue(exists(stale))
    }

    func testOneUndeletableFileDoesNotStopTheRest() throws {
        let locked = try make("S-Shot-\(uuid).mp4")
        let other = try make("S-Shot-4F8B6E58-1C2D-4E7A-9B3F-5A6D7C8E9F01.mp4")
        try fm.setAttributes([.immutable: true], ofItemAtPath: locked.path)
        defer { try? fm.setAttributes([.immutable: false], ofItemAtPath: locked.path) }
        _ = clean()
        XCTAssertFalse(exists(other))
    }
}
