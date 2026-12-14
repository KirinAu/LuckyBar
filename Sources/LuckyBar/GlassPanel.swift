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

    /// Generous transparent outer margin so `NSGlassEffectView`'s natural Gaussian elevation
    /// shadow fades completely to zero alpha without being clipped into a visible box.
    private static let shadowInsets = NSEdgeInsets(top: 20, left: 44, bottom: 52, right: 44)
    private static let cornerRadius: CGFloat = 22

    private var panel: GlassPanel?
    private var wrapperView: GlassWrapperView?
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
                    self?.resizeTo(contentHeight: height)
                }
            )
        )
        let host = NSHostingView(rootView: wrapped)
        host.translatesAutoresizingMaskIntoConstraints = true
        host.autoresizingMask = [.width, .height]

        let backdrop = makeGlassBackdrop(wrapping: host)
        let wrapper = GlassWrapperView(glassView: backdrop)

        panel.contentView = wrapper
        wrapperView = wrapper
        glassView = backdrop
        hostingView = host

        let fitting = host.fittingSize
        let contentSize = NSSize(width: max(fitting.width, 310), height: max(fitting.height, 120))
        let frame = targetWindowFrame(for: contentSize, relativeTo: button)
        panel.setFrame(frame, display: true)
        layoutViews(in: frame.size)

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
        wrapperView = nil
        glassView = nil
        hostingView = nil
        onClose?()
    }

    private func layoutViews(in windowSize: NSSize) {
        let m = Self.shadowInsets
        let contentRect = NSRect(
            x: m.left,
            y: m.bottom,
            width: max(1, windowSize.width - m.left - m.right),
            height: max(1, windowSize.height - m.top - m.bottom)
        )
        wrapperView?.frame = NSRect(origin: .zero, size: windowSize)
        glassView?.frame = contentRect
        hostingView?.frame = glassView?.bounds ?? NSRect(origin: .zero, size: contentRect.size)
    }

    private func resizeTo(contentHeight: CGFloat) {
        guard let panel, panel.isVisible, contentHeight > 40 else { return }
        let m = Self.shadowInsets
        let desiredWindowHeight = ceil(contentHeight) + m.top + m.bottom
        guard abs(panel.frame.height - desiredWindowHeight) >= 1 else { return }
        var frame = panel.frame
        let topContentY = frame.maxY - m.top
        frame.size.height = desiredWindowHeight
        frame.origin.y = (topContentY + m.top) - desiredWindowHeight
        if let screen = panel.screen ?? NSScreen.main {
            let minContentY = screen.visibleFrame.minY + 8
            if frame.origin.y + m.bottom < minContentY {
                frame.origin.y = minContentY - m.bottom
                frame.size.height = max(120 + m.top + m.bottom, (topContentY - minContentY) + m.top + m.bottom)
            }
        }
        panel.setFrame(frame, display: true)
        layoutViews(in: frame.size)
    }

    private func targetWindowFrame(for contentSize: NSSize, relativeTo button: NSStatusBarButton) -> NSRect {
        let m = Self.shadowInsets
        let buttonRect = button.window?.frame ?? .zero
        let screen = button.window?.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var contentX = (buttonRect.midX - contentSize.width / 2).rounded()
        contentX = min(max(contentX, visible.minX + 8), visible.maxX - contentSize.width - 8)
        let topContentY = (buttonRect.minY > 0 ? buttonRect.minY : visible.maxY) - 6
        let maxContentHeight = max(160, topContentY - visible.minY - 8)
        let contentHeight = min(contentSize.height, maxContentHeight)
        return NSRect(
            x: contentX - m.left,
            y: topContentY - contentHeight - m.bottom,
            width: contentSize.width + m.left + m.right,
            height: contentHeight + m.top + m.bottom
        )
    }

    private func visibleGlassScreenFrame() -> NSRect? {
        guard let panel else { return nil }
        let m = Self.shadowInsets
        return NSRect(
            x: panel.frame.minX + m.left,
            y: panel.frame.minY + m.bottom,
            width: panel.frame.width - m.left - m.right,
            height: panel.frame.height - m.top - m.bottom
        )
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
        // Disable WindowServer's rectangular borderless shadow/rim; the rounded glass view
        // renders its own rounded elevation shadow cleanly inside the transparent outer margin.
        panel.hasShadow = false
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.transient, .moveToActiveSpace, .ignoresCycle]
        panel.onCancel = { [weak self] in self?.close() }
        return panel
    }

    private func makeGlassBackdrop(wrapping content: NSView) -> NSView {
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = Self.cornerRadius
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
        effect.layer?.cornerRadius = Self.cornerRadius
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
            if let glassFrame = self.visibleGlassScreenFrame(), glassFrame.contains(mouse) { return }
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

/// Transparent wrapper that hosts the inset rounded glass view and ignores hits in the outer shadow gutter.
private final class GlassWrapperView: NSView {
    private weak var glassView: NSView?

    init(glassView: NSView) {
        self.glassView = glassView
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        addSubview(glassView)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let glassView, glassView.frame.contains(point) else { return nil }
        return super.hitTest(point)
    }
}

private final class GlassPanel: NSPanel {
    var onCancel: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    // Allow the transparent top shadow margin to extend slightly into the menu bar area so the
    // visible glass card stays anchored right below the menu bar icon.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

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
