import ServiceManagement
import SwiftUI

struct PanelView: View {
    @ObservedObject var monitor: SystemMonitor
    let switcher: WiFiSwitcher

    @AppStorage("showMemory") private var showMemory = true
    @AppStorage("showStorage") private var showStorage = true
    @AppStorage("showCPU") private var showCPU = true
    @AppStorage("showStatus") private var showStatus = true

    @AppStorage(Island.positionKey) private var islandPosition = IslandPosition.sides

    @AppStorage(MeterStyle.key) private var meterStyle = MeterStyle.both
    @AppStorage("expandOutputs") private var expandOutputs = false

    private var s: Snapshot { monitor.snapshot }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if showMemory {
                UsageRow(icon: "memorychip", title: "Memory", fraction: s.memory.fraction,
                         detail: usageText(s.memory, style: .memory))
            }
            if showStorage {
                UsageRow(icon: "internaldrive", title: "Storage", fraction: s.storage.fraction,
                         detail: usageText(s.storage, style: .file))
            }
            if showCPU {
                UsageRow(icon: "cpu", title: "CPU", fraction: s.cpu, detail: nil)
            }
            if showStatus {
                if showMemory || showStorage || showCPU { Divider() }
                statusRows
            }
            Divider()
            footer
        }
        .padding(16)
        .frame(width: 310)
    }

    @ViewBuilder private var statusRows: some View {
        WiFiSection(switcher: switcher, state: s.wifi, currentSSID: s.ssid, refresh: monitor.refresh)
        if let battery = s.battery {
            InfoRow(icon: battery.isCharging ? "battery.100.bolt" : battery.isPluggedIn ? "powerplug.fill" : "battery.75",
                    title: "Battery", value: percent(battery.level), detail: batteryDetail(battery))
        }
        HStack(spacing: 10) {
            Button(action: monitor.toggleMute) {
                Image(systemName: s.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill").frame(width: 20)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(s.isMuted ? "Unmute" : "Mute")
            if let volume = s.volume {
                Slider(value: Binding(get: { volume }, set: monitor.setVolume), in: 0...1)
                    .accessibilityLabel("Volume")
                Text(s.isMuted ? "Muted" : percent(volume))
                    .monospacedDigit().foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .trailing)
            } else {
                Text("No volume control").foregroundStyle(.secondary)
                Spacer()
            }
            Button { withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { expandOutputs.toggle() } } label: {
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    .rotationEffect(.degrees(expandOutputs ? 90 : 0))
                    .frame(width: 14, height: 18).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Choose sound output")
        }
        if expandOutputs {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(s.outputs, content: outputRow)
                Button("Sound Settings…") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(.plain).font(.caption).foregroundStyle(.secondary).padding(.top, 6)
            }
            .padding(.leading, 30)
        }
    }

    private func outputRow(_ output: AudioOutput) -> some View {
        let isCurrent = output.id == s.currentOutput
        return Button { if !isCurrent { monitor.selectOutput(output) } } label: {
            HStack(spacing: 8) {
                Image(systemName: output.symbol).frame(width: 20)
                    .foregroundColor(isCurrent ? .accentColor : .secondary)
                Text(output.name).lineLimit(1).truncationMode(.middle)
                Spacer()
                if isCurrent { Image(systemName: "checkmark").font(.caption.weight(.bold)) }
            }
            .frame(height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var footer: some View {
        HStack {
            Menu("Customize") {
                Toggle("Memory", isOn: $showMemory)
                Toggle("Storage", isOn: $showStorage)
                Toggle("CPU", isOn: $showCPU)
                Toggle("Wi-Fi, Battery, Volume", isOn: $showStatus)
                Divider()
                Picker("Activity Bars", selection: $meterStyle) {
                    Text("CPU and Memory").tag(MeterStyle.both)
                    Text("CPU Only").tag(MeterStyle.cpu)
                    Text("Memory Only").tag(MeterStyle.memory)
                    Text("Off").tag(MeterStyle.off)
                }
                Picker("Network Speed", selection: $islandPosition) {
                    Text("Beside the Notch").tag(IslandPosition.sides)
                    Text("Below the Notch").tag(IslandPosition.below)
                    Text("Off").tag(IslandPosition.off)
                }
                Toggle("Open at Login", isOn: Binding(
                    get: { SMAppService.mainApp.status == .enabled }, set: setOpenAtLogin))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            Spacer()
            Button("Quit") { NSApp.terminate(nil) }.buttonStyle(.plain)
        }
        .foregroundStyle(.secondary)
    }

    private func batteryDetail(_ b: Battery) -> String {
        let time = b.minutesLeft.map { $0 >= 60 ? "\($0 / 60) h \($0 % 60) min" : "\($0) min" }
        if b.isCharging { return "Charging" + (time.map { " · \($0) until full" } ?? "") }
        if b.isPluggedIn {
            return b.level >= 0.995 ? "Fully charged · Using power adapter"
                : "Using power adapter · Charging on hold at \(percent(b.level))"
        }
        return (b.isLowPowerMode ? "Low Power Mode" : "On battery") + (time.map { " · \($0) left" } ?? "")
    }

    private func usageText(_ u: Usage, style: ByteCountFormatter.CountStyle) -> String {
        let used = ByteCountFormatter.string(fromByteCount: Int64(u.used), countStyle: style)
        let total = ByteCountFormatter.string(fromByteCount: Int64(u.total), countStyle: style)
        return "\(used) of \(total) used"
    }

    private func setOpenAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

private func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }

private struct UsageRow: View {
    let icon: String
    let title: String
    let fraction: Double
    let detail: String?

    private var color: Color { fraction >= 0.9 ? .red : fraction >= 0.75 ? .orange : .accentColor }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).frame(width: 20)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(title).fontWeight(.medium)
                    Spacer()
                    Text(percent(fraction)).monospacedDigit()
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.quaternary)
                        Capsule().fill(color).frame(width: max(6, g.size.width * fraction))
                    }
                }
                .frame(height: 6)
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct InfoRow: View {
    let icon: String
    let title: String
    let value: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).frame(width: 20)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(title).fontWeight(.medium)
                    Spacer()
                    Text(value).monospacedDigit()
                }
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
