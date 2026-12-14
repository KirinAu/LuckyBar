import Foundation
import IOKit

/// Live power and battery telemetry read directly from AppleSMC with AppleSmartBattery fallback.
struct PowerSnapshot: Equatable {
    /// Total power currently drawn by the Mac (watts, >= 0).
    var systemWatts: Double
    /// Power drawn from the external adapter (watts, >= 0). Zero when running on battery.
    var adapterWatts: Double
    /// Net battery power (watts): positive while charging, negative while discharging, ~0 when idle.
    var batteryWatts: Double
    /// Battery temperature in Celsius, if reported.
    var temperature: Double?
    /// Battery charge cycle count, if reported.
    var cycleCount: Int?

    enum FlowMode: Equatable {
        /// Running on battery: Battery -> Mac.
        case batteryOnly(watts: Double)
        /// Plugged in, battery idle/full/on hold: Adapter -> Mac.
        case adapterOnly(watts: Double)
        /// Plugged in and charging: Adapter -> Mac + Battery.
        case charging(adapter: Double, system: Double, battery: Double)
        /// Plugged in, but system load exceeds adapter so battery supplements: Adapter -> Mac <- Battery.
        case hybridDischarge(adapter: Double, system: Double, battery: Double)
    }

    func flowMode(isPluggedIn: Bool, isCharging: Bool) -> FlowMode {
        if !isPluggedIn {
            let watts = systemWatts > 0.05 ? systemWatts : abs(batteryWatts)
            return .batteryOnly(watts: max(0, watts))
        }
        if batteryWatts >= 0.3 || (isCharging && batteryWatts > 0.1) {
            let charge = max(0, batteryWatts)
            let adapter = adapterWatts > 0.1 ? adapterWatts : (systemWatts + charge)
            let system = systemWatts > 0.05 ? systemWatts : max(0, adapter - charge)
            return .charging(adapter: adapter, system: system, battery: charge)
        }
        if batteryWatts <= -0.3 && adapterWatts >= 0.3 {
            let discharge = abs(batteryWatts)
            let system = systemWatts > 0.05 ? systemWatts : (adapterWatts + discharge)
            return .hybridDischarge(adapter: adapterWatts, system: system, battery: discharge)
        }
        let watts = systemWatts > 0.05 ? systemWatts : adapterWatts
        return .adapterOnly(watts: max(0, watts))
    }

    static func formatWatts(_ watts: Double) -> String {
        let value = max(0, watts)
        return value >= 100 ? String(format: "%.0f W", value) : String(format: "%.1f W", value)
    }

    static func compactWatts(_ watts: Double) -> String {
        let value = max(0, watts)
        return value >= 100 ? String(format: "%.0fW", value) : String(format: "%.1fW", value)
    }
}

/// Reads real-time wattage and battery thermals from AppleSMC (zero-root on Apple Silicon),
/// falling back to AppleSmartBattery IORegistry properties when SMC keys are unavailable.
final class PowerMonitor {
    private let smc = SMCReader()
    private var lastCycleRead: TimeInterval?
    private var cachedCycleCount: Int?

    func read(battery: Battery?, forceSlowRead: Bool = false) -> PowerSnapshot? {
        let now = ProcessInfo.processInfo.systemUptime
        let smcSystem = smc.readFloat("PSTR")
        let smcAdapter = smc.readFloat("PDTR") ?? smcAdapterFromVI()
        let smcBattery = smcBatteryPower()
        let smcTemp = smcTemperature()

        let needBatteryRegistry = smcSystem == nil
            || smcAdapter == nil
            || (battery != nil && (smcBattery == nil || smcTemp == nil))
            || (battery != nil && (forceSlowRead || lastCycleRead.map({ now - $0 >= 30 }) ?? true))

        var reg: SmartBatteryData?
        if needBatteryRegistry {
            reg = SmartBatteryData.read()
            if let cycles = reg?.cycleCount {
                cachedCycleCount = cycles
                lastCycleRead = now
            }
        }

        let isPluggedIn = battery?.isPluggedIn ?? true
        let system = smcSystem ?? reg?.systemWatts
        var adapter = smcAdapter ?? reg?.adapterWatts
        var batt = smcBattery ?? reg?.batteryWatts

        guard system != nil || adapter != nil || batt != nil else { return nil }

        // Clamp idle sensor noise (e.g. 0.0001 W on PDTR while unplugged).
        if !isPluggedIn || (adapter ?? 0) < 0.2 {
            adapter = 0
        }
        if let b = batt, abs(b) < 0.15 {
            batt = 0
        }

        let finalAdapter = max(0, adapter ?? 0)
        var finalBattery = battery == nil ? 0 : (batt ?? 0)
        if !isPluggedIn && finalBattery > 0 {
            finalBattery = -finalBattery
        }

        var finalSystem = max(0, system ?? 0)
        if finalSystem < 0.05 {
            if !isPluggedIn {
                finalSystem = abs(finalBattery)
            } else if finalAdapter > 0 {
                finalSystem = max(0, finalAdapter - finalBattery)
            }
        }

        return PowerSnapshot(
            systemWatts: finalSystem,
            adapterWatts: finalAdapter,
            batteryWatts: finalBattery,
            temperature: smcTemp ?? reg?.temperature,
            cycleCount: battery != nil ? (reg?.cycleCount ?? cachedCycleCount) : nil
        )
    }

    private func smcAdapterFromVI() -> Double? {
        guard let v = smc.readFloat("VD0R"), let i = smc.readFloat("ID0R") else { return nil }
        return max(0, v * i)
    }

    private func smcBatteryPower() -> Double? {
        guard let rawV = smc.readUInt16("B0AV"), let rawI = smc.readInt16("B0AC") else { return nil }
        // Apple Silicon SMC stores ui16/si16 in little-endian; sanity-check voltage range (3V..30V).
        let mv: UInt16
        let ma: Int16
        if rawV >= 3_000 && rawV <= 30_000 {
            mv = rawV
            ma = rawI
        } else {
            let swappedV = rawV.byteSwapped
            guard swappedV >= 3_000 && swappedV <= 30_000 else { return nil }
            mv = swappedV
            ma = rawI.byteSwapped
        }
        return (Double(mv) * Double(ma)) / 1_000_000.0
    }

    private func smcTemperature() -> Double? {
        for key in ["TB0T", "TB1T", "TB2T"] {
            if let temp = smc.readTemperature(key), temp > 0 && temp < 90 {
                return temp
            }
        }
        return nil
    }
}

// MARK: - AppleSmartBattery IORegistry fallback & cycle count

private struct SmartBatteryData {
    var systemWatts: Double?
    var adapterWatts: Double?
    var batteryWatts: Double?
    var temperature: Double?
    var cycleCount: Int?

    static func read() -> SmartBatteryData? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }

        var unmanaged: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &unmanaged, kCFAllocatorDefault, 0) == kIOReturnSuccess,
              let dict = unmanaged?.takeRetainedValue() as? [String: Any] else { return nil }

        var data = SmartBatteryData()
        data.cycleCount = (dict["CycleCount"] as? NSNumber)?.intValue

        if let rawTemp = (dict["Temperature"] as? NSNumber)?.doubleValue, rawTemp > 0 {
            let celsius = rawTemp > 100 ? rawTemp / 100.0 : rawTemp
            if celsius > 0 && celsius < 90 { data.temperature = celsius }
        }

        if let telemetry = dict["PowerTelemetryData"] as? [String: Any] {
            if let load = (telemetry["SystemLoad"] as? NSNumber)?.doubleValue, load >= 0 {
                data.systemWatts = load / 1000.0
            }
            if let powerIn = (telemetry["SystemPowerIn"] as? NSNumber)?.doubleValue, powerIn >= 0 {
                data.adapterWatts = powerIn / 1000.0
            }
            if let battNum = telemetry["BatteryPower"] as? NSNumber {
                let signedMilliwatts = Int64(bitPattern: battNum.uint64Value)
                data.batteryWatts = Double(signedMilliwatts) / 1000.0
            }
        }

        if data.batteryWatts == nil,
           let voltage = (dict["Voltage"] as? NSNumber)?.doubleValue,
           let ampNum = (dict["InstantAmperage"] ?? dict["Amperage"]) as? NSNumber {
            let signedMilliamps = Int64(bitPattern: ampNum.uint64Value)
            data.batteryWatts = (voltage * Double(signedMilliamps)) / 1_000_000.0
        }

        return data
    }
}

// MARK: - AppleSMC user-client reader

private final class SMCReader {
    private var service: io_service_t = IO_OBJECT_NULL
    private var connection: io_connect_t = 0
    private var keyInfoCache: [String: KeyInfo?] = [:]

    private struct KeyInfo {
        let size: UInt32
        let type: UInt32
    }

    // Kernel ABI layout for AppleSMCClient (exact 80-byte struct).
    private struct Vers {
        var major: UInt8 = 0
        var minor: UInt8 = 0
        var build: UInt8 = 0
        var reserved: UInt8 = 0
        var release: UInt16 = 0
    }

    private struct PLimitData {
        var version: UInt16 = 0
        var length: UInt16 = 0
        var cpuPLimit: UInt32 = 0
        var gpuPLimit: UInt32 = 0
        var memPLimit: UInt32 = 0
    }

    private struct RawKeyInfo {
        var dataSize: UInt32 = 0
        var dataType: UInt32 = 0
        var dataAttributes: UInt8 = 0
    }

    private typealias Bytes32 = (
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
    )

    private struct KeyData {
        var key: UInt32 = 0
        var vers = Vers()
        var pLimitData = PLimitData()
        var keyInfo = RawKeyInfo()
        var padding: UInt16 = 0
        var result: UInt8 = 0
        var status: UInt8 = 0
        var data8: UInt8 = 0
        var data32: UInt32 = 0
        var bytes: Bytes32 = (
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
        )
    }

    private static let kSMCReadKey: UInt8 = 5
    private static let kSMCGetKeyInfo: UInt8 = 9
    private static let typeFloat = fourCC("flt ")
    private static let typeSP78 = fourCC("sp78")
    private static let typeUI16 = fourCC("ui16")
    private static let typeSI16 = fourCC("si16")

    init() {
        precondition(MemoryLayout<KeyData>.stride == 80)
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard svc != IO_OBJECT_NULL else { return }
        var conn: io_connect_t = 0
        if IOServiceOpen(svc, mach_task_self_, 0, &conn) == kIOReturnSuccess {
            service = svc
            connection = conn
        } else {
            IOObjectRelease(svc)
        }
    }

    deinit {
        if connection != 0 { IOServiceClose(connection) }
        if service != IO_OBJECT_NULL { IOObjectRelease(service) }
    }

    func readFloat(_ key: String) -> Double? {
        guard let (info, bytes) = readBytes(key),
              info.type == Self.typeFloat, bytes.count == 4 else { return nil }
        let bits = UInt32(bytes[0])
            | (UInt32(bytes[1]) << 8)
            | (UInt32(bytes[2]) << 16)
            | (UInt32(bytes[3]) << 24)
        let value = Double(Float(bitPattern: bits))
        return value.isFinite ? value : nil
    }

    func readTemperature(_ key: String) -> Double? {
        guard let (info, bytes) = readBytes(key) else { return nil }
        if info.type == Self.typeFloat, bytes.count == 4 {
            let bits = UInt32(bytes[0])
                | (UInt32(bytes[1]) << 8)
                | (UInt32(bytes[2]) << 16)
                | (UInt32(bytes[3]) << 24)
            let value = Double(Float(bitPattern: bits))
            return value.isFinite ? value : nil
        }
        if info.type == Self.typeSP78, bytes.count == 2 {
            let raw = Int16(bitPattern: (UInt16(bytes[0]) << 8) | UInt16(bytes[1]))
            return Double(raw) / 256.0
        }
        return nil
    }

    func readUInt16(_ key: String) -> UInt16? {
        guard let (info, bytes) = readBytes(key),
              info.type == Self.typeUI16, bytes.count == 2 else { return nil }
        #if arch(arm64)
        return UInt16(bytes[0]) | (UInt16(bytes[1]) << 8)
        #else
        return (UInt16(bytes[0]) << 8) | UInt16(bytes[1])
        #endif
    }

    func readInt16(_ key: String) -> Int16? {
        guard let (info, bytes) = readBytes(key),
              info.type == Self.typeSI16, bytes.count == 2 else { return nil }
        #if arch(arm64)
        let raw = UInt16(bytes[0]) | (UInt16(bytes[1]) << 8)
        #else
        let raw = (UInt16(bytes[0]) << 8) | UInt16(bytes[1])
        #endif
        return Int16(bitPattern: raw)
    }

    private func readBytes(_ key: String) -> (KeyInfo, [UInt8])? {
        guard connection != 0 else { return nil }
        let info: KeyInfo
        if let cached = keyInfoCache[key] {
            guard let found = cached else { return nil }
            info = found
        } else {
            var input = KeyData()
            input.key = Self.fourCC(key)
            input.data8 = Self.kSMCGetKeyInfo
            guard let output = call(input), output.keyInfo.dataSize > 0, output.keyInfo.dataSize <= 32 else {
                keyInfoCache[key] = .some(nil)
                return nil
            }
            info = KeyInfo(size: output.keyInfo.dataSize, type: output.keyInfo.dataType)
            keyInfoCache[key] = info
        }

        var input = KeyData()
        input.key = Self.fourCC(key)
        input.keyInfo.dataSize = info.size
        input.data8 = Self.kSMCReadKey
        guard let output = call(input) else { return nil }
        let data = withUnsafeBytes(of: output.bytes) { Array($0.prefix(Int(info.size))) }
        return (info, data)
    }

    private func call(_ input: KeyData) -> KeyData? {
        var inp = input
        var out = KeyData()
        var outSize = MemoryLayout<KeyData>.stride
        let kr = IOConnectCallStructMethod(connection, 2, &inp, MemoryLayout<KeyData>.stride, &out, &outSize)
        guard kr == kIOReturnSuccess, out.result == 0 else { return nil }
        return out
    }

    private static func fourCC(_ s: String) -> UInt32 {
        s.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
    }
}
