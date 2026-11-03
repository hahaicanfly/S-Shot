import XCTest
import AppKit
import SShotRecordCore
@testable import SShotRecord

/// F-020 FR-64: the editor window builds with a full range, and its trim buttons report the range.
final class RecordingEditorWindowTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("editor-window-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func testOpensWithTheWholeClipAndReportsTheRange() async throws {
        let clip = try await makeTestClip(in: dir, seconds: 2, width: 64, height: 64)
        await MainActor.run {
        let editor = RecordingEditorWindow(clip: clip, title: "t", aspect: CGSize(width: 64, height: 64), duration: 2)
        XCTAssertTrue(editor.range.isFull)
        var reported: [TrimRange] = []
        editor.onSaveMP4 = { reported.append($0) }
        editor.onSaveGIF = { _, range in reported.append(range) }
        editor.simulateTrim(start: 0.5, end: 1.5)
        editor.simulateSaveMP4()
        editor.simulateSaveGIF()
        XCTAssertEqual(reported.map(\.start), [0.5, 0.5])
        XCTAssertEqual(reported.map(\.end), [1.5, 1.5])
        editor.simulateReset()
        XCTAssertTrue(editor.range.isFull)
        editor.close()
        }
    }
}
