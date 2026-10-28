import AppKit
import ImageIO
import SShotCore

/// Small non-activating toast near the top of the active screen (FR-6, FR-10).
/// What it shows comes from `HUDContent` (SShotCore); this is the presentation.
@MainActor
final class HUD {
    static let shared = HUD()
    private var panel: NSPanel?
    /// A panel still fading out, removed at once if another toast replaces it.
    private var fading: NSPanel?
    private var hideTask: Task<Void, Never>?
    private var action: (() -> Void)?

    func show(_ message: String, kind: HUDKind = .info, actionTitle: String? = nil, duration: Duration = .seconds(3),
              action: (() -> Void)? = nil) {
        show(HUDContent(kind: kind, message: message), actionTitle: actionTitle, duration: duration, action: action)
    }

    func show(_ content: HUDContent, actionTitle: String? = nil, duration: Duration = .seconds(3), action: (() -> Void)? = nil) {
        hide(animated: false)
        fading?.orderOut(nil)
        fading = nil
        self.action = action
        var views: [NSView] = [icon(content.kind)]
        if let url = content.thumbnailURL { views.append(thumbnail(of: url)) }
        let label = NSTextField(labelWithString: content.message)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        if let detail = content.detail {
            let detailLabel = NSTextField(labelWithString: detail)
            detailLabel.font = .systemFont(ofSize: 11)
            detailLabel.textColor = .secondaryLabelColor
            detailLabel.lineBreakMode = .byTruncatingMiddle
            detailLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 260).isActive = true
            let texts = NSStackView(views: [label, detailLabel])
            texts.orientation = .vertical
            texts.alignment = .leading
            texts.spacing = 2
            views.append(texts)
        } else {
            views.append(label)
        }
        if let actionTitle {
            let button = NSButton(title: actionTitle, target: self, action: #selector(runAction))
            button.bezelStyle = .rounded
            views.append(button)
        }
        let stack = NSStackView(views: views)
        stack.spacing = Theme.Spacing.s
        stack.edgeInsets = NSEdgeInsets(top: Theme.Spacing.m, left: Theme.Spacing.l, bottom: Theme.Spacing.m, right: Theme.Spacing.m)
        let effect = NSVisualEffectView()
        effect.material = .hudWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = Theme.panelRadius
        effect.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            stack.topAnchor.constraint(equalTo: effect.topAnchor),
            stack.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
        ])
        let size = stack.fittingSize
        let screen = SCKEngine.screenUnderMouse().visibleFrame
        let frame = CGRect(x: screen.midX - size.width / 2, y: screen.maxY - size.height - 24, width: size.width, height: size.height)
        let p = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .transient]
        p.contentView = effect
        p.alphaValue = 0
        p.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = Self.fade
            p.animator().alphaValue = 1
        }
        panel = p
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.hide()
        }
    }

    func hide(animated: Bool = true) {
        hideTask?.cancel()
        hideTask = nil
        action = nil
        guard let p = panel else { return }
        panel = nil
        guard animated else { return p.orderOut(nil) }
        fading = p
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = Self.fade
            p.animator().alphaValue = 0
        }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.fade))
            p.orderOut(nil)
            if self?.fading === p { self?.fading = nil }
        }
    }

    private static let fade: TimeInterval = 0.2

    private func icon(_ kind: HUDKind) -> NSImageView {
        let view = NSImageView()
        view.image = NSImage(systemSymbolName: kind.symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 18, weight: .medium))
        view.contentTintColor = switch kind {
        case .success: .systemGreen
        case .failure: .systemRed
        case .info: .secondaryLabelColor
        }
        return view
    }

    /// 40 pt preview of a saved file, decoded off the main thread at thumbnail size.
    private func thumbnail(of url: URL) -> NSImageView {
        let view = NSImageView()
        Task { [weak view] in
            let image = await Task.detached(priority: .userInitiated) { Self.thumbnailImage(url, maxPixels: 120) }.value
            if let image { view?.image = NSImage(cgImage: image, size: .zero) }
        }
        view.imageScaling = .scaleProportionallyUpOrDown
        view.wantsLayer = true
        view.layer?.cornerRadius = 4
        view.layer?.masksToBounds = true
        view.widthAnchor.constraint(equalToConstant: 40).isActive = true
        view.heightAnchor.constraint(equalToConstant: 40).isActive = true
        return view
    }

    nonisolated private static func thumbnailImage(_ url: URL, maxPixels: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: maxPixels]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    @objc private func runAction() {
        let action = self.action
        hide()
        action?()
    }
}
