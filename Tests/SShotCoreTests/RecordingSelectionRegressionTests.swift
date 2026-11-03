import XCTest
import CoreGraphics
@testable import SShotCore

/// F-017: screen recording reuses the selection overlay with no features. A remembered preset, Option,
/// or an edge index must not change anything there (DEC-8, plan section 3 "recording isolation").
final class RecordingSelectionRegressionTests: XCTestCase {
    private let displays = [SnapFixture.display]

    private func run(_ m: inout SelectionStateMachine) -> [CGRect?] {
        var rects: [CGRect?] = []
        let gestures: [(CGPoint, CGPoint)] = [(CGPoint(x: 250.4, y: 150.6), CGPoint(x: 603.2, y: 503.7)),
                                              (CGPoint(x: 700, y: 700), CGPoint(x: 100, y: 120))]
        for (a, b) in gestures {
            m.mouseDown(at: a); m.mouseDragged(to: b); _ = m.mouseUp(at: b)
            rects.append(m.dragRect)
        }
        return rects
    }

    func testNoFeaturesMeansPlainBehaviourEvenWithPresetIndexesAndOption() {
        var plain = SelectionStateMachine(mode: .region, displays: displays)
        var recording = SelectionStateMachine(mode: .region, displays: displays) // what RecordingFlow gets
        recording.setPreset(.ratio(16, 9))      // a remembered screenshot preset
        recording.setPixelSize(width: 100)
        recording.lockCurrentRatio()
        recording.attachEdgeIndexes(SnapFixture.indexes())
        recording.bypassSnap = true
        recording.bypassSnap = false
        XCTAssertEqual(recording.preset, .freeform)
        XCTAssertFalse(recording.isSnappingAvailable)
        XCTAssertEqual(run(&recording), run(&plain))
        XCTAssertNil(recording.snapGuideX)
    }

    func testFixedPresetNeverPlacesARectangleInRecording() {
        var m = SelectionStateMachine(mode: .region, displays: displays)
        m.setPreset(.fixed(1280, 720))
        m.mouseDown(at: CGPoint(x: 500, y: 400))
        XCTAssertEqual(m.dragRect?.size, .zero)
        XCTAssertNil(m.hitTest(CGPoint(x: 500, y: 400)))
    }

    func testHintBarStateStaysDefault() {
        let m = SelectionStateMachine(mode: .region, displays: displays)
        XCTAssertTrue(m.features.isEmpty)
    }
}
