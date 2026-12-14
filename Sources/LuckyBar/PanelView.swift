import ServiceManagement
import SwiftUI

struct PanelView: View {
    let monitor: SystemMonitor
    let switcher: WiFiSwitcher

    @AppStorage(AppLanguage.key) private var language = AppLanguage.system

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PanelContentView(monitor: monitor, switcher: switcher)
            Divider()
            PanelFooterView()
        }
        .padding(16)
        .frame(width: 310)
        .typesetForAppLanguage()
        .id(language) // rebuilds every text as soon as the language changes
    }
}

/// Observes live system metrics independently from the Customize menu so periodic refreshes never
/// rebuild an open NSMenu or collapse its submenus.
private struct PanelContentView: View {
    @ObservedObject var monitor: SystemMonitor
    let switcher: WiFiSwitcher

    @AppStorage("showMemory") private var showMemory = true
    @AppStorage("showStorage") private var showStorage = true
    @AppStorage("showCPU") private var showCPU = true
    @AppStorage("showPower") private var showPower = true
    @AppStorage("showStatus") private var showStatus = true
    @AppStorage("expandOutputs") private var expandOutputs = false

    private var s: Snapshot { monitor.snapshot }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if showMemory {
                UsageRow(icon: "memorychip", title: tr("Memory", "内存"), fraction: s.memory.fraction,
                         detail: usageText(s.memory, style: .memory))
            }
            if showStorage {
                UsageRow(icon: "internaldrive", title: tr("Storage", "储存空间"), fraction: s.storage.fraction,
                         detail: usageText(s.storage, style: .file))
            }
            if showCPU {
                UsageRow(icon: "cpu", title: "CPU", fraction: s.cpu, detail: nil)
            }
            if showPower, (!showStatus || s.battery == nil), let power = s.power {
                standalonePowerSection(power)
            }
            if showStatus {
                if showMemory || showStorage || showCPU || (showPower && s.battery == nil && s.power != nil) { Divider() }
                statusRows
            }
        }
    }

    @ViewBuilder private var statusRows: some View {
        WiFiSection(switcher: switcher, state: s.wifi, currentSSID: s.ssid, refresh: monitor.refresh)
        if let battery = s.battery {
            VStack(alignment: .leading, spacing: 8) {
                InfoRow(icon: batteryIcon(battery),
                        title: tr("Battery", "电池"), value: percent(battery.level), detail: batteryDetail(battery))
                if showPower, let power = s.power {
                    PowerFlowView(power: power, battery: battery)
                }
            }
        }
        HStack(spacing: 10) {
            Button(action: monitor.toggleMute) {
                Image(systemName: s.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill").frame(width: 20)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(s.isMuted ? tr("Unmute", "取消静音") : tr("Mute", "静音"))
            if let volume = s.volume {
                Slider(value: Binding(get: { volume }, set: monitor.setVolume), in: 0...1)
                    .accessibilityLabel(tr("Volume", "音量"))
                Text(s.isMuted ? tr("Muted", "静音") : percent(volume))
                    .monospacedDigit().foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .trailing)
            } else {
                Text(tr("No volume control", "无法调节音量")).foregroundStyle(.secondary)
                Spacer()
            }
            Button { withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { expandOutputs.toggle() } } label: {
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    .rotationEffect(.degrees(expandOutputs ? 90 : 0))
                    .frame(width: 14, height: 18).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("Choose sound output", "选择声音输出"))
        }
        if expandOutputs {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(s.outputs, content: outputRow)
                Button(tr("Sound Settings…", "声音设置…")) {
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

    private func standalonePowerSection(_ power: PowerSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "bolt.fill").frame(width: 20)
                Text(tr("Power", "功耗")).fontWeight(.medium)
                Spacer()
                Text(PowerSnapshot.formatWatts(power.systemWatts)).monospacedDigit()
            }
            PowerFlowView(power: power, battery: s.battery)
        }
    }

    private func batteryIcon(_ battery: Battery) -> String {
        if battery.isCharging { return "battery.100.bolt" }
        if battery.isPluggedIn { return "powerplug.fill" }
        switch battery.level {
        case 0.875...: return "battery.100"
        case 0.625...: return "battery.75"
        case 0.375...: return "battery.50"
        case 0.125...: return "battery.25"
        default: return "battery.0"
        }
    }

    private func batteryDetail(_ b: Battery) -> String {
        let time = b.minutesLeft.map { $0 >= 60 ? tr("\($0 / 60) h \($0 % 60) min", "\($0 / 60) 小时 \($0 % 60) 分钟") : tr("\($0) min", "\($0) 分钟") }
        if b.isCharging { return tr("Charging", "正在充电") + (time.map { tr(" · \($0) until full", " · \($0)后充满") } ?? "") }
        if b.isPluggedIn {
            return b.level >= 0.995 ? tr("Fully charged · Using power adapter", "已充满 · 正在使用电源适配器")
                : tr("Using power adapter · Charging on hold at \(percent(b.level))",
                     "正在使用电源适配器 · 已在 \(percent(b.level)) 暂停充电")
        }
        return (b.isLowPowerMode ? tr("Low Power Mode", "低电量模式") : tr("On battery", "正在使用电池"))
            + (time.map { tr(" · \($0) left", " · 剩余 \($0)") } ?? "")
    }

    private func usageText(_ u: Usage, style: ByteCountFormatter.CountStyle) -> String {
        let used = ByteCountFormatter.string(fromByteCount: Int64(u.used), countStyle: style)
        let total = ByteCountFormatter.string(fromByteCount: Int64(u.total), countStyle: style)
        return tr("\(used) of \(total) used", "已用 \(used)，共 \(total)")
    }
}

/// Separate view with no dependency on `SystemMonitor` so live telemetry ticks never rebuild the
/// Customize menu while it is open.
private struct PanelFooterView: View {
    @AppStorage("showMemory") private var showMemory = true
    @AppStorage("showStorage") private var showStorage = true
    @AppStorage("showCPU") private var showCPU = true
    @AppStorage("showPower") private var showPower = true
    @AppStorage("showStatus") private var showStatus = true
    @AppStorage(Island.positionKey) private var islandPosition = IslandPosition.sides
    @AppStorage(MeterStyle.key) private var meterStyle = MeterStyle.both
    @AppStorage(StatusIcon.powerInMenuBarKey) private var showMenuBarPower = false
    @AppStorage(GlassStyle.key) private var glassStyle = GlassStyle.regular
    @AppStorage(AppLanguage.key) private var language = AppLanguage.system

    var body: some View {
        HStack {
            Menu(tr("Customize", "自定")) {
                Toggle(tr("Memory", "内存"), isOn: $showMemory)
                Toggle(tr("Storage", "储存空间"), isOn: $showStorage)
                Toggle("CPU", isOn: $showCPU)
                Toggle(tr("Power", "功耗"), isOn: $showPower)
                Toggle(tr("Wi-Fi, Battery, Volume", "Wi-Fi、电池、音量"), isOn: $showStatus)
                Divider()
                Picker(tr("Activity Bars", "活动条"), selection: $meterStyle) {
                    Text(tr("CPU and Memory", "CPU 和内存")).tag(MeterStyle.both)
                    Text(tr("CPU Only", "仅 CPU")).tag(MeterStyle.cpu)
                    Text(tr("Memory Only", "仅内存")).tag(MeterStyle.memory)
                    Text(tr("Off", "关闭")).tag(MeterStyle.off)
                }
                Toggle(tr("Power in Menu Bar", "菜单栏显示功耗"), isOn: $showMenuBarPower)
                Picker(tr("Network Speed", "网速"), selection: $islandPosition) {
                    Text(tr("Beside the Notch", "刘海两侧")).tag(IslandPosition.sides)
                    Text(tr("Below the Notch", "刘海下方")).tag(IslandPosition.below)
                    Text(tr("Off", "关闭")).tag(IslandPosition.off)
                }
                if #available(macOS 26.0, *) {
                    Picker(tr("Glass Style", "玻璃质感"), selection: $glassStyle) {
                        Text(tr("Liquid Glass (Default)", "标准液体玻璃")).tag(GlassStyle.regular)
                        Text(tr("Clear Tinted", "清透液体玻璃")).tag(GlassStyle.softClear)
                        Text(tr("Ultra Clear", "极致通透")).tag(GlassStyle.clear)
                    }
                }
                // Named in both languages so it can be found from either.
                Picker(tr("Language (语言)", "语言 (Language)"), selection: $language) {
                    Text(tr("Same as System", "跟随系统")).tag(AppLanguage.system)
                    Text(verbatim: "English").tag(AppLanguage.english)
                    Text(verbatim: "简体中文").tag(AppLanguage.chinese)
                }
                Divider()
                Toggle(tr("Open at Login", "登录时打开"), isOn: Binding(
                    get: { SMAppService.mainApp.status == .enabled }, set: setOpenAtLogin))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            Spacer()
            Button(tr("Quit", "退出")) { NSApp.terminate(nil) }.buttonStyle(.plain)
        }
        .foregroundStyle(.secondary)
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
