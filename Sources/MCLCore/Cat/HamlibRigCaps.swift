import Foundation
import os

/// The serial line of a hamlib rig model, read from `rigctl -m <model> --dump-caps` (MCL-145): after a model is
/// picked, Settings fill the speed, data bits, parity, stop bits and flow control from it, so the user needs not
/// know the rig's serial parameters. Running `rigctl --dump-caps` only prints the model's capabilities: no serial
/// port and no rig is touched.
public enum HamlibRigCaps {

    /// `Serial speed: 4800..115200 baud, 8N1, ctrl=CTS/RTS` of an RS-232 rig.
    public struct SerialLine: Equatable, Sendable {
        public let minBaud: Int
        public let maxBaud: Int
        public let dataBits: Int
        public let parity: SerialParity
        public let stopBits: Int
        public let flow: FlowControl

        public init(minBaud: Int, maxBaud: Int, dataBits: Int, parity: SerialParity, stopBits: Int,
                    flow: FlowControl) {
            self.minBaud = minBaud
            self.maxBaud = maxBaud
            self.dataBits = dataBits
            self.parity = parity
            self.stopBits = stopBits
            self.flow = flow
        }

        /// The speed hamlib opens the port with when none is given: the model's highest.
        public var defaultBaud: Int { maxBaud }

        /// The frame as hamlib writes it: data bits, parity letter, stop bits (`8N1`).
        public var frame: String {
            "\(dataBits)\(parity.rawValue.prefix(1))\(stopBits)"
        }
    }

    /// The serial line of a `--dump-caps` output; `nil` for a rig that is not on RS-232 (network, USB-only, dummy)
    /// or an output without the line.
    public static func serialLine(_ dumpCaps: String) -> SerialLine? {
        var portType: String?
        var speed: String?
        for raw in dumpCaps.split(whereSeparator: \.isNewline) {
            let line = String(raw)
            if line.hasPrefix("Port type:") {
                portType = String(line.dropFirst("Port type:".count)).trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("Serial speed:") {
                speed = String(line.dropFirst("Serial speed:".count)).trimmingCharacters(in: .whitespaces)
            }
        }
        guard portType == "RS-232", let speed else { return nil }
        // „4800..115200 baud", „8N1", „ctrl=CTS/RTS".
        let parts: [String] = speed.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count >= 2 else { return nil }
        let rates: [Int] = parts[0].split(separator: " ").first.map {
            $0.components(separatedBy: "..").compactMap { Int($0) }
        } ?? []
        guard rates.count == 2, rates[0] > 0, rates[1] >= rates[0] else { return nil }
        let frame: [Character] = Array(parts[1])
        guard frame.count == 3, let data = Int(String(frame[0])), let stop = Int(String(frame[2])),
              let parity = parityOf(frame[1]) else { return nil }
        let control: String = parts.count > 2 && parts[2].hasPrefix("ctrl=")
            ? String(parts[2].dropFirst("ctrl=".count)) : "NONE"
        let flow: FlowControl
        switch control.uppercased() {
        case "CTS/RTS", "RTS/CTS", "HARDWARE": flow = .hardware
        case "XONXOFF", "XON/XOFF": flow = .xonxoff
        default: flow = .none
        }
        return SerialLine(minBaud: rates[0], maxBaud: rates[1], dataBits: data, parity: parity, stopBits: stop,
                          flow: flow)
    }

    static func parityOf(_ letter: Character) -> SerialParity? {
        switch letter {
        case "N": return SerialParity.none
        case "E": return .even
        case "O": return .odd
        case "M": return .mark
        case "S": return .space
        default: return nil
        }
    }

    /// `rigctl -m <model> --dump-caps` of the installed hamlib, read as `serialLine`; `nil` without hamlib, for an
    /// unknown model or a rig not on a serial line. Blocks: run it off the main thread.
    public static func serialLine(model: Int) -> SerialLine? {
        serialLine(model: model, binary: HamlibBinary.resolve("rigctl"))
    }

    static func serialLine(model: Int, binary: String) -> SerialLine? {
        let output = OSAllocatedUnfairLock(initialState: "")
        let runner = ProcessRunner(executable: binary, arguments: ["-m", String(model), "--dump-caps"]) { line in
            output.withLock { $0 += line + "\n" }
        }
        do {
            try runner.start()
        } catch {
            return nil
        }
        runner.waitForOutput(timeoutMs: 5_000)
        runner.waitForExit(timeoutMs: 5_000)
        return serialLine(output.withLock { $0 })
    }
}
