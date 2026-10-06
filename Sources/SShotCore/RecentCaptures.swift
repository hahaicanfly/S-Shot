import Foundation

/// The most recently saved captures, newest first (FR-23).
public struct RecentCaptures: Equatable, Codable, Sendable {
    public static let limit = 5
    public private(set) var urls: [URL] = []
    public init() {}

    public mutating func add(_ url: URL) {
        urls.removeAll { $0 == url }
        urls.insert(url, at: 0)
        if urls.count > Self.limit { urls.removeLast(urls.count - Self.limit) }
    }

    /// Only the entries whose file still exists.
    public func pruned(exists: (URL) -> Bool) -> RecentCaptures {
        var r = self
        r.urls = urls.filter(exists)
        return r
    }
}

public struct RecentCapturesStore {
    private static let key = "sshot.recents.v1"
    private let defaults: UserDefaults
    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public func load() -> RecentCaptures {
        guard let data = defaults.data(forKey: Self.key),
              let r = try? JSONDecoder().decode(RecentCaptures.self, from: data) else { return RecentCaptures() }
        return r
    }

    public func save(_ recents: RecentCaptures) {
        if let data = try? JSONEncoder().encode(recents) { defaults.set(data, forKey: Self.key) }
    }
}
