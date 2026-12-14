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
        // Always use appearance-aware drawing when a battery badge is present so the frosted
        // foreground capsule renders with proper light/dark glass translucency instead of template monochrome.
        let isTinted = s.battery != nil || tint != nil || flash != nil || volumeLevel > 0
        let trailingWidth = powerWidth(for: s, showPower: showPower)
        let size = NSSize(width: displaySize + reservedWidth + trailingWidth, height: displaySize)
        let image = NSImage(size: size, flipped: false) { _ in
            // A template image only needs alpha; with a tint, labelColor follows the menu bar's appearance.
            let ink: NSColor = isTinted ? .labelColor : .black
            NSGraphicsContext.current?.saveGraphicsState()
            NSGraphicsContext.current?.cgContext.scaleBy(x: displaySize / side, y: displaySize / side)
            let ringColor = tint ?? ink
            drawBattery(s.battery, ink: ink, tint: ringColor, launch: launch)
            drawPower(s.battery, ink: ink, ringTint: ringColor, launch: launch)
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

    /// Places a frosted foreground capsule over the continuous top of the battery ring, diffusing
    /// the ring smoothly through the glass layer behind the percentage, bolt or plug.
    private static func drawPower(_ battery: Battery?, ink: NSColor, ringTint: NSColor, launch: LaunchAnimation?) {
        let amount = launch?.power ?? 1
        guard let battery, amount > 0, let context = NSGraphicsContext.current?.cgContext else { return }
        let isDark = NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let onPower = battery.isCharging || battery.isPluggedIn
        let percent = Int((battery.level * 100).rounded())
        let font = numberFont(size: percent >= 100 ? 5.6 : 6.4)
        let number = NSAttributedString(string: "\(percent)", attributes: [
            .font: font, .foregroundColor: ink, .kern: -0.25
        ])
        let contentWidth = onPower ? 4.4 : number.size().width
        let pillWidth = min(max(contentWidth + (percent >= 100 ? 2.4 : 2.8), 7.4), 13.4)
        let pillHeight: CGFloat = 5.9
        let pillCenter = NSPoint(x: center.x, y: 16.55)
        let pillRect = NSRect(x: pillCenter.x - pillWidth / 2, y: pillCenter.y - pillHeight / 2,
                              width: pillWidth, height: pillHeight)
        let pillRadius = pillHeight / 2
        let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: pillRadius, yRadius: pillRadius)
        let pillCGPath = CGPath(roundedRect: pillRect, cornerWidth: pillRadius, cornerHeight: pillRadius, transform: nil)
        let clampedAmount = min(amount, 1)

        context.saveGState()
        defer { context.restoreGState() }
        grow(around: pillCenter, by: amount)

        // 1. Softly clear the crisp ring strictly inside the glass capsule, then re-render the
        //    exact continuous battery ring through a multi-pass optical blur so it visibly passes
        //    behind the frosted surface without competing with the foreground glyph.
        context.saveGState()
        context.setAlpha(clampedAmount)
        context.setBlendMode(.clear)
        context.addPath(pillCGPath)
        context.fillPath()
        context.restoreGState()

        // 2. Subtle elevation shadow so the frosted badge reads as a foreground layer.
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -0.35), blur: 1.0,
                          color: NSColor.black.withAlphaComponent(isDark ? 0.45 : 0.16).cgColor)
        let glassBase = isDark
            ? NSColor(srgbRed: 0.16, green: 0.17, blue: 0.20, alpha: 0.62 * clampedAmount)
            : NSColor(srgbRed: 0.96, green: 0.97, blue: 0.99, alpha: 0.66 * clampedAmount)
        glassBase.setFill()
        pillPath.fill()
        context.restoreGState()

        // 3. Diffused pass-through of the continuous battery ring inside the frosted capsule.
        context.saveGState()
        context.addPath(pillCGPath)
        context.clip()
        for (blurWidth, alpha) in [(CGFloat(4.2), CGFloat(0.11)),
                                   (CGFloat(3.1), CGFloat(0.16)),
                                   (CGFloat(2.2), CGFloat(0.18))] {
            drawBattery(battery, ink: ink, tint: ringTint, launch: launch,
                        lineWidth: blurWidth, alphaMultiplier: alpha * clampedAmount)
        }
        // Subtle top-to-bottom frosted glass sheen.
        let sheenColors = isDark
            ? [NSColor.white.withAlphaComponent(0.16 * clampedAmount).cgColor,
               NSColor.white.withAlphaComponent(0.03 * clampedAmount).cgColor]
            : [NSColor.white.withAlphaComponent(0.55 * clampedAmount).cgColor,
               NSColor.white.withAlphaComponent(0.18 * clampedAmount).cgColor]
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                     colors: sheenColors as CFArray, locations: [0, 1]) {
            context.drawLinearGradient(gradient,
                                       start: CGPoint(x: pillRect.midX, y: pillRect.maxY),
                                       end: CGPoint(x: pillRect.midX, y: pillRect.minY),
                                       options: [])
        }
        context.restoreGState()

        // 4. Crisp translucent glass rim separating the foreground pill from both the ring and menu bar.
        let border = isDark
            ? NSColor.white.withAlphaComponent(0.28 * clampedAmount)
            : NSColor.black.withAlphaComponent(0.16 * clampedAmount)
        let borderRect = pillRect.insetBy(dx: 0.25, dy: 0.25)
        let borderPath = NSBezierPath(roundedRect: borderRect, xRadius: borderRect.height / 2, yRadius: borderRect.height / 2)
        borderPath.lineWidth = 0.5
        border.setStroke()
        borderPath.stroke()

        // 5. Foreground battery percentage, bolt or plug centered cleanly on top of the frosted layer.
        guard onPower else {
            let line = CTLineCreateWithAttributedString(number)
            let glyphBounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            context.textMatrix = .identity
            context.textPosition = CGPoint(x: pillCenter.x - glyphBounds.midX,
                                           y: pillCenter.y - glyphBounds.midY)
            CTLineDraw(line, context)
            return
        }
        ink.setFill()
        if battery.isCharging {
            let bolt = NSBezierPath()
            let points: [(CGFloat, CGFloat)] = [
                (10.65, 18.85), (8.25, 16.25), (9.7, 16.25),
                (9.35, 14.25), (11.75, 16.85), (10.3, 16.85)
            ]
            bolt.move(to: NSPoint(x: points[0].0, y: points[0].1))
            for p in points.dropFirst() { bolt.line(to: NSPoint(x: p.0, y: p.1)) }
            bolt.close()
            bolt.fill()
        } else {
            // Upright plug centered comfortably inside the frosted capsule.
            NSBezierPath(rect: NSRect(x: 8.8, y: 17.55, width: 0.75, height: 1.25)).fill()
            NSBezierPath(rect: NSRect(x: 10.45, y: 17.55, width: 0.75, height: 1.25)).fill()
            NSBezierPath(roundedRect: NSRect(x: 8.15, y: 15.45, width: 3.7, height: 2.3), xRadius: 0.85, yRadius: 0.85).fill()
            NSBezierPath(rect: NSRect(x: 9.6, y: 14.45, width: 0.8, height: 1.15)).fill()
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
