import SwiftUI

/// AlDente-inspired live power flow card adapted to LuckyBar's native popover aesthetic.
struct PowerFlowView: View {
    let power: PowerSnapshot
    let battery: Battery?

    private var mode: PowerSnapshot.FlowMode {
        power.flowMode(isPluggedIn: battery?.isPluggedIn ?? true,
                       isCharging: battery?.isCharging ?? false)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            flowDiagram
            if let summary = breakdownText {
                Text(summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            if hasBatteryMeta {
                HStack(spacing: 12) {
                    if let temp = power.temperature {
                        HStack(spacing: 4) {
                            Image(systemName: "thermometer.medium")
                            Text(String(format: "%.1f°C", temp)).monospacedDigit()
                        }
                    }
                    if let cycles = power.cycleCount {
                        HStack(spacing: 4) {
                            Image(systemName: "clock.arrow.circlepath")
                            Text(tr("\(cycles) cycles", "循环 \(cycles) 次")).monospacedDigit()
                        }
                    }
                    Spacer(minLength: 0)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
    }

    private var hasBatteryMeta: Bool {
        battery != nil && (power.temperature != nil || power.cycleCount != nil)
    }

    @ViewBuilder private var flowDiagram: some View {
        switch mode {
        case .batteryOnly(let watts):
            HStack(spacing: 6) {
                nodeBox(symbol: batterySymbol(battery), tint: dischargeTint(watts), width: 38)
                flowBar(text: PowerSnapshot.formatWatts(watts),
                        tint: dischargeTint(watts),
                        direction: .right,
                        compact: false)
                nodeBox(symbol: deviceSymbol, tint: .secondary, width: 38)
            }
        case .adapterOnly(let watts):
            HStack(spacing: 6) {
                nodeBox(symbol: "powerplug.fill", tint: .green, width: 38)
                flowBar(text: PowerSnapshot.formatWatts(watts),
                        tint: .green,
                        direction: .right,
                        compact: false)
                nodeBox(symbol: deviceSymbol, tint: .secondary, width: 38)
            }
        case .charging(let adapter, _, let charge):
            HStack(spacing: 5) {
                nodeBox(symbol: "powerplug.fill", tint: .green, width: 32)
                flowBar(text: PowerSnapshot.formatWatts(adapter),
                        tint: .green,
                        direction: .right,
                        compact: true)
                nodeBox(symbol: deviceSymbol, tint: .secondary, width: 32)
                flowBar(text: "+\(PowerSnapshot.formatWatts(charge))",
                        tint: .green,
                        direction: .right,
                        compact: true)
                nodeBox(symbol: "battery.100.bolt", tint: .green, width: 32)
            }
        case .hybridDischarge(let adapter, _, let discharge):
            HStack(spacing: 5) {
                nodeBox(symbol: "powerplug.fill", tint: .green, width: 32)
                flowBar(text: PowerSnapshot.formatWatts(adapter),
                        tint: .green,
                        direction: .right,
                        compact: true)
                nodeBox(symbol: deviceSymbol, tint: .secondary, width: 32)
                flowBar(text: PowerSnapshot.formatWatts(discharge),
                        tint: .orange,
                        direction: .left,
                        compact: true)
                nodeBox(symbol: batterySymbol(battery), tint: .orange, width: 32)
            }
        }
    }

    private func nodeBox(symbol: String, tint: Color, width: CGFloat) -> some View {
        Image(systemName: symbol)
            .font(.system(size: width >= 36 ? 14 : 12.5, weight: .medium))
            .foregroundStyle(tint)
            .frame(width: width, height: 36)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.primary.opacity(0.055))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.75)
            )
    }

    private enum FlowDirection { case left, right }

    private func flowBar(text: String, tint: Color, direction: FlowDirection, compact: Bool) -> some View {
        let gradient = LinearGradient(
            colors: direction == .right
                ? [tint.opacity(0.03), tint.opacity(0.22)]
                : [tint.opacity(0.22), tint.opacity(0.03)],
            startPoint: .leading,
            endPoint: .trailing
        )
        return ZStack {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(0.04))
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(gradient)
            HStack(spacing: 0) {
                if direction == .left {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(tint.opacity(0.55))
                        .padding(.leading, compact ? 5 : 9)
                }
                Spacer(minLength: 0)
                if direction == .right {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(tint.opacity(0.55))
                        .padding(.trailing, compact ? 5 : 9)
                }
            }
            Text(text)
                .font(.system(size: compact ? 11.5 : 13, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.leading, compact ? (direction == .left ? 14 : 6) : 20)
                .padding(.trailing, compact ? (direction == .right ? 14 : 6) : 20)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 36)
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(tint.opacity(0.22), lineWidth: 0.75)
        )
    }

    private var breakdownText: String? {
        switch mode {
        case .batteryOnly, .adapterOnly:
            return nil
        case .charging(let adapter, let system, let charge):
            let s = PowerSnapshot.formatWatts(system)
            let a = PowerSnapshot.formatWatts(adapter)
            let c = PowerSnapshot.formatWatts(charge)
            return tr("System \(s) · Adapter \(a) · Charging \(c)",
                      "整机 \(s) · 电源 \(a) · 充电 \(c)")
        case .hybridDischarge(let adapter, let system, let discharge):
            let s = PowerSnapshot.formatWatts(system)
            let a = PowerSnapshot.formatWatts(adapter)
            let d = PowerSnapshot.formatWatts(discharge)
            return tr("System \(s) · Adapter \(a) · Battery \(d)",
                      "整机 \(s) · 电源 \(a) · 电池 \(d)")
        }
    }

    private var accessibilityText: String {
        let s = PowerSnapshot.formatWatts(power.systemWatts)
        var parts = [tr("System power \(s)", "整机功耗 \(s)")]
        if let temp = power.temperature {
            parts.append(tr("Battery temperature \(String(format: "%.1f", temp))°C",
                            "电池温度 \(String(format: "%.1f", temp))°C"))
        }
        if let cycles = power.cycleCount {
            parts.append(tr("\(cycles) charge cycles", "循环次数 \(cycles) 次"))
        }
        return parts.joined(separator: ", ")
    }

    private var deviceSymbol: String {
        battery == nil ? "desktopcomputer" : "laptopcomputer"
    }

    private func dischargeTint(_ watts: Double) -> Color {
        if watts >= 45 { return .red }
        if watts >= 25 { return .orange }
        return .accentColor
    }

    private func batterySymbol(_ battery: Battery?) -> String {
        guard let level = battery?.level else { return "battery.75" }
        switch level {
        case 0.875...: return "battery.100"
        case 0.625...: return "battery.75"
        case 0.375...: return "battery.50"
        case 0.125...: return "battery.25"
        default: return "battery.0"
        }
    }
}
