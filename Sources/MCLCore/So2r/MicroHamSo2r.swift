import Foundation

/// SO2R control of a microHAM keyer (MK2R / MK2R+) over its control port, the USB-only alternative to OTRSP.
/// Commands are upper-case ASCII, each ended by CR; a command the box does not accept comes back as `E` followed
/// by a copy of it and a CR.
///
/// - `FT1` / `FT2` — transmit focus (the box has to be set to TX auto focus),
/// - `FR1` / `FR2` / `FRS` — receive focus on rig 1, rig 2 or both (stereo; RX auto focus),
/// - `FRDxxxxxxxxxxxx` — headphone sources directly, twelve 0/1 digits,
/// - `AS1dd` / `AS2dd` — the accessory output of rig 1 / 2 by decimal value (outputs set to protocol control),
/// - `SAs` — function (scenario) 1-8.
///
/// The control port is a USB virtual serial port, so its line speed is only nominal (8N1, no flow control; 9600 is
/// used). The replies are read: a rejected command is remembered and reported through `onRejected`.
///
/// Not verified against a device: whether `dd` is written with two digits (the manual only says "by decimal value"),
/// whether the function digit of `SA` counts from 0 or 1 (the manual says "Function 1 - 8"; the digit range the
/// box takes is not documented), and the order of the 12 `FRD` digits beyond the manual's one example (`100000000010` = main receiver
/// of rig 1 to the left ear and of rig 2 to the right ear).
public final class MicroHamSo2r: So2rController {

    /// One command of the protocol; `encoded()` is what goes on the wire (without the CR).
    public enum Command: Equatable, Sendable {
        case transmitFocus(Int32)
        case receiveFocus(Int32, stereo: Bool)
        case headphones(String)
        case accessoryOutput(Int32, value: Int32)
        case function(Int32)

        /// - Throws: `JavaIllegalArgumentError` for a rig other than 1 or 2, a value outside 0-15, a function outside
        ///   1-8 or a headphone mask that is not twelve 0/1 digits.
        public func encoded() throws(JavaIllegalArgumentError) -> String {
            switch self {
            case .transmitFocus(let radio):
                return "FT" + String(try MicroHamSo2r.rig(radio))
            case .receiveFocus(let radio, let stereo):
                let rig: Int32 = try MicroHamSo2r.rig(radio)
                return stereo ? "FRS" : "FR" + String(rig)
            case .headphones(let mask):
                guard mask.utf8.count == 12, mask.utf8.allSatisfy({ $0 == 0x30 || $0 == 0x31 }) else {
                    throw JavaIllegalArgumentError(message: "Headphone mask of 12 digits 0/1: " + mask)
                }
                return "FRD" + mask
            case .accessoryOutput(let radio, let value):
                let rig: Int32 = try MicroHamSo2r.rig(radio)
                if value < 0 || value > 15 {
                    throw JavaIllegalArgumentError(message: "AUX value 0-15: " + String(value))
                }
                return "AS" + String(rig) + (value < 10 ? "0" : "") + String(value)
            case .function(let index):
                if index < 1 || index > 8 {
                    throw JavaIllegalArgumentError(message: "Function 1-8: " + String(index))
                }
                return "SA" + String(index)
            }
        }
    }

    /// A line the box sent back.
    public enum Reply: Equatable, Sendable {
        /// `E<command>`: the box did not accept `command`.
        case rejected(String)
        /// Anything else (not documented, kept as it came).
        case other(String)
    }

    /// Collects the bytes the box sends and cuts them into CR / LF terminated lines.
    public struct ReplyDecoder: Sendable {
        private var pending: [UInt8] = []

        public init() {}

        /// Feeds bytes; returns the lines they completed (empty lines are skipped).
        public mutating func feed(_ bytes: [UInt8]) -> [Reply] {
            var out: [Reply] = []
            for byte in bytes {
                if byte == 0x0D || byte == 0x0A {
                    if !pending.isEmpty {
                        out.append(Self.reply(String(decoding: pending, as: UTF8.self)))
                        pending.removeAll(keepingCapacity: true)
                    }
                } else {
                    pending.append(byte)
                }
            }
            return out
        }

        static func reply(_ line: String) -> Reply {
            line.hasPrefix("E") ? .rejected(String(line.dropFirst())) : .other(line)
        }
    }

    private let sink: @Sendable (String) -> Void
    private let closer: @Sendable () throws -> Void
    private let replies = ReplyState()
    /// Called (on the reading thread) with each command the box rejected.
    private let onRejected: @Sendable (String) -> Void

    /// For tests and other transports: commands go to `sink` (without the CR).
    public init(sink: @escaping @Sendable (String) -> Void) {
        self.sink = sink
        self.closer = {}
        self.onRejected = { _ in }
    }

    init(sink: @escaping @Sendable (String) -> Void, closer: @escaping @Sendable () throws -> Void,
         onRejected: @escaping @Sendable (String) -> Void = { _ in }) {
        self.sink = sink
        self.closer = closer
        self.onRejected = onRejected
    }

    /// Line setup of the control port.
    static let serialSettings = SerialPort.Settings(baud: 9_600, dataBits: 8, stopBits: 1, parity: .none)

    /// Opens the controller on the control port of the box (a virtual serial port).
    ///
    /// - Throws: `SerialPortInvalidPortError` (the path does not exist), `JavaIOError` (opening failed).
    /// `onRejected` is called on the reading thread for each command the box answers with `E<command>`.
    public static func open(portPath: String,
                            onRejected: @escaping @Sendable (String) -> Void = { _ in }) throws -> MicroHamSo2r {
        try open(portPath: portPath, modem: SerialPort.PosixModemControl(), onRejected: onRejected)
    }

    static func open(portPath: String, modem: any SerialPort.ModemControl,
                     onRejected: @escaping @Sendable (String) -> Void = { _ in }) throws -> MicroHamSo2r {
        guard let port = try SerialPort.openLikeJSerialComm(portPath: portPath, settings: serialSettings, modem: modem) else {
            throw JavaIOError("microHAM: cannot open port " + portPath)
        }
        let box = MicroHamSo2r(sink: { command in
            try? port.write(LineSocket.encodeAscii(command + "\r"))
        }, closer: {
            try port.close()
        }, onRejected: onRejected)
        let thread = Thread { [weak box] in
            // A read timeout is only silence; anything else (closing, unplugging) ends the loop.
            while box != nil {
                do {
                    let byte = try port.read()
                    if byte < 0 { return }
                    box?.receive([UInt8(truncatingIfNeeded: byte)])
                } catch let error as ByteTransportError where error.message == SerialPort.timeoutMessage {
                    continue
                } catch {
                    return
                }
            }
        }
        thread.name = "microHAM replies"
        thread.start()
        return box
    }

    public func send(_ command: Command) throws(JavaIllegalArgumentError) {
        sink(try command.encoded())
    }

    public func tx(_ radio: Int32) throws(JavaIllegalArgumentError) {
        try send(.transmitFocus(radio))
    }

    public func rx(_ radio: Int32, stereo: Bool) throws(JavaIllegalArgumentError) {
        try send(.receiveFocus(radio, stereo: stereo))
    }

    public func focus(_ radio: Int32, stereo: Bool) throws(JavaIllegalArgumentError) {
        try tx(radio)
        try rx(radio, stereo: stereo)
    }

    /// Headphone sources directly (`FRD`): twelve 0/1 digits.
    public func headphones(_ mask: String) throws(JavaIllegalArgumentError) {
        try send(.headphones(mask))
    }

    /// Recalls function (scenario) 1-8 of the box.
    public func function(_ index: Int32) throws(JavaIllegalArgumentError) {
        try send(.function(index))
    }

    /// A macro command as written.
    public func raw(_ command: String) {
        sink(command)
    }

    public func aux(_ radio: Int32, value: Int32) throws(JavaIllegalArgumentError) {
        try send(.accessoryOutput(radio, value: value))
    }

    /// Bytes read from the control port: the replies are decoded and a rejected command is remembered.
    public func receive(_ bytes: [UInt8]) {
        for command in replies.take(bytes) {
            onRejected(command)
        }
    }

    /// The commands the box rejected, oldest first.
    public var rejectedCommands: [String] {
        replies.rejected
    }

    public func close() {
        try? closer()
    }

    fileprivate static func rig(_ radio: Int32) throws(JavaIllegalArgumentError) -> Int32 {
        if radio != 1 && radio != 2 {
            throw JavaIllegalArgumentError(message: "Rig 1 or 2: " + String(radio))
        }
        return radio
    }

    private final class ReplyState: @unchecked Sendable {
        private let lock = NSLock()
        private var decoder = ReplyDecoder()
        private var list: [String] = []

        /// Returns the commands rejected in these bytes.
        func take(_ bytes: [UInt8]) -> [String] {
            lock.lock()
            defer { lock.unlock() }
            var fresh: [String] = []
            for reply in decoder.feed(bytes) {
                if case .rejected(let command) = reply {
                    list.append(command)
                    fresh.append(command)
                }
            }
            return fresh
        }

        var rejected: [String] {
            lock.lock()
            defer { lock.unlock() }
            return list
        }
    }
}
