import AppKit

enum MeterStyle: String {
    case all, both, cpuGPU, memoryGPU, cpu, memory, gpu, off

    static let key = "meterStyle"
    static var current: MeterStyle {
        MeterStyle(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .all
    }
    var showsCPU: Bool { self == .all || self == .both || self == .cpuGPU || self == .cpu }
    var showsMemory: Bool { self == .all || self == .both || self == .memoryGPU || self == .memory }
    var showsGPU: Bool { self == .all || self == .cpuGPU || self == .memoryGPU || self == .gpu }
}

/// The CPU, memory and GPU bars beside the round icon, rising and falling with the live load.
/// Levels are read twice a second; Core Animation fills in the motion at the display's frame rate.
final class ActivityMeterView: NSView {
    private static let barSize = CGSize(width: 4, height: 17)
    private static let gap: CGFloat = 2.5
    private static let leading: CGFloat = 4

    /// Space to leave free to the right of the round icon.
    static func width(for style: MeterStyle) -> CGFloat {
        let count = CGFloat([style.showsCPU, style.showsMemory, style.showsGPU].filter { $0 }.count)
        guard count > 0 else { return 0 }
        return leading + count * barSize.width + (count - 1) * gap
    }

    private let cpuBar = BarLayer()
    private let memoryBar = BarLayer()
    private let gpuBar = BarLayer()
    private let cpuLoad = CPULoad()
    private var timer: Timer?
    private var cpu = 0.0
    private var memory = 0.0
    private var gpu: Double?
    private var memoryPressure = 1
    private var style = MeterStyle.off
    private var isCPURevealed = true
    private var isMemoryRevealed = true
    private var isGPURevealed = true

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(cpuBar)
        layer?.addSublayer(memoryBar)
        layer?.addSublayer(gpuBar)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    // Clicks belong to the status item button underneath.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Shows fixed values; used for previews.
    func show(_ style: MeterStyle, cpu: Double, memory: Double, gpu: Double?, pressure: Int) {
        self.cpu = cpu
        self.memory = memory
        self.gpu = gpu
        memoryPressure = pressure
        setStyle(style)
        refresh()
    }

    func setStyle(_ style: MeterStyle) {
        guard style != self.style else { return }
        self.style = style
        needsLayout = true
    }

    /// For the launch animation: the bars stay hidden until they are revealed, then rise to their levels.
    func hideBars() {
        isCPURevealed = false
        isMemoryRevealed = false
        isGPURevealed = false
        refresh()
    }

    func revealCPU() {
        guard !isCPURevealed else { return }
        isCPURevealed = true
        refresh()
    }

    func revealMemory() {
        guard !isMemoryRevealed else { return }
        isMemoryRevealed = true
        refresh()
    }

    func revealGPU() {
        guard !isGPURevealed else { return }
        isGPURevealed = true
        refresh()
    }

    func startLiveUpdates() {
        guard timer == nil else { return }
        sample()
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.sample() }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func sample() {
        guard style != .off else { return }
        cpu = cpuLoad.read() ?? cpu
        memory = SystemMonitor.readMemory()?.fraction ?? memory
        memoryPressure = SystemMonitor.readMemoryPressure()
        gpu = style.showsGPU ? SystemMonitor.readGPU() : nil
        refresh()
    }

    override func layout() {
        super.layout()
        // The button centers its image, which is the icon plus the space reserved for the bars.
        let imageWidth = StatusIcon.displaySize + Self.width(for: style)
        var x = (bounds.midX - imageWidth / 2 + StatusIcon.displaySize + Self.leading).rounded()
        let y = ((bounds.height - Self.barSize.height) / 2 * 2).rounded() / 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cpuBar.isHidden = !style.showsCPU
        memoryBar.isHidden = !style.showsMemory
        gpuBar.isHidden = !style.showsGPU
        for bar in [cpuBar, memoryBar, gpuBar] where !bar.isHidden {
            bar.frame = CGRect(origin: CGPoint(x: x, y: y), size: Self.barSize)
            x += Self.barSize.width + Self.gap
        }
        CATransaction.commit()
        refresh()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refresh()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        for bar in [cpuBar, memoryBar, gpuBar] { bar.contentsScale = window?.backingScaleFactor ?? 2 }
    }

    private func refresh() {
        let cpuTint: NSColor? = cpu >= 0.9 ? .systemRed : cpu >= 0.75 ? .systemOrange : nil
        let memoryTint: NSColor? = memoryPressure >= 4 ? .systemRed
            : memoryPressure >= 2 ? .systemOrange : nil
        let gpuTint: NSColor = gpu.map { $0 >= 0.9 ? .systemRed : $0 >= 0.75 ? .systemOrange : .labelColor } ?? .clear
        effectiveAppearance.performAsCurrentDrawingAppearance {
            cpuBar.opacity = isCPURevealed ? 1 : 0
            memoryBar.opacity = isMemoryRevealed ? 1 : 0
            gpuBar.opacity = isGPURevealed ? 1 : 0
            cpuBar.show(isCPURevealed ? cpu : 0, color: cpuTint ?? .labelColor, track: .labelColor)
            memoryBar.show(isMemoryRevealed ? memory : 0, color: memoryTint ?? .labelColor, track: .labelColor)
            gpuBar.show(isGPURevealed ? gpu ?? 0 : 0, color: gpuTint, track: .labelColor)
        }
    }
}

private final class BarLayer: CALayer {
    private let fill = CALayer()
    private var level = -1.0

    override init() {
        super.init()
        masksToBounds = true
        cornerRadius = 2
        fill.anchorPoint = .zero
        addSublayer(fill)
    }

    override init(layer: Any) { // used by Core Animation for its presentation copies
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ newLevel: Double, color: NSColor, track: NSColor) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        backgroundColor = track.withAlphaComponent(0.28).cgColor
        fill.backgroundColor = color.cgColor
        // Moves under one pixel are invisible but would keep the screen redrawing, so skip them.
        let isResize = fill.bounds.width != bounds.width
        guard isResize || level < 0 || abs(newLevel - level) >= 0.03 else { return CATransaction.commit() }
        let height = max(2, bounds.height * CGFloat(min(max(newLevel, 0), 1)))
        let old = fill.presentation()?.bounds.height ?? fill.bounds.height
        fill.bounds = CGRect(x: 0, y: 0, width: bounds.width, height: height)
        CATransaction.commit()
        if level >= 0, !isResize,
           !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let spring = CASpringAnimation(keyPath: "bounds.size.height")
            spring.fromValue = old
            spring.toValue = height
            spring.damping = 24
            spring.stiffness = 160
            spring.duration = min(spring.settlingDuration, 0.45)
            fill.add(spring, forKey: "level")
        }
        level = newLevel
    }
}
