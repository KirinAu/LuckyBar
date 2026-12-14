import AppKit
import SwiftUI

enum GlassStyle: String {
    case regular, softClear, clear

    static let key = "glassStyle"
    static var current: GlassStyle {
        GlassStyle(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .regular
    }
}

/// Borderless floating panel backed by macOS 26/27 `NSGlassEffectView` (Liquid Glass)
/// with automatic top-pinned resizing, click-outside dismissal, and Escape-to-close.
final class LiquidGlassPanelController: NSObject {
    var onClose: (() -> Void)?

    private var panel: GlassPanel?
    private var glassView: NSView?
    private var hostingView: NSHostingView<AnyView>?
    private weak var anchorButton: NSStatusBarButton?
    private var globalClickMonitor: Any?
    private var localKeyMonitor: Any?
    private var defaultsObserver: NSObjectProtocol?

    var isShown: Bool { panel?.isVisible == true }

    override init() {
        super.init()
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.async { self?.applyGlassStyle() }
        }
    }

    deinit {
        if let defaultsObserver { NotificationCenter.default.removeObserver(defaultsObserver) }
    }

    func show<Content: View>(relativeTo button: NSStatusBarButton, content: Content) {
        anchorButton = button
        let panel = self.panel ?? makePanel()
        self.panel = panel

        let wrapped = AnyView(
            GlassContentContainer(
                content: content,
                onHeightChange: { [weak self] height in
                    self?.resizeTo(height: height)
                }
            )
        )
        let host = NSHostingView(rootView: wrapped)
        host.translatesAutoresizingMaskIntoConstraints = true
        host.autoresizingMask = [.width, .height]

        let backdrop = makeGlassBackdrop(wrapping: host)
        panel.contentView = backdrop
        glassView = backdrop
        hostingView = host

        let fitting = host.fittingSize
        let width = max(fitting.width, 310)
        let height = max(fitting.height, 120)
        let frame = targetFrame(for: NSSize(width: width, height: height), relativeTo: button)
        panel.setFrame(frame, display: true)
        backdrop.frame = NSRect(origin: .zero, size: frame.size)
        host.frame = backdrop.bounds

        NSApp.activate(ignoringOtherApps: true)
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.alphaValue = 1
            panel.makeKeyAndOrderFront(nil)
        } else {
            panel.alphaValue = 0
            panel.makeKeyAndOrderFront(nil)
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.14
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1
            }
        }
        installMonitors()
    }

    func close() {
        removeMonitors()
        guard let panel, panel.isVisible else { return }
        panel.orderOut(nil)
        panel.contentView = nil
        glassView = nil
        hostingView = nil
        onClose?()
    }

    private func resizeTo(height: CGFloat) {
        guard let panel, panel.isVisible, height > 40 else { return }
        let roundedHeight = ceil(height)
        guard abs(panel.frame.height - roundedHeight) >= 1 else { return }
        var frame = panel.frame
        let topY = frame.maxY
        frame.size.height = roundedHeight
        frame.origin.y = topY - roundedHeight
        if let screen = panel.screen ?? NSScreen.main {
            let minY = screen.visibleFrame.minY + 8
            if frame.origin.y < minY {
                frame.origin.y = minY
                frame.size.height = max(120, topY - minY)
            }
        }
        panel.setFrame(frame, display: true)
        glassView?.frame = NSRect(origin: .zero, size: frame.size)
        hostingView?.frame = glassView?.bounds ?? NSRect(origin: .zero, size: frame.size)
        panel.invalidateShadow()
    }

    private func targetFrame(for size: NSSize, relativeTo button: NSStatusBarButton) -> NSRect {
        let buttonRect = button.window?.frame ?? .zero
        let screen = button.window?.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var x = (buttonRect.midX - size.width / 2).rounded()
        x = min(max(x, visible.minX + 8), visible.maxX - size.width - 8)
        let topY = (buttonRect.minY > 0 ? buttonRect.minY : visible.maxY) - 6
        let maxHeight = max(160, topY - visible.minY - 8)
        let height = min(size.height, maxHeight)
        return NSRect(x: x, y: topY - height, width: size.width, height: height)
    }

    private func makePanel() -> GlassPanel {
        let panel = GlassPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.transient, .moveToActiveSpace, .ignoresCycle]
        panel.onCancel = { [weak self] in self?.close() }
        return panel
    }

    private func makeGlassBackdrop(wrapping content: NSView) -> NSView {
        let cornerRadius: CGFloat = 22
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = cornerRadius
            if #available(macOS 27.0, *) {
                glass.effectIsInteractive = true
            }
            configure(glass: glass, for: GlassStyle.current)
            glass.contentView = content
            return glass
        }
        let effect = NSVisualEffectView()
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = cornerRadius
        effect.layer?.masksToBounds = true
        effect.addSubview(content)
        return effect
    }

    private func applyGlassStyle() {
        if #available(macOS 26.0, *), let glass = glassView as? NSGlassEffectView {
            configure(glass: glass, for: GlassStyle.current)
        }
    }

    @available(macOS 26.0, *)
    private func configure(glass: NSGlassEffectView, for style: GlassStyle) {
        switch style {
        case .regular:
            // Authentic Control Center Liquid Glass: optical edge refraction + readable blur.
            glass.style = .regular
            glass.tintColor = nil
        case .softClear:
            // Extra watery clear Liquid Glass with an adaptive translucent frost tint for readability.
            glass.style = .clear
            glass.tintColor = NSColor(name: nil) { appearance in
                let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                return isDark
                    ? NSColor(srgbRed: 0.11, green: 0.12, blue: 0.15, alpha: 0.52)
                    : NSColor(srgbRed: 0.96, green: 0.97, blue: 0.99, alpha: 0.56)
            }
        case .clear:
            glass.style = .clear
            glass.tintColor = nil
        }
    }

    private func installMonitors() {
        removeMonitors()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            guard let self else { return }
            let mouse = NSEvent.mouseLocation
            if let iconFrame = self.anchorButton?.window?.frame, iconFrame.contains(mouse) { return }
            if let panelFrame = self.panel?.frame, panelFrame.contains(mouse) { return }
            self.close()
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { // Escape
                self?.close()
                return nil
            }
            return event
        }
    }

    private func removeMonitors() {
        if let globalClickMonitor { NSEvent.removeMonitor(globalClickMonitor) }
        globalClickMonitor = nil
        if let localKeyMonitor { NSEvent.removeMonitor(localKeyMonitor) }
        localKeyMonitor = nil
    }
}

private final class GlassPanel: NSPanel {
    var onCancel: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}

private struct GlassContentContainer<Content: View>: View {
    let content: Content
    let onHeightChange: (CGFloat) -> Void

    var body: some View {
        content
            .background(
                GeometryReader { geo in
                    Color.clear
                        .onAppear { onHeightChange(geo.size.height) }
                        .onChange(of: geo.size.height) { newHeight in
                            onHeightChange(newHeight)
                        }
                }
            )
            .overlay {
                if #unavailable(macOS 26.0) {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.62),
                                    Color.white.opacity(0.14),
                                    Color.white.opacity(0.32)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.75
                        )
                        .allowsHitTesting(false)
                }
            }
    }
}
