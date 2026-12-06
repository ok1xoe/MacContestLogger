import Foundation
import os

/// Where and how to reach the radio's scope: its own CI-V serial port (not the one `rigctld` holds).
public struct IcomScopeConfig: Equatable, Sendable {
    public static let defaultBaud = 115_200
    /// The address MCL uses as the controller.
    public static let controllerAddress: UInt8 = 0xE0

    public var portPath: String
    public var baud: Int
    /// The radio's CI-V address (IC-7300 `94`, IC-7610 `98`, IC-785x `8E` by default).
    public var rigAddress: UInt8
    /// `0` main scope, `1` sub scope (IC-7610, IC-785x).
    public var scopeId: UInt8

    public init(portPath: String, baud: Int = IcomScopeConfig.defaultBaud, rigAddress: UInt8 = 0x94,
                scopeId: UInt8 = 0) {
        self.portPath = portPath
        self.baud = baud
        self.rigAddress = rigAddress
        self.scopeId = scopeId
    }
}

/// A problem the scope source reports (shown in the display's info line).
public struct IcomScopeError: Error, CustomStringConvertible, Equatable, Sendable {
    public let message: String

    public init(_ message: String) {
        self.message = message
    }

    public var description: String { message }
}

/// The scope of an Icom radio (IC-7300, IC-7610, IC-785x) read over a CI-V serial port of its own as a spectrum
/// source. `rigctld` owns the CAT port, so this source needs a second CI-V link (a second USB serial port of the
/// radio, or a CI-V level converter on the REMOTE jack): the port, speed and the radio's CI-V address are options.
///
/// `start` opens the port through the injected opener (the live opener is the shared serial port; the inert
/// hardware refuses it), asks the radio for the scope output (`27 10 01`, `27 11 01`) and reads on a thread of its
/// own; `stop` switches the output off (`27 11 00`) and closes the port without blocking the caller. The thread
/// feeds `ingest`, which cuts frames, builds lines (`IcomScopeDecoder`) and keeps the newest line and the waterfall
/// rows. The span is whatever the radio's scope shows (`supportsSpan` is false).
public final class IcomScopeSource: SpectrumSource {

    /// One amplitude unit in dB: the radio's 0…160 is its display height, not a calibrated level, so this scale is an
    /// approximation (the display works relative to the noise floor).
    public static let dbPerUnit = 0.5
    public static let floorDb = -80.0
    /// Waterfall rows kept.
    public static let rows = 300
    /// Amplitude units over the floor that fill the waterfall's colour range.
    private static let waterfallUnits: Float = 60

    public typealias Opener = @Sendable (_ path: String, _ baud: Int) throws -> any ByteTransport

    private struct State {
        var config = IcomScopeConfig(portPath: "")
        var running = false
        var transport: (any ByteTransport)?
        var generation = 0
        var decoder = IcomScopeDecoder(rigAddress: 0x94)
        var parser = CivFrameParser()
        var frame: SpectrumFrame?
        var serial = 0
        var history: [[Float]] = []
        var error: String?
        var outOfRange = false
        var refusals = 0
        var lastLineSeconds: Double?
        var secondsPerLine = 0.1
    }

    private let open: Opener
    private let configProvider: @Sendable () -> IcomScopeConfig
    private let now: @Sendable () -> Double
    private let state = OSAllocatedUnfairLock(initialState: State())
    /// Held while a port is being closed; `start` waits for it (the port is locked exclusively).
    private let closing = DispatchGroup()
    private let closeQueue = DispatchQueue(label: "icom-scope-close", qos: .utility)
    private let readerGroup = DispatchGroup()

    public init(open: @escaping Opener, config: @escaping @Sendable () -> IcomScopeConfig,
                now: @escaping @Sendable () -> Double = { ProcessInfo.processInfo.systemUptime }) {
        self.open = open
        self.configProvider = config
        self.now = now
    }

    // MARK: - SpectrumSource

    public func start() throws {
        let alreadyRunning: Bool = state.withLock { $0.running }
        guard !alreadyRunning else { return }
        let config: IcomScopeConfig = configProvider()
        guard !config.portPath.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw IcomScopeError("No CI-V port chosen for the scope (spectrum options)")
        }
        guard closing.wait(timeout: .now() + 3) == .success else {
            throw IcomScopeError("The previous scope connection is still closing")
        }
        let transport: any ByteTransport
        do {
            transport = try open(config.portPath, config.baud)
        } catch {
            throw IcomScopeError("Cannot open " + config.portPath + ": " + Self.describe(error))
        }
        let controller: UInt8 = IcomScopeConfig.controllerAddress
        let enable: [UInt8] = IcomScopeCommands.scope(on: true, rig: config.rigAddress, controller: controller)
            + IcomScopeCommands.waveOutput(on: true, rig: config.rigAddress, controller: controller)
        do {
            try transport.write(enable)
        } catch {
            close(transport)
            throw IcomScopeError("Cannot write to " + config.portPath + ": " + Self.describe(error))
        }
        let generation: Int = state.withLock { s in
            s.generation += 1
            s.config = config
            s.running = true
            s.transport = transport
            s.decoder = IcomScopeDecoder(rigAddress: config.rigAddress, scopeId: config.scopeId)
            s.parser = CivFrameParser()
            s.frame = nil
            s.serial = 0
            s.history = []
            s.error = nil
            s.outOfRange = false
            s.refusals = 0
            s.lastLineSeconds = nil
            s.secondsPerLine = 0.1
            return s.generation
        }
        readerGroup.enter()
        let thread = Thread { [weak self] in
            self?.readLoop(transport, generation: generation)
            self?.readerGroup.leave()
        }
        thread.name = "icom-scope-reader"
        thread.qualityOfService = .utility
        thread.start()
    }

    public func stop() {
        let taken: (transport: any ByteTransport, config: IcomScopeConfig)? = state.withLock { s in
            guard s.running, let transport = s.transport else { return nil }
            s.running = false
            s.transport = nil
            s.generation += 1
            return (transport, s.config)
        }
        guard let taken else { return }
        // Best effort: the output goes off, then the port is closed on a lane of its own (closing may wait for the
        // reader to leave its read).
        try? taken.transport.write(IcomScopeCommands.waveOutput(on: false, rig: taken.config.rigAddress,
                                                                 controller: IcomScopeConfig.controllerAddress))
        close(taken.transport)
    }

    public var lastError: String? {
        state.withLock { s in
            if let error = s.error {
                return error
            }
            if s.outOfRange {
                return "The dial frequency is outside the scope's fixed edges (no waveform from the radio)"
            }
            if s.refusals > 0 {
                return "The radio refused a scope command (CI-V address or model setting?)"
            }
            return nil
        }
    }

    public var supportsSpan: Bool {
        false
    }

    public var secondsPerFrame: Double {
        state.withLock { $0.secondsPerLine }
    }

    public func latestFrame(tuning: SpectrumTuning) -> (frame: SpectrumFrame, serial: Int)? {
        state.withLock { s in
            guard s.running, let frame = s.frame else { return nil }
            return (frame, s.serial)
        }
    }

    public func waterfallRows() -> [[Float]] {
        state.withLock { $0.history }
    }

    // MARK: - reading

    /// Feeds bytes read from the port: frames, lines, the newest line and the waterfall row. The reader thread calls
    /// it; tests feed recorded bytes directly.
    func ingest(_ bytes: [UInt8]) {
        let seconds: Double = now()
        state.withLock { s in
            for frame in s.parser.feed(bytes) {
                for event in s.decoder.accept(frame) {
                    switch event {
                    case .accepted:
                        break
                    case .refused:
                        s.refusals += 1
                    case .line(let line):
                        Self.take(line, seconds: seconds, into: &s)
                    }
                }
            }
        }
    }

    /// Lines delivered, lines dropped by the decoder and frames dropped by the parser (diagnostics and tests).
    var counters: (delivered: Int, dropped: Int, frames: Int) {
        state.withLock { ($0.decoder.deliveredLines, $0.decoder.droppedLines, $0.parser.droppedFrames) }
    }

    /// The source is started and has not stopped on its own.
    var isRunning: Bool {
        state.withLock { $0.running }
    }

    private static func take(_ line: IcomScopeLine, seconds: Double, into s: inout State) {
        s.outOfRange = line.outOfRange
        guard !line.outOfRange, line.amplitudes.count >= 2 else { return }
        let count: Int = line.amplitudes.count
        let step: Double = Double(line.highHz - line.lowHz) / Double(count - 1)
        let levels: [Double] = line.amplitudes.map { Double($0) * dbPerUnit + floorDb }
        s.frame = SpectrumFrame(startHz: Double(line.lowHz), stepHz: step, levelsDb: levels)
        s.serial += 1
        if let last = s.lastLineSeconds {
            let interval: Double = Swift.min(2, Swift.max(0.02, seconds - last))
            s.secondsPerLine = s.secondsPerLine * 0.8 + interval * 0.2
        }
        s.lastLineSeconds = seconds
        if let first = s.history.first, first.count != count {
            s.history = []
        }
        let sorted: [UInt8] = line.amplitudes.sorted()
        let floor: Float = Float(sorted[sorted.count / 2])
        let row: [Float] = line.amplitudes.map { Swift.max(0, Swift.min(1, (Float($0) - floor) / waterfallUnits)) }
        s.history.insert(row, at: 0)
        if s.history.count > rows {
            s.history.removeLast(s.history.count - rows)
        }
    }

    private func readLoop(_ transport: any ByteTransport, generation: Int) {
        var chunk: [UInt8] = []
        while true {
            let value: Int
            do {
                value = try transport.read()
            } catch {
                if Self.isTimeout(error), isCurrent(generation) {
                    flush(&chunk)
                    continue
                }
                finish(generation, reason: "Scope port error: " + Self.describe(error))
                return
            }
            if value < 0 {
                finish(generation, reason: "Scope port closed")
                return
            }
            chunk.append(UInt8(truncatingIfNeeded: value))
            // A frame ends with FD: hand over whole frames promptly, everything else when the line goes quiet.
            if value == Int(CivFrame.terminator) || chunk.count >= 256 {
                flush(&chunk)
            }
            if !isCurrent(generation) {
                return
            }
        }
    }

    private func flush(_ chunk: inout [UInt8]) {
        guard !chunk.isEmpty else { return }
        ingest(chunk)
        chunk.removeAll(keepingCapacity: true)
    }

    private func isCurrent(_ generation: Int) -> Bool {
        state.withLock { $0.generation == generation && $0.running }
    }

    /// The reader ended on its own (the cable was pulled, the port reported an error): remembered, shown, and the
    /// source stays stopped until the display starts it again. After `stop` it does nothing.
    private func finish(_ generation: Int, reason: String) {
        let transport: (any ByteTransport)? = state.withLock { s in
            guard s.generation == generation, s.running else { return nil }
            s.running = false
            s.error = reason
            s.generation += 1
            let transport = s.transport
            s.transport = nil
            return transport
        }
        if let transport {
            close(transport)
        }
    }

    private func close(_ transport: any ByteTransport) {
        closing.enter()
        closeQueue.async { [closing] in
            try? transport.close()
            closing.leave()
        }
    }

    /// Waits until the reader thread has left (tests).
    func waitForReader() {
        readerGroup.wait()
    }

    /// Waits until the closing port is closed (tests).
    func waitForClose() {
        closing.wait()
    }

    private static func isTimeout(_ error: any Error) -> Bool {
        (error as? ByteTransportError)?.message == SerialPort.timeoutMessage
    }

    private static func describe(_ error: any Error) -> String {
        if let transport = error as? ByteTransportError {
            return transport.message ?? "unknown error"
        }
        return String(describing: error)
    }
}
