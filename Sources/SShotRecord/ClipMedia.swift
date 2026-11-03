import AVFoundation
import ImageIO
import UniformTypeIdentifiers
import SShotRecordCore

/// Reads what a preview card needs from a finished recording.
public enum ClipMedia {
    public struct Info: Sendable {
        public let duration: Double
        public let pixelWidth: Int
        public let pixelHeight: Int
        /// First frame, downscaled for the card.
        public let thumbnail: CGImage
    }

    public static func info(of url: URL, thumbnailMaxPixels: CGFloat = 400) async throws -> Info {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw GIFExporter.Failure.noVideo }
        let size = try await track.load(.naturalSize)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: thumbnailMaxPixels, height: thumbnailMaxPixels)
        let thumbnail = try await generator.image(at: .zero).image
        return Info(duration: duration, pixelWidth: Int(size.width), pixelHeight: Int(size.height), thumbnail: thumbnail)
    }
}

/// Turns a recording into a looping GIF at 1x (DEC-5), off the main thread.
public enum GIFExporter {
    public enum Failure: LocalizedError {
        case noVideo, cannotCreateFile, cannotFinish
        public var errorDescription: String? {
            switch self {
            case .noVideo: L10n.tr("error.gif.noVideo")
            case .cannotCreateFile: L10n.tr("error.gif.cannotCreateFile")
            case .cannotFinish: L10n.tr("error.gif.cannotFinish")
            }
        }
    }

    /// Writes to a staging file next to `destination` and renames it into place only when complete, so a
    /// cancel or failure leaves nothing behind and an existing `destination` is never replaced (FR-66).
    /// `scale` divides the recorded pixels (`GIFScale.divisor`); `loops` false writes no loop count, so it
    /// plays once. `progress` gets 0…1 from the exporting task.
    public static func export(_ source: URL, to destination: URL, rate: GIFFrameRate, scale: CGFloat,
                              loops: Bool = true, progress: @escaping @Sendable (Double) -> Void) async throws {
        let staged = AtomicFileWriter.stagingURL(in: destination.deletingLastPathComponent(), fileExtension: "gif")
        do {
            try await render(source, to: staged, rate: rate, scale: scale, loops: loops, progress: progress)
            try AtomicFileWriter.commit(staged: staged, to: destination)
        } catch {
            try? FileManager.default.removeItem(at: staged)
            throw error
        }
    }

    /// Writes the GIF straight to `file`; the caller owns staging (see `AtomicFileWriter.write`).
    public static func render(_ source: URL, to file: URL, rate: GIFFrameRate, scale: CGFloat,
                              loops: Bool = true, progress: @escaping @Sendable (Double) -> Void) async throws {
        let asset = AVURLAsset(url: source)
        let duration = try await asset.load(.duration).seconds
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw Failure.noVideo }
        let natural = try await track.load(.naturalSize)
        let size = GIFSchedule.outputSize(pixelWidth: Int(natural.width), pixelHeight: Int(natural.height), scale: scale)
        let times = GIFSchedule.frameTimes(duration: duration, rate: rate)
        guard !times.isEmpty else { throw Failure.noVideo }

        guard let gif = CGImageDestinationCreateWithURL(file as CFURL, UTType.gif.identifier as CFString, times.count, nil)
        else { throw Failure.cannotCreateFile }
        if loops {
            CGImageDestinationSetProperties(gif, [
                kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0],
            ] as CFDictionary)
        }
        let frame = [
            kCGImagePropertyGIFDictionary as String: [
                kCGImagePropertyGIFDelayTime as String: rate.delay,
                kCGImagePropertyGIFUnclampedDelayTime as String: rate.delay,
            ],
        ] as CFDictionary

        // One sequential decode. Screen recordings have a variable frame rate (a new frame only when the
        // screen changes), so each GIF frame is the last video frame at or before its time — what was on
        // screen then. Seeking per time with AVAssetImageGenerator failed to decode at 50 fps.
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        ])
        output.alwaysCopiesSampleData = false
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? Failure.cannotFinish }
        defer { reader.cancelReading() }

        var written = 0
        var latest: CMSampleBuffer?
        func emit(until limit: Double) throws {
            while written < times.count, times[written] < limit, let latest {
                try Task.checkCancellation()
                guard let pixels = latest.imageBuffer, let image = scaled(pixels, to: size) else { throw Failure.cannotFinish }
                CGImageDestinationAddImage(gif, image, frame)
                written += 1
                progress(Double(written) / Double(times.count))
            }
        }
        while written < times.count, let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard sample.imageBuffer != nil else { continue }
            // Small slack so float rounding never assigns a time to the frame before it.
            try emit(until: sample.presentationTimeStamp.seconds - 1e-4)
            latest = sample
        }
        if reader.status == .failed { throw reader.error ?? Failure.cannotFinish }
        try emit(until: .infinity)
        try Task.checkCancellation()
        guard written == times.count, CGImageDestinationFinalize(gif) else { throw Failure.cannotFinish }
    }

    private static func scaled(_ pixels: CVPixelBuffer, to size: (width: Int, height: Int)) -> CGImage? {
        CVPixelBufferLockBaseAddress(pixels, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bgra = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let full = CGContext(data: CVPixelBufferGetBaseAddress(pixels),
                                   width: CVPixelBufferGetWidth(pixels), height: CVPixelBufferGetHeight(pixels),
                                   bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pixels),
                                   space: space, bitmapInfo: bgra)?.makeImage(),
              let out = CGContext(data: nil, width: size.width, height: size.height, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: space, bitmapInfo: bgra)
        else { return nil }
        // Drawn before the buffer is unlocked, so the decoder can reuse it afterwards.
        out.interpolationQuality = .high
        out.draw(full, in: CGRect(x: 0, y: 0, width: size.width, height: size.height))
        return out.makeImage()
    }
}
