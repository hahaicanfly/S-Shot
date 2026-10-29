import AVFoundation

/// Joins the segments of a paused recording into one MP4 without re-encoding (F-013 v3).
public enum ClipJoiner {
    public enum Failure: LocalizedError {
        case noSegments, cannotExport
        public var errorDescription: String? {
            switch self {
            case .noSegments: L10n.tr("error.join.noSegments")
            case .cannotExport: L10n.tr("error.join.cannotExport")
            }
        }
    }

    /// Writes the readable `segments` back to back into `destination`; unreadable ones (a segment cut
    /// short) are skipped so they never cost the good ones (review v3 Blocker). A single readable
    /// segment is just moved there. The segment files are left to the caller unless moved.
    public static func join(_ segments: [URL], to destination: URL) async throws {
        let parts = await readableParts(segments)
        guard let first = parts.first else { throw Failure.noSegments }
        if parts.count == 1 { return try FileManager.default.moveItem(at: first.url, to: destination) }

        let composition = AVMutableComposition()
        guard let track = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { throw Failure.cannotExport }
        var cursor = CMTime.zero
        for part in parts {
            try track.insertTimeRange(part.range, of: part.track, at: cursor)
            cursor = cursor + part.range.duration
        }
        guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough)
        else { throw Failure.cannotExport }
        try await export.export(to: destination, as: .mp4)
    }

    /// The segments that hold a readable, non-empty video track, in order.
    public static func readableSegments(_ segments: [URL]) async -> [URL] {
        await readableParts(segments).map(\.url)
    }

    /// Keeps each asset alive with its track: a track whose asset is gone fails the export (-12780).
    private static func readableParts(_ segments: [URL])
        async -> [(url: URL, asset: AVURLAsset, track: AVAssetTrack, range: CMTimeRange)] {
        var parts: [(url: URL, asset: AVURLAsset, track: AVAssetTrack, range: CMTimeRange)] = []
        for url in segments where FileManager.default.fileExists(atPath: url.path) {
            let asset = AVURLAsset(url: url)
            guard let track = try? await asset.loadTracks(withMediaType: .video).first,
                  let range = try? await track.load(.timeRange), range.duration > .zero else { continue }
            parts.append((url, asset, track, range))
        }
        return parts
    }
}
