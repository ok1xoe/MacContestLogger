import Foundation
import Testing
@testable import MCLCore

/// The serial line of a hamlib model from `rigctl --dump-caps` (MCL-145).
@Suite struct HamlibRigCapsTests {

    static func caps(port: String, speed: String?) -> String {
        var lines = ["Caps dump for model: 3073", "Model name:\tIC-7300", "Mfg name:\tIcom", "Port type:\t" + port]
        if let speed {
            lines.append("Serial speed: " + speed)
        }
        lines.append("Write delay: 0ms, timeout 1000ms, 3 retry")
        return lines.joined(separator: "\n")
    }

    @Test func theSerialLineIsRead() {
        #expect(HamlibRigCaps.serialLine(Self.caps(port: "RS-232", speed: "4800..115200 baud, 8N1, ctrl=NONE"))
                == .init(minBaud: 4_800, maxBaud: 115_200, dataBits: 8, parity: .none, stopBits: 1, flow: .none))
        let yaesu = HamlibRigCaps.serialLine(Self.caps(port: "RS-232", speed: "4800..38400 baud, 8N2, ctrl=CTS/RTS"))
        #expect(yaesu == .init(minBaud: 4_800, maxBaud: 38_400, dataBits: 8, parity: .none, stopBits: 2,
                               flow: .hardware))
        #expect(yaesu?.defaultBaud == 38_400)
        #expect(yaesu?.frame == "8N2")
        let even = HamlibRigCaps.serialLine(Self.caps(port: "RS-232", speed: "1200..9600 baud, 7E1, ctrl=XONXOFF"))
        #expect(even?.parity == .even && even?.dataBits == 7 && even?.flow == .xonxoff && even?.frame == "7E1")
    }

    @Test func aRigNotOnASerialLineGivesNothing() {
        #expect(HamlibRigCaps.serialLine(Self.caps(port: "Network link", speed: "0..0 baud, 0N0, ctrl=NONE")) == nil)
        #expect(HamlibRigCaps.serialLine(Self.caps(port: "RS-232", speed: nil)) == nil)
        #expect(HamlibRigCaps.serialLine(Self.caps(port: "RS-232", speed: "fast")) == nil)
        #expect(HamlibRigCaps.serialLine("") == nil)
    }

    /// The runner path: a stand-in for `rigctl` (a shell script printing a caps dump), never the real hamlib.
    @Test func theCapsComeFromTheBinary() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rigcaps-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let script = dir.appendingPathComponent("rigctl")
        try """
        #!/bin/sh
        [ "$1" = "-m" ] && [ "$2" = "2031" ] && [ "$3" = "--dump-caps" ] || exit 1
        echo "Port type:\tRS-232"
        echo "Serial speed: 4800..115200 baud, 8N1, ctrl=CTS/RTS"
        """.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        #expect(HamlibRigCaps.serialLine(model: 2031, binary: script.path)?.flow == .hardware)
        #expect(HamlibRigCaps.serialLine(model: 9999, binary: script.path) == nil)
        #expect(HamlibRigCaps.serialLine(model: 2031, binary: dir.appendingPathComponent("missing").path) == nil)
    }
}
