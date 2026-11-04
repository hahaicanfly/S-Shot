import AppKit
import ScreenCaptureKit
import SShotCore

/// Takes frames of one scroll capture and stitches them as they arrive (F-021 FR-70 / FR-71).
///
/// DEC-4 B (step 2 probe): a stream's frames differ from a screenshot by one level in about 6% of the
/// pixels, so every frame is a full-display `SCScreenshotManager` capture cropped exactly as a region
/// screenshot is (`RegionComposer`). Finishing without scrolling therefore gives the region screenshot.
/// Frames are taken one after another, at most every `ScrollCaptureLimits.frameInterval` (DEC-5), so a
/// slow frame never piles up behind others. S-Shot's own windows and the pointer are left out.
actor ScrollFrameSource {
    enum Failure: LocalizedError {
        case displayNotFound, permissionRevoked, unreadableFrame, outOfMemory
        var errorDescription: String? {
            switch self {
            case .displayNotFound: L10n.tr("error.scroll.displayNotFound")
            case .permissionRevoked: L10n.tr("error.scroll.permission")
            case .unreadableFrame, .outOfMemory: L10n.tr("error.scroll.frame")
            }
        }
    }

    struct Progress: Sendable {
        /// Rows stitched so far.
        let height: Int
        /// The last frame could not be placed (FR-71: scroll back a little).
        let lost: Bool
    }

    enum Ending: Sendable { case stopped, reachedLimit }

    private let target: ScrollTarget
    private let display: DisplayInfo
    private var stitcher: ScrollStitcher?
    private var stopRequested = false

    init(target: ScrollTarget, display: DisplayInfo) {
        self.target = target
        self.display = display
    }

    /// Show S-Shot's frame and panel before calling this. Runs until `stop()`, cancellation, the height
    /// limit, or a failure; `progress` is told after every frame.
    func run(progress: @escaping @MainActor @Sendable (Progress) -> Void) async throws -> Ending {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let scDisplay = content.displays.first(where: { $0.displayID == target.displayID }) else {
            throw Failure.displayNotFound
        }
        // All of S-Shot (frame, panel, cards, HUD, pinned images), as the recorder does.
        let pid = ProcessInfo.processInfo.processIdentifier
        let filter = if let me = content.applications.first(where: { $0.processID == pid }) {
            SCContentFilter(display: scDisplay, excludingApplications: [me], exceptingWindows: [])
        } else {
            SCContentFilter(display: scDisplay, excludingWindows: content.windows.filter { $0.owningApplication?.processID == pid })
        }
        let size = SelectionGeometry.pixelSize(for: CGSize(width: scDisplay.width, height: scDisplay.height), scale: display.scale)
        let config = SCStreamConfiguration()
        config.width = size.width
        config.height = size.height
        config.showsCursor = false

        // At least one frame even when Done came before it (FR-72: no scrolling gives the region screenshot).
        while !Task.isCancelled, stitcher == nil || !stopRequested {
            let started = ContinuousClock.now
            guard CGPreflightScreenCaptureAccess() else { throw Failure.permissionRevoked }
            let shot: CGImage
            do {
                shot = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            } catch {
                throw CGPreflightScreenCaptureAccess() ? error : Failure.permissionRevoked
            }
            guard !Task.isCancelled else { break }
            // A frame taken when Done was pressed is still added: it shows what the user saw last.
            guard let composed = RegionComposer.compose(target.rect, displays: [display], images: [display.id: shot]),
                  let frame = ScrollFrame(image: composed.image, scale: target.scale) else { throw Failure.unreadableFrame }
            if let stitcher {
                let outcome = stitcher.add(frame)
                await progress(Progress(height: stitcher.height, lost: outcome == .lost))
                if outcome == .reachedLimit { return .reachedLimit }
            } else {
                guard let first = ScrollStitcher(first: frame, maxHeight: ScrollCaptureLimits.maxHeight) else {
                    throw Failure.outOfMemory
                }
                stitcher = first
                await progress(Progress(height: first.height, lost: false))
                if first.isFull { return .reachedLimit }
            }
            let elapsed = ContinuousClock.now - started
            if elapsed < ScrollCaptureLimits.frameInterval {
                try? await Task.sleep(for: ScrollCaptureLimits.frameInterval - elapsed)
            }
        }
        return .stopped
    }

    func stop() { stopRequested = true }

    /// The long image so far, at the display's scale; nil before the first frame. Call once, after `run`.
    func makeImage() -> CapturedImage? {
        defer { stitcher = nil }
        return stitcher?.makeImage().map { CapturedImage(image: $0, scale: target.scale) }
    }
}
