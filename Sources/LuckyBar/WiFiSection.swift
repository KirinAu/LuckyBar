import SwiftUI

struct WiFiSection: View {
    @ObservedObject var switcher: WiFiSwitcher
    let state: WiFi
    let currentSSID: String?
    let refresh: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { switcher.toggleExpanded() } } label: {
                HStack(spacing: 10) {
                    Image(systemName: state == .off ? "wifi.slash" : "wifi").frame(width: 20)
                    Text("Wi-Fi").fontWeight(.medium)
                    Spacer()
                    Text(summary).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(switcher.isExpanded ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(tr("Shows networks you can switch to", "显示可以切换的网络"))

            if switcher.isExpanded { details.padding(.leading, 30) }
        }
    }

    private var summary: String {
        switch state {
        case .off: return tr("Off", "已关闭")
        case .disconnected: return tr("Not connected", "未连接")
        case .connected: return currentSSID ?? tr("Connected", "已连接")
        }
    }

    @ViewBuilder private var details: some View {
        HStack {
            Toggle("Wi-Fi", isOn: Binding(get: { state != .off },
                                          set: { switcher.setPower($0, completion: refresh) }))
                .toggleStyle(.switch).controlSize(.mini).labelsHidden()
            Text(state == .off ? tr("Off", "已关闭") : tr("On", "已打开")).foregroundStyle(.secondary)
            Spacer()
            if switcher.isScanning {
                ProgressView().controlSize(.small)
            } else if state != .off {
                Button {
                    switcher.startHotspotBrowsing()
                    switcher.scan()
                } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.plain).accessibilityLabel(tr("Scan again", "重新扫描"))
            }
        }
        if !switcher.canReadNames, currentSSID == nil { permission }
        if state != .off {
            if !switcher.hotspots.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Personal Hotspots", "个人热点"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                    ForEach(switcher.hotspots) { hotspotRow($0) }
                }
            }
            let regularNetworks = filteredRegularNetworks
            if regularNetworks.isEmpty && switcher.hotspots.isEmpty {
                Text(switcher.isScanning ? tr("Looking for networks…", "正在查找网络…") : tr("No networks found", "未找到网络"))
                    .font(.caption).foregroundStyle(.secondary)
            } else if !regularNetworks.isEmpty {
                if !switcher.hotspots.isEmpty {
                    Text(tr("Other Networks", "其他网络"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                }
                ScrollView {
                    VStack(spacing: 0) { ForEach(regularNetworks) { row($0) } }
                }
                .frame(height: min(CGFloat(regularNetworks.count) * 28, switcher.hotspots.isEmpty ? 196 : 156))
            }
        }
        if let ssid = switcher.passwordPrompt { passwordField(ssid) }
        if let message = switcher.message {
            Text(message).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
        }
        Button(tr("Wi-Fi Settings…", "Wi-Fi 设置…")) { open("x-apple.systempreferences:com.apple.wifi-settings-extension") }
            .buttonStyle(.plain).font(.caption).foregroundStyle(.secondary)
    }

    @ViewBuilder private var permission: some View {
        Text(tr("macOS needs Location permission to show the name of your current network.",
                "macOS 需要定位权限才能显示当前网络的名称。"))
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Button(switcher.authorization == .notDetermined ? tr("Allow…", "允许…")
               : tr("Open Location Settings…", "打开定位设置…")) {
            if switcher.authorization == .notDetermined {
                switcher.requestPermission()
            } else {
                open("x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")
            }
        }
        .controlSize(.small)
    }

    private var filteredRegularNetworks: [WiFiNetwork] {
        let hotspotNames = Set(switcher.hotspots.map(\.name))
        return switcher.networks.filter { !hotspotNames.contains($0.ssid) }
    }

    private func hotspotRow(_ hotspot: PersonalHotspot) -> some View {
        let isCurrent = hotspot.name == currentSSID
        return Button {
            guard !isCurrent else { return }
            switcher.joinHotspot(hotspot, onConnected: refresh)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "checkmark").font(.caption.weight(.bold))
                    .opacity(isCurrent ? 1 : 0)
                Image(systemName: "personalhotspot")
                    .font(.caption)
                    .foregroundStyle(isCurrent ? Color.accentColor : .secondary)
                Text(hotspot.name).lineLimit(1).truncationMode(.middle)
                Spacer()
                if switcher.joining == hotspot.name {
                    ProgressView().controlSize(.small)
                } else {
                    HStack(spacing: 4) {
                        if let net = hotspot.networkType {
                            Text(net)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                        Image(systemName: "cellularbars", variableValue: Double(hotspot.signal) / 4.0)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Image(systemName: hotspotBatterySymbol(hotspot.battery))
                            .font(.caption)
                            .foregroundStyle(hotspot.battery <= 20 ? Color.red : .secondary)
                    }
                    .help(tr("\(hotspot.name) · Battery \(hotspot.battery)%",
                             "\(hotspot.name) · 电量 \(hotspot.battery)%"))
                }
            }
            .frame(height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(switcher.joining != nil)
    }

    private func hotspotBatterySymbol(_ level: Int) -> String {
        switch level {
        case 88...: return "battery.100"
        case 63...: return "battery.75"
        case 38...: return "battery.50"
        case 13...: return "battery.25"
        default: return "battery.0"
        }
    }

    private func row(_ network: WiFiNetwork) -> some View {
        Button {
            guard network.ssid != currentSSID else { return }
            switcher.password = ""
            switcher.select(network)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "checkmark").font(.caption.weight(.bold))
                    .opacity(network.ssid == currentSSID ? 1 : 0)
                Text(network.ssid).lineLimit(1).truncationMode(.middle)
                Spacer()
                if switcher.joining == network.ssid {
                    ProgressView().controlSize(.small)
                } else {
                    if network.hasPassword { Text(tr("Remembered", "已记住")).font(.caption).foregroundStyle(.secondary) }
                    if !network.isOpen { Image(systemName: "lock.fill").font(.caption).foregroundStyle(.secondary) }
                    if network.isPersonalHotspot {
                        Image(systemName: "personalhotspot").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Image(systemName: "wifi", variableValue: network.rssi >= -65 ? 1 : network.rssi >= -75 ? 0.6 : 0.3)
                    }
                }
            }
            .frame(height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(switcher.joining != nil)
    }

    private func passwordField(_ ssid: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(tr("Password for “\(ssid)”", "“\(ssid)”的密码")).font(.caption)
            HStack {
                SecureField(tr("Password", "密码"), text: $switcher.password)
                    .textFieldStyle(.roundedBorder).onSubmit { submit(ssid) }
                Button(tr("Join", "加入")) { submit(ssid) }.disabled(switcher.password.isEmpty || switcher.joining != nil)
            }
            Toggle(tr("Remember in my keychain", "记住到我的钥匙串"), isOn: $switcher.rememberPassword).font(.caption)
        }
    }

    private func submit(_ ssid: String) {
        guard !switcher.password.isEmpty, let network = switcher.networks.first(where: { $0.ssid == ssid }) else { return }
        switcher.join(network, password: switcher.password)
        switcher.password = ""
    }

    private func open(_ address: String) {
        if let url = URL(string: address) { NSWorkspace.shared.open(url) }
    }
}
