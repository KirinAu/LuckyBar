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

    /// Appearance-tuned high-contrast volume palette (green -> yellow -> orange -> red).
    /// Light mode uses deeper, richer tones so yellow and green stand out cleanly on bright menu bars.
    private static func volumeColor(at index: Int) -> NSColor {
        let isDark = NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        if isDark {
            switch index {
            case 0: return NSColor(srgbRed: 0.19, green: 0.84, blue: 0.35, alpha: 1) // vivid green
            case 1: return NSColor(srgbRed: 1.00, green: 0.84, blue: 0.04, alpha: 1) // bright yellow
            case 2: return NSColor(srgbRed: 1.00, green: 0.58, blue: 0.00, alpha: 1) // bright orange
            default: return NSColor(srgbRed: 1.00, green: 0.27, blue: 0.23, alpha: 1) // bright red
            }
        }
        switch index {
        case 0: return NSColor(srgbRed: 0.07, green: 0.68, blue: 0.24, alpha: 1) // rich emerald
        case 1: return NSColor(srgbRed: 0.93, green: 0.71, blue: 0.00, alpha: 1) // vivid golden yellow
        case 2: return NSColor(srgbRed: 0.96, green: 0.40, blue: 0.00, alpha: 1) // punchy orange
        default: return NSColor(srgbRed: 0.89, green: 0.15, blue: 0.16, alpha: 1) // rich crimson
        }
    }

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
            let ringColor = tint ?? ink
            drawBatteryWithFrost(s.battery, ink: ink, tint: ringColor, launch: launch)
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

    private static func powerBadgeMetrics(for battery: Battery) -> (onPower: Bool, number: NSAttributedString, font: NSFont, width: CGFloat) {
        let onPower = battery.isCharging || battery.isPluggedIn
        let percent = Int((battery.level * 100).rounded())
        let font = numberFont(size: percent >= 100 ? 6.2 : 7.2)
        let number = NSAttributedString(string: "\(percent)", attributes: [
            .font: font, .foregroundColor: NSColor.black, .kern: -0.2
        ])
        let width = onPower ? 5.2 : number.size().width
        return (onPower, number, font, width)
    }

    /// Draws the continuous battery ring. Behind the top battery badge, instead of cutting a hard
    /// gap, the ring feathers smoothly into a soft frosted blur that flows unbroken behind the glyph.
    private static func drawBatteryWithFrost(_ battery: Battery?, ink: NSColor, tint: NSColor, launch: LaunchAnimation?) {
        let amount = min(max(launch?.power ?? 1, 0), 1)
        guard let battery, amount > 0, let context = NSGraphicsContext.current?.cgContext else {
            drawBattery(battery, ink: ink, tint: tint, launch: launch)
            return
        }
        let metrics = powerBadgeMetrics(for: battery)
        let frostCenter = CGPoint(x: center.x, y: 17.5)
        let rx = metrics.width / 2 + 3.4
        let ry: CGFloat = 3.8

        // Layer 1: Continuous crisp ring, softly attenuated behind the top glyph via a smooth radial feather.
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        drawBattery(battery, ink: ink, tint: tint, launch: launch)
        applyEllipticalGradientMask(in: context, center: frostCenter, rx: rx, ry: ry,
                                    blendMode: .destinationOut,
                                    stops: [
                                        (0.00, 0.86 * amount),
                                        (0.55, 0.80 * amount),
                                        (0.82, 0.30 * amount),
                                        (1.00, 0.00)
                                    ])
        context.endTransparencyLayer()

        // Layer 2: Soft frosted bloom of the exact continuous ring strictly inside the feathered zone.
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        for (blurWidth, alpha) in [(CGFloat(3.5), CGFloat(0.09)),
                                   (CGFloat(2.6), CGFloat(0.13))] {
            drawBattery(battery, ink: ink, tint: tint, launch: launch,
                        lineWidth: blurWidth, alphaMultiplier: alpha * amount)
        }
        applyEllipticalGradientMask(in: context, center: frostCenter, rx: rx, ry: ry,
                                    blendMode: .destinationIn,
                                    stops: [
                                        (0.00, 1.00),
                                        (0.55, 0.85),
                                        (0.84, 0.25),
                                        (1.00, 0.00)
                                    ])
        context.endTransparencyLayer()
    }

    private static func applyEllipticalGradientMask(in context: CGContext, center: CGPoint,
                                                    rx: CGFloat, ry: CGFloat,
                                                    blendMode: CGBlendMode,
                                                    stops: [(CGFloat, CGFloat)]) {
        let colors = stops.map { NSColor.black.withAlphaComponent($0.1).cgColor } as CFArray
        let locations = stops.map { $0.0 }
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                        colors: colors, locations: locations) else { return }
        context.saveGState()
        context.setBlendMode(blendMode)
        context.translateBy(x: center.x, y: center.y)
        context.scaleBy(x: rx, y: ry)
        context.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0,
                                   endCenter: .zero, endRadius: 1, options: [.drawsAfterEndLocation])
        context.restoreGState()
    }

    private static func drawBattery(_ battery: Battery?, ink: NSColor, tint: NSColor, launch: LaunchAnimation?,
                                    lineWidth: CGFloat = 1.9, alphaMultiplier: CGFloat = 1) {
        let start: CGFloat = 212, sweep: CGFloat = 244 // clockwise, open at the bottom
        func ring(_ fraction: CGFloat, _ color: NSColor) {
            guard fraction > 0 else { return }
            let path = NSBezierPath()
            path.appendArc(withCenter: center, radius: radius, startAngle: start,
                           endAngle: start - sweep * fraction, clockwise: true)
            path.lineWidth = lineWidth
            path.lineCapStyle = .round
            color.withAlphaComponent(color.alphaComponent * alphaMultiplier).setStroke()
            path.stroke()
        }
        ring(launch?.track ?? 1, ink.withAlphaComponent(dim))
        ring(CGFloat(battery?.level ?? 1) * (launch?.level ?? 1), tint) // Macs without a battery show a full ring
    }

    /// Clean, frameless foreground battery indicator sitting naturally over the frosted ring top.
    private static func drawPower(_ battery: Battery?, ink: NSColor, amount: CGFloat) {
        guard let battery, amount > 0, let context = NSGraphicsContext.current?.cgContext else { return }
        let onPower = battery.isCharging || battery.isPluggedIn
        let percent = Int((battery.level * 100).rounded())
        let font = numberFont(size: percent >= 100 ? 6.2 : 7.2)
        let number = NSAttributedString(string: "\(percent)", attributes: [
            .font: font, .foregroundColor: ink, .kern: -0.2
        ])

        context.saveGState()
        defer { context.restoreGState() }
        grow(around: NSPoint(x: center.x, y: 17), by: amount)
        guard onPower else {
            let line = CTLineCreateWithAttributedString(number)
            let glyphBounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            let topCenterY = side - glyphBounds.height / 2 - 0.7
            context.textMatrix = .identity
            context.textPosition = CGPoint(x: center.x - glyphBounds.midX,
                                           y: topCenterY - glyphBounds.midY)
            CTLineDraw(line, context)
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
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let arcRadius: CGFloat = 8.55
        let arcWidth: CGFloat = 2.6
        // Outer round caps extend ~8.7° beyond 232°..308°, giving a 223.3°..316.7° visual span.
        let coreStart: CGFloat = 232, coreEnd: CGFloat = 308
        let visualStart: CGFloat = 223.3, visualEnd: CGFloat = 316.7
        let gap: CGFloat = 3.2
        let segmentSpan = (visualEnd - visualStart - gap * 3) / 4

        let outerArc = CGMutablePath()
        outerArc.addArc(center: center, radius: arcRadius,
                        startAngle: coreStart * .pi / 180, endAngle: coreEnd * .pi / 180, clockwise: false)
        let clipPath = outerArc.copy(strokingWithWidth: arcWidth, lineCap: .round, lineJoin: .round, miterLimit: 10)

        context.saveGState()
        context.addPath(clipPath)
        context.clip()

        let trackColor = flash.flatMap { ink.withAlphaComponent(dim).blended(withFraction: $0.amount, of: .systemBlue) }
            ?? ink.withAlphaComponent(dim)

        for i in 0..<4 {
            let launchScale = min(max(launch?.volume(i) ?? 1, 0), 1)
            guard launchScale > 0 else { continue }
            let segStart = visualStart + CGFloat(i) * (segmentSpan + gap)
            let segEnd = segStart + segmentSpan
            let mid = (segStart + segEnd) / 2
            let half = (segmentSpan / 2) * launchScale

            // Dim track for this segment.
            strokeArcSegment(in: context, radius: arcRadius, width: arcWidth + 0.8,
                             startDeg: mid - half, endDeg: mid + half, color: trackColor)

            // Solid proportional fill clipped cleanly to this segment's angular range.
            let fill = min(max(level * 4 - Double(i), 0), 1)
            if fill > 0 {
                let activeEnd = (mid - half) + (2 * half) * CGFloat(fill)
                let baseColor = volumeColor(at: i)
                let color = flash.flatMap { baseColor.blended(withFraction: $0.amount, of: .systemBlue) } ?? baseColor
                strokeArcSegment(in: context, radius: arcRadius, width: arcWidth + 0.8,
                                 startDeg: mid - half, endDeg: activeEnd, color: color)
            }
        }

        context.restoreGState()
    }

    private static func strokeArcSegment(in context: CGContext, radius: CGFloat, width: CGFloat,
                                         startDeg: CGFloat, endDeg: CGFloat, color: NSColor) {
        guard endDeg > startDeg else { return }
        let path = CGMutablePath()
        path.addArc(center: center, radius: radius,
                    startAngle: startDeg * .pi / 180, endAngle: endDeg * .pi / 180, clockwise: false)
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(width)
        context.setLineCap(.butt)
        context.addPath(path)
        context.strokePath()
    }

    private static func grow(around point: NSPoint, by scale: CGFloat) {
        guard scale != 1, let context = NSGraphicsContext.current?.cgContext else { return }
        context.translateBy(x: point.x * (1 - scale), y: point.y * (1 - scale))
        context.scaleBy(x: scale, y: scale)
    }
}
