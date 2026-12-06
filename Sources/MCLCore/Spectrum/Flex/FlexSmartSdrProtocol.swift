import Foundation

/// One line the radio sends on the SmartSDR TCP command channel (port 4992): the version (`V1.0.0.0`), the client
/// handle (`H6F4EC23D`), the answer to a command (`R<seq>|<hex code>|<text>`), a status (`S<handle>|<text>`) or a
/// message (`M<hex code>|<text>`). Each line is ASCII text.
public enum FlexMessage: Equatable, Sendable {
    case version(String)
    case handle(String)
    case response(seq: Int, code: UInt32, text: String)
    case status(handle: String, body: String)
    case message(code: UInt32, text: String)

    /// `nil` for a line that is none of these (an empty line, an unknown prefix, a malformed answer).
    public static func parse(_ line: String) -> FlexMessage? {
        let trimmed: String = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return nil }
        let rest = String(trimmed.dropFirst())
        switch first {
        case "V":
            return .version(rest)
        case "H":
            return rest.isEmpty ? nil : .handle(rest)
        case "R":
            let parts: [Substring] = rest.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false)
            guard parts.count >= 2, let seq = Int(parts[0]), let code = UInt32(parts[1], radix: 16) else { return nil }
            return .response(seq: seq, code: code, text: parts.count > 2 ? String(parts[2]) : "")
        case "S":
            let parts: [Substring] = rest.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { return nil }
            return .status(handle: String(parts[0]), body: String(parts[1]))
        case "M":
            let parts: [Substring] = rest.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, let code = UInt32(parts[0], radix: 16) else { return nil }
            return .message(code: code, text: String(parts[1]))
        default:
            return nil
        }
    }

    /// The severity of a message: bits 24–25 of its number (0 information, 1 warning, 2 error, 3 fatal).
    public static func severity(ofMessage code: UInt32) -> Int {
        Int((code >> 24) & 0x3)
    }
}

/// The fields of a panadapter status (`S<handle>|display pan 0x40000000 center=14.1 bandwidth=0.2 …`) that the
/// display needs. A status carries only what changed, so every field is optional.
public struct FlexPanStatus: Equatable, Sendable {
    /// The panadapter's stream id as the radio writes it (`0x40000000`).
    public var id: String
    public var centerMHz: Double?
    public var bandwidthMHz: Double?
    public var minDbm: Double?
    public var maxDbm: Double?
    public var xPixels: Int?
    public var yPixels: Int?
    public var fps: Int?
    /// The handle of the client that owns the panadapter (`client_handle=`), when the status names it.
    public var clientHandle: String?
    /// The status says the panadapter is gone.
    public var removed: Bool

    /// `nil` when the body is not about a panadapter.
    public static func parse(_ body: String) -> FlexPanStatus? {
        let tokens: [Substring] = body.split(separator: " ", omittingEmptySubsequences: true)
        guard let kindIndex = tokens.firstIndex(where: { $0 == "pan" || $0 == "panafall" }),
              kindIndex + 1 < tokens.count else { return nil }
        // „display pan <id>" and „pan <id>" (the radio leaves out the group in some versions).
        let id = String(tokens[kindIndex + 1])
        guard id.lowercased().hasPrefix("0x"), UInt32(id.dropFirst(2), radix: 16) != nil else { return nil }
        var status = FlexPanStatus(id: id, removed: false)
        for token in tokens[(kindIndex + 2)...] {
            if token == "removed" {
                status.removed = true
                continue
            }
            let pair: [Substring] = token.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard pair.count == 2 else { continue }
            let value = String(pair[1])
            switch pair[0] {
            case "center": status.centerMHz = Double(value)
            case "bandwidth": status.bandwidthMHz = Double(value)
            case "min_dbm": status.minDbm = Double(value)
            case "max_dbm": status.maxDbm = Double(value)
            case "x_pixels", "xpixels": status.xPixels = Int(value)
            case "y_pixels", "ypixels": status.yPixels = Int(value)
            case "fps": status.fps = Int(value)
            case "client_handle": status.clientHandle = value
            default: break
            }
        }
        return status
    }

    /// The panadapter stream id as a number.
    public var streamId: UInt32? {
        UInt32(id.dropFirst(2), radix: 16)
    }
}

/// The command texts of the SmartSDR TCP API (without the `C<seq>|` prefix, which the session adds).
public enum FlexCommands {

    /// The TCP port of the command channel.
    public static let commandPort = 4992

    public static let clientGui = "client gui"
    public static let subscribePanadapters = "sub pan all"

    /// The UDP port the radio sends the streams to (once at the start of a session).
    public static func clientUdpPort(_ port: Int) -> String {
        "client udpport " + String(port)
    }

    /// Creates a panadapter with its waterfall.
    public static func createPanafall(centerHz: Int64, bandwidthHz: Int64, xPixels: Int, yPixels: Int, fps: Int,
                                      minDbm: Int, maxDbm: Int) -> String {
        "display panafall create x=\(xPixels) y=\(yPixels) fps=\(fps) center=\(mhz(centerHz))"
            + " bandwidth=\(mhz(bandwidthHz)) min_dbm=\(minDbm) max_dbm=\(maxDbm)"
    }

    /// Sets the centre, width, size and level range of a panadapter.
    public static func setPanafall(id: String, centerHz: Int64, bandwidthHz: Int64, xPixels: Int, yPixels: Int,
                                   fps: Int, minDbm: Int, maxDbm: Int) -> String {
        "display panafall set \(id) center=\(mhz(centerHz)) bandwidth=\(mhz(bandwidthHz)) xpixels=\(xPixels)"
            + " ypixels=\(yPixels) fps=\(fps) min_dbm=\(minDbm) max_dbm=\(maxDbm)"
    }

    /// Moves or widens a panadapter that is already set up.
    public static func moveAndWiden(id: String, centerHz: Int64, bandwidthHz: Int64) -> String {
        "display panafall set \(id) center=\(mhz(centerHz)) bandwidth=\(mhz(bandwidthHz))"
    }

    public static func removePanafall(id: String) -> String {
        "display panafall remove \(id)"
    }

    /// Hz as MHz with six decimals, without a locale (`14100000` → `14.100000`).
    public static func mhz(_ hz: Int64) -> String {
        let whole: Int64 = hz / 1_000_000
        let fraction: String = String(Swift.abs(hz % 1_000_000))
        return String(whole) + "." + String(repeating: "0", count: 6 - fraction.count) + fraction
    }

    /// The command line on the wire: `C<seq>|<command>` and a line feed.
    public static func line(seq: Int, _ command: String) -> String {
        "C" + String(seq) + "|" + command + "\n"
    }
}
