import Foundation
@testable import MCLAppModel
@testable import MCLCore
import os
import Testing

/// The spectrum display with the SpyServer source: it is picked in the options, connects through the app's connector
/// (a scripted fake here, nothing real) when the window is open, shows the server's lines through the shared
/// pipeline, follows an address change, names its failures in the info line and refuses to connect while the network
/// is switched off.
@MainActor @Suite struct SpectrumSpyServerModelTests {

    typealias P = SpyServerProtocol

    /// A connection the test feeds; reads block until fed.
    final class Scripted: SpyServerConnection, @unchecked Sendable {
        private let condition = NSCondition()
        private var queue: [SpyServerRead] = []
        private var closed = false

        func feed(_ bytes: [UInt8]) {
            condition.lock()
            queue.append(.data(bytes))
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

        func write(_ bytes: [UInt8]) throws {}

        func close() {
            condition.lock()
            closed = true
            condition.broadcast()
            condition.unlock()
        }
    }

    final class Dialer: @unchecked Sendable {
        private let lock = OSAllocatedUnfairLock(initialState: [String]())
        let connection = Scripted()
        var dialed: [String] { lock.withLock { $0 } }
        var connector: SpyServerConnector {
            { [self] host, port in
                lock.withLock { $0.append(host + ":" + String(port)) }
                return connection
            }
        }
    }

    static let device = P.DeviceInfo(
        deviceType: 2, serial: 1, maximumSampleRate: 768_000, maximumBandwidth: 660_000, decimationStageCount: 8,
        gainStageCount: 0, maximumGainIndex: 0, minimumFrequency: 0, maximumFrequency: 1_700_000_000,
        resolution: 16, minimumIqDecimation: 2, forcedIqFormat: 1)
    static let sync = P.ClientSync(
        canControl: true, gain: 0, deviceCenterFrequency: 14_100_000, iqCenterFrequency: 14_100_000,
        fftCenterFrequency: 14_100_000, minimumIqCenterFrequency: 82_500, maximumIqCenterFrequency: 1_699_917_500,
        minimumFftCenterFrequency: 330_000, maximumFftCenterFrequency: 1_699_670_000)

    static func message(_ kind: UInt32, stream: UInt32, body: [UInt8]) -> [UInt8] {
        P.MessageHeader(protocolId: 2 << 24 | 1_700, messageType: kind, streamType: stream, sequence: 0,
                        bodySize: body.count).bytes + body
    }

    static var handshake: [UInt8] {
        message(0, stream: 0, body: device.body) + message(1, stream: 0, body: sync.body)
    }

    /// A line with a strong signal at bin 512 (the middle: the rig's frequency).
    static var line: [UInt8] {
        var bytes = [UInt8](repeating: 60, count: 1_024)
        for bin in 510...514 {
            bytes[bin] = 230
        }
        return message(301, stream: 4, body: bytes)
    }

    static func app(_ dialer: Dialer?) async throws -> KeyingApp {
        try await KeyingApp.make(adjust: { environment in
            environment.network.isInert = false
            if let dialer {
                environment.network.spyServerConnector = dialer.connector
            }
        })
    }

    func shown(_ app: KeyingApp, _ model: WaterfallModel) async {
        app.radioClock.advance(by: 100)
        await model.settle()
        await runMainQueue()
    }

    @Test func theServersLinesAreShownThroughThePipelineAndTheWindowClosesTheConnection() async throws {
        let dialer = Dialer()
        let app: KeyingApp = try await Self.app(dialer)
        let model: WaterfallModel = app.model.makeWaterfall()
        app.model.rig.tuneTo(14_100_000)
        model.updateSetup {
            $0.source = .spyServer
            $0.set(.spyServerHost, "sdr.example")
            $0.set(.spyServerPort, "5556")
        }
        // Not connected while the window is closed.
        #expect(model.runningKind == nil)
        #expect(dialer.dialed.isEmpty)
        #expect(model.sourceSupportsSpan)
        await model.open()
        #expect(model.runningKind == .spyServer)
        let source = try #require(model.madeSources[.spyServer] as? SpyServerSource)
        dialer.connection.feed(Self.handshake)
        dialer.connection.feed(Self.line)
        #expect(source.waitForFrames(1))
        await shown(app, model)
        #expect(dialer.dialed == ["sdr.example:5556"])
        let picture: SpectrumPicture = try #require(model.picture)
        #expect(picture.count == 1_024)
        #expect(model.showsBandSource)
        #expect(!model.infoLine.isError)
        // The 200 kHz default span is shown by the 330 kHz window around the rig's frequency; the strong signal at
        // the middle is found at the rig's frequency.
        #expect(Swift.abs(picture.axis.stepHz * Double(picture.count) - 330_000) < 1e-6)
        #expect(picture.signals.contains { Swift.abs($0.centerHz - 14_100_000) < 1_000 })
        #expect(model.image != nil)
        model.close()
        #expect(model.runningKind == nil)
        #expect(source.waitForSessionsEnded(1))
        await app.settle()
    }

    @Test func anotherHostInTheOptionsMovesTheRunningSource() async throws {
        let dialer = Dialer()
        let app: KeyingApp = try await Self.app(dialer)
        let model: WaterfallModel = app.model.makeWaterfall()
        model.updateSetup {
            $0.source = .spyServer
            $0.set(.spyServerHost, "one.example")
        }
        await model.open()
        let source = try #require(model.madeSources[.spyServer] as? SpyServerSource)
        dialer.connection.feed(Self.handshake)
        dialer.connection.feed(Self.line)
        #expect(source.waitForFrames(1))
        model.updateSetup { $0.set(.spyServerHost, "two.example") }
        #expect(source.waitForSessionsEnded(1))
        #expect(model.runningKind == .spyServer)
        model.close()
        await app.settle()
    }

    @Test func aMissingHostIsAnErrorInTheInfoLineAndTheWindowGoesOn() async throws {
        let app: KeyingApp = try await Self.app(Dialer())
        let model: WaterfallModel = app.model.makeWaterfall()
        model.updateSetup { $0.source = .spyServer }
        await model.open()
        #expect(model.runningKind == nil)
        #expect(model.infoLine.isError)
        #expect(model.infoLine.text.czech == "Zdroj spektra: No SpyServer address is set")
        model.close()
        await app.settle()
    }

    @Test func theInertNetworkRefusesTheConnectionAndSaysSoInTheInfoLine() async throws {
        // The default network of the tests is inert: the connector refuses before any I/O.
        let app: KeyingApp = try await KeyingApp.make()
        let model: WaterfallModel = app.model.makeWaterfall()
        model.updateSetup {
            $0.source = .spyServer
            $0.set(.spyServerHost, "sdr.example")
        }
        await model.open()
        let source = try #require(model.madeSources[.spyServer] as? SpyServerSource)
        #expect(source.waitForSessionsEnded(1))
        #expect(model.infoLine.isError)
        #expect(model.infoLine.text.czech.contains("Network disabled (MCL_INERT_NETWORK)"))
        model.close()
        await app.settle()
    }
}
