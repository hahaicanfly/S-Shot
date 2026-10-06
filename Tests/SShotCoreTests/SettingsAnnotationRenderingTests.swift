import XCTest
import CoreGraphics
import ImageIO
@testable import SShotCore

// MARK: - Helpers

func makeSolidImage(width: Int, height: Int, r: UInt8 = 255, g: UInt8 = 255, b: UInt8 = 255) -> CGImage {
    let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return ctx.makeImage()!
}

/// Pixel at (x, y) with origin at TOP-left.
func pixel(_ image: CGImage, x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8) {
    var data = [UInt8](repeating: 0, count: 4)
    let ctx = CGContext(data: &data, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
    return (data[0], data[1], data[2])
}

// MARK: - Settings (FR-5, 11, 12, 15)

final class SettingsTests: XCTestCase {
    private func freshDefaults() -> UserDefaults {
        let name = "sshot.tests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    func testDefaults() {
        let s = SettingsStore(defaults: freshDefaults()).load()
        XCTAssertEqual(s.format, .png)
        XCTAssertTrue(s.saveDirectory.path.hasSuffix("Pictures/S-Shot"))
        // FR-5 (v1.1): ⌥⇧3 full screen, ⌥⇧4 region, window unassigned.
        XCTAssertEqual(s.hotkeys[.fullScreen], Hotkey(keyCode: 20, modifiers: [.option, .shift]))
        XCTAssertEqual(s.hotkeys[.region], Hotkey(keyCode: 21, modifiers: [.option, .shift]))
        XCTAssertNil(s.hotkeys[.window])
        XCTAssertFalse(s.hotkeys.values.contains(where: HotkeyConflicts.isSystemShortcut))
    }

    func testRoundTrip() {
        let store = SettingsStore(defaults: freshDefaults())
        var s = store.load()
        s.format = .jpg
        s.saveDirectory = URL(fileURLWithPath: "/tmp/shots")
        s.hotkeys[.region] = Hotkey(keyCode: 1, modifiers: [.control, .option])
        store.save(s)
        XCTAssertEqual(store.load(), s)
    }

    // Review gap: corrupt stored data falls back to defaults instead of crashing
    func testCorruptDataFallsBackToDefaults() {
        let d = freshDefaults()
        d.set(Data("not json".utf8), forKey: "sshot.settings.v1")
        XCTAssertEqual(SettingsStore(defaults: d).load(), .defaults())
    }

    func testSystemConflictDetection() {
        XCTAssertTrue(HotkeyConflicts.isSystemShortcut(Hotkey(keyCode: 20, modifiers: [.command, .shift])))
        XCTAssertTrue(HotkeyConflicts.isSystemShortcut(Hotkey(keyCode: 21, modifiers: [.command, .shift])))
        XCTAssertTrue(HotkeyConflicts.isSystemShortcut(Hotkey(keyCode: 23, modifiers: [.command, .shift])))
        XCTAssertFalse(HotkeyConflicts.isSystemShortcut(Hotkey(keyCode: 1, modifiers: [.control, .option])))
    }

    // FR-5: ⌥⇧5 is reserved for future screen recording.
    func testReservedShortcutDetection() {
        XCTAssertTrue(HotkeyConflicts.isReserved(Hotkey(keyCode: 23, modifiers: [.option, .shift])))
        XCTAssertFalse(HotkeyConflicts.isReserved(Hotkey(keyCode: 21, modifiers: [.option, .shift])))
        XCTAssertFalse(HotkeyConflicts.isReserved(Hotkey(keyCode: 23, modifiers: [.command, .shift])))
    }

    // DEC-4: settings saved before v1.1 keep the user's hotkeys.
    func testStoredHotkeysAreNotOverwrittenByNewDefaults() {
        let store = SettingsStore(defaults: freshDefaults())
        var s = store.load()
        s.hotkeys = [.region: Hotkey(keyCode: 23, modifiers: [.command, .shift])]
        store.save(s)
        XCTAssertEqual(store.load().hotkeys, [.region: Hotkey(keyCode: 23, modifiers: [.command, .shift])])
    }

    func testDuplicateDetection() {
        var s = SettingsStore(defaults: freshDefaults()).load()
        XCTAssertTrue(HotkeyConflicts.duplicates(in: s).isEmpty)
        s.hotkeys[.window] = s.hotkeys[.region]
        XCTAssertEqual(Set(HotkeyConflicts.duplicates(in: s)), [.region, .window])
    }
}

// MARK: - Annotation model (FR-7, 8, 9)

final class AnnotationDocumentTests: XCTestCase {
    private func rect() -> Annotation {
        Annotation(tool: .rectangle, style: .default, points: [CGPoint(x: 1, y: 1), CGPoint(x: 9, y: 9)])
    }

    func testDefaultStyleIsRedFourPoints() {
        XCTAssertEqual(AnnotationStyle.default.lineWidth, 4)
        XCTAssertEqual(AnnotationStyle.default.color, RGBAColor(red: 1, green: 0, blue: 0, alpha: 1))
        XCTAssertEqual(AnnotationStyle.allowedLineWidths, [2, 4, 8])
    }

    func testAddUndoRedo() {
        var doc = AnnotationDocument()
        XCTAssertFalse(doc.canUndo)
        doc.add(rect())
        XCTAssertEqual(doc.annotations.count, 1)
        XCTAssertTrue(doc.canUndo)
        doc.undo()
        XCTAssertEqual(doc.annotations.count, 0)
        XCTAssertTrue(doc.canRedo)
        doc.redo()
        XCTAssertEqual(doc.annotations.count, 1)
        XCTAssertFalse(doc.canRedo)
    }

    func testNewAnnotationClearsRedo() {
        var doc = AnnotationDocument()
        doc.add(rect()); doc.undo()
        doc.add(rect())
        XCTAssertFalse(doc.canRedo)
    }

    func testUndoRedoOnEmptyIsNoop() {
        var doc = AnnotationDocument()
        doc.undo(); doc.redo()
        XCTAssertTrue(doc.annotations.isEmpty)
    }

    func testUnlimitedUndo() {
        var doc = AnnotationDocument()
        for _ in 0..<500 { doc.add(rect()) }
        for _ in 0..<500 { doc.undo() }
        XCTAssertTrue(doc.annotations.isEmpty)
    }

    func testArrowHeadGeometry() {
        let tip = CGPoint(x: 100, y: 0)
        let (a, b) = ArrowGeometry.headPoints(from: CGPoint(x: 0, y: 0), to: tip, lineWidth: 4)
        // both head points are the same distance from the tip and lie behind it
        let da = hypot(a.x - tip.x, a.y - tip.y), db = hypot(b.x - tip.x, b.y - tip.y)
        XCTAssertEqual(da, db, accuracy: 0.001)
        XCTAssertGreaterThan(da, 0)
        XCTAssertLessThan(a.x, tip.x)
        XCTAssertEqual(a.y, -b.y, accuracy: 0.001)
    }
}

// MARK: - Rendering & encoding (FR-11, 14)

final class RenderingTests: XCTestCase {
    func testRenderKeepsPixelSize() {
        let out = AnnotationRenderer.render(base: makeSolidImage(width: 300, height: 200), annotations: [])
        XCTAssertEqual(out.width, 300)
        XCTAssertEqual(out.height, 200)
    }

    func testRectangleOutlineIsDrawn() {
        let base = makeSolidImage(width: 100, height: 100) // white
        let a = Annotation(tool: .rectangle, style: AnnotationStyle(color: .init(red: 1, green: 0, blue: 0, alpha: 1), lineWidth: 8),
                           points: [CGPoint(x: 20, y: 20), CGPoint(x: 80, y: 80)])
        let out = AnnotationRenderer.render(base: base, annotations: [a])
        let edge = pixel(out, x: 20, y: 50) // on the left edge
        XCTAssertGreaterThan(edge.r, 200); XCTAssertLessThan(edge.g, 60)
        let inside = pixel(out, x: 50, y: 50) // hollow interior untouched
        XCTAssertEqual(inside.g, 255)
    }

    // Review W4 (FR-8/14): lineWidth is in points; pixels drawn = lineWidth * scale.
    func testLineWidthScalesWithBackingScale() {
        let base = makeSolidImage(width: 100, height: 100)
        let a = Annotation(tool: .pen, style: .default, points: [CGPoint(x: 10, y: 50), CGPoint(x: 90, y: 50)]) // 4pt
        let x1 = AnnotationRenderer.render(base: base, annotations: [a], scale: 1)
        let x2 = AnnotationRenderer.render(base: base, annotations: [a], scale: 2)
        XCTAssertEqual(pixel(x1, x: 50, y: 53).g, 255) // 4px wide: covers y 48...52 only
        XCTAssertLessThan(pixel(x2, x: 50, y: 53).g, 60) // 8px wide: covers y 46...54
    }

    // Review S4: annotations can be drawn straight into an existing (top-left origin) context,
    // so the canvas can overlay the in-progress stroke without recompositing the whole image.
    func testDrawIntoContextUsesTopLeftOrigin() {
        let ctx = CGContext(data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
        ctx.translateBy(x: 0, y: 100); ctx.scaleBy(x: 1, y: -1)
        let a = Annotation(tool: .pen, style: .default, points: [CGPoint(x: 10, y: 20), CGPoint(x: 90, y: 20)])
        AnnotationRenderer.draw([a], in: ctx, scale: 1)
        let out = ctx.makeImage()!
        XCTAssertLessThan(pixel(out, x: 50, y: 20).g, 60)
        XCTAssertEqual(pixel(out, x: 50, y: 80).g, 255)
    }

    func testArrowHeadScalesWithScale() {
        let tip = CGPoint(x: 100, y: 0)
        let (a1, _) = ArrowGeometry.headPoints(from: .zero, to: tip, lineWidth: 4, scale: 1)
        let (a2, _) = ArrowGeometry.headPoints(from: .zero, to: tip, lineWidth: 4, scale: 2)
        XCTAssertEqual(hypot(tip.x - a2.x, tip.y - a2.y), 2 * hypot(tip.x - a1.x, tip.y - a1.y), accuracy: 0.001)
    }

    func testPenStrokeIsDrawn() {
        let base = makeSolidImage(width: 100, height: 100)
        let a = Annotation(tool: .pen, style: .default, points: [CGPoint(x: 10, y: 50), CGPoint(x: 90, y: 50)])
        let out = AnnotationRenderer.render(base: base, annotations: [a])
        XCTAssertLessThan(pixel(out, x: 50, y: 50).g, 60)
    }

    func testPngEncoding() throws {
        let data = try ImageEncoder.encode(makeSolidImage(width: 20, height: 10), format: .png)
        XCTAssertEqual(Array(data.prefix(4)), [0x89, 0x50, 0x4E, 0x47])
        let src = CGImageSourceCreateWithData(data as CFData, nil)!
        let img = CGImageSourceCreateImageAtIndex(src, 0, nil)!
        XCTAssertEqual(img.width, 20); XCTAssertEqual(img.height, 10)
    }

    // Resolution: without DPI metadata a 2x capture is tagged 72 dpi and opens at twice its size
    // (looking upscaled) in Preview, Keynote, Pages and Word; macOS screenshots use 72 × scale.
    func testEncodingRecordsDpiFromScale() throws {
        for format in [ImageFormat.png, .jpg] {
            let data = try ImageEncoder.encode(makeSolidImage(width: 20, height: 10), format: format, scale: 2)
            let props = CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithData(data as CFData, nil)!, 0, nil) as! [CFString: Any]
            XCTAssertEqual(props[kCGImagePropertyDPIWidth] as? Double, 144, "\(format)")
            XCTAssertEqual(props[kCGImagePropertyDPIHeight] as? Double, 144, "\(format)")
        }
        let plain = try ImageEncoder.encode(makeSolidImage(width: 20, height: 10), format: .png)
        let props = CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithData(plain as CFData, nil)!, 0, nil) as! [CFString: Any]
        XCTAssertEqual(props[kCGImagePropertyDPIWidth] as? Double ?? 72, 72)
    }

    func testJpgEncoding() throws {
        let data = try ImageEncoder.encode(makeSolidImage(width: 20, height: 10), format: .jpg)
        XCTAssertEqual(Array(data.prefix(2)), [0xFF, 0xD8])
    }
}
