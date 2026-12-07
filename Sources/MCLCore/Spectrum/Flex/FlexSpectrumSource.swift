import Foundation
import os

/// A FlexRadio SmartSDR panadapter as a spectrum source. It opens the radio's TCP command channel (port 4992),
/// registers a UDP port for the radio's streams (`client udpport`), subscribes to panadapter status, creates a
/// panadapter centred on the rig's frequency and reads its FFT datagrams (VITA-49, UDP). Lines split over several
/// datagrams are put back together (`FlexFrameAssembler`); a bin is a pixel row of the radio's own rendering and is
/// turned into dBm with the panadapter's level range. The sockets are the `FlexTransport` ports, so everything
/// above them runs without a radio.
///
/// The panadapter follows the rig: when the dial moves out of the middle half of the span the centre is set again,
/// and `configure(spanHz:)` sets its width. `start()` returns at once; a connection that fails later is reported
/// through `lastError` (and `problem`).
public final class FlexSpectrumSource: SpectrumSource {

    /// The size and level range asked of the radio.
    public static let xPixels = 1_024
    public static let yPixels = 700
    public static let framesPerSecond = 10
    public static let minDbm = -130
    public static let maxDbm = -50
    /// The centre when the rig reports no frequency yet.
    public static let fallbackCenterHz: Int64 = 14_100_000
    public static let defaultSpanHz = 200_000.0
    /// Waterfall rows kept (as the other sources).
    public static let rows = 300

    private enum Purpose {
        case tolerated, required, create, setup
    }

    private struct State {
        var host = ""
        var generation = 0
        var running = false
        var link: (any FlexCommandLink)?
        var data: (any FlexDataLink)?
        var dataPort = 0
        var handle: String?
        var nextSeq = 1
        var pending: [Int: (command: String, purpose: Purpose)] = [:]
        var created = false
        var panId: String?
        var panStream: UInt32?
        var configured = false
        // What was asked of the radio.
        var spanHz = FlexSpectrumSource.defaultSpanHz
        var requestedCenterHz: Int64 = 0
        var requestedBandwidthHz: Int64 = 0
        var lastDialHz: Int64 = 0
        // What the radio says the panadapter is.
        var centerHz = 0.0
        var bandwidthHz = 0.0
        var minDbm = Double(FlexSpectrumSource.minDbm)
        var maxDbm = Double(FlexSpectrumSource.maxDbm)
        var yPixels = FlexSpectrumSource.yPixels
        var assembler = FlexFrameAssembler()
        var problem: FlexProblem?
        var frame: SpectrumFrame?
        var serial = 0
        var history: [[Double]] = []
    }

    private let transport: FlexTransport
    private let state = OSAllocatedUnfairLock(initialState: State())
    private let problemHook = OSAllocatedUnfairLock<(@Sendable () -> Void)?>(initialState: nil)
    private let frameHook = OSAllocatedUnfairLock<(@Sendable () -> Void)?>(initialState: nil)

    public init(transport: FlexTransport) {
        self.transport = transport
    }

    /// The radio's address, `host` or `host:port` (the port defaults to 4992). Read when the source starts.
    public var host: String {
        get { state.withLock { $0.host } }
        set { state.withLock { $0.host = newValue } }
    }

    /// Called after every completed line (tests wait on it instead of sleeping).
    public var onFrame: (@Sendable () -> Void)? {
        get { frameHook.withLock { $0 } }
        set { frameHook.withLock { $0 = newValue } }
    }

    /// Called when the session fails after it has started (a lost connection, a failed send; tests wait on it).
    public var onProblem: (@Sendable () -> Void)? {
        get { problemHook.withLock { $0 } }
        set { problemHook.withLock { $0 = newValue } }
    }

    public var problem: FlexProblem? {
        state.withLock { $0.problem }
    }

    /// Lines lost on the way (a datagram that never came, a line abandoned half-way).
    public var lostFrames: Int {
        state.withLock { $0.assembler.lostFrames }
    }

    /// The panadapter's stream id once the radio has given it (`0x40000000`).
    public var panadapterId: String? {
        state.withLock { $0.panId }
    }

    // MARK: - SpectrumSource

    public var secondsPerFrame: Double {
        1 / Double(Self.framesPerSecond)
    }

    public var supportsSpan: Bool {
        true
    }

    public var lastError: String? {
        problem?.description
    }

    public func start() throws {
        stop()
        let address: String = state.withLock { $0.host }.trimmingCharacters(in: .whitespaces)
        guard !address.isEmpty else {
            state.withLock { $0.problem = .noHost }
            throw FlexProblem.noHost
        }
        let (name, port) = Self.split(address)
        let generation: Int = state.withLock { s in
            s.generation += 1
            s.running = true
            s.problem = nil
            s.link = nil
            s.data = nil
            s.handle = nil
            s.nextSeq = 1
            s.pending = [:]
            s.created = false
            s.panId = nil
            s.panStream = nil
            s.configured = false
            s.assembler = FlexFrameAssembler()
            s.frame = nil
            s.serial = 0
            s.history = []
            return s.generation
        }
        let data: any FlexDataLink = transport.makeDataLink()
        let boundPort: Int
        do {
            boundPort = try data.open(port: 0, onDatagram: { [weak self] bytes in
                self?.receive(bytes, generation: generation)
            })
        } catch {
            let problem: FlexProblem = (error as? FlexProblem) ?? .dataPort(ErrorText.message(error))
            state.withLock { s in
                s.running = false
                s.problem = problem
            }
            throw problem
        }
        let link: any FlexCommandLink = transport.makeCommandLink()
        state.withLock { s in
            s.data = data
            s.dataPort = boundPort
            s.link = link
        }
        link.open(host: name, port: port, events: FlexLinkEvents(
            opened: {},
            line: { [weak self] line in self?.handle(line, generation: generation) },
            closed: { [weak self] reason in self?.closed(reason, generation: generation) }))
    }

    public func stop() {
        let (link, data, removal) = state.withLock { s -> ((any FlexCommandLink)?, (any FlexDataLink)?, String?) in
            s.generation += 1
            s.running = false
            let link = s.link
            let data = s.data
            var removal: String?
            if let id = s.panId, s.handle != nil {
                removal = FlexCommands.line(seq: s.nextSeq, FlexCommands.removePanafall(id: id))
            }
            s.link = nil
            s.data = nil
            s.panId = nil
            s.panStream = nil
            s.pending = [:]
            return (link, data, removal)
        }
        if let removal {
            try? link?.send(removal)
        }
        link?.close()
        data?.close()
    }

    public func configure(spanHz: Double) {
        guard spanHz.isFinite, spanHz > 0 else { return }
        let send: [String] = state.withLock { s in
            guard s.spanHz != spanHz else { return [] }
            s.spanHz = spanHz
            s.history = []
            guard s.configured, let id = s.panId else { return [] }
            return widen(&s, id: id, centerHz: s.requestedCenterHz, bandwidthHz: Int64(spanHz.rounded()))
        }
        transmit(send)
    }

    public func latestFrame(tuning: SpectrumTuning) -> (frame: SpectrumFrame, serial: Int)? {
        let (result, send): ((SpectrumFrame, Int)?, [String]) = state.withLock { s in
            var commands: [String] = []
            if tuning.dialHz > 0 {
                s.lastDialHz = tuning.dialHz
                if s.configured, let id = s.panId, s.requestedBandwidthHz > 0,
                   Swift.abs(tuning.dialHz - s.requestedCenterHz) * 4 > s.requestedBandwidthHz {
                    commands = widen(&s, id: id, centerHz: tuning.dialHz, bandwidthHz: s.requestedBandwidthHz)
                }
            }
            return (s.frame.map { ($0, s.serial) }, commands)
        }
        transmit(send)
        return result
    }

    public func waterfallRows() -> [[Float]] {
        state.withLock { s in
            guard let first = s.history.first, !first.isEmpty else { return [] }
            let floor: Double = SpectrumTrace.median(first)
            return s.history.map { row in
                row.map { Float(Swift.max(0, Swift.min(1, ($0 - floor) / 40))) }
            }
        }
    }

    // MARK: - the radio's side

    /// `host` or `host:port`.
    static func split(_ address: String) -> (host: String, port: Int) {
        if let colon = address.lastIndex(of: ":"), let port = Int(address[address.index(after: colon)...]),
           (1...65_535).contains(port), !address[..<colon].contains(":") {
            return (String(address[..<colon]), port)
        }
        return (address, FlexCommands.commandPort)
    }

    /// Queues a command (its number, text on the wire) under the state lock.
    private func queue(_ s: inout State, _ command: String, _ purpose: Purpose) -> String {
        let seq: Int = s.nextSeq
        s.nextSeq += 1
        s.pending[seq] = (command, purpose)
        return FlexCommands.line(seq: seq, command)
    }

    private func widen(_ s: inout State, id: String, centerHz: Int64, bandwidthHz: Int64) -> [String] {
        s.requestedCenterHz = centerHz
        s.requestedBandwidthHz = bandwidthHz
        return [queue(&s, FlexCommands.moveAndWiden(id: id, centerHz: centerHz, bandwidthHz: bandwidthHz), .setup)]
    }

    private func fullSetup(_ s: inout State, id: String) -> String {
        queue(&s, FlexCommands.setPanafall(id: id, centerHz: s.requestedCenterHz, bandwidthHz: s.requestedBandwidthHz,
                                           xPixels: Self.xPixels, yPixels: Self.yPixels, fps: Self.framesPerSecond,
                                           minDbm: Self.minDbm, maxDbm: Self.maxDbm), .setup)
    }

    private func transmit(_ lines: [String]) {
        guard !lines.isEmpty, let link = state.withLock({ $0.link }) else { return }
        for line in lines {
            do {
                try link.send(line)
            } catch {
                state.withLock { s in
                    if s.running, s.problem == nil {
                        s.problem = .lost(FlexProblem.lostDetail(for: error))
                    }
                }
                onProblem?()
                return
            }
        }
    }

    private func closed(_ reason: String?, generation: Int) {
        let reported: Bool = state.withLock { s in
            guard s.generation == generation, s.running else { return false }
            s.problem = s.handle == nil ? .connect(reason ?? "") : .lost(reason)
            return true
        }
        if reported {
            onProblem?()
        }
    }

    private func handle(_ line: String, generation: Int) {
        guard let message = FlexMessage.parse(line) else { return }
        let send: [String] = state.withLock { s in
            guard s.generation == generation, s.running else { return [] }
            return process(message, &s)
        }
        transmit(send)
    }

    /// One message of the radio against the state; returns the commands to send in answer.
    private func process(_ message: FlexMessage, _ s: inout State) -> [String] {
        var send: [String] = []
        switch message {
        case .version:
            break
        case .handle(let handle):
            guard s.handle == nil else { return send }
            s.handle = handle
            s.requestedCenterHz = s.lastDialHz > 0 ? s.lastDialHz : Self.fallbackCenterHz
            s.requestedBandwidthHz = Int64(s.spanHz.rounded())
            s.centerHz = Double(s.requestedCenterHz)
            s.bandwidthHz = Double(s.requestedBandwidthHz)
            send.append(queue(&s, FlexCommands.clientGui, .tolerated))
            send.append(queue(&s, FlexCommands.clientUdpPort(s.dataPort), .required))
            send.append(queue(&s, FlexCommands.subscribePanadapters, .required))
            send.append(queue(&s, FlexCommands.createPanafall(
                centerHz: s.requestedCenterHz, bandwidthHz: s.requestedBandwidthHz, xPixels: Self.xPixels,
                yPixels: Self.yPixels, fps: Self.framesPerSecond, minDbm: Self.minDbm, maxDbm: Self.maxDbm),
                              .create))
            s.created = true
        case .response(let seq, let code, let text):
            guard let sent = s.pending.removeValue(forKey: seq) else { return send }
            if code != 0 {
                if sent.purpose != .tolerated, s.problem == nil {
                    s.problem = .command(sent.command, String(code, radix: 16, uppercase: true), text)
                }
                return send
            }
            if sent.purpose == .create, s.panId == nil, let id = Self.panId(in: text) {
                adopt(&s, id: id, send: &send)
            }
        case .status(let owner, let body):
            guard let pan = FlexPanStatus.parse(body) else { return send }
            if s.panId == nil, s.created, owner == s.handle || pan.clientHandle == s.handle {
                adopt(&s, id: pan.id, send: &send)
            }
            guard pan.streamId == s.panStream else { return send }
            if pan.removed {
                s.problem = .panadapterRemoved
                s.panId = nil
                s.panStream = nil
                return send
            }
            if let center = pan.centerMHz { s.centerHz = (center * 1_000_000).rounded() }
            if let width = pan.bandwidthMHz { s.bandwidthHz = (width * 1_000_000).rounded() }
            if let low = pan.minDbm { s.minDbm = low }
            if let high = pan.maxDbm { s.maxDbm = high }
            if let rows = pan.yPixels, rows > 0 { s.yPixels = rows }
        case .message(let code, let text):
            if FlexMessage.severity(ofMessage: code) >= 2, s.problem == nil {
                s.problem = .radio(text)
            }
        }
        return send
    }

    /// The panadapter is ours: remember it and give it its full setup.
    private func adopt(_ s: inout State, id: String, send: inout [String]) {
        guard let stream = UInt32(id.dropFirst(2), radix: 16) else { return }
        s.panId = id
        s.panStream = stream
        s.configured = true
        send.append(fullSetup(&s, id: id))
    }

    /// The first `0x…` token of a create answer.
    static func panId(in text: String) -> String? {
        for token in text.split(whereSeparator: { $0 == " " || $0 == "|" || $0 == "=" }) {
            if token.lowercased().hasPrefix("0x"), UInt32(token.dropFirst(2), radix: 16) != nil {
                return String(token)
            }
        }
        return nil
    }

    private func receive(_ bytes: [UInt8], generation: Int) {
        guard let packet = FlexFftPacket.decode(bytes) else { return }
        let completed: Bool = state.withLock { s in
            guard s.generation == generation, s.running, packet.streamId == s.panStream,
                  let bins = s.assembler.add(packet) else { return false }
            let rows: Double = Double(Swift.max(1, s.yPixels))
            let range: Double = s.maxDbm - s.minDbm
            let levels: [Double] = bins.map { bin in
                s.maxDbm - Double(Swift.min(Int(bin), s.yPixels)) / rows * range
            }
            let width: Double = s.bandwidthHz > 0 ? s.bandwidthHz : s.spanHz
            let frame = SpectrumFrame(startHz: (s.centerHz - width / 2).rounded(), stepHz: width / Double(levels.count),
                                      levelsDb: levels)
            s.frame = frame
            s.serial += 1
            s.history.insert(levels, at: 0)
            if s.history.count > Self.rows {
                s.history.removeLast(s.history.count - Self.rows)
            }
            return true
        }
        if completed {
            onFrame?()
        }
    }
}
