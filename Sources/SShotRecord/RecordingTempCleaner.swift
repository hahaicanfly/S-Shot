import Foundation
import SShotRecordCore

/// Deletes stale recording temporary files left behind by a crash (F-020 FR-67). What may go is decided by
/// `StaleTempSelector`; this only lists the given folders (not recursively) and removes what it selected.
public enum RecordingTempCleaner {
    /// Returns the files that were deleted. A folder that cannot be listed, or a file that cannot be removed,
    /// is skipped without affecting the others.
    @discardableResult
    public static func run(scanning targets: [(directory: URL, kind: TempDirectoryKind)], now: Date = Date(),
                           minAge: TimeInterval = StaleTempSelector.defaultMinAge) -> [URL] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey]
        var deleted: [URL] = []
        for (directory, kind) in targets {
            guard let urls = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys) else { continue }
            let entries = urls.compactMap { url -> TempEntry? in
                guard let values = try? url.resourceValues(forKeys: Set(keys)), let modified = values.contentModificationDate else { return nil }
                return TempEntry(name: url.lastPathComponent, isRegularFile: values.isRegularFile ?? false,
                                 isSymbolicLink: values.isSymbolicLink ?? false, modified: modified)
            }
            for name in StaleTempSelector.select(entries: entries, kind: kind, now: now, minAge: minAge) {
                let url = directory.appendingPathComponent(name)
                if (try? FileManager.default.removeItem(at: url)) != nil { deleted.append(url) }
            }
        }
        return deleted
    }
}
