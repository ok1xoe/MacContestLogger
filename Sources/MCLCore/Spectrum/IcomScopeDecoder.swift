import Foundation

/// One complete spectrum-scope line of an Icom radio, as the radio drew it: amplitudes 0…160 (the height of the
/// radio's own display) over `lowHz … highHz`.
public struct IcomScopeLine: Equatable, Sendable {
    public enum Mode: Equatable, Sendable {
        /// Centre mode: the radio reports the centre and the half span.
        case center
        /// Fixed mode: the radio reports the lower and the upper edge.
        case fixed
    }

    public let mode: Mode
    public let lowHz: Int64
    public let highHz: Int64
    /// One value per point of the radio's display (0…160), lowest frequency first; empty when `outOfRange`.
    public let amplitudes: [UInt8]
    /// The dial is outside the fixed edges: the radio sends no waveform.
    public let outOfRange: Bool

    public init(mode: Mode, lowHz: Int64, highHz: Int64, amplitudes: [UInt8], outOfRange: Bool = false) {
        self.mode = mode
        self.lowHz = lowHz
        self.highHz = highHz
        self.amplitudes = amplitudes
        self.outOfRange = outOfRange
    }

    public var centerHz: Double {
        Double(lowHz + highHz) / 2
    }
}

/// Builds scope lines out of the CI-V frames of one Icom radio (IC-7300, IC-7610, IC-785x family).
///
/// The scope output is command `0x27`, sub-command `0x00`: `27 00 <scope> <seq> <seqMax> …` with the scope id
/// (`00` main, `01` sub), the sequence number and the number of frames of the line in BCD. A line comes as `seqMax`
/// frames: frame 1 carries only the description (mode `00` centre / `01` fixed, two 5-byte BCD frequencies —
/// centre and half span, or lower and upper edge — and the out-of-range flag `00`/`01`), frames 2…`seqMax` carry the
/// waveform bytes (0…160) in order. A line is delivered when its last frame arrives; a frame out of sequence drops
/// the line under construction (counted) and the decoder waits for the next frame 1. Replies of the radio to the
/// commands MCL sends (`FB` accepted, `FA` refused) come out as events too.
///
/// Frames not from the radio's address, not addressed to the controller (or to everyone, `00`) and frames of the
/// other scope are ignored: that is also how the echo of MCL's own commands, which some links return, is dropped.
public struct IcomScopeDecoder: Sendable {

    public static let scopeCommand: UInt8 = 0x27
    public static let waveSub: UInt8 = 0x00
    public static let maxAmplitude: UInt8 = 160
    /// The most waveform points one line may have (the radios send 475 or 689).
    public static let maxPoints = 2_048
    private static let describeBytes = 12

    public enum Event: Equatable, Sendable {
        case line(IcomScopeLine)
        /// The radio accepted a command (`FB`).
        case accepted
        /// The radio refused a command (`FA`).
        case refused
    }

    public let rigAddress: UInt8
    public let controllerAddress: UInt8
    public let scopeId: UInt8

    /// Lines abandoned because a frame was missing, repeated, out of order or malformed.
    public private(set) var droppedLines = 0
    /// Waveform bytes above 160 that were limited to 160.
    public private(set) var clampedBytes = 0
    /// Lines delivered.
    public private(set) var deliveredLines = 0

    private struct Pending {
        let mode: IcomScopeLine.Mode
        let lowHz: Int64
        let highHz: Int64
        let seqMax: Int
        var next: Int
        var amplitudes: [UInt8]
    }

    private var pending: Pending?
    /// After an out-of-range description the data frames of the same line are skipped silently.
    private var skipping = false

    public init(rigAddress: UInt8, controllerAddress: UInt8 = 0xE0, scopeId: UInt8 = 0) {
        self.rigAddress = rigAddress
        self.controllerAddress = controllerAddress
        self.scopeId = scopeId
    }

    /// Takes one frame; returns what it completed.
    public mutating func accept(_ frame: CivFrame) -> [Event] {
        guard frame.from == rigAddress, frame.to == controllerAddress || frame.to == 0x00 else { return [] }
        switch frame.command {
        case CivFrame.ok:
            return [.accepted]
        case CivFrame.ng:
            return [.refused]
        case Self.scopeCommand:
            return acceptScope(frame.payload)
        default:
            return []
        }
    }

    private mutating func acceptScope(_ payload: [UInt8]) -> [Event] {
        guard payload.count >= 4, payload[0] == Self.waveSub, payload[1] == scopeId else { return [] }
        guard let seq = CivBcd.byte(payload[2]), let seqMax = CivBcd.byte(payload[3]), seq >= 1, seqMax >= seq else {
            drop()
            return []
        }
        let body: ArraySlice<UInt8> = payload[4...]
        if seq == 1 {
            return begin(seqMax: seqMax, body: body)
        }
        if skipping {
            if seq == seqMax {
                skipping = false
            }
            return []
        }
        guard var current = pending, current.next == seq, current.seqMax == seqMax else {
            drop()
            return []
        }
        for value in body {
            if value > Self.maxAmplitude {
                clampedBytes += 1
            }
            current.amplitudes.append(Swift.min(value, Self.maxAmplitude))
        }
        guard current.amplitudes.count <= Self.maxPoints else {
            drop()
            return []
        }
        if seq == seqMax {
            pending = nil
            guard current.amplitudes.count >= 2 else {
                droppedLines += 1
                return []
            }
            deliveredLines += 1
            return [.line(IcomScopeLine(mode: current.mode, lowHz: current.lowHz, highHz: current.highHz,
                                        amplitudes: current.amplitudes))]
        }
        current.next = seq + 1
        pending = current
        return []
    }

    private mutating func begin(seqMax: Int, body: ArraySlice<UInt8>) -> [Event] {
        if pending != nil {
            // The previous line never finished.
            droppedLines += 1
            pending = nil
        }
        skipping = false
        guard body.count >= Self.describeBytes else {
            droppedLines += 1
            return []
        }
        let start: Int = body.startIndex
        let modeByte: UInt8 = body[start]
        guard modeByte <= 1, let first = CivBcd.frequency(body[(start + 1)..<(start + 6)]),
              let second = CivBcd.frequency(body[(start + 6)..<(start + 11)]),
              body[start + 11] <= 1 else {
            droppedLines += 1
            return []
        }
        let mode: IcomScopeLine.Mode = modeByte == 0 ? .center : .fixed
        let low: Int64
        let high: Int64
        switch mode {
        case .center:
            low = Swift.max(0, first - second)
            high = first + second
        case .fixed:
            low = first
            high = second
        }
        guard high > low else {
            droppedLines += 1
            return []
        }
        if body[start + 11] == 1 {
            skipping = seqMax > 1
            deliveredLines += 1
            return [.line(IcomScopeLine(mode: mode, lowHz: low, highHz: high, amplitudes: [], outOfRange: true))]
        }
        guard seqMax >= 2 else {
            droppedLines += 1
            return []
        }
        pending = Pending(mode: mode, lowHz: low, highHz: high, seqMax: seqMax, next: 2, amplitudes: [])
        return []
    }

    private mutating func drop() {
        if pending != nil {
            droppedLines += 1
        }
        pending = nil
    }
}

/// The commands MCL sends to the radio's scope.
public enum IcomScopeCommands {

    /// `27 10 01` / `27 10 00`: the scope on or off (the radio's own scope screen).
    public static func scope(on: Bool, rig: UInt8, controller: UInt8) -> [UInt8] {
        frame(rig: rig, controller: controller, sub: 0x10, value: on ? 1 : 0)
    }

    /// `27 11 01` / `27 11 00`: the scope waveform data output to the controller on or off.
    public static func waveOutput(on: Bool, rig: UInt8, controller: UInt8) -> [UInt8] {
        frame(rig: rig, controller: controller, sub: 0x11, value: on ? 1 : 0)
    }

    private static func frame(rig: UInt8, controller: UInt8, sub: UInt8, value: UInt8) -> [UInt8] {
        CivFrame(to: rig, from: controller, command: IcomScopeDecoder.scopeCommand, payload: [sub, value]).encoded() ?? []
    }
}
