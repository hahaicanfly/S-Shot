import Foundation
import XCTest
@testable import SShotCore

final class UpdateCheckerTests: XCTestCase {
    // MARK: - SemanticVersion

    func testParsesValidVersions() {
        XCTAssertEqual(SemanticVersion(parsing: "1.0.0"), SemanticVersion(major: 1, minor: 0, patch: 0))
        XCTAssertEqual(SemanticVersion(parsing: "v1.2.3"), SemanticVersion(major: 1, minor: 2, patch: 3))
        XCTAssertEqual(SemanticVersion(parsing: "V2.10.0"), SemanticVersion(major: 2, minor: 10, patch: 0))
        XCTAssertEqual(SemanticVersion(parsing: "  v3.4.5 \n"), SemanticVersion(major: 3, minor: 4, patch: 5))
    }

    func testRejectsInvalidVersions() {
        for invalid in ["", "   ", "1.2", "1.2.3.4", "1.2.3-beta.1", "-1.0.0", "1.-2.0", "abc", "v", "1.a.0"] {
            XCTAssertNil(SemanticVersion(parsing: invalid), "Expected nil for \(invalid)")
        }
    }

    func testComparesSemanticVersionsNumerically() {
        XCTAssertLessThan(SemanticVersion(major: 1, minor: 9, patch: 0), SemanticVersion(major: 1, minor: 10, patch: 0))
        XCTAssertLessThan(SemanticVersion(major: 1, minor: 0, patch: 0), SemanticVersion(major: 1, minor: 0, patch: 1))
        XCTAssertLessThan(SemanticVersion(major: 1, minor: 99, patch: 99), SemanticVersion(major: 2, minor: 0, patch: 0))
        XCTAssertEqual(SemanticVersion(major: 1, minor: 2, patch: 3), SemanticVersion(major: 1, minor: 2, patch: 3))
        XCTAssertEqual(SemanticVersion(major: 1, minor: 2, patch: 3).description, "1.2.3")
    }

    // MARK: - AppVersion

    func testAppVersionReadsBundleShortVersionString() {
        XCTAssertEqual(
            AppVersion.current(infoDictionary: ["CFBundleShortVersionString": "1.4.2"]),
            SemanticVersion(major: 1, minor: 4, patch: 2)
        )
        XCTAssertEqual(AppVersion.displayString(infoDictionary: ["CFBundleShortVersionString": "1.4.2"]), "1.4.2")
        XCTAssertNil(AppVersion.current(infoDictionary: nil))
        XCTAssertNil(AppVersion.current(infoDictionary: [:]))
        XCTAssertNil(AppVersion.current(infoDictionary: ["CFBundleShortVersionString": "invalid"]))
        XCTAssertEqual(AppVersion.displayString(infoDictionary: nil), "0.0.0")
        XCTAssertEqual(AppVersion.displayString(infoDictionary: ["CFBundleShortVersionString": ""]), "0.0.0")
    }

    // MARK: - GitHubReleaseParser

    func testParsesValidGitHubReleaseJSON() throws {
        let json = """
        {
          "tag_name": "v1.2.0",
          "html_url": "https://github.com/hahaicanfly/S-Shot/releases/tag/v1.2.0",
          "body": "Bug fixes and improvements",
          "draft": false,
          "prerelease": false
        }
        """
        let info = try GitHubReleaseParser.parse(data: Data(json.utf8), owner: "hahaicanfly", repo: "S-Shot")
        XCTAssertEqual(info.tagName, "v1.2.0")
        XCTAssertEqual(info.version, SemanticVersion(major: 1, minor: 2, patch: 0))
        XCTAssertEqual(info.htmlURL.absoluteString, "https://github.com/hahaicanfly/S-Shot/releases/tag/v1.2.0")
        XCTAssertEqual(info.notes, "Bug fixes and improvements")
    }

    func testRejectsDraftAndPrerelease() {
        let draft = """
        {
          "tag_name": "v1.2.0",
          "html_url": "https://github.com/hahaicanfly/S-Shot/releases/tag/v1.2.0",
          "draft": true,
          "prerelease": false
        }
        """
        XCTAssertThrowsError(try GitHubReleaseParser.parse(data: Data(draft.utf8))) { error in
            XCTAssertEqual(error as? UpdateCheckError, .invalidResponse)
        }

        let prerelease = """
        {
          "tag_name": "v1.2.0",
          "html_url": "https://github.com/hahaicanfly/S-Shot/releases/tag/v1.2.0",
          "draft": false,
          "prerelease": true
        }
        """
        XCTAssertThrowsError(try GitHubReleaseParser.parse(data: Data(prerelease.utf8))) { error in
            XCTAssertEqual(error as? UpdateCheckError, .invalidResponse)
        }
    }

    func testRejectsUntrustedReleaseURLs() {
        let badURLs = [
            "http://github.com/hahaicanfly/S-Shot/releases/tag/v1.2.0",
            "https://evil.example/hahaicanfly/S-Shot/releases/tag/v1.2.0",
            "https://github.com/other/S-Shot/releases/tag/v1.2.0",
            "https://github.com/hahaicanfly/other/releases/tag/v1.2.0",
            "https://user@github.com/hahaicanfly/S-Shot/releases/tag/v1.2.0",
            "https://github.com:8443/hahaicanfly/S-Shot/releases/tag/v1.2.0",
            "https://github.com/hahaicanfly/S-Shot/issues/1",
            "https://github.com/hahaicanfly/S-Shot/releases/tag/v1.2.0\\n"
        ]
        for url in badURLs {
            let json = """
            {
              "tag_name": "v1.2.0",
              "html_url": "\(url)",
              "draft": false,
              "prerelease": false
            }
            """
            XCTAssertThrowsError(try GitHubReleaseParser.parse(data: Data(json.utf8)), "Should reject \(url)") { error in
                XCTAssertEqual(error as? UpdateCheckError, .untrustedURL)
            }
        }
    }

    func testRejectsMalformedJSONOrInvalidTag() {
        XCTAssertThrowsError(try GitHubReleaseParser.parse(data: Data("not json".utf8))) { error in
            XCTAssertEqual(error as? UpdateCheckError, .invalidResponse)
        }
        let badTag = """
        {
          "tag_name": "nightly-build",
          "html_url": "https://github.com/hahaicanfly/S-Shot/releases/tag/nightly",
          "draft": false,
          "prerelease": false
        }
        """
        XCTAssertThrowsError(try GitHubReleaseParser.parse(data: Data(badTag.utf8))) { error in
            XCTAssertEqual(error as? UpdateCheckError, .invalidResponse)
        }
    }

    // MARK: - UpdateChecker

    func testUpdateCheckerOutcomesWithFakeClient() async {
        let checker = UpdateChecker()
        XCTAssertEqual(checker.endpointURL.absoluteString, "https://api.github.com/repos/hahaicanfly/S-Shot/releases/latest")
        XCTAssertEqual(checker.releasesPageURL.absoluteString, "https://github.com/hahaicanfly/S-Shot/releases")

        let current = SemanticVersion(major: 1, minor: 0, patch: 0)
        let releaseJSON = """
        {
          "tag_name": "v1.1.0",
          "html_url": "https://github.com/hahaicanfly/S-Shot/releases/tag/v1.1.0",
          "draft": false,
          "prerelease": false
        }
        """
        let newerClient = FakeUpdateClient(result: .success((200, Data(releaseJSON.utf8))))
        let newerOutcome = await checker.check(currentVersion: current, client: newerClient)
        XCTAssertEqual(newerClient.requestedURLs, [checker.endpointURL])
        if case .updateAvailable(let c, let latest) = newerOutcome {
            XCTAssertEqual(c, current)
            XCTAssertEqual(latest.version, SemanticVersion(major: 1, minor: 1, patch: 0))
        } else {
            XCTFail("Expected updateAvailable, got \(newerOutcome)")
        }

        let sameOutcome = await checker.check(currentVersion: SemanticVersion(major: 1, minor: 1, patch: 0), client: newerClient)
        if case .upToDate(let c, _) = sameOutcome {
            XCTAssertEqual(c, SemanticVersion(major: 1, minor: 1, patch: 0))
        } else {
            XCTFail("Expected upToDate, got \(sameOutcome)")
        }

        let aheadOutcome = await checker.check(currentVersion: SemanticVersion(major: 2, minor: 0, patch: 0), client: newerClient)
        if case .upToDate(let c, _) = aheadOutcome {
            XCTAssertEqual(c, SemanticVersion(major: 2, minor: 0, patch: 0))
        } else {
            XCTFail("Expected upToDate for ahead build, got \(aheadOutcome)")
        }

        let notFound = await checker.check(currentVersion: current, client: FakeUpdateClient(result: .success((404, Data()))))
        XCTAssertEqual(notFound, .failed(.noReleases))

        let forbidden = await checker.check(currentVersion: current, client: FakeUpdateClient(result: .success((403, Data()))))
        XCTAssertEqual(forbidden, .failed(.rateLimited))

        let tooMany = await checker.check(currentVersion: current, client: FakeUpdateClient(result: .success((429, Data()))))
        XCTAssertEqual(tooMany, .failed(.rateLimited))

        let serverErr = await checker.check(currentVersion: current, client: FakeUpdateClient(result: .success((500, Data()))))
        XCTAssertEqual(serverErr, .failed(.httpStatus(500)))

        struct SampleError: LocalizedError {
            var errorDescription: String? { "offline" }
        }
        let netErr = await checker.check(currentVersion: current, client: FakeUpdateClient(result: .failure(SampleError())))
        XCTAssertEqual(netErr, .failed(.network("offline")))
    }
}

private final class FakeUpdateClient: UpdateCheckClient, @unchecked Sendable {
    private let result: Result<(statusCode: Int, data: Data), Error>
    private(set) var requestedURLs: [URL] = []

    init(result: Result<(statusCode: Int, data: Data), Error>) {
        self.result = result
    }

    func fetchLatestRelease(from url: URL) async throws -> (statusCode: Int, data: Data) {
        requestedURLs.append(url)
        return try result.get()
    }
}
