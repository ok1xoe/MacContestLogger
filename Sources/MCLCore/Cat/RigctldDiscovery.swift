import Darwin
import Foundation

/// A running `rigctld` that answered the protocol: where it listens, the rig behind it and what the rig is tuned to.
public struct RigctldInstance: Equatable, Sendable, Identifiable {
    public let host: String
    public let port: Int
    /// „Mfg Model" from `\dump_caps`; `nil` when the daemon did not tell.
    public let model: String?
    public let freqHz: Int64
    /// The rig's mode as hamlib names it (`USB`, `CW`, `PKTUSB`…).
    public let mode: String

    public var id: String { host + ":" + String(port) }

    public init(host: String, port: Int, model: String?, freqHz: Int64, mode: String) {
        self.host = host
        self.port = port
        self.model = model
        self.freqHz = freqHz
        self.mode = mode
    }
}

/// Finds running `rigctld` daemons: on this Mac (ports 4532–4540) or, on an explicit request, in the local IPv4
/// network (/24 around each of the Mac's addresses, ports 4532 and 4534). A port counts only when it answers the
/// rigctld protocol, not merely when it accepts a connection. Only reading commands are sent (`f`, `m`, `s`,
/// `\dump_caps`): the rig is never set and never keyed. Every call blocks: run it off the main thread.
public enum RigctldDiscovery {

    /// A host and port to probe.
    public struct Target: Hashable, Sendable {
        public let host: String
        public let port: Int

        public init(host: String, port: Int) {
            self.host = host
            self.port = port
        }
    }

    /// The ports a daemon on this Mac is looked for on (the default 4532 and the next ones a second rig or a
    /// rotator setup would take).
    public static let localPorts: [Int] = Array(4532...4540)
    /// The ports probed on the other hosts of the network: the default and the usual second rig.
    public static let networkPorts: [Int] = [4532, 4534]
    /// Connect and read timeout of one probe.
    public static let probeTimeoutMs = 400
    /// Probes at once.
    public static let parallelism = 32

    /// The targets on this Mac.
    public static func localTargets(ports: [Int] = localPorts) -> [Target] {
        ports.map { Target(host: "127.0.0.1", port: $0) }
    }

    /// The targets of the local network: every other host of the /24 around each `addresses` entry (an address
    /// and its netmask, both dotted IPv4); a narrower network than /24 is kept to its own hosts. Loopback and
    /// link-local (169.254.x.x) networks are skipped.
    public static func networkTargets(addresses: [(address: String, netmask: String)],
                                      ports: [Int] = networkPorts) -> [Target] {
        var hosts: [UInt32] = []
        var own: Set<UInt32> = []
        for entry in addresses {
            guard let address = ipv4(entry.address), let mask = ipv4(entry.netmask) else { continue }
            let first: UInt32 = address >> 24
            if first == 127 || (address >> 16) == 0xA9FE {
                continue
            }
            own.insert(address)
            // At most a /24: a wider network (a /16 at home or work) is cut to the /24 the Mac is in.
            let effective: UInt32 = mask | 0xFFFF_FF00
            let network: UInt32 = address & effective
            let broadcast: UInt32 = network | ~effective
            guard broadcast > network + 1 else { continue }
            for host in (network + 1)..<broadcast where !hosts.contains(host) {
                hosts.append(host)
            }
        }
        return hosts.filter { !own.contains($0) }.flatMap { host in
            ports.map { Target(host: dotted(host), port: $0) }
        }
    }

    /// The Mac's IPv4 addresses with their netmasks (up interfaces, no loopback).
    public static func interfaceAddresses() -> [(address: String, netmask: String)] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return [] }
        defer { freeifaddrs(list) }
        var out: [(address: String, netmask: String)] = []
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let entry: ifaddrs = pointer.pointee
            let flags = Int32(entry.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0, let addr = entry.ifa_addr, let mask = entry.ifa_netmask,
                  addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            let address: UInt32 = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                UInt32(bigEndian: $0.pointee.sin_addr.s_addr)
            }
            let netmask: UInt32 = mask.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                UInt32(bigEndian: $0.pointee.sin_addr.s_addr)
            }
            out.append((dotted(address), dotted(netmask)))
        }
        return out
    }

    /// One probe: connects, reads the frequency and the mode (the rig answers = a rigctld) and asks for the model.
    /// `nil` = nothing listens, it is not a rigctld or it did not answer in time.
    public static func probe(_ target: Target, timeoutMs: Int = probeTimeoutMs) -> RigctldInstance? {
        // A log of its own: the scan's failed connections stay out of the CAT log window.
        let log = CatTrafficLog(maxLines: 50)
        guard let client = try? RigctldClient(host: target.host, port: target.port, timeoutMs: timeoutMs, log: log)
        else { return nil }
        defer { client.close() }
        guard let state = try? client.read() else { return nil }
        let model: String? = (try? client.sendRaw("\\dump_caps")).flatMap { reply in
            reply.code == 0 ? modelName(reply.lines) : nil
        }
        return RigctldInstance(host: target.host, port: target.port, model: model, freqHz: state.freqHz,
                               mode: state.rawMode)
    }

    /// Probes the targets `parallelism` at a time; the answering daemons in the targets' order.
    public static func scan(_ targets: [Target], parallelism: Int = parallelism,
                            probe: @escaping @Sendable (Target) -> RigctldInstance? = { probe($0) })
        -> [RigctldInstance] {
        let found = OSAllocatedResults(count: targets.count)
        let queue = DispatchQueue(label: "mcl.rigctld-discovery", attributes: .concurrent)
        let slots = DispatchSemaphore(value: max(parallelism, 1))
        let group = DispatchGroup()
        for (index, target) in targets.enumerated() {
            slots.wait()
            group.enter()
            queue.async {
                defer {
                    slots.signal()
                    group.leave()
                }
                if let instance = probe(target) {
                    found.set(index, instance)
                }
            }
        }
        group.wait()
        return found.values()
    }

    /// „Mfg name" and „Model name" of a `\dump_caps` reply (`Icom IC-7300`); `nil` without a model name.
    static func modelName(_ lines: [String]) -> String? {
        func value(_ key: String) -> String? {
            lines.first { $0.hasPrefix(key) }.map {
                String($0.dropFirst(key.count)).trimmingCharacters(in: .whitespaces)
            }.flatMap { $0.isEmpty ? nil : $0 }
        }
        guard let model = value("Model name:") else { return nil }
        guard let maker = value("Mfg name:"), !model.hasPrefix(maker) else { return model }
        return maker + " " + model
    }

    static func ipv4(_ text: String) -> UInt32? {
        let parts: [Substring] = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var value: UInt32 = 0
        for part in parts {
            guard let byte = UInt8(part) else { return nil }
            value = value << 8 | UInt32(byte)
        }
        return value
    }

    static func dotted(_ value: UInt32) -> String {
        [24, 16, 8, 0].map { String((value >> UInt32($0)) & 0xFF) }.joined(separator: ".")
    }
}

/// The scan's results by target index (written from the probe threads).
private final class OSAllocatedResults: @unchecked Sendable {
    private let lock = NSLock()
    private var slots: [RigctldInstance?]

    init(count: Int) {
        slots = Array(repeating: nil, count: count)
    }

    func set(_ index: Int, _ instance: RigctldInstance) {
        lock.withLock { slots[index] = instance }
    }

    func values() -> [RigctldInstance] {
        lock.withLock { slots.compactMap { $0 } }
    }
}
