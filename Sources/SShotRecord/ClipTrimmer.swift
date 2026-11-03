import AVFoundation
import SShotRecordCore

/// Exports only the trim range of a recording as MP4 (F-020 FR-65). The clip is re-encoded when cut so
/// the first frame is exactly the picture at the start point (DEC-5); a full range is a plain copy.
public enum ClipTrimmer {
    public enum Failure: LocalizedError {
        case noVideo, cannotExport
        public var errorDescription: String? {
            switch self {
            case .noVideo: L10n.tr("error.gif.noVideo")
            case .cannotExport: L10n.tr("error.trim.cannotExport")
            }
        }
    }

    /// Writes the range of `source` to `destination` through a staging file; `destination` is never replaced
    /// and a failure or cancel leaves nothing behind (FR-66).
    public static func trim(_ source: URL, range: TrimRange, to destination: URL) async throws {
        let staged = AtomicFileWriter.stagingURL(in: destination.deletingLastPathComponent(), fileExtension: "mp4")
        do {
            let asset = AVURLAsset(url: source)
            let duration = try await asset.load(.duration).seconds
            guard try await !asset.loadTracks(withMediaType: .video).isEmpty, duration > 0 else { throw Failure.noVideo }
            // Re-fitted to the real clip so a range made for another length cannot overrun it.
            let cut = TrimRange(duration: duration, start: range.start, end: range.end)
            if cut.isFull {
                try FileManager.default.copyItem(at: source, to: staged)
            } else {
                guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality)
                else { throw Failure.cannotExport }
                export.timeRange = CMTimeRange(start: CMTime(seconds: cut.start, preferredTimescale: 600),
                                               duration: CMTime(seconds: cut.length, preferredTimescale: 600))
                try await export.export(to: staged, as: .mp4)
            }
            try Task.checkCancellation()
            try AtomicFileWriter.commit(staged: staged, to: destination)
        } catch {
            try? FileManager.default.removeItem(at: staged)
            throw error
        }
    }
}
