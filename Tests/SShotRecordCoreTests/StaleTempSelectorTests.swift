import XCTest
@testable import SShotRecordCore

/// F-020 FR-67: which leftover files the launch cleanup may delete.
final class StaleTempSelectorTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_000_000)
    private let uuid = "0F8B6E58-1C2D-4E7A-9B3F-5A6D7C8E9F01"

    private func entry(_ name: String, regular: Bool = true, symlink: Bool = false, age: TimeInterval = 7200) -> TempEntry {
        TempEntry(name: name, isRegularFile: regular, isSymbolicLink: symlink, modified: now.addingTimeInterval(-age))
    }

    private func select(_ entries: [TempEntry], _ kind: TempDirectoryKind = .appTemp, minAge: TimeInterval = 3600) -> [String] {
        StaleTempSelector.select(entries: entries, kind: kind, now: now, minAge: minAge)
    }

    func testAppTempTakesOldRecordingFilesOfBothTypes() {
        let names = ["S-Shot-\(uuid).mp4", "S-Shot-\(uuid).gif"]
        XCTAssertEqual(select(names.map { entry($0) }), names)
    }

    func testRecentFilesStay() {
        XCTAssertEqual(select([entry("S-Shot-\(uuid).mp4", age: 60)]), [])
    }

    func testExactlyTheMinimumAgeIsStale() {
        XCTAssertEqual(select([entry("S-Shot-\(uuid).mp4", age: 3600)]), ["S-Shot-\(uuid).mp4"])
        XCTAssertEqual(select([entry("S-Shot-\(uuid).mp4", age: 3599.9)]), [])
    }

    func testFileDatedInTheFutureStays() {
        XCTAssertEqual(select([entry("S-Shot-\(uuid).mp4", age: -500)]), [])
    }

    func testNamesOutsideThePatternAreNeverSelected() {
        let others = [
            "S-Shot-notes.mp4", "S-Shot-\(uuid).mp4.bak", "S-Shot-\(uuid).mov", "S-Shot-\(uuid.lowercased()).mp4",
            "S-Shot-\(uuid.dropLast()).mp4", "S-Shot \(uuid).mp4", "x S-Shot-\(uuid).mp4", "\(uuid).gif", "S-Shot-\(uuid).GIF",
            "S-Shot 2026-11-03 at 10.00.00.mp4", "報告-\(uuid).mp4", ".DS_Store", "", "S-Shot-\(uuid).partial",
            ".S-Shot-\(uuid).partial", "S-Shot-\(uuid)/..mp4",
        ]
        XCTAssertEqual(select(others.map { entry($0) }), [])
    }

    func testDirectoriesAndSymbolicLinksAreNeverSelected() {
        let name = "S-Shot-\(uuid).mp4"
        XCTAssertEqual(select([entry(name, regular: false)]), [])
        XCTAssertEqual(select([entry(name, regular: true, symlink: true)]), [])
        XCTAssertEqual(select([entry(name, regular: false, symlink: true)]), [])
    }

    func testSaveFolderOnlyTakesHiddenPartialFiles() {
        let partial = ".S-Shot-\(uuid).partial"
        let entries = [entry(partial), entry("S-Shot-\(uuid).mp4"), entry("S-Shot-\(uuid).gif"),
                       entry("S-Shot 2026-11-03 at 10.00.00.mp4"), entry("S-Shot-\(uuid).partial")]
        XCTAssertEqual(select(entries, .saveFolder), [partial])
    }

    func testAppTempIgnoresPartialFiles() {
        XCTAssertEqual(select([entry(".S-Shot-\(uuid).partial")], .appTemp), [])
    }

    func testPartialNameBuilderMatchesTheSelector() {
        let name = TempFileName.partial(uuid: UUID())
        XCTAssertEqual(select([entry(name)], .saveFolder), [name])
        let temp = TempFileName.appTemp(uuid: UUID(), fileExtension: "gif")
        XCTAssertEqual(select([entry(temp)], .appTemp), [temp])
    }
}
