import AppKit
import SwiftUI

/// `LuckyBar --preview <folder>` draws sample icon states and the live panel to PNG files.
enum Preview {
    static func write(to folder: URL) {
        let monitor = SystemMonitor()
        RunLoop.main.run(until: Date().addingTimeInterval(2.6)) // CPU load needs two samples
        print(monitor.snapshot)

        func sample(_ level: Double, charging: Bool = false, _ wifi: WiFi, _ volume: Double) -> Snapshot {
            Snapshot(battery: Battery(level: level, isCharging: charging, isPluggedIn: charging),
                     wifi: wifi, volume: volume)
        }
        let states = [monitor.snapshot,
                      sample(1, .connected(bars: 3, rssi: -50), 1),
                      sample(0.6, .connected(bars: 2, rssi: -70), 0.5),
                      sample(0.75, charging: true, .connected(bars: 3, rssi: -50), 0.75),
                      Snapshot(battery: Battery(level: 0.8, isCharging: false, isPluggedIn: true),
                               wifi: .connected(bars: 3, rssi: -50), volume: 0.75),
                      sample(0.15, .connected(bars: 1, rssi: -80), 0.3),
                      Snapshot(battery: Battery(level: 0.55, isCharging: false, isPluggedIn: false, isLowPowerMode: true),
                               wifi: .connected(bars: 3, rssi: -50), volume: 0.75),
                      sample(0.8, .off, 0)]
        save(HStack(spacing: 24) {
            ForEach(states.indices, id: \.self) { i in
                VStack(spacing: 12) {
                    Image(nsImage: StatusIcon.image(for: states[i])).resizable().frame(width: 100, height: 100)
                    Image(nsImage: StatusIcon.image(for: states[i]))
                }
            }
        }.padding(24), to: folder.appendingPathComponent("icons.png"))
        let flashes = [DeviceFlash(symbol: "airpods", amount: 1), DeviceFlash(symbol: "airpodspro", amount: 1),
                       DeviceFlash(symbol: "airpodsmax", amount: 1), DeviceFlash(symbol: "headphones", amount: 1),
                       DeviceFlash(symbol: "airpodspro", amount: 0.5)]
        save(HStack(spacing: 24) {
            ForEach(flashes.indices, id: \.self) { i in
                VStack(spacing: 12) {
                    let image = StatusIcon.image(for: sample(0.75, charging: i < 2, .connected(bars: 3, rssi: -50), 0.75),
                                                 flash: flashes[i])
                    Image(nsImage: image).resizable().frame(width: 100, height: 100)
                    Image(nsImage: image)
                }
            }
        }.padding(24), to: folder.appendingPathComponent("flash.png"))
        let times = [0.0, 0.1, 0.2, 0.35, 0.45, 0.55, 0.65, 0.75, 0.85, 1.0, 1.2, 1.4]
        save(VStack(spacing: 16) {
            ForEach([states[2], states[3]].indices, id: \.self) { row in
                HStack(spacing: 16) {
                    ForEach(times, id: \.self) { time in
                        Image(nsImage: StatusIcon.image(for: [states[2], states[3]][row], launch: LaunchAnimation(time: time)))
                            .resizable().frame(width: 72, height: 72)
                    }
                }
            }
        }.padding(16), to: folder.appendingPathComponent("launch.png"))
        saveMeters(to: folder.appendingPathComponent("meters.png"))
        savePowerMeters(to: folder.appendingPathComponent("meters-power.png"))
        saveVolumeDots(to: folder.appendingPathComponent("volume-dots.png"))
        savePowerStates(to: folder.appendingPathComponent("power.png"))
        let speed = NetworkSpeed()
        speed.start()
        RunLoop.main.run(until: Date().addingTimeInterval(4.2))
        print("down", IslandView.format(speed.down), "up", IslandView.format(speed.up))
        save(VStack(spacing: 12) {
            IslandView(speed: speed, position: .sides, notchHeight: 32).frame(width: 267, height: 32)
            IslandView(speed: speed, position: .below, notchHeight: 32).frame(width: 179, height: 54)
        }.padding(12),
             to: folder.appendingPathComponent("island.png"))
        speed.stop()
        let switcher = WiFiSwitcher()
        save(PanelView(monitor: monitor, switcher: switcher), to: folder.appendingPathComponent("panel.png"))
        // Re-selecting the current output proves the call works without changing the sound.
        print("outputs", monitor.snapshot.outputs.map { "\($0.name) [\($0.symbol)]" },
              "reselect current:", AudioVolume().select(monitor.snapshot.currentOutput))
        let wasExpanded = UserDefaults.standard.bool(forKey: "expandOutputs")
        UserDefaults.standard.set(true, forKey: "expandOutputs")
        save(PanelView(monitor: monitor, switcher: switcher), to: folder.appendingPathComponent("sound.png"))
        UserDefaults.standard.set(wasExpanded, forKey: "expandOutputs")
        switcher.isExpanded = true
        switcher.hotspots = [
            PersonalHotspot(id: "iphone-1", name: "zxh的iPhone", battery: 20, signal: 3, networkType: "5G", isIPad: false)
        ]
        switcher.networks = [
            WiFiNetwork(ssid: "Home", rssi: -48, isSaved: true, hasPassword: true, isOpen: false, isEnterprise: false),
            WiFiNetwork(ssid: "Cafe", rssi: -70, isSaved: false, isOpen: true, isEnterprise: false),
            WiFiNetwork(ssid: "Neighbor", rssi: -82, isSaved: false, isOpen: false, isEnterprise: false)]
        switcher.passwordPrompt = "Neighbor"
        save(PanelView(monitor: monitor, switcher: switcher), to: folder.appendingPathComponent("wifi.png"))
    }

    /// Renders the bars' real layers, as the menu bar shows them, at 4x.
    private static func saveMeters(to url: URL) {
        let loads: [(cpu: Double, memory: Double, pressure: Int)] = [(0.08, 0.5, 1), (0.45, 0.79, 1), (0.82, 0.88, 2), (0.97, 0.96, 4)]
        let cell = NSSize(width: 56, height: 33), scale: CGFloat = 4
        guard let context = CGContext(data: nil, width: Int(cell.width * scale) * loads.count, height: Int(cell.height * scale),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        context.scaleBy(x: scale, y: scale)
        context.setFillColor(CGColor(gray: 0.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: cell.width * CGFloat(loads.count), height: cell.height))
        for load in loads {
            let snapshot = Snapshot(battery: Battery(level: 0.76, isCharging: false, isPluggedIn: false),
                                    wifi: .connected(bars: 3, rssi: -50), volume: 0.75)
            let reserved = ActivityMeterView.width(for: .both)
            let icon = NSImageView(image: StatusIcon.image(for: snapshot, reservedWidth: reserved))
            icon.frame = NSRect(origin: .zero, size: cell)
            let meter = ActivityMeterView(frame: icon.frame)
            let root = NSView(frame: icon.frame)
            root.wantsLayer = true
            root.appearance = NSAppearance(named: .darkAqua)
            root.addSubview(icon)
            root.addSubview(meter)
            let window = NSWindow(contentRect: root.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView = root
            meter.show(.both, cpu: load.cpu, memory: load.memory, pressure: load.pressure)
            root.layoutSubtreeIfNeeded()
            root.displayIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            root.layer?.render(in: context)
            context.translateBy(x: cell.width, y: 0)
        }
        guard let image = context.makeImage() else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
    }

    private static func saveVolumeDots(to url: URL) {
        let samples: [Snapshot] = [
            Snapshot(battery: Battery(level: 0.68, isCharging: false, isPluggedIn: false),
                     wifi: .connected(bars: 3, rssi: -50), volume: 0.0),
            Snapshot(battery: Battery(level: 0.68, isCharging: false, isPluggedIn: false),
                     wifi: .connected(bars: 3, rssi: -50), volume: 0.37),
            Snapshot(battery: Battery(level: 1.0, isCharging: false, isPluggedIn: false),
                     wifi: .connected(bars: 3, rssi: -50), volume: 0.75),
            Snapshot(battery: Battery(level: 0.75, isCharging: true, isPluggedIn: true),
                     wifi: .connected(bars: 3, rssi: -50), volume: 0.75),
            Snapshot(battery: Battery(level: 0.80, isCharging: false, isPluggedIn: true),
                     wifi: .connected(bars: 3, rssi: -50), volume: 1.0),
            Snapshot(battery: Battery(level: 0.15, isCharging: false, isPluggedIn: false),
                     wifi: .connected(bars: 2, rssi: -70), volume: 0.5)
        ]
        let cell = NSSize(width: 40, height: 40), scale: CGFloat = 4
        let rows = 2
        guard let context = CGContext(data: nil, width: Int(cell.width * scale) * samples.count,
                                      height: Int(cell.height * scale) * rows,
                                      bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        context.scaleBy(x: scale, y: scale)
        for (rowIndex, isDark) in [false, true].enumerated() {
            let y = CGFloat(rows - 1 - rowIndex) * cell.height
            context.setFillColor(CGColor(gray: isDark ? 0.16 : 0.90, alpha: 1))
            context.fill(CGRect(x: 0, y: y, width: cell.width * CGFloat(samples.count), height: cell.height))
            for (i, snap) in samples.enumerated() {
                let icon = NSImageView(image: StatusIcon.image(for: snap))
                icon.frame = NSRect(origin: .zero, size: cell)
                let root = NSView(frame: icon.frame)
                root.wantsLayer = true
                root.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
                root.addSubview(icon)
                let window = NSWindow(contentRect: root.frame, styleMask: .borderless, backing: .buffered, defer: false)
                window.contentView = root
                root.layoutSubtreeIfNeeded()
                root.displayIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
                context.saveGState()
                context.translateBy(x: CGFloat(i) * cell.width, y: y)
                root.layer?.render(in: context)
                context.restoreGState()
            }
        }
        guard let image = context.makeImage() else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
    }

    private static func savePowerStates(to url: URL) {
        let samples: [(String, PowerSnapshot, Battery?)] = [
            ("On Battery (20.6 W)",
             PowerSnapshot(systemWatts: 20.6, adapterWatts: 0, batteryWatts: -20.6, temperature: 31.1, cycleCount: 369),
             Battery(level: 0.74, isCharging: false, isPluggedIn: false, minutesLeft: 192)),
            ("High Load on Battery (52.4 W)",
             PowerSnapshot(systemWatts: 52.4, adapterWatts: 0, batteryWatts: -52.4, temperature: 38.2, cycleCount: 369),
             Battery(level: 0.48, isCharging: false, isPluggedIn: false, minutesLeft: 65)),
            ("Adapter Direct / Hold (18.4 W)",
             PowerSnapshot(systemWatts: 18.4, adapterWatts: 18.4, batteryWatts: 0, temperature: 30.4, cycleCount: 369),
             Battery(level: 0.80, isCharging: false, isPluggedIn: true)),
            ("Charging (65.0 W -> 18.2 W + 46.8 W)",
             PowerSnapshot(systemWatts: 18.2, adapterWatts: 65.0, batteryWatts: 46.8, temperature: 34.6, cycleCount: 369),
             Battery(level: 0.56, isCharging: true, isPluggedIn: true, minutesLeft: 42)),
            ("Hybrid Discharge (30.0 W + 15.2 W)",
             PowerSnapshot(systemWatts: 45.2, adapterWatts: 30.0, batteryWatts: -15.2, temperature: 37.9, cycleCount: 369),
             Battery(level: 0.62, isCharging: false, isPluggedIn: true))
        ]
        save(VStack(alignment: .leading, spacing: 14) {
            ForEach(samples.indices, id: \.self) { i in
                VStack(alignment: .leading, spacing: 6) {
                    Text(samples[i].0).font(.caption).foregroundStyle(.secondary)
                    PowerFlowView(power: samples[i].1, battery: samples[i].2)
                }
            }
        }.padding(16).frame(width: 310), to: url)
    }

    private static func savePowerMeters(to url: URL) {
        let cases: [(watts: Double, charging: Bool, cpu: Double, memory: Double)] = [
            (9.4, false, 0.15, 0.52),
            (20.6, false, 0.42, 0.72),
            (65.0, true, 0.78, 0.84)
        ]
        let cell = NSSize(width: 96, height: 33), scale: CGFloat = 4
        guard let context = CGContext(data: nil, width: Int(cell.width * scale) * cases.count, height: Int(cell.height * scale),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        context.scaleBy(x: scale, y: scale)
        context.setFillColor(CGColor(gray: 0.18, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: cell.width * CGFloat(cases.count), height: cell.height))
        for c in cases {
            let snapshot = Snapshot(
                battery: Battery(level: 0.74, isCharging: c.charging, isPluggedIn: c.charging),
                wifi: .connected(bars: 3, rssi: -50),
                volume: 0.75,
                power: PowerSnapshot(systemWatts: c.watts, adapterWatts: c.charging ? c.watts : 0,
                                     batteryWatts: c.charging ? 20 : -c.watts, temperature: 31.1, cycleCount: 369)
            )
            let reserved = ActivityMeterView.width(for: .both)
            let trailing = StatusIcon.powerWidth(for: snapshot, showPower: true)
            let icon = NSImageView(image: StatusIcon.image(for: snapshot, reservedWidth: reserved, showPower: true))
            icon.frame = NSRect(origin: .zero, size: cell)
            let meter = ActivityMeterView(frame: icon.frame)
            let root = NSView(frame: icon.frame)
            root.wantsLayer = true
            root.appearance = NSAppearance(named: .darkAqua)
            root.addSubview(icon)
            root.addSubview(meter)
            let window = NSWindow(contentRect: root.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView = root
            meter.show(.both, cpu: c.cpu, memory: c.memory, pressure: 1, trailingWidth: trailing)
            root.layoutSubtreeIfNeeded()
            root.displayIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            root.layer?.render(in: context)
            context.translateBy(x: cell.width, y: 0)
        }
        guard let image = context.makeImage() else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
    }

    private static func save<V: View>(_ view: V, to url: URL) {
        let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
