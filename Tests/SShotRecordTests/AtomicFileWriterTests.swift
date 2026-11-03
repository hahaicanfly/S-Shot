import XCTest
@testable import SShotRecord
import SShotRecordCore

/// F-020 FR-66: exports are written to a staging file and renamed into place only when complete.
final class AtomicFileWriterTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("atomic-writer-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
        try? FileManager.default.removeItem(at: dir)
    }

    private func names() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).sorted()
    }

    private func put(_ name: String, _ text: String) throws {
        try Data(text.utf8).write(to: dir.appendingPathComponent(name))
    }

    private func text(_ name: String) throws -> String {
        try String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)
    }

    func testWriteStagesNextToTheDestinationThenRenames() throws {
        var stagedName = ""
        let url = try AtomicFileWriter.write(inFolder: dir, fileName: { _ in "out.gif" }) { staged in
            stagedName = staged.lastPathComponent
            XCTAssertEqual(staged.deletingLastPathComponent().standardizedFileURL, self.dir.standardizedFileURL)
            XCTAssertEqual(self.names(), [], "nothing visible under the final name while writing")
            try Data("done".utf8).write(to: staged)
        }
        XCTAssertEqual(url.lastPathComponent, "out.gif")
        XCTAssertEqual(try text("out.gif"), "done")
        XCTAssertEqual(names(), ["out.gif"], "no staging file is left")
        XCTAssertTrue(stagedName.hasPrefix(".S-Shot-") && stagedName.hasSuffix(".partial"), stagedName)
    }

    func testFailureLeavesNoStagingFileAndKeepsExistingFiles() throws {
        try put("old.gif", "old bytes")
        struct Boom: Error {}
        XCTAssertThrowsError(try AtomicFileWriter.write(inFolder: dir, fileName: { _ in "old.gif" }) { staged in
            try Data("half".utf8).write(to: staged)
            throw Boom()
        })
        XCTAssertEqual(names(), ["old.gif"])
        XCTAssertEqual(try text("old.gif"), "old bytes")
    }

    func testCancelledAsyncWriteLeavesNothing() async throws {
        let folder = dir!
        let task = Task {
            try await AtomicFileWriter.write(inFolder: folder, fileName: { _ in "c.gif" }) { staged in
                try Data("half".utf8).write(to: staged)
                try await Task.sleep(for: .seconds(30))
            }
        }
        try await Task.sleep(for: .milliseconds(100))
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("expected cancellation")
        } catch is CancellationError {}
        XCTAssertEqual(names(), [])
    }

    func testNeverOverwritesAFileThatAppearedMeanwhile() throws {
        try put("taken.mp4", "someone else")
        var calls = 0
        let url = try AtomicFileWriter.write(inFolder: dir, fileName: { _ in
            calls += 1
            return calls == 1 ? "taken.mp4" : "free.mp4" // the first name was free when picked, taken at rename time
        }) { try Data("mine".utf8).write(to: $0) }
        XCTAssertEqual(url.lastPathComponent, "free.mp4")
        XCTAssertEqual(try text("taken.mp4"), "someone else")
        XCTAssertEqual(try text("free.mp4"), "mine")
        XCTAssertEqual(names(), ["free.mp4", "taken.mp4"])
    }

    func testGivesUpAfterTwentyCollisions() throws {
        try put("taken.mp4", "someone else")
        var calls = 0
        XCTAssertThrowsError(try AtomicFileWriter.write(inFolder: dir, fileName: { _ in
            calls += 1
            return "taken.mp4"
        }) { try Data("mine".utf8).write(to: $0) }) { error in
            XCTAssertEqual(error as? AtomicFileWriter.Failure, .nameTaken)
        }
        XCTAssertEqual(calls, AtomicFileWriter.maxNameAttempts)
        XCTAssertEqual(AtomicFileWriter.maxNameAttempts, 20)
        XCTAssertEqual(names(), ["taken.mp4"])
        XCTAssertEqual(try text("taken.mp4"), "someone else")
    }

    func testCommitRefusesToReplaceAnExistingFile() throws {
        try put("a.tmp", "new")
        try put("b.mp4", "existing")
        XCTAssertThrowsError(try AtomicFileWriter.commit(staged: dir.appendingPathComponent("a.tmp"),
                                                         to: dir.appendingPathComponent("b.mp4")))
        XCTAssertEqual(try text("b.mp4"), "existing")
        XCTAssertEqual(try text("a.tmp"), "new")
    }

    func testCommitMovesIntoAFreeName() throws {
        try put("a.tmp", "new")
        try AtomicFileWriter.commit(staged: dir.appendingPathComponent("a.tmp"), to: dir.appendingPathComponent("b.mp4"))
        XCTAssertEqual(names(), ["b.mp4"])
        XCTAssertEqual(try text("b.mp4"), "new")
    }

    func testUnwritableFolderFailsWithoutLeavingAnything() throws {
        try put("keep.gif", "keep")
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.path)
        XCTAssertThrowsError(try AtomicFileWriter.write(inFolder: dir, fileName: { _ in "new.gif" }) {
            try Data("x".utf8).write(to: $0)
        })
        XCTAssertEqual(names(), ["keep.gif"])
        XCTAssertEqual(try text("keep.gif"), "keep")
    }

    func testStagingNameFollowsTheLaunchCleanupPatterns() {
        let userFolder = AtomicFileWriter.stagingURL(in: dir, fileExtension: "mp4").lastPathComponent
        XCTAssertEqual(StaleTempSelector.select(entries: [entry(userFolder)], kind: .saveFolder, now: Date(), minAge: 0), [userFolder])
        let inTemp = AtomicFileWriter.stagingURL(in: FileManager.default.temporaryDirectory, fileExtension: "mp4").lastPathComponent
        XCTAssertEqual(StaleTempSelector.select(entries: [entry(inTemp)], kind: .appTemp, now: Date(), minAge: 0), [inTemp])
    }

    private func entry(_ name: String) -> TempEntry {
        TempEntry(name: name, isRegularFile: true, isSymbolicLink: false, modified: Date(timeIntervalSince1970: 0))
    }
}
