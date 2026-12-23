import Foundation

/// Parsed `major.minor.patch` semantic version (optional `v`/`V` prefix).
public struct SemanticVersion: Equatable, Comparable, Hashable, Sendable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int

    public init(major: Int, minor: Int, patch: Int) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    public init?(parsing raw: String) {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            trimmed.removeFirst()
        }
        let parts = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        var nums: [Int] = []
        nums.reserveCapacity(3)
        for part in parts {
            guard !part.isEmpty, part.allSatisfy({ $0.isASCII && $0.isNumber }), let val = Int(part), val >= 0 else {
                return nil
            }
            nums.append(val)
        }
        self.major = nums[0]
        self.minor = nums[1]
        self.patch = nums[2]
    }

    public var description: String {
        "\(major).\(minor).\(patch)"
    }

    public static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        return lhs.patch < rhs.patch
    }
}

/// Reads the running app's version from `Info.plist` (`CFBundleShortVersionString`) as the single source of truth.
public enum AppVersion {
    public static func current(bundle: Bundle = .main) -> SemanticVersion? {
        current(infoDictionary: bundle.infoDictionary)
    }

    public static func current(infoDictionary: [String: Any]?) -> SemanticVersion? {
        guard let raw = infoDictionary?["CFBundleShortVersionString"] as? String else { return nil }
        return SemanticVersion(parsing: raw)
    }

    public static func displayString(bundle: Bundle = .main) -> String {
        displayString(infoDictionary: bundle.infoDictionary)
    }

    public static func displayString(infoDictionary: [String: Any]?) -> String {
        guard let raw = infoDictionary?["CFBundleShortVersionString"] as? String else { return "0.0.0" }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "0.0.0" }
        return SemanticVersion(parsing: trimmed)?.description ?? trimmed
    }
}

public struct ReleaseInfo: Equatable, Sendable {
    public let tagName: String
    public let version: SemanticVersion
    public let htmlURL: URL
    public let notes: String?

    public init(tagName: String, version: SemanticVersion, htmlURL: URL, notes: String? = nil) {
        self.tagName = tagName
        self.version = version
        self.htmlURL = htmlURL
        self.notes = notes
    }
}

public enum UpdateCheckError: Error, Equatable, Sendable {
    case noReleases
    case rateLimited
    case httpStatus(Int)
    case invalidResponse
    case untrustedURL
    case network(String)
}

public enum UpdateCheckOutcome: Equatable, Sendable {
    case updateAvailable(current: SemanticVersion, latest: ReleaseInfo)
    case upToDate(current: SemanticVersion, latest: ReleaseInfo)
    case failed(UpdateCheckError)
}

/// Network transport abstraction so update checks can be tested without hitting the network.
public protocol UpdateCheckClient: Sendable {
    func fetchLatestRelease(from url: URL) async throws -> (statusCode: Int, data: Data)
}

public enum GitHubReleaseParser {
    private struct Payload: Decodable {
        let tag_name: String
        let html_url: String
        let body: String?
        let draft: Bool?
        let prerelease: Bool?
    }

    public static func parse(
        data: Data,
        owner: String = UpdateChecker.defaultOwner,
        repo: String = UpdateChecker.defaultRepo
    ) throws -> ReleaseInfo {
        let payload: Payload
        do {
            payload = try JSONDecoder().decode(Payload.self, from: data)
        } catch {
            throw UpdateCheckError.invalidResponse
        }

        guard payload.draft != true, payload.prerelease != true else {
            throw UpdateCheckError.invalidResponse
        }

        guard let version = SemanticVersion(parsing: payload.tag_name) else {
            throw UpdateCheckError.invalidResponse
        }

        let htmlURL = try validateReleaseURL(payload.html_url, owner: owner, repo: repo)
        return ReleaseInfo(tagName: payload.tag_name, version: version, htmlURL: htmlURL, notes: payload.body)
    }

    public static func validateReleaseURL(_ raw: String, owner: String, repo: String) throws -> URL {
        let hasControl = raw.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
        guard !hasControl,
              let components = URLComponents(string: raw),
              components.scheme?.lowercased() == "https",
              components.host?.lowercased() == "github.com",
              components.user == nil,
              components.password == nil,
              components.port == nil,
              let url = components.url else {
            throw UpdateCheckError.untrustedURL
        }

        let parts = url.standardized.pathComponents
        guard parts.count >= 4,
              parts[0] == "/",
              parts[1] == owner,
              parts[2] == repo,
              parts[3] == "releases",
              !components.path.contains("..") else {
            throw UpdateCheckError.untrustedURL
        }
        return url
    }
}

/// On-demand GitHub Releases update checker (FR-77); performs zero background requests.
public struct UpdateChecker: Sendable {
    public static let defaultOwner = "hahaicanfly"
    public static let defaultRepo = "S-Shot"

    public let owner: String
    public let repo: String

    public init(owner: String = defaultOwner, repo: String = defaultRepo) {
        self.owner = owner
        self.repo = repo
    }

    public var endpointURL: URL {
        URL(string: "https://api.github.com/repos/\(owner)/\(repo)/releases/latest")!
    }

    public var releasesPageURL: URL {
        URL(string: "https://github.com/\(owner)/\(repo)/releases")!
    }

    public func check(currentVersion: SemanticVersion, client: any UpdateCheckClient) async -> UpdateCheckOutcome {
        let statusCode: Int
        let data: Data
        do {
            (statusCode, data) = try await client.fetchLatestRelease(from: endpointURL)
        } catch {
            return .failed(.network(error.localizedDescription))
        }

        switch statusCode {
        case 200:
            break
        case 404:
            return .failed(.noReleases)
        case 403, 429:
            return .failed(.rateLimited)
        default:
            return .failed(.httpStatus(statusCode))
        }

        do {
            let release = try GitHubReleaseParser.parse(data: data, owner: owner, repo: repo)
            if release.version > currentVersion {
                return .updateAvailable(current: currentVersion, latest: release)
            }
            return .upToDate(current: currentVersion, latest: release)
        } catch let error as UpdateCheckError {
            return .failed(error)
        } catch {
            return .failed(.invalidResponse)
        }
    }
}
