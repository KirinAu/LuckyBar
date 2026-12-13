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
            .accessibilityHint("Shows networks you can switch to")

            if switcher.isExpanded { details.padding(.leading, 30) }
        }
    }

    private var summary: String {
        switch state {
        case .off: return "Off"
        case .disconnected: return "Not connected"
        case .connected: return currentSSID ?? "Connected"
        }
    }

    @ViewBuilder private var details: some View {
        HStack {
            Toggle("Wi-Fi", isOn: Binding(get: { state != .off },
                                          set: { switcher.setPower($0, completion: refresh) }))
                .toggleStyle(.switch).controlSize(.mini).labelsHidden()
            Text(state == .off ? "Off" : "On").foregroundStyle(.secondary)
            Spacer()
            if switcher.isScanning {
                ProgressView().controlSize(.small)
            } else if state != .off {
                Button(action: switcher.scan) { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.plain).accessibilityLabel("Scan again")
            }
        }
        if !switcher.canReadNames, currentSSID == nil { permission }
        if state != .off {
            if switcher.networks.isEmpty {
                Text(switcher.isScanning ? "Looking for networks…" : "No networks found")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(spacing: 0) { ForEach(switcher.networks) { row($0) } }
                }
                .frame(height: min(CGFloat(switcher.networks.count) * 28, 196))
            }
        }
        if let ssid = switcher.passwordPrompt { passwordField(ssid) }
        if let message = switcher.message {
            Text(message).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
        }
        Button("Wi-Fi Settings…") { open("x-apple.systempreferences:com.apple.wifi-settings-extension") }
            .buttonStyle(.plain).font(.caption).foregroundStyle(.secondary)
    }

    @ViewBuilder private var permission: some View {
        Text("macOS needs Location permission to show the name of your current network.")
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Button(switcher.authorization == .notDetermined ? "Allow…" : "Open Location Settings…") {
            if switcher.authorization == .notDetermined {
                switcher.requestPermission()
            } else {
                open("x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")
            }
        }
        .controlSize(.small)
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
                    if network.hasPassword { Text("Remembered").font(.caption).foregroundStyle(.secondary) }
                    if !network.isOpen { Image(systemName: "lock.fill").font(.caption).foregroundStyle(.secondary) }
                    Image(systemName: "wifi", variableValue: network.rssi >= -65 ? 1 : network.rssi >= -75 ? 0.6 : 0.3)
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
            Text("Password for “\(ssid)”").font(.caption)
            HStack {
                SecureField("Password", text: $switcher.password).textFieldStyle(.roundedBorder).onSubmit { submit(ssid) }
                Button("Join") { submit(ssid) }.disabled(switcher.password.isEmpty || switcher.joining != nil)
            }
            Toggle("Remember in my keychain", isOn: $switcher.rememberPassword).font(.caption)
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
