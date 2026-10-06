import AppKit

/// Small non-activating toast near the top of the active screen (FR-6, FR-10).
/// Pure presentation — there is no logic here to move into SShotCore.
@MainActor
final class HUD {
    static let shared = HUD()
    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?
    private var action: (() -> Void)?

    func show(_ message: String, actionTitle: String? = nil, duration: Duration = .seconds(3), action: (() -> Void)? = nil) {
        hide()
        self.action = action
        let label = NSTextField(labelWithString: message)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        var views: [NSView] = [label]
        if let actionTitle {
            let button = NSButton(title: actionTitle, target: self, action: #selector(runAction))
            button.bezelStyle = .rounded
            views.append(button)
        }
        let stack = NSStackView(views: views)
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 10, left: 16, bottom: 10, right: 12)
        let effect = NSVisualEffectView()
        effect.material = .hudWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 10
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
        p.orderFrontRegardless()
        panel = p
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.hide()
        }
    }

    func hide() {
        hideTask?.cancel()
        hideTask = nil
        panel?.orderOut(nil)
        panel = nil
        action = nil
    }

    @objc private func runAction() {
        let action = self.action
        hide()
        action?()
    }
}
