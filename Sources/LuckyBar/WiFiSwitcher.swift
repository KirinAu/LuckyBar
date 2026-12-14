import CoreLocation
import CoreWLAN
import Foundation
import os

struct WiFiNetwork: Identifiable, Equatable {
    var ssid: String
    var rssi: Int
    var isSaved: Bool // known to macOS
    var hasPassword = false // remembered by this app, so joining needs no typing
    var isOpen: Bool
    var isEnterprise: Bool
    var isPersonalHotspot = false
    var id: String { ssid }
}

/// Scans for networks and nearby Apple Instant Hotspots, and joins them.
/// CoreWLAN calls block, so they run on a background queue.
final class WiFiSwitcher: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var isExpanded = false
    @Published var networks: [WiFiNetwork] = []
    @Published var hotspots: [PersonalHotspot] = []
    @Published private(set) var isScanning = false
    @Published private(set) var joining: String?
    @Published var passwordPrompt: String?
    @Published var password = "" // typed text, cleared as soon as it is submitted
    @Published var rememberPassword = true
    @Published var message: String?
    @Published private(set) var authorization: CLAuthorizationStatus = .notDetermined

    private let log = Logger(subsystem: "local.luckybar", category: "wifi")
    private let queue = DispatchQueue(label: "wifi-switcher", qos: .userInitiated)
    private let location = CLLocationManager()
    private let hotspotManager = HotspotManager()
    private var found: [String: CWNetwork] = [:] // only touched on `queue`

    /// macOS hides network names from apps without Location permission.
    var canReadNames: Bool { authorization == .authorizedAlways }

    override init() {
        super.init()
        location.delegate = self
        authorization = location.authorizationStatus
        hotspotManager.onUpdate = { [weak self] list in
            self?.hotspots = list
        }
    }

    func toggleExpanded() {
        isExpanded.toggle()
        passwordPrompt = nil
        password = ""
        message = nil
        if isExpanded {
            startHotspotBrowsing()
            scan()
        } else {
            stopHotspotBrowsing()
        }
    }

    func startHotspotBrowsing() {
        guard CWWiFiClient.shared().interface()?.powerOn() == true else { return }
        hotspotManager.startBrowsing()
    }

    func stopHotspotBrowsing() {
        hotspotManager.stopBrowsing()
    }

    func requestPermission() { location.requestWhenInUseAuthorization() }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorization = manager.authorizationStatus
        if isExpanded { scan() }
    }

    func scan() {
        guard !isScanning else { return }
        isScanning = true
        queue.async { [self] in
            var list: [WiFiNetwork] = []
            var failure: String?
            if let interface = CWWiFiClient.shared().interface(), interface.powerOn() {
                do {
                    let profiles = interface.configuration()?.networkProfiles.array as? [CWNetworkProfile] ?? []
                    let saved = Set(profiles.compactMap(\.ssid))
                    let knownHotspots = Set(profiles.compactMap { profile -> String? in
                        guard let ssid = profile.ssid,
                              (profile.value(forKey: "isPersonalHotspot") as? Bool) == true else { return nil }
                        return ssid
                    })
                    found = [:]
                    for network in try interface.scanForNetworks(withName: nil) {
                        guard let ssid = network.ssid, !ssid.isEmpty, ssid != "<redacted>" else { continue }
                        // One name can come from several access points; keep the strongest.
                        if let other = found[ssid], other.rssiValue >= network.rssiValue { continue }
                        found[ssid] = network
                    }
                    list = found.map { ssid, network in
                        WiFiNetwork(ssid: ssid, rssi: network.rssiValue, isSaved: saved.contains(ssid),
                                    hasPassword: PasswordStore.hasPassword(for: ssid),
                                    isOpen: network.supportsSecurity(.none),
                                    isEnterprise: [.wpaEnterprise, .wpaEnterpriseMixed, .wpa2Enterprise, .wpa3Enterprise,
                                                   .enterprise].contains { network.supportsSecurity($0) },
                                    isPersonalHotspot: knownHotspots.contains(ssid))
                    }.sorted { ($0.isSaved ? 1 : 0, $0.rssi) > ($1.isSaved ? 1 : 0, $1.rssi) }
                } catch {
                    failure = tr("Scan failed: \(error.localizedDescription)", "扫描失败：\(error.localizedDescription)")
                }
            }
            DispatchQueue.main.async {
                self.isScanning = false
                if let failure { self.message = failure } else { self.networks = list }
            }
        }
    }

    func setPower(_ on: Bool, completion: @escaping () -> Void) {
        message = nil
        queue.async {
            var failure: String?
            do { try CWWiFiClient.shared().interface()?.setPower(on) } catch { failure = error.localizedDescription }
            DispatchQueue.main.async {
                self.message = failure
                if !on {
                    self.networks = []
                    self.hotspots = []
                    self.stopHotspotBrowsing()
                }
                completion()
                // The radio needs a moment before it can scan.
                if on, failure == nil {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                        if self.isExpanded { self.startHotspotBrowsing() }
                        self.scan()
                    }
                }
            }
        }
    }

    func select(_ network: WiFiNetwork) {
        guard joining == nil else { return }
        message = nil
        passwordPrompt = nil
        // macOS never hands its saved passwords to other apps, and trying without one drops the
        // current connection before failing. So ask first unless this app remembers the password.
        if network.isOpen || network.hasPassword {
            join(network, password: nil)
        } else if network.isEnterprise {
            message = tr("“\(network.ssid)” needs a work or school sign-in. Join it in Wi-Fi Settings.",
                         "“\(network.ssid)”需要单位或学校账户登录，请在 Wi-Fi 设置中加入。")
        } else {
            passwordPrompt = network.ssid
        }
    }

    /// `password` is what the user just typed; nil means an open network or a remembered password.
    func join(_ network: WiFiNetwork, password: String?) {
        guard joining == nil else { return }
        joining = network.ssid
        message = nil
        let remember = rememberPassword
        queue.async { [self] in
            let failure = attempt(network, password: password)
            var saveFailed = false
            if failure == nil, let password, remember {
                saveFailed = !PasswordStore.save(password, for: network.ssid)
            }
            DispatchQueue.main.async {
                self.joining = nil
                if let failure {
                    self.message = tr("Could not join “\(network.ssid)”: \(failure)",
                                      "无法加入“\(network.ssid)”：\(failure)")
                    if !network.isOpen, !network.isEnterprise { self.passwordPrompt = network.ssid }
                } else {
                    self.passwordPrompt = nil
                    if password != nil, remember, !saveFailed,
                       let i = self.networks.firstIndex(where: { $0.ssid == network.ssid }) {
                        self.networks[i].hasPassword = true
                    }
                    if saveFailed {
                        self.message = tr("Joined, but the password could not be saved to your keychain.",
                                          "已加入，但密码未能保存到钥匙串。")
                    }
                }
            }
        }
    }

    /// Wakes a nearby iPhone/iPad Instant Hotspot over Continuity and associates with its Wi-Fi AP.
    func joinHotspot(_ hotspot: PersonalHotspot, onConnected: @escaping () -> Void) {
        guard joining == nil else { return }
        joining = hotspot.name
        message = nil
        passwordPrompt = nil
        hotspotManager.enable(hotspot) { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let error):
                DispatchQueue.main.async {
                    self.joining = nil
                    self.message = tr("Could not connect to “\(hotspot.name)”: \(error.localizedDescription)",
                                      "无法连接到“\(hotspot.name)”：\(error.localizedDescription)")
                }
            case .success(let info):
                self.queue.async {
                    let failure = self.associateHotspot(ssid: info.ssid, password: info.password)
                    DispatchQueue.main.async {
                        self.joining = nil
                        if let failure {
                            self.message = tr("Could not join “\(hotspot.name)”: \(failure)",
                                              "无法加入“\(hotspot.name)”：\(failure)")
                        } else {
                            onConnected()
                            self.scan()
                        }
                    }
                }
            }
        }
    }

    private func associateHotspot(ssid: String, password: String) -> String? {
        guard let interface = CWWiFiClient.shared().interface() else {
            return tr("No Wi-Fi hardware.", "没有 Wi-Fi 硬件。")
        }
        // The iPhone may need a moment after Continuity wakeup before its AP beacon appears.
        var target: CWNetwork?
        for attemptIndex in 0..<5 {
            if let matches = try? interface.scanForNetworks(withName: ssid),
               let best = matches.max(by: { $0.rssiValue < $1.rssiValue }) {
                target = best
                break
            }
            if attemptIndex < 4 { Thread.sleep(forTimeInterval: 1.0) }
        }
        guard let target else {
            return tr("Personal Hotspot did not appear in time.", "未能及时搜索到该个人热点。")
        }
        do {
            try interface.associate(to: target, password: password.isEmpty ? nil : password)
            return nil
        } catch {
            let code = (error as NSError).code
            log.error("Hotspot join failed, code \(code)")
            return "\(error.localizedDescription) (\(code))"
        }
    }

    /// Returns nil on success, otherwise the reason.
    private func attempt(_ network: WiFiNetwork, password: String?) -> String? {
        guard let interface = CWWiFiClient.shared().interface() else { return tr("No Wi-Fi hardware.", "没有 Wi-Fi 硬件。") }
        guard let target = found[network.ssid] else { return tr("The network is no longer in range.", "该网络已不在范围内。") }
        let secret = password ?? (network.isOpen ? nil : PasswordStore.password(for: network.ssid))
        guard secret != nil || network.isOpen else { return tr("Enter the password to continue.", "请输入密码以继续。") }
        do {
            try interface.associate(to: target, password: secret)
            return nil
        } catch {
            let code = (error as NSError).code
            log.error("Join failed, code \(code), password supplied: \(secret != nil)")
            return "\(error.localizedDescription) (\(code))"
        }
    }
}
