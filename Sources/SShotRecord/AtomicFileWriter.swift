import Foundation
import SShotRecordCore

/// Writes an export under a staging name and renames it into place only when it is complete, so a
/// failure or cancel never leaves a half-written file and never touches an existing one (F-020 FR-66).
public enum AtomicFileWriter {
    public enum Failure: LocalizedError, Equatable {
        case nameTaken
        public var errorDescription: String? {
            switch self {
            case .nameTaken: L10n.tr("error.save.nameTaken")
            }
        }
    }

    /// How many names are tried when the chosen one is taken by the time of the rename.
    public static let maxNameAttempts = 20

    /// A fresh staging file in `folder`: the hidden `.S-Shot-<UUID>.partial` in a user folder (same volume as
    /// the destination, so the final rename is atomic), or `S-Shot-<UUID>.<ext>` in the system temporary
    /// directory. Both are names the launch cleanup recognises (FR-67).
    public static func stagingURL(in folder: URL, fileExtension: String) -> URL {
        let temp = FileManager.default.temporaryDirectory.standardizedFileURL.resolvingSymlinksInPath()
        let isTemp = folder.standardizedFileURL.resolvingSymlinksInPath() == temp
        let name = isTemp ? TempFileName.appTemp(fileExtension: fileExtension) : TempFileName.partial()
        return folder.appendingPathComponent(name)
    }

    /// Renames `staged` to `destination`, failing (and changing nothing) if `destination` exists.
    public static func commit(staged: URL, to destination: URL) throws {
        let result = staged.withUnsafeFileSystemRepresentation { from in
            destination.withUnsafeFileSystemRepresentation { to in
                guard let from, let to else { return EINVAL }
                return renamex_np(from, to, UInt32(RENAME_EXCL)) == 0 ? 0 : errno
            }
        }
        guard result == 0 else { throw CocoaError(.fileWriteUnknown, userInfo: [NSUnderlyingErrorKey: POSIXError(POSIXErrorCode(rawValue: result) ?? .EIO)]) }
    }

    /// Runs `produce` on a staging file in `folder`, then places it under the name `fileName` picks from the
    /// names already in the folder. A taken name is picked again (up to `maxNameAttempts`).
    @discardableResult
    public static func write(inFolder folder: URL, fileExtension: String = "tmp",
                             fileName: (Set<String>) -> String, produce: (URL) throws -> Void) throws -> URL {
        let staged = stagingURL(in: folder, fileExtension: fileExtension)
        do {
            try produce(staged)
            return try place(staged: staged, inFolder: folder, fileName: fileName)
        } catch {
            try? FileManager.default.removeItem(at: staged)
            throw error
        }
    }

    /// Async variant for exports; a cancelled `produce` leaves no staging file either.
    @discardableResult
    public static func write(inFolder folder: URL, fileExtension: String = "tmp",
                             fileName: (Set<String>) -> String, produce: (URL) async throws -> Void) async throws -> URL {
        let staged = stagingURL(in: folder, fileExtension: fileExtension)
        do {
            try await produce(staged)
            try Task.checkCancellation()
            return try place(staged: staged, inFolder: folder, fileName: fileName)
        } catch {
            try? FileManager.default.removeItem(at: staged)
            throw error
        }
    }

    private static func place(staged: URL, inFolder folder: URL, fileName: (Set<String>) -> String) throws -> URL {
        for _ in 0..<maxNameAttempts {
            let existing = Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            let destination = folder.appendingPathComponent(fileName(existing))
            do {
                try commit(staged: staged, to: destination)
                return destination
            } catch let error as CocoaError where (error.userInfo[NSUnderlyingErrorKey] as? POSIXError)?.code == .EEXIST {
                continue
            }
        }
        throw Failure.nameTaken
    }
}
