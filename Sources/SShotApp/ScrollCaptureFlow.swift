import AppKit
import SShotCore
import SShotRecord
import SShotRecordCore

/// Scroll capture (F-021 phase 1): hotkey / menu → live region overlay → frame outside the region and a
/// control panel → the user scrolls → frames are stitched → the long image goes out like a screenshot
/// (FR-73). Every way out (Done, the hotkey again, the height limit, Cancel / Esc, a failure, revoked
/// permission) goes through `end(_:image:)`, which also tells the hotkey book through `onPhaseChange`.
@MainActor
final class ScrollCaptureController {
    /// The finished long image, handed to the same output as a screenshot.
    var onCaptured: ((CapturedImage) -> Void)?
    var onPermissionDenied: (() -> Void)?
    /// After every phase change; the hotkey book registers Esc only while capturing (DEC-2).
    var onPhaseChange: ((ScrollCapturePhase) -> Void)?

    private var session = ScrollCaptureSession()
    private let indicator = RecordingIndicator()
    private let panel = ScrollCapturePanel()
    private var source: ScrollFrameSource?
    private var run: Task<Void, Never>?
    /// Bumped by every end, so a late result from an earlier capture is ignored.
    private var generation = 0

    init() {
        panel.onDone = { [weak self] in self?.finish() }
        panel.onCancel = { [weak self] in self?.cancel() }
    }

    /// Selecting, capturing or finishing: screenshots and recording do not start (FR-69).
    var isBusy: Bool { session.isBusy }
    var phase: ScrollCapturePhase { session.phase }

    /// The hotkey or the menu item. `othersBusy`: a screenshot overlay is up or a recording is on.
    func toggle(othersBusy: Bool) {
        switch session.toggle(othersBusy: othersBusy) {
        case .beginSelection:
            changed()
            select()
        case .finish: finish()
        case .none: break
        }
    }

    /// Esc or the panel's Cancel: nothing is output (FR-72).
    func cancel() {
        guard session.phase == .capturing else { return }
        end(.cancelled)
    }

    private func select() {
        guard CGPreflightScreenCaptureAccess() else {
            end(.failed)
            onPermissionDenied?()
            return
        }
        let generation = self.generation
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(200)) // menu dismissal, as for screenshots
            let displays = SCKEngine.displays()
            // An empty `frozen` map keeps the overlay on the live screen; no presets or snapping (FR-70).
            let result = await OverlayController.run(mode: .region, displays: displays)
            guard generation == self.generation else { return }
            guard case .region(let rect) = result else { return end(.cancelled) }
            guard let target = ScrollRegion.target(for: rect, in: displays),
                  let display = displays.first(where: { $0.id == target.displayID }) else { return end(.cancelled) }
            guard ScrollRegion.isLargeEnough(target) else {
                HUD.shared.show(L10n.tr("hud.scroll.tooSmall", ScrollRegion.minimumPixelWidth, ScrollRegion.minimumPixelHeight),
                                kind: .failure)
                return end(.cancelled)
            }
            guard session.selectionEnded(selected: true) else { return }
            begin(target, display)
        }
    }

    private func begin(_ target: ScrollTarget, _ display: DisplayInfo) {
        // Shown before the first frame, so they already exist when S-Shot's windows are left out.
        indicator.show(around: target.rect)
        let screen = NSScreen.screens.first { SCKEngine.displayID(of: $0) == target.displayID }
        let visible = screen.flatMap { ScreenSpace.topLeft($0.visibleFrame) } ?? target.rect
        panel.update(height: target.pixelHeight, lost: false)
        panel.show(at: RecordingControlsLayout.frame(barSize: ScrollCapturePanel.size, region: target.rect, visible: visible))
        changed()
        let source = ScrollFrameSource(target: target, display: display)
        self.source = source
        let generation = self.generation
        run = Task { @MainActor [weak self] in
            do {
                let ending = try await source.run { [weak self] progress in
                    guard let self, self.generation == generation else { return }
                    self.panel.update(height: progress.height, lost: progress.lost)
                }
                self?.sourceEnded(ending, generation: generation)
            } catch {
                self?.sourceFailed(error, generation: generation)
            }
        }
    }

    /// Done, or the hotkey pressed again (FR-70).
    private func finish() {
        guard let source, session.beginFinishing() else { return }
        changed()
        let generation = self.generation
        let run = self.run
        Task { @MainActor in
            await source.stop()
            await run?.value
            guard generation == self.generation else { return } // failed or cancelled meanwhile
            deliver(await source.makeImage(), as: .completed)
        }
    }

    private func sourceEnded(_ ending: ScrollFrameSource.Ending, generation: Int) {
        guard generation == self.generation, ending == .reachedLimit, let source, session.beginFinishing() else { return }
        changed()
        Task { @MainActor in
            let image = await source.makeImage()
            guard generation == self.generation else { return }
            HUD.shared.show(L10n.tr("hud.scroll.reachedLimit", ScrollCaptureLimits.maxHeight), kind: .info, duration: .seconds(5))
            deliver(image, as: .reachedLimit)
        }
    }

    private func sourceFailed(_ error: any Error, generation: Int) {
        guard generation == self.generation, session.isBusy else { return }
        let revoked = (error as? ScrollFrameSource.Failure) == .permissionRevoked
        HUD.shared.show(L10n.tr("error.scroll.failed", error.localizedDescription), kind: .failure, duration: .seconds(6))
        end(revoked ? .permissionRevoked : .failed)
    }

    private func deliver(_ image: CapturedImage?, as reason: ScrollCaptureEnd) {
        guard let image else {
            HUD.shared.show(L10n.tr("error.scroll.failed", L10n.tr("error.scroll.frame")), kind: .failure)
            return end(.failed)
        }
        end(reason, image: image)
    }

    /// The one way out of a scroll capture: hides the frame and panel, stops taking frames, returns the
    /// session to idle (so Esc is released) and outputs the image only when finished.
    private func end(_ reason: ScrollCaptureEnd, image: CapturedImage? = nil) {
        generation += 1
        indicator.hide()
        panel.hide()
        if let source { Task { await source.stop() } }
        run?.cancel()
        run = nil
        source = nil
        session.end(reason)
        changed()
        if let image, reason == .completed || reason == .reachedLimit { onCaptured?(image) }
    }

    private func changed() { onPhaseChange?(session.phase) }
}
