import Foundation

/// The wire format of the SpyServer streaming protocol (TCP, default port 5555) as far as a spectrum client needs
/// it: the hello, the settings, the message header, the device information, the client synchronisation and the
/// 8-bit FFT line. Everything is little-endian and every field is an unsigned 32-bit integer; there are no magic
/// bytes and no checksums, so a framing error ends the connection.
///
/// The server does the FFT: a client asks for the FFT stream (`streamingMode` 5, FFT with IQ) and gets one message of
/// one byte per bin per line. The IQ stream the mode needs is read and discarded, so MCL has no FFT of its own.
public enum SpyServerProtocol {

    /// The protocol version a client announces: 2.0.1700 (`major << 24 | minor << 16 | build`).
    public static let clientVersion: UInt32 = (2 << 24) | (0 << 16) | 1_700
    public static let defaultPort = 5_555
    /// The largest body a message may announce (1 MiB); a larger one is a framing error.
    public static let maxBodySize = 1 << 20
    public static let commandHeaderSize = 8
    public static let messageHeaderSize = 20
    public static let deviceInfoSize = 48
    public static let clientSyncSize = 36
    /// The bins the client asks for in a line, and the protocol's limits for it.
    public static let defaultPixels = 1_024
    public static let pixelsRange = 100...32_768
    /// The dB window the 0…255 of a byte is mapped onto: byte 255 is `-offset`, byte 0 is `-offset - range`.
    public static let fftDbOffset = 0
    public static let fftDbRange = 140

    public enum CommandType: UInt32 {
        case hello = 0
        case setSetting = 2
        case ping = 3
    }

    public enum Setting: UInt32 {
        case streamingMode = 0
        case streamingEnabled = 1
        case gain = 2
        case iqFormat = 100
        case iqFrequency = 101
        case iqDecimation = 102
        case iqDigitalGain = 103
        case fftFormat = 200
        case fftFrequency = 201
        case fftDecimation = 202
        case fftDbOffset = 203
        case fftDbRange = 204
        case fftDisplayPixels = 205
    }

    /// The message kind is the low 16 bits of the header's message type (the high 16 bits are flags).
    public enum MessageKind: UInt32 {
        case deviceInfo = 0
        case clientSync = 1
        case pong = 2
        case uint8Iq = 100
        case int16Iq = 101
        case uint8Fft = 301
    }

    public enum StreamType {
        public static let iq: UInt32 = 1
        public static let fft: UInt32 = 4
    }

    /// `streamingMode`: FFT and IQ (the FFT alone is not sent by the servers that were tried).
    public static let streamingModeFftIq: UInt32 = 5
    public static let formatUint8: UInt32 = 1

    // MARK: - commands

    /// A command: the 8-byte header (type, body size) and the body.
    public static func command(_ type: CommandType, body: [UInt8] = []) -> [UInt8] {
        le(type.rawValue) + le(UInt32(body.count)) + body
    }

    /// HELLO: the protocol version and the client's name (raw bytes, no terminator).
    public static func hello(clientName: String) -> [UInt8] {
        command(.hello, body: le(clientVersion) + Array(clientName.utf8.prefix(200)))
    }

    /// SET_SETTING: the setting and its value.
    public static func setting(_ setting: Setting, _ value: UInt32) -> [UInt8] {
        command(.setSetting, body: le(setting.rawValue) + le(value))
    }

    /// PING with an optional token; the server answers with a PONG of the same body.
    public static func ping(token: [UInt8] = []) -> [UInt8] {
        command(.ping, body: token)
    }

    // MARK: - messages

    public struct MessageHeader: Equatable, Sendable {
        public let protocolId: UInt32
        public let messageType: UInt32
        public let streamType: UInt32
        public let sequence: UInt32
        public let bodySize: Int

        public init(protocolId: UInt32, messageType: UInt32, streamType: UInt32, sequence: UInt32, bodySize: Int) {
            self.protocolId = protocolId
            self.messageType = messageType
            self.streamType = streamType
            self.sequence = sequence
            self.bodySize = bodySize
        }

        /// The message kind (the low 16 bits).
        public var kind: UInt32 {
            messageType & 0xFFFF
        }

        /// The server's protocol major version.
        public var major: UInt32 {
            protocolId >> 24
        }

        /// The server's build (the low 16 bits of the version).
        public var build: Int {
            Int(protocolId & 0xFFFF)
        }

        /// The 20 bytes of the header.
        public var bytes: [UInt8] {
            SpyServerProtocol.le(protocolId) + SpyServerProtocol.le(messageType) + SpyServerProtocol.le(streamType)
                + SpyServerProtocol.le(sequence) + SpyServerProtocol.le(UInt32(bodySize))
        }
    }

    /// The device the server serves (message 0).
    public struct DeviceInfo: Equatable, Sendable {
        public let deviceType: UInt32
        public let serial: UInt32
        public let maximumSampleRate: UInt32
        public let maximumBandwidth: UInt32
        public let decimationStageCount: UInt32
        public let gainStageCount: UInt32
        public let maximumGainIndex: UInt32
        public let minimumFrequency: UInt32
        public let maximumFrequency: UInt32
        public let resolution: UInt32
        public let minimumIqDecimation: UInt32
        public let forcedIqFormat: UInt32

        public init(deviceType: UInt32, serial: UInt32, maximumSampleRate: UInt32, maximumBandwidth: UInt32,
                    decimationStageCount: UInt32, gainStageCount: UInt32, maximumGainIndex: UInt32,
                    minimumFrequency: UInt32, maximumFrequency: UInt32, resolution: UInt32,
                    minimumIqDecimation: UInt32, forcedIqFormat: UInt32) {
            self.deviceType = deviceType
            self.serial = serial
            self.maximumSampleRate = maximumSampleRate
            self.maximumBandwidth = maximumBandwidth
            self.decimationStageCount = decimationStageCount
            self.gainStageCount = gainStageCount
            self.maximumGainIndex = maximumGainIndex
            self.minimumFrequency = minimumFrequency
            self.maximumFrequency = maximumFrequency
            self.resolution = resolution
            self.minimumIqDecimation = minimumIqDecimation
            self.forcedIqFormat = forcedIqFormat
        }

        /// `nil` when the body is shorter than 48 bytes (a longer one is accepted).
        public init?(body: [UInt8]) {
            guard body.count >= SpyServerProtocol.deviceInfoSize else { return nil }
            func word(_ i: Int) -> UInt32 { SpyServerProtocol.word(body, at: i * 4) }
            self.init(deviceType: word(0), serial: word(1), maximumSampleRate: word(2), maximumBandwidth: word(3),
                      decimationStageCount: word(4), gainStageCount: word(5), maximumGainIndex: word(6),
                      minimumFrequency: word(7), maximumFrequency: word(8), resolution: word(9),
                      minimumIqDecimation: word(10), forcedIqFormat: word(11))
        }

        public var body: [UInt8] {
            [deviceType, serial, maximumSampleRate, maximumBandwidth, decimationStageCount, gainStageCount,
             maximumGainIndex, minimumFrequency, maximumFrequency, resolution, minimumIqDecimation, forcedIqFormat]
                .flatMap { SpyServerProtocol.le($0) }
        }

        /// The name of the device the server reports.
        public var deviceName: String {
            switch deviceType {
            case 1: "Airspy One"
            case 2: "Airspy HF+"
            case 3: "RTL-SDR"
            default: "unknown device"
            }
        }
    }

    /// What the server tells this client about the shared device (message 1).
    public struct ClientSync: Equatable, Sendable {
        public let canControl: Bool
        public let gain: UInt32
        public let deviceCenterFrequency: UInt32
        public let iqCenterFrequency: UInt32
        public let fftCenterFrequency: UInt32
        public let minimumIqCenterFrequency: UInt32
        public let maximumIqCenterFrequency: UInt32
        public let minimumFftCenterFrequency: UInt32
        public let maximumFftCenterFrequency: UInt32

        public init(canControl: Bool, gain: UInt32, deviceCenterFrequency: UInt32, iqCenterFrequency: UInt32,
                    fftCenterFrequency: UInt32, minimumIqCenterFrequency: UInt32, maximumIqCenterFrequency: UInt32,
                    minimumFftCenterFrequency: UInt32, maximumFftCenterFrequency: UInt32) {
            self.canControl = canControl
            self.gain = gain
            self.deviceCenterFrequency = deviceCenterFrequency
            self.iqCenterFrequency = iqCenterFrequency
            self.fftCenterFrequency = fftCenterFrequency
            self.minimumIqCenterFrequency = minimumIqCenterFrequency
            self.maximumIqCenterFrequency = maximumIqCenterFrequency
            self.minimumFftCenterFrequency = minimumFftCenterFrequency
            self.maximumFftCenterFrequency = maximumFftCenterFrequency
        }

        /// `nil` when the body is shorter than 36 bytes (a longer one, as some servers send, is accepted).
        public init?(body: [UInt8]) {
            guard body.count >= SpyServerProtocol.clientSyncSize else { return nil }
            func word(_ i: Int) -> UInt32 { SpyServerProtocol.word(body, at: i * 4) }
            self.init(canControl: word(0) != 0, gain: word(1), deviceCenterFrequency: word(2),
                      iqCenterFrequency: word(3), fftCenterFrequency: word(4), minimumIqCenterFrequency: word(5),
                      maximumIqCenterFrequency: word(6), minimumFftCenterFrequency: word(7),
                      maximumFftCenterFrequency: word(8))
        }

        public var body: [UInt8] {
            [canControl ? 1 : 0, gain, deviceCenterFrequency, iqCenterFrequency, fftCenterFrequency,
             minimumIqCenterFrequency, maximumIqCenterFrequency, minimumFftCenterFrequency,
             maximumFftCenterFrequency].flatMap { SpyServerProtocol.le($0) }
        }
    }

    /// Why a stream cannot go on.
    public enum FramingError: Error, Equatable, Sendable, CustomStringConvertible {
        case unsupportedVersion(UInt32)
        case bodyTooLarge(Int)

        public var description: String {
            switch self {
            case .unsupportedVersion(let id):
                "unsupported SpyServer protocol version " + String(id >> 24) + "." + String((id >> 16) & 0xFF)
            case .bodyTooLarge(let size):
                "invalid SpyServer message size " + String(size)
            }
        }
    }

    /// Cuts the byte stream into messages: bytes arrive in any pieces, a message is complete once its header and
    /// the body the header announces are there. A message of a kind the client does not use is still returned (the
    /// caller skips it); a header with another major version or a body over 1 MiB throws, as the stream cannot be
    /// re-synchronised.
    public struct MessageParser: Sendable {
        private var buffer: [UInt8] = []

        public init() {}

        public mutating func append(_ bytes: [UInt8]) {
            buffer.append(contentsOf: bytes)
        }

        /// The next complete message, `nil` while more bytes are needed.
        public mutating func next() throws -> (header: MessageHeader, body: [UInt8])? {
            guard buffer.count >= SpyServerProtocol.messageHeaderSize else { return nil }
            let header = MessageHeader(protocolId: SpyServerProtocol.word(buffer, at: 0),
                                       messageType: SpyServerProtocol.word(buffer, at: 4),
                                       streamType: SpyServerProtocol.word(buffer, at: 8),
                                       sequence: SpyServerProtocol.word(buffer, at: 12),
                                       bodySize: Int(SpyServerProtocol.word(buffer, at: 16)))
            guard header.major == 2 else { throw FramingError.unsupportedVersion(header.protocolId) }
            guard header.bodySize <= SpyServerProtocol.maxBodySize else {
                throw FramingError.bodyTooLarge(header.bodySize)
            }
            let end: Int = SpyServerProtocol.messageHeaderSize + header.bodySize
            guard buffer.count >= end else { return nil }
            let body = Array(buffer[SpyServerProtocol.messageHeaderSize..<end])
            buffer.removeFirst(end)
            return (header, body)
        }

        /// Bytes held that do not make a message yet.
        public var pendingCount: Int {
            buffer.count
        }
    }

    // MARK: - the FFT line

    /// A line of the server's 8-bit FFT as dB: byte 255 is `-offset`, byte 0 is `-offset - range`, linear in
    /// between (decoded with the offset and range that were sent). The absolute level is relative to the device's
    /// full scale, not calibrated; the display works on the shape and the floor.
    public static func fftLevelsDb(_ body: [UInt8], offsetDb: Int = fftDbOffset, rangeDb: Int = fftDbRange)
        -> [Double] {
        let low = Double(-offsetDb - rangeDb)
        let scale = Double(rangeDb) / 255
        return body.map { low + Double($0) * scale }
    }

    // MARK: - bytes

    static func le(_ value: UInt32) -> [UInt8] {
        [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF), UInt8((value >> 16) & 0xFF), UInt8(value >> 24)]
    }

    static func word(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8 | UInt32(bytes[offset + 2]) << 16
            | UInt32(bytes[offset + 3]) << 24
    }
}
