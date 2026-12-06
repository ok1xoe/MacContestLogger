import Darwin
import Foundation
import os
import Testing
@testable import MCLCore

/// The SpyServer client: the exact bytes of the commands, the framing and decoding of the server's messages, the
/// plan of a session (window, span, IQ) and the source that runs it against a scripted connection. No real
/// connection, no sleeps: the connection is a fake whose reads are fed by the test and the source's thread is awaited
/// through its counters.
@Suite struct SpyServerTests {

    typealias P = SpyServerProtocol

    // MARK: - the device and the messages of a server

    /// An Airspy HF+ as a 2.0.1700 server reports it.
    static let hfPlus = P.DeviceInfo(
        deviceType: 2, serial: 2_011, maximumSampleRate: 768_000, maximumBandwidth: 660_000,
        decimationStageCount: 8, gainStageCount: 0, maximumGainIndex: 0, minimumFrequency: 0,
        maximumFrequency: 1_700_000_000, resolution: 16, minimumIqDecimation: 2, forcedIqFormat: 1)

    static let sync = P.ClientSync(
        canControl: true, gain: 0, deviceCenterFrequency: 14_100_000, iqCenterFrequency: 14_100_000,
        fftCenterFrequency: 14_100_000, minimumIqCenterFrequency: 82_500, maximumIqCenterFrequency: 1_699_917_500,
        minimumFftCenterFrequency: 330_000, maximumFftCenterFrequency: 1_699_670_000)

    static func message(_ kind: UInt32, stream: UInt32, body: [UInt8], flags: UInt32 = 0, build: UInt32 = 1_700,
                        major: UInt32 = 2) -> [UInt8] {
        P.MessageHeader(protocolId: major << 24 | build, messageType: flags << 16 | kind, streamType: stream,
                        sequence: 0, bodySize: body.count).bytes + body
    }

    static var handshake: [UInt8] {
        message(0, stream: 0, body: hfPlus.body) + message(1, stream: 0, body: sync.body)
    }

    static func fftLine(_ seed: Int = 0, bins: Int = 1_024) -> [UInt8] {
        message(301, stream: 4, body: (0..<bins).map { UInt8(($0 + seed) % 256) })
    }

    /// Splits written commands into (type, setting, value) for the setting commands.
    static func settings(_ writes: [[UInt8]]) -> [(setting: UInt32, value: UInt32)] {
        writes.compactMap { bytes in
            guard bytes.count == 16, P.word(bytes, at: 0) == 2, P.word(bytes, at: 4) == 8 else { return nil }
            return (P.word(bytes, at: 8), P.word(bytes, at: 12))
        }
    }

    // MARK: - commands

    @Test func theHelloCarriesTheProtocolVersionAndTheNameWithoutATerminator() {
        #expect(P.hello(clientName: "MCL") == [
            0x00, 0x00, 0x00, 0x00, 0x07, 0x00, 0x00, 0x00,
            0xA4, 0x06, 0x00, 0x02,
            0x4D, 0x43, 0x4C
        ])
        #expect(P.clientVersion == 0x0200_06A4)
    }

    @Test func aSettingIsTheCommandTwoWithTheSettingAndTheValue() {
        #expect(P.setting(.fftDisplayPixels, 1_024) == [
            0x02, 0x00, 0x00, 0x00, 0x08, 0x00, 0x00, 0x00,
            0xCD, 0x00, 0x00, 0x00, 0x00, 0x04, 0x00, 0x00
        ])
        #expect(P.setting(.streamingEnabled, 1) == [
            0x02, 0x00, 0x00, 0x00, 0x08, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00
        ])
        // Every setting id as the server reads it.
        let ids: [(P.Setting, UInt32)] = [
            (.streamingMode, 0), (.streamingEnabled, 1), (.gain, 2), (.iqFormat, 100), (.iqFrequency, 101),
            (.iqDecimation, 102), (.iqDigitalGain, 103), (.fftFormat, 200), (.fftFrequency, 201),
            (.fftDecimation, 202), (.fftDbOffset, 203), (.fftDbRange, 204), (.fftDisplayPixels, 205)
        ]
        for (setting, id) in ids {
            #expect(setting.rawValue == id)
        }
    }

    @Test func aPingIsCommandThreeWithAnOptionalToken() {
        #expect(P.ping() == [3, 0, 0, 0, 0, 0, 0, 0])
        #expect(P.ping(token: [1, 2]) == [3, 0, 0, 0, 2, 0, 0, 0, 1, 2])
    }

    // MARK: - messages

    @Test func theMessageHeaderIsTwentyBytesAndTheKindIsTheLowSixteenBits() {
        let header = P.MessageHeader(protocolId: 0x0200_06A4, messageType: (6 << 16) | 100, streamType: 1,
                                     sequence: 9, bodySize: 3)
        #expect(header.bytes == [
            0xA4, 0x06, 0x00, 0x02, 0x64, 0x00, 0x06, 0x00, 0x01, 0x00, 0x00, 0x00, 0x09, 0x00, 0x00, 0x00,
            0x03, 0x00, 0x00, 0x00
        ])
        #expect(header.kind == 100)
        #expect(header.major == 2)
        #expect(header.build == 1_700)
    }

    @Test func theDeviceInfoAndTheSyncAreReadFieldByField() throws {
        let body: [UInt8] = Self.hfPlus.body
        #expect(body.count == 48)
        // The bandwidth is the fourth word.
        #expect(Array(body[12..<16]) == [0x20, 0x12, 0x0A, 0x00])
        #expect(P.DeviceInfo(body: body) == Self.hfPlus)
        #expect(P.DeviceInfo(body: body + [9, 9, 9, 9])?.forcedIqFormat == 1)
        #expect(P.DeviceInfo(body: Array(body.dropLast())) == nil)
        #expect(Self.hfPlus.deviceName == "Airspy HF+")
        let sync: [UInt8] = Self.sync.body
        #expect(sync.count == 36)
        #expect(P.ClientSync(body: sync) == Self.sync)
        #expect(P.ClientSync(body: sync + [0, 0, 0, 0])?.canControl == true)
        #expect(P.ClientSync(body: Array(sync.dropLast())) == nil)
    }

    @Test func theParserCutsMessagesFromAnyPiecesAndKeepsTheRest() throws {
        let stream: [UInt8] = Self.handshake + Self.message(2, stream: 0, body: []) + Self.fftLine()
        var parser = P.MessageParser()
        var kinds: [UInt32] = []
        var bodies: [Int] = []
        // One byte at a time: nothing is lost, a zero-length body completes at once.
        for byte in stream {
            parser.append([byte])
            while let (header, body) = try parser.next() {
                kinds.append(header.kind)
                bodies.append(body.count)
            }
        }
        #expect(kinds == [0, 1, 2, 301])
        #expect(bodies == [48, 36, 0, 1_024])
        #expect(parser.pendingCount == 0)
        // Everything in one piece, with half a message after it.
        var whole = P.MessageParser()
        whole.append(stream + Array(Self.fftLine().prefix(30)))
        var count = 0
        while try whole.next() != nil { count += 1 }
        #expect(count == 4)
        #expect(whole.pendingCount == 30)
    }

    @Test func aForeignMajorVersionAndAnOversizeBodyAreFramingErrors() {
        var other = P.MessageParser()
        other.append(Self.message(0, stream: 0, body: [], major: 3))
        #expect(throws: P.FramingError.unsupportedVersion(3 << 24 | 1_700)) { try other.next() }
        var big = P.MessageParser()
        big.append(P.MessageHeader(protocolId: 2 << 24, messageType: 301, streamType: 4, sequence: 0,
                                   bodySize: (1 << 20) + 1).bytes)
        #expect(throws: P.FramingError.bodyTooLarge((1 << 20) + 1)) { try big.next() }
        // 1 MiB exactly is fine: the parser waits for the body.
        var edge = P.MessageParser()
        edge.append(P.MessageHeader(protocolId: 2 << 24, messageType: 301, streamType: 4, sequence: 0,
                                    bodySize: 1 << 20).bytes)
        #expect((try? edge.next()) == nil)
    }

    @Test func theFftBytesMapLinearlyOntoTheDbWindowOfTheSettingsThatWereSent() {
        // Offset 0, range 140: byte 255 is 0 dB, byte 0 is -140 dB.
        let levels: [Double] = P.fftLevelsDb([0, 255, 51])
        #expect(levels[0] == -140)
        #expect(levels[1] == 0)
        #expect(Swift.abs(levels[2] - (-140 + 51 * 140.0 / 255)) < 1e-12)
        // The offset moves the whole window down: byte 255 is -offset.
        let shifted: [Double] = P.fftLevelsDb([0, 255], offsetDb: 20, rangeDb: 100)
        #expect(shifted == [-120, -20])
    }

    // MARK: - the plan

    @Test func theWindowIsTheNarrowestOneThatCoversTheSpan() throws {
        func plan(_ span: Double, center: Double = 14_100_000) throws -> SpyServerPlan {
            try #require(SpyServerPlan.make(info: Self.hfPlus, sync: Self.sync, serverBuild: 1_922,
                                            wantedCenterHz: center, wantedSpanHz: span))
        }
        // The window spans bandwidth / 2^n: 660, 330, 165, 82.5, 41.25 kHz.
        let wide = try plan(700_000)
        #expect(wide.fftDecimation == 0)
        #expect(wide.spanHz == 660_000)
        let two = try plan(200_000)
        #expect(two.fftDecimation == 1)
        #expect(two.spanHz == 330_000)
        #expect(try plan(165_000).fftDecimation == 2)
        #expect(try plan(40_000).fftDecimation == 4)
        // Narrower than the deepest stage: the deepest stage.
        #expect(try plan(1).fftDecimation == 8)
        #expect(try plan(1).spanHz == 660_000.0 / 256)
    }

    @Test func theCentreStaysWhereTheServerHonoursIt() throws {
        func centre(_ wanted: Double, sync: P.ClientSync = Self.sync) throws -> UInt32 {
            try #require(SpyServerPlan.make(info: Self.hfPlus, sync: sync, serverBuild: 1_922, wantedCenterHz: wanted,
                                            wantedSpanHz: 660_000)).centerHz
        }
        #expect(try centre(7_100_000) == 7_100_000)
        #expect(try centre(100) == 330_000)
        #expect(try centre(5_000_000_000) == 1_699_670_000)
        // A client that cannot control the device slides only inside what the device receives now: the window as wide
        // as the passband leaves no room, a narrower one a little.
        var spectator = P.ClientSync(canControl: false, gain: 0, deviceCenterFrequency: 14_100_000,
                                     iqCenterFrequency: 14_100_000, fftCenterFrequency: 14_100_000,
                                     minimumIqCenterFrequency: 82_500, maximumIqCenterFrequency: 1_699_917_500,
                                     minimumFftCenterFrequency: 330_000, maximumFftCenterFrequency: 1_699_670_000)
        #expect(try centre(7_100_000, sync: spectator) == 14_100_000)
        let narrow = try #require(SpyServerPlan.make(info: Self.hfPlus, sync: spectator, serverBuild: 1_922,
                                                     wantedCenterHz: 14_000_000, wantedSpanHz: 330_000))
        #expect(narrow.centerHz == 14_000_000)
        let beyond = try #require(SpyServerPlan.make(info: Self.hfPlus, sync: spectator, serverBuild: 1_922,
                                                     wantedCenterHz: 15_000_000, wantedSpanHz: 330_000))
        #expect(beyond.centerHz == 14_100_000 + 165_000)
        // A server that sends no bounds: the device's range less half the window.
        spectator = P.ClientSync(canControl: true, gain: 0, deviceCenterFrequency: 0, iqCenterFrequency: 0,
                                 fftCenterFrequency: 0, minimumIqCenterFrequency: 0, maximumIqCenterFrequency: 0,
                                 minimumFftCenterFrequency: 0, maximumFftCenterFrequency: 0)
        #expect(try centre(100, sync: spectator) == 330_000)
    }

    @Test func theIqThatTheFftModeCarriesIsTheNarrowestTheServerAllows() throws {
        func plan(build: Int) throws -> SpyServerPlan {
            try #require(SpyServerPlan.make(info: Self.hfPlus, sync: Self.sync, serverBuild: build,
                                            wantedCenterHz: 14_100_000, wantedSpanHz: 200_000))
        }
        // A new server: one stage under the last. An old one sends no FFT below about 20 kS/s: 768 kS/s / 32 = 24.
        #expect(try plan(build: 1_922).iqDecimation == 7)
        #expect(try plan(build: 1_700).iqDecimation == 5)
        #expect(try plan(build: 1_700).iqFormat == 1)
        // The format the server forces, the decimation it demands at least.
        let info = P.DeviceInfo(deviceType: 2, serial: 1, maximumSampleRate: 768_000, maximumBandwidth: 660_000,
                            decimationStageCount: 8, gainStageCount: 0, maximumGainIndex: 0, minimumFrequency: 0,
                            maximumFrequency: 1_700_000_000, resolution: 16, minimumIqDecimation: 7,
                            forcedIqFormat: 2)
        let forced = try #require(SpyServerPlan.make(info: info, sync: Self.sync, serverBuild: 1_700,
                                                     wantedCenterHz: 14_100_000, wantedSpanHz: 200_000))
        #expect(forced.iqFormat == 2)
        #expect(forced.iqDecimation == 7)
        // No bandwidth: no plan.
        let none = P.DeviceInfo(deviceType: 2, serial: 1, maximumSampleRate: 0, maximumBandwidth: 0,
                                decimationStageCount: 0, gainStageCount: 0, maximumGainIndex: 0, minimumFrequency: 0,
                                maximumFrequency: 0, resolution: 0, minimumIqDecimation: 0, forcedIqFormat: 0)
        #expect(SpyServerPlan.make(info: none, sync: Self.sync, serverBuild: 1_700, wantedCenterHz: 1,
                                   wantedSpanHz: 1) == nil)
    }

    @Test func aStreamIsStartedWithTheSettingsInTheOrderAClientSetsThem() throws {
        let plan = try #require(SpyServerPlan.make(info: Self.hfPlus, sync: Self.sync, serverBuild: 1_922,
                                                   wantedCenterHz: 7_100_000, wantedSpanHz: 200_000))
        let commands: [[UInt8]] = plan.startCommands(pixels: 1_024)
        let pairs = Self.settings(commands)
        #expect(pairs.count == commands.count)
        let expected: [(UInt32, UInt32)] = [
            (100, 1), (102, 7), (200, 1), (202, 1), (201, 7_100_000), (205, 1_024), (203, 0), (204, 140),
            (101, 7_100_000), (0, 5), (1, 1)
        ]
        #expect(pairs.map { [$0.setting, $0.value] } == expected.map { [$0.0, $0.1] })
        // The device's gain is never set.
        #expect(!pairs.contains { $0.setting == 2 })
        // Moving the window: the width when it changed, then the FFT centre, then the IQ centre.
        let next = try #require(SpyServerPlan.make(info: Self.hfPlus, sync: Self.sync, serverBuild: 1_922,
                                                   wantedCenterHz: 7_200_000, wantedSpanHz: 100_000))
        let moved = Self.settings(plan.retuneCommands(to: next))
        #expect(moved.map { [$0.setting, $0.value] } == [[202, 2], [201, 7_200_000], [101, 7_200_000]])
        let slid = Self.settings(plan.retuneCommands(to: try #require(SpyServerPlan.make(
            info: Self.hfPlus, sync: Self.sync, serverBuild: 1_922, wantedCenterHz: 7_150_000,
            wantedSpanHz: 200_000))))
        #expect(slid.map { [$0.setting, $0.value] } == [[201, 7_150_000], [101, 7_150_000]])
    }

    // MARK: - the source against a scripted connection

    /// A connection the test feeds: reads block until bytes (or the end) are fed, writes are recorded.
    final class Scripted: SpyServerConnection, @unchecked Sendable {
        private let condition = NSCondition()
        private var queue: [SpyServerRead] = []
        private var closed = false
        private var written: [[UInt8]] = []

        func feed(_ read: SpyServerRead) {
            condition.lock()
            queue.append(read)
            condition.broadcast()
            condition.unlock()
        }

        func read() throws -> SpyServerRead {
            condition.lock()
            defer { condition.unlock() }
            while queue.isEmpty && !closed {
                condition.wait()
            }
            return queue.isEmpty ? .closed : queue.removeFirst()
        }

        func write(_ bytes: [UInt8]) throws {
            condition.lock()
            written.append(bytes)
            condition.broadcast()
            condition.unlock()
        }

        func close() {
            condition.lock()
            closed = true
            condition.broadcast()
            condition.unlock()
        }

        var writes: [[UInt8]] {
            condition.lock()
            defer { condition.unlock() }
            return written
        }

        var isClosed: Bool {
            condition.lock()
            defer { condition.unlock() }
            return closed
        }

        func waitForWrites(_ count: Int, limit: TimeInterval = 60) -> Bool {
            let deadline = Date(timeIntervalSinceNow: limit)
            condition.lock()
            defer { condition.unlock() }
            while written.count < count {
                if !condition.wait(until: deadline) { return false }
            }
            return true
        }
    }

    final class Clock: @unchecked Sendable {
        private let lock = OSAllocatedUnfairLock(initialState: 1_000.0)
        func now() -> Double { lock.withLock { $0 } }
        func advance(_ seconds: Double) { lock.withLock { $0 += seconds } }
    }

    /// The addresses the source connected to, and what it connected to.
    final class Dialer: @unchecked Sendable {
        private let lock = OSAllocatedUnfairLock(initialState: [String]())
        private let connections: [Scripted]
        private let refuse: Bool

        init(_ connections: [Scripted] = [Scripted()], refuse: Bool = false) {
            self.connections = connections
            self.refuse = refuse
        }

        var dialed: [String] { lock.withLock { $0 } }

        var connector: SpyServerConnector {
            { [self] host, port in
                let index: Int = lock.withLock { list in
                    list.append(host + ":" + String(port))
                    return list.count - 1
                }
                if refuse {
                    throw JavaSocketError(kind: .refused, javaClass: "java.net.ConnectException",
                                          message: "Connection refused")
                }
                return connections[Swift.min(index, connections.count - 1)]
            }
        }
    }

    static func tuning(_ hz: Int64) -> SpectrumTuning {
        SpectrumTuning(dialHz: hz, rawMode: "CW", cwPitch: 600)
    }

    static func setup(host: String = "sdr.example", port: Int? = nil) -> SpectrumSetup {
        var setup = SpectrumSetup()
        setup.set(.spyServerHost, host)
        if let port {
            setup.set(.spyServerPort, String(port))
        }
        return setup
    }

    @Test func aSessionSaysHelloThenStartsTheStreamAndDecodesTheLinesOntoTheBand() throws {
        let fake = Scripted()
        let dialer = Dialer([fake])
        let clock = Clock()
        let source = SpyServerSource(connect: dialer.connector, now: { clock.now() })
        source.apply(setup: Self.setup(host: "sdr.example", port: 5_556))
        // The rig is on 7.1 MHz before the session starts: the window is placed there at once.
        #expect(source.latestFrame(tuning: Self.tuning(7_100_000)) == nil)
        try source.start()
        fake.feed(.data(Self.handshake))
        fake.feed(.data(Self.fftLine(0)))
        fake.feed(.data(Self.message(100, stream: 1, body: [128, 128, 128, 128], flags: 6)))
        fake.feed(.data(Self.fftLine(10)))
        #expect(source.waitForFrames(2))
        #expect(dialer.dialed == ["sdr.example:5556"])
        #expect(source.deviceName == "Airspy HF+")
        // The first write is the hello, then the 11 settings; the IQ line in between was skipped.
        let writes: [[UInt8]] = fake.writes
        #expect(writes[0] == P.hello(clientName: "MacContestLogger"))
        let plan = try #require(SpyServerPlan.make(info: Self.hfPlus, sync: Self.sync, serverBuild: 1_700,
                                                   wantedCenterHz: 7_100_000, wantedSpanHz: 200_000))
        #expect(Array(writes[1...]) == plan.startCommands(pixels: 1_024))
        // The line: 1024 bins over the 330 kHz window around 7.1 MHz, byte to dB.
        let (frame, serial) = try #require(source.latestFrame(tuning: Self.tuning(7_100_000)))
        #expect(serial == 2)
        #expect(frame.count == 1_024)
        #expect(frame.startHz == 7_100_000 - 165_000)
        #expect(frame.stepHz == 330_000.0 / 1_024)
        #expect(frame.levelsDb[0] == -140 + 10 * 140.0 / 255)
        #expect(frame.levelsDb[245] == 0)
        #expect(frame.binInside(7_100_000) == 512)
        #expect(source.waterfallRows().count == 2)
        #expect(source.waterfallRows()[0].count == 1_024)
        #expect(source.lastError == nil)
        #expect(source.supportsSpan)
        source.stop()
        #expect(source.waitForSessionsEnded(1))
    }

    @Test func stoppingSwitchesStreamingOffAndClosesWithoutAnError() throws {
        let fake = Scripted()
        let source = SpyServerSource(connect: Dialer([fake]).connector)
        source.apply(setup: Self.setup())
        try source.start()
        fake.feed(.data(Self.handshake))
        fake.feed(.data(Self.fftLine()))
        #expect(source.waitForFrames(1))
        source.stop()
        #expect(source.waitForSessionsEnded(1))
        #expect(fake.isClosed)
        #expect(fake.writes.last == P.setting(.streamingEnabled, 0))
        #expect(source.lastError == nil)
    }

    @Test func aSourceWithoutAnAddressRefusesToStartAndAConnectFailureIsReported() throws {
        let none = SpyServerSource(connect: Dialer().connector)
        #expect(throws: SpyServerSource.SessionError("No SpyServer address is set")) { try none.start() }
        let refused = SpyServerSource(connect: Dialer(refuse: true).connector)
        refused.apply(setup: Self.setup(host: "sdr.example"))
        try refused.start()
        #expect(refused.waitForSessionsEnded(1))
        let message: String = try #require(refused.lastError)
        #expect(message.hasPrefix("Cannot connect to sdr.example:5555 ("))
        #expect(message.contains("Connection refused"))
    }

    @Test func aServerThatClosesBeforeTheDeviceInfoIsBusyOrHasNoDevice() throws {
        let fake = Scripted()
        let source = SpyServerSource(connect: Dialer([fake]).connector)
        source.apply(setup: Self.setup())
        try source.start()
        fake.feed(.closed)
        #expect(source.waitForSessionsEnded(1))
        #expect(source.lastError == "The server closed the connection (busy, or no device)")
        #expect(fake.writes == [P.hello(clientName: "MacContestLogger")])
    }

    @Test func aServerWithoutADeviceAWrongVersionAndALostConnectionAreNamed() throws {
        // Device type 0.
        let empty = Scripted()
        let a = SpyServerSource(connect: Dialer([empty]).connector)
        a.apply(setup: Self.setup())
        try a.start()
        let none = P.DeviceInfo(deviceType: 0, serial: 0, maximumSampleRate: 0, maximumBandwidth: 0,
                                decimationStageCount: 0, gainStageCount: 0, maximumGainIndex: 0, minimumFrequency: 0,
                                maximumFrequency: 0, resolution: 0, minimumIqDecimation: 0, forcedIqFormat: 0)
        empty.feed(.data(Self.message(0, stream: 0, body: none.body)))
        #expect(a.waitForSessionsEnded(1))
        #expect(a.lastError == "The server has no device")
        // Another protocol major version.
        let foreign = Scripted()
        let b = SpyServerSource(connect: Dialer([foreign]).connector)
        b.apply(setup: Self.setup())
        try b.start()
        foreign.feed(.data(Self.message(0, stream: 0, body: Self.hfPlus.body, major: 1)))
        #expect(b.waitForSessionsEnded(1))
        #expect(b.lastError == "unsupported SpyServer protocol version 1.0")
        // A truncated device info.
        let short = Scripted()
        let c = SpyServerSource(connect: Dialer([short]).connector)
        c.apply(setup: Self.setup())
        try c.start()
        short.feed(.data(Self.message(0, stream: 0, body: [1, 2, 3])))
        #expect(c.waitForSessionsEnded(1))
        #expect(c.lastError == "Malformed device information")
        // A lost connection after lines keeps the last line and says so.
        let lost = Scripted()
        let d = SpyServerSource(connect: Dialer([lost]).connector)
        d.apply(setup: Self.setup())
        try d.start()
        lost.feed(.data(Self.handshake))
        lost.feed(.data(Self.fftLine()))
        lost.feed(.closed)
        #expect(d.waitForSessionsEnded(1))
        #expect(d.lastError == "The server closed the connection")
        #expect(d.latestFrame(tuning: Self.tuning(0))?.serial == 1)
    }

    @Test func silenceEndsTheSessionAfterFiveTimeoutsInARow() throws {
        // Before the device info: the server did not answer; a line in between resets the count.
        let quiet = Scripted()
        let a = SpyServerSource(connect: Dialer([quiet]).connector)
        a.apply(setup: Self.setup())
        try a.start()
        for _ in 0..<5 {
            quiet.feed(.timeout)
        }
        #expect(a.waitForSessionsEnded(1))
        #expect(a.lastError == "The server did not answer")
        let streaming = Scripted()
        let b = SpyServerSource(connect: Dialer([streaming]).connector)
        b.apply(setup: Self.setup())
        try b.start()
        streaming.feed(.data(Self.handshake))
        for _ in 0..<4 {
            streaming.feed(.timeout)
        }
        streaming.feed(.data(Self.fftLine()))
        for _ in 0..<4 {
            streaming.feed(.timeout)
        }
        streaming.feed(.data(Self.fftLine(1)))
        #expect(b.waitForFrames(1))
        #expect(b.lastError == nil)
        for _ in 0..<5 {
            streaming.feed(.timeout)
        }
        #expect(b.waitForSessionsEnded(1))
        #expect(b.lastError == "No data from the server")
    }

    @Test func theWindowFollowsTheDialOnlyOutsideItsMiddleHalfAndNotFasterThanEightTimesASecond() throws {
        let fake = Scripted()
        let clock = Clock()
        let source = SpyServerSource(connect: Dialer([fake]).connector, now: { clock.now() })
        source.apply(setup: Self.setup())
        _ = source.latestFrame(tuning: Self.tuning(7_100_000))
        try source.start()
        fake.feed(.data(Self.handshake))
        // The first write is the hello and 11 settings follow.
        #expect(fake.waitForWrites(12))
        clock.advance(1)
        // A move inside the middle half (±82.5 kHz of the 330 kHz window): nothing is sent. The second line is a
        // barrier: the session has finished with the first one when it takes the second in.
        _ = source.latestFrame(tuning: Self.tuning(7_150_000))
        fake.feed(.data(Self.fftLine()))
        fake.feed(.data(Self.fftLine()))
        #expect(source.waitForFrames(2))
        #expect(fake.writes.count == 12)
        // Outside it: the FFT centre, then the IQ centre.
        _ = source.latestFrame(tuning: Self.tuning(7_300_000))
        fake.feed(.data(Self.fftLine()))
        #expect(fake.waitForWrites(14))
        let moved = Self.settings(Array(fake.writes[12...13]))
        #expect(moved.map { [$0.setting, $0.value] } == [[201, 7_300_000], [101, 7_300_000]])
        // The next lines are on the new axis.
        fake.feed(.data(Self.fftLine()))
        fake.feed(.data(Self.fftLine()))
        #expect(source.waitForFrames(5))
        let (frame, _) = try #require(source.latestFrame(tuning: Self.tuning(7_300_000)))
        #expect(frame.startHz == 7_300_000 - 165_000)
        // Within the interval of the last move another move waits.
        _ = source.latestFrame(tuning: Self.tuning(7_900_000))
        fake.feed(.data(Self.fftLine()))
        fake.feed(.data(Self.fftLine()))
        #expect(source.waitForFrames(7))
        #expect(fake.writes.count == 14)
        clock.advance(0.2)
        fake.feed(.data(Self.fftLine()))
        #expect(fake.waitForWrites(16))
        #expect(Self.settings(Array(fake.writes[14...15])).map(\.value) == [7_900_000, 7_900_000])
        source.stop()
        #expect(source.waitForSessionsEnded(1))
    }

    @Test func aNewSpanChangesTheFftWindowOfTheRunningStream() throws {
        let fake = Scripted()
        let clock = Clock()
        let source = SpyServerSource(connect: Dialer([fake]).connector, now: { clock.now() })
        source.apply(setup: Self.setup())
        _ = source.latestFrame(tuning: Self.tuning(14_100_000))
        try source.start()
        fake.feed(.data(Self.handshake))
        fake.feed(.data(Self.fftLine()))
        #expect(source.waitForFrames(1))
        #expect(fake.waitForWrites(12))
        source.configure(spanHz: 100_000)
        source.configure(spanHz: -5)
        source.configure(spanHz: .nan)
        clock.advance(1)
        fake.feed(.data(Self.fftLine()))
        #expect(fake.waitForWrites(15))
        // 660 / 2^3 = 82.5 kHz is too narrow for 100 kHz: the window is 165 kHz (decimation 2).
        #expect(Self.settings(Array(fake.writes[12...14])).map { [$0.setting, $0.value] }
            == [[202, 2], [201, 14_100_000], [101, 14_100_000]])
        fake.feed(.data(Self.fftLine()))
        #expect(source.waitForFrames(3))
        let (frame, _) = try #require(source.latestFrame(tuning: Self.tuning(14_100_000)))
        #expect(frame.stepHz == 165_000.0 / 1_024)
        source.stop()
        #expect(source.waitForSessionsEnded(1))
    }

    @Test func aPingGoesOutEveryFewSecondsOnceStreaming() throws {
        let fake = Scripted()
        let clock = Clock()
        let source = SpyServerSource(connect: Dialer([fake]).connector, now: { clock.now() })
        source.apply(setup: Self.setup())
        try source.start()
        fake.feed(.data(Self.handshake))
        fake.feed(.data(Self.fftLine()))
        #expect(source.waitForFrames(1))
        #expect(fake.waitForWrites(12))
        clock.advance(3.5)
        fake.feed(.data(Self.fftLine()))
        #expect(fake.waitForWrites(13))
        #expect(fake.writes[12] == P.ping())
        source.stop()
        #expect(source.waitForSessionsEnded(1))
    }

    @Test func anotherAddressInTheOptionsMovesARunningSessionToIt() throws {
        let first = Scripted()
        let second = Scripted()
        let dialer = Dialer([first, second])
        let source = SpyServerSource(connect: dialer.connector)
        source.apply(setup: Self.setup(host: "one.example"))
        try source.start()
        first.feed(.data(Self.handshake))
        first.feed(.data(Self.fftLine()))
        #expect(source.waitForFrames(1))
        // The same address changes nothing.
        source.apply(setup: Self.setup(host: "one.example"))
        #expect(dialer.dialed == ["one.example:5555"])
        source.apply(setup: Self.setup(host: " two.example ", port: 6_000))
        #expect(source.waitForSessionsEnded(1))
        #expect(first.isClosed)
        second.feed(.data(Self.handshake))
        second.feed(.data(Self.fftLine(3)))
        #expect(source.waitForFrames(2))
        #expect(dialer.dialed == ["one.example:5555", "two.example:6000"])
        #expect(source.lastError == nil)
        source.stop()
        #expect(source.waitForSessionsEnded(2))
    }

    // MARK: - the registry and the options

    @Test func theRegistryOffersTheSpyServerAndBuildsItFromTheAppsConnector() throws {
        let descriptor = try #require(SpectrumSourceRegistry.standard.descriptor(for: .spyServer))
        #expect(descriptor.title == "Airspy HF+ přes SpyServer")
        #expect(descriptor.carriesBand)
        #expect(descriptor.make == nil)
        let dialer = Dialer([Scripted()])
        let made = try #require(descriptor.makeWithContext?(SpectrumSourceContext(spyServerConnector: dialer.connector)))
        #expect(made is SpyServerSource)
        #expect(made is any SpectrumSetupAware)
        #expect(made.supportsSpan)
        #expect(SpectrumSourceRegistry.standard.resolve(.spyServer) == .spyServer)
    }

    @Test func theOptionsHoldTheHostAndThePortWithTheirDefaults() {
        var setup = SpectrumSetup()
        #expect(setup.text(.spyServerHost) == "")
        #expect(setup.text(.spyServerPort) == "5555")
        #expect(setup.number(.spyServerPort, in: 1...65_535) == 5_555)
        setup.set(.spyServerPort, "70000")
        #expect(setup.number(.spyServerPort, in: 1...65_535) == 65_535)
        setup.set(.spyServerPort, "abc")
        #expect(setup.number(.spyServerPort, in: 1...65_535) == 5_555)
        setup.set(.spyServerPort, "5555")
        #expect(setup.values["spyServerPort"] == nil)
        setup.set(.spyServerHost, "sdr.example")
        #expect(SpectrumSetup(setup.values).text(.spyServerHost) == "sdr.example")
        #expect(SpectrumSourceKind.spyServer.rawValue == "spyserver")
    }
}

/// The source over a real TCP connection to a stand-in server on 127.0.0.1 (a temporary port): the bytes that cross
/// the socket are the ones of the protocol.
@Suite(.ioSafetyNet) struct SpyServerLoopbackTests {

    typealias P = SpyServerProtocol

    /// What the stand-in saw and sends.
    final class Stand: @unchecked Sendable {
        private let lock = NSLock()
        private var received: [UInt8] = []
        let stopSeen = DispatchSemaphore(value: 0)
        let ended = DispatchSemaphore(value: 0)

        var bytes: [UInt8] {
            lock.lock()
            defer { lock.unlock() }
            return received
        }

        /// Commands the client sent, as (type, body).
        var commands: [(type: UInt32, body: [UInt8])] {
            var result: [(UInt32, [UInt8])] = []
            let data: [UInt8] = bytes
            var at = 0
            while at + 8 <= data.count {
                let size = Int(P.word(data, at: at + 4))
                guard at + 8 + size <= data.count else { break }
                result.append((P.word(data, at: at), Array(data[(at + 8)..<(at + 8 + size)])))
                at += 8 + size
            }
            return result
        }

        /// Answers the hello with the device and the sync, the start of streaming with two lines.
        func serve(_ connection: LoopbackListener.Connection) {
            defer { ended.signal() }
            var greeted = false
            var streamed = false
            var stopped = false
            func setting(_ id: UInt32, _ value: UInt32) -> ((type: UInt32, body: [UInt8])) -> Bool {
                { $0.type == 2 && P.word($0.body, at: 0) == id && P.word($0.body, at: 4) == value }
            }
            while let chunk = connection.receive() {
                lock.lock()
                received.append(contentsOf: chunk)
                lock.unlock()
                let list = commands
                if !greeted, list.contains(where: { $0.type == 0 }) {
                    greeted = true
                    connection.send(SpyServerTests.handshake)
                }
                if !streamed, list.contains(where: setting(1, 1)) {
                    streamed = true
                    connection.send(SpyServerTests.fftLine(0) + SpyServerTests.fftLine(5))
                }
                if streamed, !stopped, list.contains(where: setting(1, 0)) {
                    stopped = true
                    stopSeen.signal()
                }
            }
        }
    }

    @Test func theSourceTalksTheProtocolOverARealLoopbackSocket() throws {
        let server = Stand()
        let listener = try LoopbackListener(name: "spyserver-standin") { server.serve($0) }
        defer { listener.stop() }
        // No ping can fall into the byte-for-byte comparison below.
        let source = SpyServerSource(connect: SpyServerTcpConnection.connector, pingInterval: 3_600)
        var setup = SpectrumSetup()
        setup.set(.spyServerHost, "127.0.0.1")
        setup.set(.spyServerPort, String(listener.port))
        source.apply(setup: setup)
        _ = source.latestFrame(tuning: SpectrumTuning(dialHz: 3_650_000, rawMode: "SSB", cwPitch: 600))
        try source.start()
        #expect(source.waitForFrames(2))
        let (frame, serial) = try #require(source.latestFrame(
            tuning: SpectrumTuning(dialHz: 3_650_000, rawMode: "SSB", cwPitch: 600)))
        #expect(serial == 2)
        #expect(frame.startHz == 3_650_000 - 165_000)
        #expect(frame.levelsDb[0] == -140 + 5 * 140.0 / 255)
        source.stop()
        #expect(server.stopSeen.wait(timeout: .now() + 30) == .success)
        #expect(server.ended.wait(timeout: .now() + 30) == .success)
        // What crossed the socket: the hello, the 11 settings, the switch-off — byte for byte.
        let plan = try #require(SpyServerPlan.make(info: SpyServerTests.hfPlus, sync: SpyServerTests.sync,
                                                   serverBuild: 1_700, wantedCenterHz: 3_650_000,
                                                   wantedSpanHz: 200_000))
        let expected: [UInt8] = P.hello(clientName: "MacContestLogger")
            + plan.startCommands(pixels: 1_024).flatMap { $0 } + P.setting(.streamingEnabled, 0)
        #expect(server.bytes == expected)
    }

    /// A port that was bound (so it is free) and released without ever listening: connecting to it is refused.
    static func releasedPort() throws -> Int {
        let fd: Int32 = socket(AF_INET, SOCK_STREAM, 0)
        defer { _ = Darwin.close(fd) }
        var sin = sockaddr_in()
        sin.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        sin.sin_family = sa_family_t(AF_INET)
        sin.sin_addr.s_addr = in_addr_t(UInt32(0x7F00_0001).bigEndian)
        sin.sin_port = 0
        let bound: Int32 = withUnsafePointer(to: &sin) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard bound == 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        var actual = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &actual) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &len) }
        }
        return Int(UInt16(bigEndian: actual.sin_port))
    }

    @Test func aRefusedPortIsReportedAsAConnectFailure() throws {
        // A port that was bound and released: nothing listens there now.
        let port: Int = try Self.releasedPort()
        let source = SpyServerSource(connect: SpyServerTcpConnection.connector)
        var setup = SpectrumSetup()
        setup.set(.spyServerHost, "127.0.0.1")
        setup.set(.spyServerPort, String(port))
        source.apply(setup: setup)
        try source.start()
        #expect(source.waitForSessionsEnded(1))
        let message: String = try #require(source.lastError)
        #expect(message.hasPrefix("Cannot connect to 127.0.0.1:" + String(port) + " ("))
    }
}
