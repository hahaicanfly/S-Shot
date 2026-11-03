import Foundation

/// Names of the temporary files S-Shot creates for recordings (F-020 FR-66, FR-67).
/// One place builds them and `StaleTempSelector` recognises exactly these.
public enum TempFileName {
    /// `S-Shot-<UUID>.mp4|gif` in the system temporary directory.
    public static func appTemp(uuid: UUID = UUID(), fileExtension: String) -> String {
        "S-Shot-\(uuid.uuidString).\(fileExtension)"
    }

    /// `.S-Shot-<UUID>.partial`, the hidden staging file next to an export's destination.
    public static func partial(uuid: UUID = UUID()) -> String { ".S-Shot-\(uuid.uuidString).partial" }
}

/// Which directory is being cleaned; each accepts only its own names.
public enum TempDirectoryKind: Sendable {
    /// The system temporary directory: `S-Shot-<UUID>.mp4` / `.gif`.
    case appTemp
    /// The user's save folder: only `.S-Shot-<UUID>.partial`.
    case saveFolder
}

public struct TempEntry: Equatable, Sendable {
    public let name: String
    public let isRegularFile: Bool
    public let isSymbolicLink: Bool
    public let modified: Date

    public init(name: String, isRegularFile: Bool, isSymbolicLink: Bool, modified: Date) {
        self.name = name
        self.isRegularFile = isRegularFile
        self.isSymbolicLink = isSymbolicLink
        self.modified = modified
    }
}

public enum StaleTempSelector {
    /// Launch cleanup keeps files younger than this (DEC-7).
    public static let defaultMinAge: TimeInterval = 3600

    /// The names that are safe to delete: a regular file (not a link, not a folder), named exactly like
    /// one of S-Shot's temporary files for this directory kind, and at least `minAge` old. Anything else is
    /// never selected.
    public static func select(entries: [TempEntry], kind: TempDirectoryKind, now: Date,
                              minAge: TimeInterval = defaultMinAge) -> [String] {
        entries.filter { entry in
            entry.isRegularFile && !entry.isSymbolicLink
                && now.timeIntervalSince(entry.modified) >= minAge
                && matches(entry.name, kind)
        }.map(\.name)
    }

    private static func matches(_ name: String, _ kind: TempDirectoryKind) -> Bool {
        switch kind {
        case .appTemp:
            for ext in [".mp4", ".gif"] where name.hasSuffix(ext) {
                return isUUID(String(name.dropLast(ext.count)), prefix: "S-Shot-")
            }
            return false
        case .saveFolder:
            guard name.hasSuffix(".partial") else { return false }
            return isUUID(String(name.dropLast(".partial".count)), prefix: ".S-Shot-")
        }
    }

    /// `prefix` followed by an upper-case UUID, as `UUID().uuidString` writes it.
    private static func isUUID(_ text: String, prefix: String) -> Bool {
        guard text.hasPrefix(prefix) else { return false }
        let id = String(text.dropFirst(prefix.count))
        let groups = id.split(separator: "-", omittingEmptySubsequences: false)
        guard groups.map(\.count) == [8, 4, 4, 4, 12] else { return false }
        return id.allSatisfy { $0 == "-" || ("0"..."9").contains($0) || ("A"..."F").contains($0) }
    }
}
