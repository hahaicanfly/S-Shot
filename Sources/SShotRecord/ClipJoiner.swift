import AVFoundation

/// Joins the segments of a paused recording into one MP4 without re-encoding (F-013 v3).
public enum ClipJoiner {
    public enum Failure: LocalizedError {
        case noSegments, cannotExport
        public var errorDescription: String? {
            switch self {
            case .noSegments: "錄影沒有內容"
            case .cannotExport: "無法合併錄影片段"
            }
        }
    }

    /// Writes `segments` back to back into `destination`. A single segment is just moved there.
    /// The segment files are left to the caller unless moved.
    public static func join(_ segments: [URL], to destination: URL) async throws {
        guard let first = segments.first else { throw Failure.noSegments }
        if segments.count == 1 { return try FileManager.default.moveItem(at: first, to: destination) }

        let composition = AVMutableComposition()
        guard let track = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { throw Failure.cannotExport }
        var cursor = CMTime.zero
        for url in segments {
            let asset = AVURLAsset(url: url)
            guard let source = try await asset.loadTracks(withMediaType: .video).first else { continue }
            let range = try await source.load(.timeRange)
            try track.insertTimeRange(range, of: source, at: cursor)
            cursor = cursor + range.duration
        }
        guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough)
        else { throw Failure.cannotExport }
        try await export.export(to: destination, as: .mp4)
    }
}
