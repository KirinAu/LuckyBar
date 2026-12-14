import AppKit

/// A Bluetooth device shown in place of Wi-Fi; `amount` fades it in and out (0...1).
struct DeviceFlash {
    var symbol: String
    var amount: CGFloat
    var scale: CGFloat = 1
}

/// Ring = battery, center = Wi-Fi, four bottom dots = volume.
enum StatusIcon {
    /// Size in the menu bar, in points. Change this to resize the whole icon.
    static let displaySize: CGFloat = 24
    static let powerInMenuBarKey = "showPowerInMenuBar"
    static var showPowerInMenuBar: Bool {
        UserDefaults.standard.bool(forKey: powerInMenuBarKey)
    }
    private static let powerGap: CGFloat = 5
    private static let powerFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
    /// The drawing code below uses a 20 x 20 grid.
    private static let side: CGFloat = 20
    private static let center = NSPoint(x: 10, y: 10)
    private static let radius: CGFloat = 8.7
    private static func numberFont(size: CGFloat) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: .bold)
        return base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
    }
    private static let dim: CGFloat = 0.28
    private static let volumeColors: [NSColor] = [.systemGreen, .systemYellow, .systemOrange, .systemRed]

    static func powerWidth(for s: Snapshot, showPower: Bool) -> CGFloat {
        guard showPower, let power = s.power else { return 0 }
        let sample = power.systemWatts >= 100 ? "888W" : "88.8W"
        let measured = (sample as NSString).size(withAttributes: [.font: powerFont]).width
        return ceil(powerGap + measured)
    }

    static func image(for s: Snapshot, flash: DeviceFlash? = nil, reservedWidth: CGFloat = 0,
                      showPower: Bool = false, launch: LaunchAnimation? = nil) -> NSImage {
        let tint = ringTint(s.battery)
        let volumeLevel = s.isMuted ? 0 : (s.volume ?? 0)
        let isTinted = tint != nil || flash != nil || volumeLevel > 0
        let trailingWidth = powerWidth(for: s, showPower: showPower)
        let size = NSSize(width: displaySize + reservedWidth + trailingWidth, height: displaySize)
        let image = NSImage(size: size, flipped: false) { _ in
            // A template image only needs alpha; with a tint, labelColor follows the menu bar's appearance.
            let ink: NSColor = isTinted ? .labelColor : .black
            NSGraphicsContext.current?.saveGraphicsState()
            NSGraphicsContext.current?.cgContext.scaleBy(x: displaySize / side, y: displaySize / side)
            drawBattery(s.battery, ink: ink, tint: tint ?? ink, launch: launch)
            drawPower(s.battery, ink: ink, amount: launch?.power ?? 1)
            if let flash, let context = NSGraphicsContext.current?.cgContext {
                context.saveGState()
                context.setAlpha(1 - flash.amount)
                context.beginTransparencyLayer(auxiliaryInfo: nil)
                drawWiFi(s.wifi, ink: ink, launch: launch)
                context.endTransparencyLayer()
                context.restoreGState()
                drawDevice(flash)
            } else {
                drawWiFi(s.wifi, ink: ink, launch: launch)
            }
            drawVolume(volumeLevel, ink: ink, flash: flash, launch: launch)
            NSGraphicsContext.current?.restoreGraphicsState()

            if trailingWidth > 0, let power = s.power {
                let textAlpha = launch?.level ?? 1
                let label = NSAttributedString(
                    string: PowerSnapshot.compactWatts(power.systemWatts),
                    attributes: [
                        .font: powerFont,
                        .foregroundColor: ink.withAlphaComponent(textAlpha)
                    ]
                )
                let labelSize = label.size()
                let x = displaySize + reservedWidth + powerGap
                let y = ((displaySize - labelSize.height) / 2).rounded() + 0.5
                label.draw(at: NSPoint(x: x, y: y))
            }
            return true
        }
        image.isTemplate = !isTinted
        return image
    }

    private static func ringTint(_ battery: Battery?) -> NSColor? {
        guard let battery else { return nil }
        if battery.isCharging || battery.isPluggedIn { return .systemGreen }
        if battery.isLowPowerMode { return .systemYellow }
        return battery.level <= 0.2 ? .systemRed : nil
    }

    private static func drawBattery(_ battery: Battery?, ink: NSColor, tint: NSColor, launch: LaunchAnimation?) {
        let start: CGFloat = 212, sweep: CGFloat = 244 // clockwise, open at the bottom
        func ring(_ fraction: CGFloat, _ color: NSColor) {
            guard fraction > 0 else { return }
            let path = NSBezierPath()
            path.appendArc(withCenter: center, radius: radius, startAngle: start,
                           endAngle: start - sweep * fraction, clockwise: true)
            path.lineWidth = 1.9
            path.lineCapStyle = .round
            color.setStroke()
            path.stroke()
        }
        ring(launch?.track ?? 1, ink.withAlphaComponent(dim))
        ring(CGFloat(battery?.level ?? 1) * (launch?.level ?? 1), tint) // Macs without a battery show a full ring
    }

    /// Cuts a gap in the top of the ring: bolt = charging, plug = on power but not charging,
    /// percentage = running on battery.
    private static func drawPower(_ battery: Battery?, ink: NSColor, amount: CGFloat) {
        guard let battery, amount > 0 else { return }
        let onPower = battery.isCharging || battery.isPluggedIn
        let percent = Int((battery.level * 100).rounded())
        let font = numberFont(size: percent >= 100 ? 6.2 : 7.2)
        let number = NSAttributedString(string: "\(percent)", attributes: [
            .font: font, .foregroundColor: ink, .kern: -0.2
        ])
        let width = onPower ? 5.3 : number.size().width
        let halfGap = min(amount, 1) * asin(min((width / 2 + 1) / radius, 1)) * 180 / .pi
        NSGraphicsContext.current?.saveGraphicsState()
        NSGraphicsContext.current?.compositingOperation = .clear
        let gap = NSBezierPath()
        gap.appendArc(withCenter: center, radius: radius, startAngle: 90 - halfGap, endAngle: 90 + halfGap)
        gap.lineWidth = 3
        gap.stroke()
        NSGraphicsContext.current?.restoreGraphicsState()

        NSGraphicsContext.current?.saveGraphicsState()
        defer { NSGraphicsContext.current?.restoreGraphicsState() }
        grow(around: NSPoint(x: center.x, y: 17), by: amount)
        guard onPower else {
            // Center the digits on the ring's stroke, kept inside the image.
            let baseline = side - font.capHeight - 0.7
            number.draw(at: NSPoint(x: center.x - width / 2, y: baseline + font.descender))
            return
        }
        ink.setFill()
        if battery.isCharging {
            let bolt = NSBezierPath()
            let points: [(CGFloat, CGFloat)] = [(10.9, 20), (7.6, 16.3), (9.6, 16.3), (9.1, 13.6), (12.4, 17.3), (10.4, 17.3)]
            bolt.move(to: NSPoint(x: points[0].0, y: points[0].1))
            for p in points.dropFirst() { bolt.line(to: NSPoint(x: p.0, y: p.1)) }
            bolt.close()
            bolt.fill()
        } else {
            // Upright plug: two prongs, a body and a short cord.
            NSBezierPath(rect: NSRect(x: 8.5, y: 18, width: 0.9, height: 2)).fill()
            NSBezierPath(rect: NSRect(x: 10.6, y: 18, width: 0.9, height: 2)).fill()
            NSBezierPath(roundedRect: NSRect(x: 7.7, y: 15.4, width: 4.6, height: 2.9), xRadius: 1.1, yRadius: 1.1).fill()
            NSBezierPath(rect: NSRect(x: 9.5, y: 14.2, width: 1, height: 1.5)).fill()
        }
    }

    private static func drawWiFi(_ wifi: WiFi, ink: NSColor, launch: LaunchAnimation?) {
        var bars = 0
        if case .connected(let n, _) = wifi { bars = n }
        let apex = NSPoint(x: 10, y: 6.7)
        func color(_ bar: Int) -> NSColor { bars >= bar ? ink : ink.withAlphaComponent(dim) }

        let dot = 1.15 * (launch?.wifi(1) ?? 1)
        color(1).setFill()
        NSBezierPath(ovalIn: NSRect(x: apex.x - dot, y: apex.y - dot, width: 2 * dot, height: 2 * dot)).fill()
        for (bar, r) in [(2, CGFloat(3.3)), (3, CGFloat(6.0))] {
            let amount = launch?.wifi(bar) ?? 1
            guard amount > 0 else { continue }
            // Each arc pushes outward from the dot.
            let arc = NSBezierPath()
            arc.appendArc(withCenter: apex, radius: r * (0.5 + 0.5 * amount),
                          startAngle: 90 - 45 * min(amount, 1), endAngle: 90 + 45 * min(amount, 1))
            arc.lineWidth = 1.6 * min(amount, 1)
            arc.lineCapStyle = .round
            color(bar).setStroke()
            arc.stroke()
        }
        if wifi == .off, launch.map({ $0.wifi(3) > 0.5 }) ?? true {
            let slash = NSBezierPath()
            slash.move(to: NSPoint(x: 6.6, y: 12.6))
            slash.line(to: NSPoint(x: 13.8, y: 5.8))
            slash.lineWidth = 1.5
            slash.lineCapStyle = .round
            ink.setStroke()
            slash.stroke()
        }
    }

    private static func drawDevice(_ flash: DeviceFlash) {
        let config = NSImage.SymbolConfiguration(pointSize: 20, weight: .semibold)
            .applying(.init(hierarchicalColor: .systemBlue))
        guard let symbol = NSImage(systemSymbolName: flash.symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return }
        let scale = min(11.5 / symbol.size.width, 9.5 / symbol.size.height) * flash.scale
        let size = NSSize(width: symbol.size.width * scale, height: symbol.size.height * scale)
        symbol.draw(in: NSRect(x: center.x - size.width / 2, y: 8.9 - size.height / 2,
                               width: size.width, height: size.height),
                    from: .zero, operation: .sourceOver, fraction: flash.amount)
    }

    private static func drawVolume(_ level: Double, ink: NSColor, flash: DeviceFlash?, launch: LaunchAnimation?) {
        for i in 0..<4 {
            let angle = (237 + CGFloat(i) * 22) * .pi / 180
            let p = NSPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
            // Each dot is a quarter of the range (green -> yellow -> orange -> red) and fades in as the level crosses it.
            let fill = min(max(level * 4 - Double(i), 0), 1)
            let base: NSColor = fill <= 0
                ? ink.withAlphaComponent(dim)
                : volumeColors[i].withAlphaComponent(0.35 + 0.65 * CGFloat(fill))
            let finalColor = flash.flatMap { base.blended(withFraction: $0.amount, of: .systemBlue) } ?? base
            finalColor.setFill()
            let r = 1.1 * (launch?.volume(i) ?? 1)
            NSBezierPath(ovalIn: NSRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)).fill()
        }
    }

    private static func grow(around point: NSPoint, by scale: CGFloat) {
        guard scale != 1, let context = NSGraphicsContext.current?.cgContext else { return }
        context.translateBy(x: point.x * (1 - scale), y: point.y * (1 - scale))
        context.scaleBy(x: scale, y: scale)
    }
}
