import Foundation
@testable import MCLAppModel
@testable import MCLCore
import os
import Testing

/// The spectrum display with a registry source: the demo band is picked, started and stopped with the window, shown
/// through the same pipeline as every source, a click tunes the rig through the model's port, the span and the peak
/// hold work, and a source that cannot start shows its error. No hardware, no sockets, no sleeps.
@MainActor @Suite struct SpectrumSourceModelTests {

    /// A clock the test moves by hand.
    final class Clock: @unchecked Sendable {
        private let lock = OSAllocatedUnfairLock(initialState: 1_000.0)
        func now() -> Double { lock.withLock { $0 } }
        func advance(_ seconds: Double) { lock.withLock { $0 += seconds } }
    }

    /// A source that cannot start.
    final class Refusing: SpectrumSource {
        func latestFrame(tuning: SpectrumTuning) -> (frame: SpectrumFrame, serial: Int)? { nil }
        func waterfallRows() -> [[Float]] { [] }
        var secondsPerFrame: Double { 0.25 }
        func start() throws {
            throw SpectrumSourceTestError.refused
        }
    }

    enum SpectrumSourceTestError: Error, CustomStringConvertible {
        case refused
        var description: String { "connection refused" }
    }

    static func model(_ clock: Clock, in app: KeyingApp) -> WaterfallModel {
        let model: WaterfallModel = app.model.makeWaterfall()
        model.sourceRegistry.register(SpectrumSourceDescriptor(
            kind: .synthetic, title: "Ukázkové pásmo (bez rádia)", carriesBand: true,
            make: { SyntheticSpectrumSource(bins: 1_024, framesPerSecond: 10, now: { clock.now() }) }))
        return model
    }

    func shown(_ app: KeyingApp, _ model: WaterfallModel, _ clock: Clock) async {
        clock.advance(0.2)
        app.radioClock.advance(by: 100)
        await model.settle()
        await runMainQueue()
    }

    @Test func theDemoBandIsStartedWithTheWindowAndStoppedWithIt() async throws {
        let app: KeyingApp = try await KeyingApp.make()
        let clock = Clock()
        let model = Self.model(clock, in: app)
        app.model.rig.tuneTo(14_100_000)
        model.updateSetup { $0.source = .synthetic }
        // Not started while the window is closed.
        #expect(model.runningKind == nil)
        await model.open()
        #expect(model.runningKind == .synthetic)
        #expect(model.showsBandSource)
        #expect(model.infoLine.text.czech == "Čekám na první řádek spektra…")
        await shown(app, model, clock)
        let picture: SpectrumPicture = try #require(model.picture)
        #expect(picture.count == 1_024)
        #expect(model.infoLine.text.czech == "Ukázkové pásmo (generované, bez rádia)")
        #expect(!model.infoLine.isError)
        #expect(model.image != nil)
        #expect(!picture.signals.isEmpty)
        // Back to the audio stops the demo source; the window itself goes on.
        let made = try #require(model.madeSources[.synthetic] as? SyntheticSpectrumSource)
        model.updateSetup { $0.source = .audio }
        #expect(model.runningKind == nil)
        #expect(made.latestFrame(tuning: model.tuning) == nil)
        #expect(!model.showsBandSource)
        model.updateSetup { $0.source = .synthetic }
        #expect(model.runningKind == .synthetic)
        model.close()
        #expect(model.runningKind == nil)
        #expect(made.latestFrame(tuning: model.tuning) == nil)
        await app.settle()
    }

    @Test func aClickOnTheDemoBandTunesTheRigOnTheSignalThroughThePort() async throws {
        let app: KeyingApp = try await KeyingApp.make()
        let clock = Clock()
        let model = Self.model(clock, in: app)
        app.model.rig.tuneTo(14_100_000)
        model.updateSetup { $0.source = .synthetic }
        await model.open()
        await shown(app, model, clock)
        let picture: SpectrumPicture = try #require(model.picture)
        let target = try #require(picture.signals.first { Swift.abs($0.centerHz - 14_100_000) > 20_000 })
        let at: Double = try #require(model.fraction(ofHz: target.centerHz + 200))
        model.press(fraction: at, command: false, inSpectrum: true)
        // Snap to signal: the rig is on the signal's centre, not on the clicked pixel.
        #expect(Swift.abs(Double(app.model.rig.tuning.tunedFreqHz) - target.centerHz) <= 10)
        #expect(Swift.abs(Double(app.model.rig.tuning.tunedFreqHz) - (target.centerHz + 200)) > 50)
        // Without snapping a click on the waterfall is the clicked frequency.
        let other: Double = try #require(model.fraction(ofHz: 14_130_000))
        model.press(fraction: other, command: false, inSpectrum: false)
        let hz: Double = model.hz(atFraction: other)
        #expect(Swift.abs(Double(app.model.rig.tuning.tunedFreqHz) - hz) <= 10)
        model.close()
        await app.settle()
    }

    @Test func theSpanComesFromTheOptionsAndOnlyForASourceThatCanChangeIt() async throws {
        let app: KeyingApp = try await KeyingApp.make()
        let clock = Clock()
        let model = Self.model(clock, in: app)
        app.model.rig.tuneTo(14_100_000)
        #expect(!model.sourceSupportsSpan)
        model.updateSetup {
            $0.source = .synthetic
            $0.spanKhz = 500
        }
        #expect(model.sourceSupportsSpan)
        await model.open()
        await shown(app, model, clock)
        let wide: SpectrumPicture = try #require(model.picture)
        #expect(Swift.abs(wide.axis.stepHz * Double(wide.count) - 500_000) < 1e-6)
        model.updateSetup { $0.spanKhz = 100 }
        await shown(app, model, clock)
        let narrow: SpectrumPicture = try #require(model.picture)
        #expect(Swift.abs(narrow.axis.stepHz * Double(narrow.count) - 100_000) < 1e-6)
        model.close()
        await app.settle()
    }

    @Test func theHeldPeaksSurviveTheNextLinesUntilTheyAreCleared() async throws {
        let app: KeyingApp = try await KeyingApp.make()
        let clock = Clock()
        let model = Self.model(clock, in: app)
        app.model.rig.tuneTo(14_100_000)
        model.updateSetup {
            $0.source = .synthetic
            $0.set(.peakHold, flag: true)
        }
        await model.open()
        for _ in 0..<5 {
            await shown(app, model, clock)
        }
        let held: SpectrumPicture = try #require(model.picture)
        #expect(held.peak.count == held.instant.count)
        #expect(zip(held.peak, held.instant).allSatisfy { $0 >= $1 })
        // Keyed carriers go off, the peaks stay on them: some bin is held above its instant level.
        #expect(zip(held.peak, held.instant).contains { $0 > $1 + 10 })
        // Cleared, and no new line yet (the source's clock stands still): the peak is the instant line again.
        model.clearPeaks()
        app.radioClock.advance(by: 100)
        await model.settle()
        await runMainQueue()
        let cleared: SpectrumPicture = try #require(model.picture)
        #expect(cleared.peak == cleared.instant)
        model.close()
        await app.settle()
    }

    @Test func aSourceThatCannotStartShowsItsErrorAndTheWindowGoesOn() async throws {
        let app: KeyingApp = try await KeyingApp.make()
        let model: WaterfallModel = app.model.makeWaterfall()
        let broken = SpectrumSourceKind(rawValue: "broken")
        model.sourceRegistry.register(SpectrumSourceDescriptor(kind: broken, title: "Broken", carriesBand: true,
                                                               make: { Refusing() }))
        model.updateSetup { $0.source = broken }
        await model.open()
        #expect(model.runningKind == nil)
        #expect(model.infoLine.isError)
        #expect(model.infoLine.text.czech == "Zdroj spektra: connection refused")
        model.updateSetup { $0.source = .audio }
        #expect(model.sourceError == nil)
        model.close()
        await app.settle()
    }

    @Test func anUnknownStoredSourceFallsBackToTheReceiverAudio() async throws {
        let app: KeyingApp = try await KeyingApp.make()
        let model: WaterfallModel = app.model.makeWaterfall()
        model.updateSetup { $0.source = SpectrumSourceKind(rawValue: "from-a-newer-version") }
        #expect(model.activeKind == .audio)
        #expect(!model.showsBandSource)
        await model.open()
        #expect(model.runningKind == nil)
        model.close()
        await app.settle()
    }

    // MARK: - the Flex radio source

    /// A command channel and a data socket that only record; the test plays the radio.
    final class FlexFake: FlexCommandLink, FlexDataLink {
        private struct Inner {
            var hosts: [String] = []
            var events: FlexLinkEvents?
            var sent: [String] = []
            var closes = 0
            var handler: (@Sendable ([UInt8]) -> Void)?
        }
        private let inner = OSAllocatedUnfairLock(initialState: Inner())
        var hosts: [String] { inner.withLock { $0.hosts } }
        var sent: [String] { inner.withLock { $0.sent } }
        var closes: Int { inner.withLock { $0.closes } }
        func open(host: String, port: Int, events: FlexLinkEvents) {
            inner.withLock { $0.hosts.append(host + ":" + String(port)); $0.events = events }
        }
        func open(port: Int, onDatagram: @escaping @Sendable ([UInt8]) -> Void) throws -> Int {
            inner.withLock { $0.handler = onDatagram }
            return 40_002
        }
        func send(_ text: String) throws { inner.withLock { $0.sent.append(text) } }
        func close() { inner.withLock { $0.closes += 1 } }
        func say(_ line: String) {
            let events = inner.withLock { $0.events }
            events?.line(line)
        }
        func deliver(_ bytes: [UInt8]) {
            let handler = inner.withLock { $0.handler }
            handler?(bytes)
        }
    }

    static func flexModel(_ fake: FlexFake, in app: KeyingApp) -> WaterfallModel {
        let model: WaterfallModel = app.model.makeWaterfall()
        var ports = NetworkPorts.inert
        ports.flex = FlexTransport(makeCommandLink: { fake }, makeDataLink: { fake })
        model.network = ports
        return model
    }

    @Test func theFlexSourceNeedsAnAddressAndSaysSo() async throws {
        let app: KeyingApp = try await KeyingApp.make()
        let fake = FlexFake()
        let model = Self.flexModel(fake, in: app)
        model.updateSetup { $0.source = .flex }
        #expect(model.sourceSupportsSpan)
        await model.open()
        #expect(model.runningKind == nil)
        #expect(model.infoLine.isError)
        #expect(model.infoLine.text.czech == "Zadej adresu rádia Flex (Volby spektra → Zdroj a síť)")
        #expect(fake.hosts.isEmpty)
        model.close()
        await app.settle()
    }

    @Test func theFlexSourceRunsWithTheWindowShowsItsLinesAndRestartsOnANewAddress() async throws {
        let app: KeyingApp = try await KeyingApp.make()
        let fake = FlexFake()
        let model = Self.flexModel(fake, in: app)
        app.model.rig.tuneTo(14_100_000)
        model.updateSetup {
            $0.source = .flex
            $0.set(.flexHost, "192.168.1.50")
        }
        #expect(fake.hosts.isEmpty)
        await model.open()
        #expect(model.runningKind == .flex)
        #expect(fake.hosts == ["192.168.1.50:4992"])
        #expect(model.infoLine.text.czech == "Čekám na panadapter rádia Flex (192.168.1.50)…")
        fake.say("H6F4EC23D")
        fake.say("R4|0|0x40000000")
        let bins: [UInt16] = (0..<64).map { UInt16($0 * 10) }
        fake.deliver(FlexFftPacket(streamId: 0x4000_0000, startBin: 0, totalBins: 64, frameIndex: 1, bins: bins).encoded())
        app.radioClock.advance(by: 100)
        await model.settle()
        await runMainQueue()
        let picture: SpectrumPicture = try #require(model.picture)
        #expect(picture.count == 64)
        #expect(!model.infoLine.isError)
        #expect(model.infoLine.text.czech == "Flex SmartSDR: 192.168.1.50")
        #expect(model.showsBandSource)
        // The same address again does not restart; a new one does.
        model.updateSetup { $0.spanKhz = 500 }
        #expect(fake.hosts.count == 1)
        model.updateSetup { $0.set(.flexHost, "flex.local:5000") }
        #expect(fake.hosts == ["192.168.1.50:4992", "flex.local:5000"])
        // Closing the window removes the panadapter and closes the links.
        fake.say("H6F4EC23D")
        fake.say("R4|0|0x40000000")
        let closesBefore = fake.closes
        model.close()
        #expect(model.runningKind == nil)
        #expect(fake.sent.contains { $0.contains("display panafall remove 0x40000000") })
        #expect(fake.closes > closesBefore)
        await app.settle()
    }

    @Test func theFlexSourceUnderTheInertNetworkSaysTheNetworkIsOff() async throws {
        let app: KeyingApp = try await KeyingApp.make()
        let model: WaterfallModel = app.model.makeWaterfall()
        model.network = .inert
        model.updateSetup {
            $0.source = .flex
            $0.set(.flexHost, "192.168.1.50")
        }
        await model.open()
        #expect(model.runningKind == nil)
        #expect(model.infoLine.text.czech == "Síť je vypnutá (MCL_INERT_NETWORK)")
        model.close()
        await app.settle()
    }
}
