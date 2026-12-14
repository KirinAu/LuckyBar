import SwiftUI

/// AlDente-inspired live power flow card with split two-line branches during charging
/// (top line: charging battery, bottom line: powering the Mac) and hybrid discharge.
struct PowerFlowView: View {
    let power: PowerSnapshot
    let battery: Battery?

    private static let singleHeight: CGFloat = 36
    private static let branchHeight: CGFloat = 31
    private static let branchSpacing: CGFloat = 6
    private static var stackedHeight: CGFloat { branchHeight * 2 + branchSpacing }

    private var mode: PowerSnapshot.FlowMode {
        power.flowMode(isPluggedIn: battery?.isPluggedIn ?? true,
                       isCharging: battery?.isCharging ?? false)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            flowDiagram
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
                nodeBox(symbol: batterySymbol(battery), tint: dischargeTint(watts),
                        width: 38, height: Self.singleHeight)
                flowBar(text: PowerSnapshot.formatWatts(watts),
                        tint: dischargeTint(watts),
                        direction: .right,
                        height: Self.singleHeight)
                nodeBox(symbol: deviceSymbol, tint: .primary.opacity(0.72),
                        width: 38, height: Self.singleHeight)
            }

        case .adapterOnly(let watts):
            HStack(spacing: 6) {
                nodeBox(symbol: "powerplug.fill", tint: .green,
                        width: 38, height: Self.singleHeight)
                flowBar(text: PowerSnapshot.formatWatts(watts),
                        tint: .green,
                        direction: .right,
                        height: Self.singleHeight)
                nodeBox(symbol: deviceSymbol, tint: .primary.opacity(0.72),
                        width: 38, height: Self.singleHeight)
            }

        case .charging(let adapter, let system, let charge):
            // Two separate parallel lines from the adapter:
            // top line feeds the battery, bottom line powers the Mac.
            HStack(spacing: 6) {
                tallNodeBox(symbol: "powerplug.fill",
                            label: PowerSnapshot.formatWatts(adapter),
                            tint: .green)
                VStack(spacing: Self.branchSpacing) {
                    HStack(spacing: 6) {
                        flowBar(text: "+\(PowerSnapshot.formatWatts(charge))",
                                tint: .green,
                                direction: .right,
                                height: Self.branchHeight)
                        nodeBox(symbol: "battery.100.bolt", tint: .green,
                                width: 34, height: Self.branchHeight)
                    }
                    HStack(spacing: 6) {
                        flowBar(text: PowerSnapshot.formatWatts(system),
                                tint: dischargeTint(system),
                                direction: .right,
                                height: Self.branchHeight)
                        nodeBox(symbol: deviceSymbol, tint: .primary.opacity(0.72),
                                width: 34, height: Self.branchHeight)
                    }
                }
            }

        case .hybridDischarge(let adapter, let system, let discharge):
            // Two separate input lines merging into the Mac (adapter + battery assist).
            HStack(spacing: 6) {
                VStack(spacing: Self.branchSpacing) {
                    HStack(spacing: 6) {
                        nodeBox(symbol: "powerplug.fill", tint: .green,
                                width: 34, height: Self.branchHeight)
                        flowBar(text: PowerSnapshot.formatWatts(adapter),
                                tint: .green,
                                direction: .right,
                                height: Self.branchHeight)
                    }
                    HStack(spacing: 6) {
                        nodeBox(symbol: batterySymbol(battery), tint: .orange,
                                width: 34, height: Self.branchHeight)
                        flowBar(text: PowerSnapshot.formatWatts(discharge),
                                tint: .orange,
                                direction: .right,
                                height: Self.branchHeight)
                    }
                }
                tallNodeBox(symbol: deviceSymbol,
                            label: PowerSnapshot.formatWatts(system),
                            tint: dischargeTint(system))
            }
        }
    }

    private func nodeBox(symbol: String, tint: Color, width: CGFloat, height: CGFloat) -> some View {
        Image(systemName: symbol)
            .font(.system(size: width >= 36 ? 14 : 13, weight: .medium))
            .foregroundStyle(tint)
            .frame(width: width, height: height)
            .background(glassTile(cornerRadius: 9, tint: nil))
    }

    private func tallNodeBox(symbol: String, label: String, tint: Color) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 14.5, weight: .medium))
                .foregroundStyle(tint)
            Text(label)
                .font(.system(size: 10.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 4)
        .frame(width: 54, height: Self.stackedHeight)
        .background(glassTile(cornerRadius: 11, tint: tint))
    }

    private enum FlowDirection { case left, right }

    private func flowBar(text: String, tint: Color, direction: FlowDirection, height: CGFloat) -> some View {
        let gradient = LinearGradient(
            colors: direction == .right
                ? [tint.opacity(0.05), tint.opacity(0.24)]
                : [tint.opacity(0.24), tint.opacity(0.05)],
            startPoint: .leading,
            endPoint: .trailing
        )
        let compact = height < 34
        return ZStack {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.42))
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(gradient)
            HStack(spacing: 0) {
                if direction == .left {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(tint.opacity(0.62))
                        .padding(.leading, 8)
                }
                Spacer(minLength: 0)
                if direction == .right {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(tint.opacity(0.62))
                        .padding(.trailing, 8)
                }
            }
            Text(text)
                .font(.system(size: compact ? 12 : 13, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .padding(.horizontal, 18)
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.45), tint.opacity(0.26)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.75
                )
        )
    }

    private func glassTile(cornerRadius: CGFloat, tint: Color?) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45))
            if let tint {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(tint.opacity(0.09))
            }
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.50), Color.primary.opacity(0.10)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.75
                )
        }
    }

    private var accessibilityText: String {
        let s = PowerSnapshot.formatWatts(power.systemWatts)
        var parts = [tr("System power \(s)", "整机功耗 \(s)")]
        if case .charging(let adapter, _, let charge) = mode {
            parts.append(tr("Adapter \(PowerSnapshot.formatWatts(adapter)), charging \(PowerSnapshot.formatWatts(charge))",
                            "电源 \(PowerSnapshot.formatWatts(adapter))，充电 \(PowerSnapshot.formatWatts(charge))"))
        } else if case .hybridDischarge(let adapter, _, let discharge) = mode {
            parts.append(tr("Adapter \(PowerSnapshot.formatWatts(adapter)), battery \(PowerSnapshot.formatWatts(discharge))",
                            "电源 \(PowerSnapshot.formatWatts(adapter))，电池放电 \(PowerSnapshot.formatWatts(discharge))"))
        }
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
