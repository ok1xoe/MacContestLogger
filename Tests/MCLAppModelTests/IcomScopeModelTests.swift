import Foundation
@testable import MCLAppModel
@testable import MCLCore
import os
import Testing

/// The spectrum display with the Icom scope as its source: the link options start and restart it, a transport
/// stand-in carries recorded-style CI-V frames into the display, and without a wired serial port (the inert hardware)
/// or without a chosen port the source shows why it is not running. No serial port is opened, no hardware, no sleeps.
@MainActor @Suite struct IcomScopeModelTests {

    /// A serial port stand-in: bytes fed by the test are read by the source's reader thread, writes are recorded,
    /// closing ends the reading.
    final class ScopeLink: ByteTransport, @unchecked Sendable {
        private let condition = NSCondition()
        private var incoming: [UInt8] = []
        private var ended = false
        private var waiting = 0
        private var written: [UInt8] = []
        private var closes = 0

        func feed(_ bytes: [UInt8]) {
            condition.lock()
            incoming.append(contentsOf: bytes)
            condition.broadcast()
            condition.unlock()
        }

        func read() throws -> Int {
            condition.lock()
            defer { condition.unlock() }
            while incoming.isEmpty && !ended {
                waiting += 1
                condition.broadcast()
                condition.wait()
                waiting -= 1
            }
            return incoming.isEmpty ? -1 : Int(incoming.removeFirst())
        }

        func write(_ bytes: [UInt8]) throws {
            condition.lock()
            written.append(contentsOf: bytes)
            condition.unlock()
        }

        func close() throws {
            condition.lock()
            closes += 1
            ended = true
            condition.broadcast()
            condition.unlock()
        }

        var sent: [UInt8] {
            condition.lock()
            defer { condition.unlock() }
            return written
        }

        var closeCount: Int {
            condition.lock()
            defer { condition.unlock() }
            return closes
        }

        /// Waits until the reader has consumed everything fed (and is waiting for more).
        func waitUntilDrained() {
            condition.lock()
            defer { condition.unlock() }
            while !(incoming.isEmpty && waiting > 0) && !ended {
                condition.wait()
            }
        }
    }

    final class Wiring: @unchecked Sendable {
        private let lock = OSAllocatedUnfairLock(initialState: (paths: [String](), links: [ScopeLink]()))

        func open(_ path: String, _ baud: Int) throws -> any ByteTransport {
            let link = ScopeLink()
            lock.withLock {
                $0.paths.append(path)
                $0.links.append(link)
            }
            return link
        }

        var paths: [String] { lock.withLock { $0.paths } }
        var links: [ScopeLink] { lock.withLock { $0.links } }
    }

    static let enable: [UInt8] = [0xFE, 0xFE, 0x94, 0xE0, 0x27, 0x10, 0x01, 0xFD,
                                  0xFE, 0xFE, 0x94, 0xE0, 0x27, 0x11, 0x01, 0xFD]
    static let off: [UInt8] = [0xFE, 0xFE, 0x94, 0xE0, 0x27, 0x11, 0x00, 0xFD]
    static let wave: [UInt8] = [0, 40, 160, 40, 0, 0, 80, 0]

    /// One recorded-style line: centre 14.100000 MHz, ±7 kHz, in three frames (`27 00 00 <seq> 03 …`).
    static func line() -> [UInt8] {
        let first: [UInt8] = [0xFE, 0xFE, 0xE0, 0x94, 0x27, 0x00, 0x00, 0x01, 0x03, 0x00,
                              0x00, 0x00, 0x10, 0x14, 0x00, 0x00, 0x70, 0x00, 0x00, 0x00, 0x00, 0xFD]
        let second: [UInt8] = [0xFE, 0xFE, 0xE0, 0x94, 0x27, 0x00, 0x00, 0x02, 0x03] + Array(wave[0..<4]) + [0xFD]
        let third: [UInt8] = [0xFE, 0xFE, 0xE0, 0x94, 0x27, 0x00, 0x00, 0x03, 0x03] + Array(wave[4...]) + [0xFD]
        return first + second + third
    }

    func shown(_ app: KeyingApp, _ model: WaterfallModel) async {
        app.radioClock.advance(by: 100)
        await model.settle()
        await runMainQueue()
    }

    @Test func theScopeLinesGoThroughTheDisplayAndTheLinkIsClosedWithTheWindow() async throws {
        let app: KeyingApp = try await KeyingApp.make()
        let wiring = Wiring()
        let model: WaterfallModel = app.model.makeWaterfall()
        model.openSerial = { try wiring.open($0, $1) }
        app.model.rig.tuneTo(14_100_000)
        model.updateSetup {
            $0.source = .icomScope
            $0.set(.civPort, "/dev/cu.fake-civ")
        }
        await model.open()
        #expect(model.runningKind == .icomScope)
        #expect(model.showsBandSource)
        #expect(!model.sourceSupportsSpan)
        #expect(wiring.paths == ["/dev/cu.fake-civ"])
        let link = try #require(wiring.links.first)
        #expect(link.sent == Self.enable)
        #expect(model.infoLine.text.czech == "Čekám na první řádek spektra…")
        link.feed(Self.line())
        link.waitUntilDrained()
        await shown(app, model)
        let picture: SpectrumPicture = try #require(model.picture)
        #expect(picture.count == 8)
        #expect(picture.axis.startHz == 14_093_000)
        #expect(picture.axis.stepHz == 2_000)
        #expect(model.infoLine.text.czech == "Scope Icomu přes CI-V")
        #expect(!model.infoLine.isError)
        #expect(model.image != nil)
        model.close()
        model.icomSource.waitForClose()
        model.icomSource.waitForReader()
        #expect(model.runningKind == nil)
        #expect(link.closeCount == 1)
        #expect(link.sent == Self.enable + Self.off)
        await app.settle()
    }

    @Test func anotherPortOrAddressRestartsTheLinkAndTheSameOptionsDoNot() async throws {
        let app: KeyingApp = try await KeyingApp.make()
        let wiring = Wiring()
        let model: WaterfallModel = app.model.makeWaterfall()
        model.openSerial = { try wiring.open($0, $1) }
        model.updateSetup {
            $0.source = .icomScope
            $0.set(.civPort, "/dev/cu.first")
        }
        await model.open()
        // An unrelated option does not touch the link.
        model.updateSetup { $0.set(.peakHold, flag: true) }
        #expect(wiring.paths == ["/dev/cu.first"])
        model.updateSetup { $0.set(.civPort, "/dev/cu.second") }
        model.icomSource.waitForClose()
        #expect(wiring.paths == ["/dev/cu.first", "/dev/cu.second"])
        #expect(wiring.links[0].closeCount == 1)
        #expect(wiring.links[1].closeCount == 0)
        // The radio's address is part of the link: the enable commands go to the new one.
        model.updateSetup { $0.set(.civAddress, "98") }
        model.icomSource.waitForClose()
        #expect(wiring.paths.count == 3)
        #expect(wiring.links[2].sent == [0xFE, 0xFE, 0x98, 0xE0, 0x27, 0x10, 0x01, 0xFD,
                                         0xFE, 0xFE, 0x98, 0xE0, 0x27, 0x11, 0x01, 0xFD])
        // Back to the audio: the link goes.
        model.updateSetup { $0.source = .audio }
        model.icomSource.waitForClose()
        model.icomSource.waitForReader()
        #expect(wiring.links[2].closeCount == 1)
        #expect(model.runningKind == nil)
        model.close()
        await app.settle()
    }

    @Test func withoutAWiredPortTheSourceSaysItIsInert() async throws {
        let app: KeyingApp = try await KeyingApp.make()
        let model: WaterfallModel = app.model.makeWaterfall()
        model.updateSetup {
            $0.source = .icomScope
            $0.set(.civPort, "/dev/cu.fake-civ")
        }
        await model.open()
        #expect(model.runningKind == nil)
        #expect(model.infoLine.isError)
        #expect(model.infoLine.text.czech
                == "Zdroj spektra: Cannot open /dev/cu.fake-civ: Hardware disabled (MCL_INERT_HARDWARE)")
        model.close()
        await app.settle()
    }

    @Test func withoutAChosenPortNothingIsOpened() async throws {
        let app: KeyingApp = try await KeyingApp.make()
        let wiring = Wiring()
        let model: WaterfallModel = app.model.makeWaterfall()
        model.openSerial = { try wiring.open($0, $1) }
        model.updateSetup { $0.source = .icomScope }
        await model.open()
        #expect(model.runningKind == nil)
        #expect(wiring.paths.isEmpty)
        #expect(model.infoLine.isError)
        #expect(model.infoLine.text.czech == "Zdroj spektra: No CI-V port chosen for the scope (spectrum options)")
        // Choosing the port starts it.
        model.updateSetup { $0.set(.civPort, "/dev/cu.fake-civ") }
        #expect(model.runningKind == .icomScope)
        #expect(model.sourceError == nil)
        model.close()
        model.icomSource.waitForClose()
        model.icomSource.waitForReader()
        await app.settle()
    }
}
