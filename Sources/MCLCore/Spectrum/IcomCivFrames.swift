import Foundation

/// One CI-V frame: `FE FE <to> <from> <command> [data…] FD`. The command byte is `command`; for the scope
/// commands (`0x27`) the first data byte is the sub-command, which stays in `payload`.
public struct CivFrame: Equatable, Sendable {
    public static let preamble: UInt8 = 0xFE
    public static let terminator: UInt8 = 0xFD
    /// The reply of a radio to a command it accepted.
    public static let ok: UInt8 = 0xFB
    /// The reply of a radio to a command it refused.
    public static let ng: UInt8 = 0xFA

    public let to: UInt8
    public let from: UInt8
    public let command: UInt8
    public let payload: [UInt8]

    public init(to: UInt8, from: UInt8, command: UInt8, payload: [UInt8] = []) {
        self.to = to
        self.from = from
        self.command = command
        self.payload = payload
    }

    /// The bytes on the wire. A payload byte that would be taken for the preamble or the terminator (≥ 0xFD) cannot
    /// occur in a CI-V frame; such a frame is not encoded.
    public func encoded() -> [UInt8]? {
        guard payload.allSatisfy({ $0 < 0xFD }), to < 0xFD, from < 0xFD, command < 0xFD || command == Self.ok
                || command == Self.ng else { return nil }
        return [Self.preamble, Self.preamble, to, from, command] + payload + [Self.terminator]
    }
}

/// Cuts a CI-V byte stream into frames. Tolerates what a real link does: noise before a frame, a frame broken off by
/// a new preamble (the bus collision of the rig's own echo, a port opened mid-frame), an oversized frame. Pure value
/// type; the owner serialises the calls.
public struct CivFrameParser: Sendable {
    /// A frame longer than this is dropped (the longest scope line is ~60 bytes; the limit only stops a runaway).
    public static let maxFrameBytes = 1_024

    private enum State: Sendable {
        /// Outside a frame (before the first preamble byte).
        case idle
        /// One `FE` seen.
        case firstPreamble
        /// Inside the frame body.
        case body
    }

    private var state: State = .idle
    private var buffer: [UInt8] = []
    /// Frames dropped because they were broken off, too short or too long.
    public private(set) var droppedFrames = 0

    public init() {}

    /// Feeds bytes; returns the frames they completed.
    public mutating func feed(_ bytes: [UInt8]) -> [CivFrame] {
        var out: [CivFrame] = []
        for byte in bytes {
            switch state {
            case .idle:
                if byte == CivFrame.preamble {
                    state = .firstPreamble
                }
            case .firstPreamble:
                // `FE FE` opens a frame; anything else was noise.
                state = byte == CivFrame.preamble ? .body : .idle
                buffer = []
            case .body:
                if byte == CivFrame.preamble {
                    if buffer.isEmpty {
                        // A longer preamble (`FE FE FE`).
                        continue
                    }
                    // A frame broken off by the start of another one.
                    droppedFrames += 1
                    buffer = []
                    state = .firstPreamble
                } else if byte == CivFrame.terminator {
                    state = .idle
                    if buffer.count >= 3 {
                        out.append(CivFrame(to: buffer[0], from: buffer[1], command: buffer[2],
                                            payload: Array(buffer.dropFirst(3))))
                    } else {
                        droppedFrames += 1
                    }
                    buffer = []
                } else {
                    buffer.append(byte)
                    if buffer.count > Self.maxFrameBytes {
                        droppedFrames += 1
                        buffer = []
                        state = .idle
                    }
                }
            }
        }
        return out
    }
}

/// CI-V BCD helpers: two decimal digits per byte, the frequency little-endian (the first byte holds 10 Hz and 1 Hz).
public enum CivBcd {

    /// One byte as a number 0…99; `nil` when a nibble is not a decimal digit.
    public static func byte(_ value: UInt8) -> Int? {
        let high: Int = Int(value >> 4)
        let low: Int = Int(value & 0x0F)
        return high <= 9 && low <= 9 ? high * 10 + low : nil
    }

    /// A number 0…99 as one BCD byte.
    public static func encodeByte(_ value: Int) -> UInt8 {
        UInt8((value / 10 % 10) << 4 | (value % 10))
    }

    /// A frequency of `bytes` BCD bytes, the least significant first; `nil` for an invalid digit.
    public static func frequency(_ bytes: ArraySlice<UInt8>) -> Int64? {
        var total: Int64 = 0
        var scale: Int64 = 1
        for value in bytes {
            guard let pair = byte(value) else { return nil }
            total += Int64(pair) * scale
            scale *= 100
        }
        return total
    }

    /// A frequency in Hz as `count` BCD bytes, the least significant first.
    public static func encodeFrequency(_ hz: Int64, count: Int = 5) -> [UInt8] {
        var rest: Int64 = Swift.max(0, hz)
        var out: [UInt8] = []
        for _ in 0..<count {
            out.append(encodeByte(Int(rest % 100)))
            rest /= 100
        }
        return out
    }
}
