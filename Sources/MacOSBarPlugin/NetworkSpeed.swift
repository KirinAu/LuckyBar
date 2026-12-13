import Combine
import Darwin
import Foundation

/// Measures download and upload speed once a second while running.
final class NetworkSpeed: ObservableObject {
    @Published private(set) var down = 0.0 // bytes per second
    @Published private(set) var up = 0.0

    private var timer: Timer?
    private var last: (totals: [String: (received: UInt64, sent: UInt64)], time: TimeInterval)?

    func start() {
        guard timer == nil else { return }
        sample()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.sample() }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        last = nil
        down = 0
        up = 0
    }

    private func sample() {
        let now = ProcessInfo.processInfo.systemUptime
        let totals = Self.readTotals()
        defer { last = (totals, now) }
        guard let last, now > last.time else { return }
        var received: UInt64 = 0, sent: UInt64 = 0
        for (name, t) in totals {
            // Skip interfaces that just appeared or whose counters were reset.
            guard let old = last.totals[name], t.received >= old.received, t.sent >= old.sent else { continue }
            received += t.received - old.received
            sent += t.sent - old.sent
        }
        let newDown = Double(received) / (now - last.time), newUp = Double(sent) / (now - last.time)
        if newDown != down { down = newDown }
        if newUp != up { up = newUp }
    }

    /// 64-bit byte counters of the physical interfaces (en*). VPN and proxy tunnels are left out
    /// because their traffic also passes through a physical interface and would count twice.
    static func readTotals() -> [String: (received: UInt64, sent: UInt64)] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, 6, nil, &length, nil, 0) == 0, length > 0 else { return [:] }
        length += 4096 // room for an interface that appears between the two calls
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, 6, &buffer, &length, nil, 0) == 0 else { return [:] }

        var totals: [String: (received: UInt64, sent: UInt64)] = [:]
        buffer.withUnsafeBytes { raw in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let size = Int(raw.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
                guard size > 0 else { break }
                defer { offset += size }
                guard raw[offset + 3] == UInt8(RTM_IFINFO2),
                      offset + MemoryLayout<if_msghdr2>.size <= length else { continue }
                let message = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                guard if_indextoname(UInt32(message.ifm_index), &name) != nil else { continue }
                let interface = String(cString: name)
                if interface.hasPrefix("en") {
                    totals[interface] = (message.ifm_data.ifi_ibytes, message.ifm_data.ifi_obytes)
                }
            }
        }
        return totals
    }
}
