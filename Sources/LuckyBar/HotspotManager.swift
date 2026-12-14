import Foundation
import ObjectiveC
import os

/// A nearby Apple Instant Hotspot (iPhone / iPad) discovered over Continuity.
struct PersonalHotspot: Identifiable, Equatable {
    var id: String
    var name: String
    var battery: Int // 0...100
    var signal: Int // 0...4
    var networkType: String? // "5G", "LTE", "4G", etc.
    var isIPad: Bool
}

@objc private protocol SFRemoteHotspotSessionBridge: NSObjectProtocol {
    @objc var delegate: AnyObject? { get set }
    @objc func startBrowsing()
    @objc func stopBrowsing()
    @objc(enableRemoteHotspotForDevice:withCompletionHandler:)
    func enableRemoteHotspot(forDevice device: AnyObject,
                             withCompletionHandler handler: @escaping (AnyObject?, NSError?) -> Void)
}

/// Discovers and wakes nearby iPhone/iPad Personal Hotspots via Sharing.framework's
/// `SFRemoteHotspotSession` (loaded dynamically so it degrades gracefully if unavailable).
final class HotspotManager: NSObject {
    var onUpdate: (([PersonalHotspot]) -> Void)?

    private let log = Logger(subsystem: "local.luckybar", category: "hotspot")
    private var session: SFRemoteHotspotSessionBridge?
    private var devicesByID: [String: AnyObject] = [:]
    private var isBrowsing = false

    private static let sharingLoaded: Bool = {
        Bundle(path: "/System/Library/PrivateFrameworks/Sharing.framework")?.load() ?? false
    }()

    override init() {
        super.init()
        guard Self.sharingLoaded,
              let cls = NSClassFromString("SFRemoteHotspotSession") as? NSObject.Type else {
            return
        }
        let raw = cls.init()
        guard raw.responds(to: NSSelectorFromString("startBrowsing")),
              raw.responds(to: NSSelectorFromString("stopBrowsing")),
              raw.responds(to: NSSelectorFromString("enableRemoteHotspotForDevice:withCompletionHandler:")) else {
            return
        }
        let bridged = unsafeBitCast(raw, to: SFRemoteHotspotSessionBridge.self)
        bridged.delegate = self
        session = bridged
    }

    deinit {
        stopBrowsing()
    }

    func startBrowsing() {
        guard let session, !isBrowsing else { return }
        isBrowsing = true
        session.startBrowsing()
    }

    func stopBrowsing() {
        guard let session, isBrowsing else { return }
        isBrowsing = false
        session.stopBrowsing()
    }

    /// Asks the iPhone/iPad over Continuity to spin up its Personal Hotspot and returns the
    /// live SSID and passphrase to associate with via CoreWLAN.
    func enable(_ hotspot: PersonalHotspot,
                completion: @escaping (Result<(ssid: String, password: String), Error>) -> Void) {
        guard let session, let device = devicesByID[hotspot.id] else {
            let err = NSError(domain: "local.luckybar.hotspot", code: 1,
                              userInfo: [NSLocalizedDescriptionKey: tr("Hotspot is no longer in range.", "该个人热点已不在范围内。")])
            completion(.failure(err))
            return
        }
        session.enableRemoteHotspot(forDevice: device) { [weak self] info, error in
            if let error {
                self?.log.error("Instant Hotspot enable failed: \(error.localizedDescription)")
                completion(.failure(error))
                return
            }
            guard let infoObj = info as? NSObject,
                  let ssid = infoObj.value(forKey: "name") as? String, !ssid.isEmpty else {
                let err = NSError(domain: "local.luckybar.hotspot", code: 2,
                                  userInfo: [NSLocalizedDescriptionKey: tr("Could not start Personal Hotspot.", "无法启动个人热点。")])
                completion(.failure(err))
                return
            }
            let password = (infoObj.value(forKey: "password") as? String) ?? ""
            completion(.success((ssid: ssid, password: password)))
        }
    }

    // MARK: - SFRemoteHotspotSessionDelegate

    @objc(session:updatedFoundDevices:)
    func session(_ session: AnyObject, updatedFoundDevices devices: [AnyObject]) {
        var nextMap: [String: AnyObject] = [:]
        var list: [PersonalHotspot] = []
        for raw in devices {
            guard let obj = raw as? NSObject,
                  let name = obj.value(forKey: "deviceName") as? String, !name.isEmpty else { continue }
            let id = (obj.value(forKey: "deviceIdentifier") as? String) ?? name
            let battery = (obj.value(forKey: "batteryLife") as? NSNumber)?.intValue ?? 0
            let signal = (obj.value(forKey: "signalStrength") as? NSNumber)?.intValue ?? 0
            let rawType = (obj.value(forKey: "networkType") as? NSNumber)?.intValue ?? 0
            let model = (obj.value(forKey: "model") as? String) ?? ""
            nextMap[id] = raw
            list.append(PersonalHotspot(
                id: id,
                name: name,
                battery: min(max(battery, 0), 100),
                signal: min(max(signal, 0), 4),
                networkType: Self.networkLabel(for: rawType),
                isIPad: model.localizedCaseInsensitiveContains("ipad")
            ))
        }
        list.sort { ($0.signal, $0.name) > ($1.signal, $1.name) }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.devicesByID = nextMap
            self.onUpdate?(list)
        }
    }

    private static func networkLabel(for code: Int) -> String? {
        switch code {
        case 1: return "1x"
        case 2: return "GPRS"
        case 3: return "EDGE"
        case 4: return "3G"
        case 5: return "HSDPA"
        case 6: return "4G"
        case 7: return "LTE"
        case 8: return "5G"
        default: return nil
        }
    }
}
