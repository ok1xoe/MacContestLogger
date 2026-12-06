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
}
