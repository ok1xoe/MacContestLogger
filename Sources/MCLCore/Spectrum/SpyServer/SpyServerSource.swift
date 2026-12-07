import Foundation
import os

/// A spectrum source that takes the FFT lines of a SpyServer (Airspy's streaming server for the Airspy HF+ and the
/// other Airspy and RTL-SDR devices; TCP, default port 5555). The server computes the FFT and sends one byte per
/// bin; the source decodes the bytes to dB and puts the bins on the band around the rig's frequency. It reads and
/// discards the IQ stream the FFT mode comes with.
///
/// The session runs on a thread of its own (connect, handshake, settings, the read loop), so `start()` returns at
/// once and a failure shows in `lastError`. The FFT window follows the rig: it is moved when the dial leaves the
/// middle half of the window (at most eight times a second) and the span asked with `configure(spanHz:)` picks the
/// narrowest window the device offers that covers it. The device's own gain is never changed, and a client that
/// cannot control the device (a second one on the same server) keeps its window inside what the device receives.
public final class SpyServerSource: SpectrumSource, SpectrumSetupAware {

    public static let clientName = "MacContestLogger"
    /// The line rate of the servers' FFT (their default); measured from the lines once they arrive.
    public static let defaultFramesPerSecond = 15.0
    /// Waterfall rows kept (as the other sources).
    public static let rows = 300
    /// The centre when the rig reports no frequency.
    public static let fallbackCenterHz = 14_100_000.0
    /// The silence that ends a session: this many read timeouts in a row.
    public static let silenceLimit = 5
    /// The shortest time between two moves of the window.
    public static let retuneInterval = 0.125
    /// A ping every few seconds keeps a path through a NAT open.
    public static let pingInterval = 3.0

    public struct SessionError: Error, CustomStringConvertible, Equatable, Sendable {
        public let description: String
        public init(_ description: String) {
            self.description = description
        }
    }

    private struct State {
        var host = ""
        var port = SpyServerProtocol.defaultPort
        var generation = 0
        var running = false
        var connection: (any SpyServerConnection)?
        var lastError: String?
        var wantedCenterHz: Double?
        var wantedSpanHz = 200_000.0
        var frame: SpectrumFrame?
        var serial = 0
        var history: [[Double]] = []
        var secondsPerFrame = 1 / SpyServerSource.defaultFramesPerSecond
        var lastFrameSeconds: Double?
        var device: String?
    }

    private let connect: SpyServerConnector
    private let now: @Sendable () -> Double
    private let pixels: Int
    private let pingInterval: Double
    private let state = OSAllocatedUnfairLock(initialState: State())

    /// Counters the tests wait on (frames taken in, sessions ended), guarded by the condition.
    private let signal = NSCondition()
    nonisolated(unsafe) private var framesTaken = 0
    nonisolated(unsafe) private var sessionsEnded = 0

    public init(connect: @escaping SpyServerConnector,
                now: @escaping @Sendable () -> Double = { Date().timeIntervalSinceReferenceDate },
                pixels: Int = SpyServerProtocol.defaultPixels, pingInterval: Double = SpyServerSource.pingInterval) {
        self.pingInterval = pingInterval
        self.connect = connect
        self.now = now
        self.pixels = Swift.min(SpyServerProtocol.pixelsRange.upperBound,
                                Swift.max(SpyServerProtocol.pixelsRange.lowerBound, pixels))
    }

    // MARK: - SpectrumSource

    public var secondsPerFrame: Double {
        state.withLock { $0.secondsPerFrame }
    }

    public var supportsSpan: Bool {
        true
    }

    public func configure(spanHz: Double) {
        guard spanHz.isFinite, spanHz > 0 else { return }
        state.withLock { $0.wantedSpanHz = spanHz }
    }

    public var lastError: String? {
        state.withLock { $0.lastError }
    }

    /// The device the server reported (`Airspy HF+`), once it has.
    public var deviceName: String? {
        state.withLock { $0.device }
    }

    public func latestFrame(tuning: SpectrumTuning) -> (frame: SpectrumFrame, serial: Int)? {
        state.withLock { s in
            if tuning.dialHz > 0 {
                s.wantedCenterHz = Double(tuning.dialHz)
            }
            return s.frame.map { ($0, s.serial) }
        }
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

    // MARK: - lifecycle

    /// Reads the server's address from the options (the host and the port); a session that runs on another address
    /// goes to the new one.
    public func apply(setup: SpectrumSetup) {
        let host: String = setup.text(.spyServerHost).trimmingCharacters(in: .whitespaces)
        let port: Int = setup.number(.spyServerPort, in: 1...65_535)
        let restart: Bool = state.withLock { s in
            let changed: Bool = s.host != host || s.port != port
            s.host = host
            s.port = port
            return changed && s.running
        }
        if restart {
            stop()
            try? start()
        }
    }

    /// Opens the session on its own thread; throws only when there is no address to connect to.
    public func start() throws {
        let launch: (generation: Int, host: String, port: Int)? = state.withLock { s in
            guard !s.host.isEmpty else { return nil }
            s.generation += 1
            s.running = true
            s.lastError = nil
            s.frame = nil
            s.serial = 0
            s.history = []
            s.lastFrameSeconds = nil
            s.device = nil
            return (s.generation, s.host, s.port)
        }
        guard let launch else {
            throw SessionError("No SpyServer address is set")
        }
        let thread = Thread { [self] in
            run(generation: launch.generation, host: launch.host, port: launch.port)
        }
        thread.name = "spyserver"
        thread.qualityOfService = .utility
        thread.start()
    }

    /// Ends the session: streaming is switched off (best effort) and the connection closed, which ends the read.
    public func stop() {
        let connection: (any SpyServerConnection)? = state.withLock { s in
            s.generation += 1
            s.running = false
            s.lastError = nil
            defer { s.connection = nil }
            return s.connection
        }
        if let connection {
            try? connection.write(SpyServerProtocol.setting(.streamingEnabled, 0))
            connection.close()
        }
    }

    // MARK: - the session

    private func isCurrent(_ generation: Int) -> Bool {
        state.withLock { $0.generation == generation }
    }

    private func run(generation: Int, host: String, port: Int) {
        defer {
            signal.lock()
            sessionsEnded += 1
            signal.broadcast()
            signal.unlock()
        }
        let connection: any SpyServerConnection
        do {
            connection = try connect(host, port)
        } catch {
            fail(generation, "Cannot connect to " + host + ":" + String(port) + " (" + ErrorText.message(error) + ")")
            return
        }
        let accepted: Bool = state.withLock { s in
            guard s.generation == generation else { return false }
            s.connection = connection
            return true
        }
        guard accepted else {
            connection.close()
            return
        }
        defer { connection.close() }
        do {
            try session(connection, generation: generation)
        } catch {
            fail(generation, String(describing: error))
        }
    }

    private func fail(_ generation: Int, _ message: String) {
        state.withLock { s in
            if s.generation == generation {
                s.lastError = message
            }
        }
    }

    private func session(_ connection: any SpyServerConnection, generation: Int) throws {
        try connection.write(SpyServerProtocol.hello(clientName: Self.clientName))
        var parser = SpyServerProtocol.MessageParser()
        var info: SpyServerProtocol.DeviceInfo?
        var sync: SpyServerProtocol.ClientSync?
        var build = 0
        var plan: SpyServerPlan?
        var silent = 0
        var lastRetune: Double = -.infinity
        var lastPing: Double = now()
        while isCurrent(generation) {
            switch try connection.read() {
            case .timeout:
                silent += 1
                if silent >= Self.silenceLimit {
                    throw SessionError(plan == nil ? "The server did not answer" : "No data from the server")
                }
            case .closed:
                guard isCurrent(generation) else { return }
                throw SessionError(info == nil
                    ? "The server closed the connection (busy, or no device)" : "The server closed the connection")
            case .data(let bytes):
                silent = 0
                parser.append(bytes)
            }
            while let (header, body) = try parser.next() {
                build = header.build
                switch SpyServerProtocol.MessageKind(rawValue: header.kind) {
                case .deviceInfo:
                    guard let parsed = SpyServerProtocol.DeviceInfo(body: body) else {
                        throw SessionError("Malformed device information")
                    }
                    guard parsed.deviceType != 0 else { throw SessionError("The server has no device") }
                    info = parsed
                    state.withLock { $0.device = parsed.deviceName }
                case .clientSync:
                    guard let parsed = SpyServerProtocol.ClientSync(body: body) else {
                        throw SessionError("Malformed client synchronisation")
                    }
                    sync = parsed
                case .uint8Fft where header.streamType == SpyServerProtocol.StreamType.fft:
                    if let plan {
                        take(fft: body, plan: plan)
                    }
                default:
                    break
                }
            }
            guard isCurrent(generation), let info, let sync else { continue }
            let wanted = state.withLock { ($0.wantedCenterHz ?? Self.fallbackCenterHz, $0.wantedSpanHz) }
            if let current = plan {
                let seconds: Double = now()
                if seconds - lastRetune >= Self.retuneInterval,
                   let next = SpyServerPlan.make(info: info, sync: sync, serverBuild: build,
                                                 wantedCenterHz: wanted.0, wantedSpanHz: wanted.1),
                   next.fftDecimation != current.fftDecimation
                    || Swift.abs(Double(next.centerHz) - Double(current.centerHz)) > current.spanHz / 4 {
                    for command in current.retuneCommands(to: next) {
                        try connection.write(command)
                    }
                    state.withLock { s in
                        s.history = []
                        s.lastFrameSeconds = nil
                    }
                    plan = next
                    lastRetune = seconds
                }
                if seconds - lastPing >= pingInterval {
                    try connection.write(SpyServerProtocol.ping())
                    lastPing = seconds
                }
            } else {
                guard let first = SpyServerPlan.make(info: info, sync: sync, serverBuild: build,
                                                     wantedCenterHz: wanted.0, wantedSpanHz: wanted.1) else {
                    throw SessionError("The server reports no bandwidth")
                }
                for command in first.startCommands(pixels: pixels) {
                    try connection.write(command)
                }
                plan = first
                lastRetune = now()
            }
        }
    }

    /// One FFT line of the server: bytes to dB, bins onto the band by the window the session asked for.
    private func take(fft body: [UInt8], plan: SpyServerPlan) {
        guard !body.isEmpty else { return }
        let seconds: Double = now()
        let levels: [Double] = SpyServerProtocol.fftLevelsDb(body)
        let frame = SpectrumFrame(startHz: Double(plan.centerHz) - plan.spanHz / 2,
                                  stepHz: plan.spanHz / Double(body.count), levelsDb: levels)
        state.withLock { s in
            if let last = s.lastFrameSeconds, seconds > last {
                let measured: Double = Swift.min(2, Swift.max(0.01, seconds - last))
                s.secondsPerFrame = s.secondsPerFrame * 0.8 + measured * 0.2
            }
            s.lastFrameSeconds = seconds
            s.history.insert(levels, at: 0)
            if s.history.count > Self.rows {
                s.history.removeLast(s.history.count - Self.rows)
            }
            s.frame = frame
            s.serial += 1
        }
        signal.lock()
        framesTaken += 1
        signal.broadcast()
        signal.unlock()
    }

    // MARK: - test seams

    /// Blocks until `count` lines have been taken in (all sessions together); `false` after the safety limit.
    func waitForFrames(_ count: Int, limit: TimeInterval = 60) -> Bool {
        let deadline = Date(timeIntervalSinceNow: limit)
        signal.lock()
        defer { signal.unlock() }
        while framesTaken < count {
            if !signal.wait(until: deadline) { return false }
        }
        return true
    }

    /// Blocks until `count` sessions have ended (an error, the server closing, `stop`); `false` after the limit.
    func waitForSessionsEnded(_ count: Int, limit: TimeInterval = 60) -> Bool {
        let deadline = Date(timeIntervalSinceNow: limit)
        signal.lock()
        defer { signal.unlock() }
        while sessionsEnded < count {
            if !signal.wait(until: deadline) { return false }
        }
        return true
    }
}
