import XCTest

/// F-014: every target's English and Traditional Chinese text files stay in step, and every key the
/// code looks up exists. Reads the source tree, so it covers all four targets from one place.
final class LocalizationTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static let targets = ["SShotCore", "SShotRecordCore", "SShotRecord", "SShotApp"]
    private static let languages = ["en", "zh-Hant"]

    private func table(_ target: String, _ language: String) throws -> [String: String] {
        let url = Self.root.appendingPathComponent("Sources/\(target)/Resources/\(language).lproj/Localizable.strings")
        let data = try Data(contentsOf: url)
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
        return try XCTUnwrap(plist as? [String: String], "\(target) \(language) is not a strings table")
    }

    /// `%@`, `%ld`, `%1$@`, … in order of appearance; `%%` is not an argument.
    private func specifiers(_ text: String) -> [String] {
        let regex = try! NSRegularExpression(pattern: "%(?:\\d+\\$)?l{0,2}[@dDiuxXfs]")
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
            .map { (text as NSString).substring(with: $0.range) }
            .sorted()
    }

    func testBothLanguagesHaveTheSameKeysAndArguments() throws {
        for target in Self.targets {
            let en = try table(target, "en"), zh = try table(target, "zh-Hant")
            XCTAssertEqual(Set(en.keys).subtracting(zh.keys), [], "\(target): missing in zh-Hant")
            XCTAssertEqual(Set(zh.keys).subtracting(en.keys), [], "\(target): missing in en")
            for (key, text) in en {
                XCTAssertFalse(text.isEmpty, "\(target) en \(key) is empty")
                guard let other = zh[key] else { continue }
                XCTAssertFalse(other.isEmpty, "\(target) zh-Hant \(key) is empty")
                XCTAssertEqual(specifiers(text), specifiers(other), "\(target) \(key): arguments differ")
            }
        }
    }

    func testEveryKeyUsedInCodeExists() throws {
        let call = try NSRegularExpression(pattern: "L10n\\.(tr|text|plural)\\(\"([^\"]+)\"")
        for target in Self.targets {
            let en = try table(target, "en")
            let dir = Self.root.appendingPathComponent("Sources/\(target)")
            let files = try XCTUnwrap(FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil))
            for case let url as URL in files where url.pathExtension == "swift" {
                let source = try String(contentsOf: url, encoding: .utf8)
                for match in call.matches(in: source, range: NSRange(source.startIndex..., in: source)) {
                    let kind = (source as NSString).substring(with: match.range(at: 1))
                    let key = (source as NSString).substring(with: match.range(at: 2))
                    let keys = kind == "plural" ? ["\(key).one", "\(key).other"] : [key]
                    for k in keys {
                        XCTAssertNotNil(en[k], "\(target)/\(url.lastPathComponent): unknown key \(k)")
                    }
                }
            }
        }
    }

    /// Count-dependent text comes as a `.one` / `.other` pair, and English tells them apart.
    func testPluralKeysComeInPairs() throws {
        for target in Self.targets {
            for language in Self.languages {
                let t = try table(target, language)
                for key in t.keys where key.hasSuffix(".one") {
                    let base = String(key.dropLast(4))
                    XCTAssertNotNil(t["\(base).other"], "\(target) \(language): \(base).other missing")
                }
                for key in t.keys where key.hasSuffix(".other") {
                    let base = String(key.dropLast(6))
                    XCTAssertNotNil(t["\(base).one"], "\(target) \(language): \(base).one missing")
                }
            }
            let en = try table(target, "en")
            for key in en.keys where key.hasSuffix(".one") {
                let base = String(key.dropLast(4))
                XCTAssertNotEqual(en[key], en["\(base).other"], "\(target) en \(base): singular equals plural")
            }
        }
    }
}
