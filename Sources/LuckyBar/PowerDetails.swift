import Foundation
import IOKit

/// Where the power is going right now, as macOS reports it for the internal battery.
struct PowerDetails: Equatable {
    /// What the Mac itself uses, in watts.
    var systemWatts: Double?
    /// Drawn from the power adapter, in watts; nil on battery.
    var adapterWatts: Double?
    /// Positive while the battery charges, negative while it supplies the Mac.
    var batteryWatts: Double?
    /// The adapter's rating, in watts.
    var adapterRating: Int?
    var cycleCount: Int?
    /// Full charge capacity compared with the original design, like System Settings shows it.
    var health: Double?

    /// Reads the battery's IORegistry entry; needs no permission. Nil on Macs without a battery.
    static func read() -> PowerDetails? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }
        var unmanaged: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &unmanaged, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let properties = unmanaged?.takeRetainedValue() as? [String: Any] else { return nil }

        func number(_ key: String, in dictionary: [String: Any]? = nil) -> Int? {
            ((dictionary ?? properties)[key] as? NSNumber)?.intValue
        }
        let telemetry = properties["PowerTelemetryData"] as? [String: Any]
        let pluggedIn = (properties["ExternalConnected"] as? Bool) ?? false

        var details = PowerDetails()
        // Millivolts times milliamps; the current is negative while discharging.
        if let volts = number("Voltage"), let amps = number("InstantAmperage") ?? number("Amperage") {
            details.batteryWatts = Double(volts) * Double(amps) / 1_000_000
        }
        if pluggedIn, let input = number("SystemPowerIn", in: telemetry) {
            details.adapterWatts = Double(input) / 1000
        }
        if let load = number("SystemLoad", in: telemetry), load > 0 {
            details.systemWatts = Double(load) / 1000
        } else if !pluggedIn, let battery = details.batteryWatts {
            details.systemWatts = abs(battery)
        } else {
            details.systemWatts = details.adapterWatts
        }
        if pluggedIn, let watts = number("Watts", in: properties["AdapterDetails"] as? [String: Any]), watts > 0 {
            details.adapterRating = watts
        }
        details.cycleCount = number("CycleCount")
        let data = properties["BatteryData"] as? [String: Any]
        if let design = number("DesignCapacity", in: data), design > 0,
           let full = number("NominalChargeCapacity", in: data) ?? number("AppleRawMaxCapacity") {
            details.health = min(Double(full) / Double(design), 1)
        }
        return details
    }
}
