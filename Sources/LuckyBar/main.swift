import AppKit
import Combine
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let monitor = SystemMonitor()
    private let switcher = WiFiSwitcher()
    private let meter = ActivityMeterView()
    private var settingsObserver: NSObjectProtocol?
    private let bluetooth = BluetoothAudio()
    private var flashTimer: Timer?
    private var flash: DeviceFlash?
    private var launch: LaunchAnimation?
    private let panel = LiquidGlassPanelController()
    private var island: Island?
    private var statusItem: NSStatusItem!
    private var subscription: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = "LuckyBar"
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePanel)
        if let button = statusItem.button {
            meter.frame = button.bounds
            meter.autoresizingMask = [.width, .height]
            button.addSubview(meter)
        }

        panel.onClose = { [weak self] in
            guard let self else { return }
            self.monitor.isPanelOpen = false
            self.switcher.stopHotspotBrowsing()
        }

        island = Island()

        subscription = monitor.$snapshot.sink { [weak self] snapshot in
            guard let self else { return }
            self.drawIcon(snapshot)
            self.describeIcon(snapshot)
        }
        meter.startLiveUpdates()
        settingsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            // Deferred because this can arrive in the middle of a layout; see Island.
            DispatchQueue.main.async {
                guard let self else { return }
                self.drawIcon(self.monitor.snapshot)
                self.describeIcon(self.monitor.snapshot)
            }
        }
        bluetooth.onConnect = { [weak self] symbol in self?.showConnected(symbol) }
        playLaunchAnimation()
    }

    /// Assembles the icon part by part, in place.
    private func playLaunchAnimation() {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        launch = LaunchAnimation(time: 0)
        meter.hideBars()
        drawIcon(monitor.snapshot)
        // Starts a moment later, once macOS has put the icon in its place.
        let start = ProcessInfo.processInfo.systemUptime + 0.3
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            let t = ProcessInfo.processInfo.systemUptime - start
            self.launch = t < LaunchAnimation.duration ? LaunchAnimation(time: max(t, 0)) : nil
            if t >= LaunchAnimation.cpuBarStart { self.meter.revealCPU() }
            if t >= LaunchAnimation.memoryBarStart { self.meter.revealMemory() }
            self.drawIcon(self.monitor.snapshot)
            if self.launch == nil { timer.invalidate() }
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    private func describeIcon(_ snapshot: Snapshot) {
        let cpu = Int((snapshot.cpu * 100).rounded()), memory = Int((snapshot.memory.fraction * 100).rounded())
        var tip = tr("CPU \(cpu)% · Memory \(memory)%", "CPU \(cpu)% · 内存 \(memory)%")
        if let power = snapshot.power {
            let watts = PowerSnapshot.formatWatts(power.systemWatts)
            tip += tr(" · Power \(watts)", " · 功耗 \(watts)")
        }
        statusItem.button?.toolTip = tip
        statusItem.button?.setAccessibilityLabel(tr("Battery, Wi-Fi and volume", "电池、Wi-Fi 和音量"))
    }

    private func drawIcon(_ snapshot: Snapshot) {
        let style = MeterStyle.current
        let showPower = StatusIcon.showPowerInMenuBar
        let trailingWidth = StatusIcon.powerWidth(for: snapshot, showPower: showPower)
        statusItem.button?.image = StatusIcon.image(for: snapshot, flash: flash,
                                                    reservedWidth: ActivityMeterView.width(for: style),
                                                    showPower: showPower,
                                                    launch: launch)
        meter.setStyle(style, trailingWidth: trailingWidth)
    }

    /// Springs the device symbol in with a small bounce, holds it, then eases back to Wi-Fi.
    private func showConnected(_ symbol: String) {
        let settle = 0.8, leave = 2.1, end = 2.5
        let start = ProcessInfo.processInfo.systemUptime
        flashTimer?.invalidate()
        var isResting = false
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            let t = ProcessInfo.processInfo.systemUptime - start
            if t >= end {
                timer.invalidate()
                self.flash = nil
            } else if t >= leave {
                let p = (t - leave) / (end - leave)
                let eased = p * p * p // starts slowly, then speeds away
                self.flash = DeviceFlash(symbol: symbol, amount: 1 - eased, scale: 1 - 0.5 * eased)
            } else if t >= settle {
                if isResting { return } // nothing changes during the hold
                isResting = true
                self.flash = DeviceFlash(symbol: symbol, amount: 1)
            } else {
                let spring = 1 - exp(-8 * t) * cos(13 * t)
                self.flash = DeviceFlash(symbol: symbol, amount: 1 - pow(1 - min(t / 0.25, 1), 3),
                                         scale: 0.3 + 0.7 * spring)
            }
            self.drawIcon(self.monitor.snapshot)
        }
        RunLoop.main.add(timer, forMode: .common)
        flashTimer = timer
    }

    /// Opening the app again shows the panel, which helps when the notch hides the icon.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !panel.isShown { statusItem.button?.performClick(nil) }
        return false
    }

    @objc private func togglePanel() {
        guard let button = statusItem.button else { return }
        if panel.isShown {
            panel.close()
        } else {
            monitor.isPanelOpen = true
            monitor.refresh()
            if switcher.isExpanded {
                switcher.startHotspotBrowsing()
                switcher.scan()
            }
            panel.show(relativeTo: button, content: PanelView(monitor: monitor, switcher: switcher))
        }
    }

    func applicationDidResignActive(_ notification: Notification) {
        if panel.isShown { panel.close() }
    }
}

let app = NSApplication.shared
if let i = CommandLine.arguments.firstIndex(of: "--preview"), i + 1 < CommandLine.arguments.count {
    Preview.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
} else {
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
