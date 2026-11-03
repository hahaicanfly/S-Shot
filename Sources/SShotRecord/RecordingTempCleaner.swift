import Foundation
import os
import SShotRecordCore

private let log = Logger(subsystem: "S-Shot", category: "RecordingTempCleaner")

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
            let urls: [URL]
            do {
                urls = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys)
            } catch {
                // A folder that does not exist (yet) is normal; anything else is worth a line. Names only, no contents.
                if (error as? CocoaError)?.code != .fileReadNoSuchFile {
                    log.error("cannot list \(directory.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
                }
                continue
            }
            let entries = urls.compactMap { url -> TempEntry? in
                guard let values = try? url.resourceValues(forKeys: Set(keys)), let modified = values.contentModificationDate else {
                    log.error("cannot read attributes of \(url.lastPathComponent, privacy: .public)")
                    return nil
                }
                return TempEntry(name: url.lastPathComponent, isRegularFile: values.isRegularFile ?? false,
                                 isSymbolicLink: values.isSymbolicLink ?? false, modified: modified)
            }
            for name in StaleTempSelector.select(entries: entries, kind: kind, now: now, minAge: minAge) {
                let url = directory.appendingPathComponent(name)
                do {
                    try FileManager.default.removeItem(at: url)
                    deleted.append(url)
                } catch {
                    log.error("cannot delete \(name, privacy: .public): \(error.localizedDescription, privacy: .public)")
                }
            }
        }
        return deleted
    }
}
