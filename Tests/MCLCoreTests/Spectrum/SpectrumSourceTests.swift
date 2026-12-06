import Foundation
import os
import Testing
@testable import MCLCore

/// The spectrum source abstraction: the protocol's defaults, the registry, the generated demo band (axis, carriers,
/// lines from an injected clock, span, start / stop) and the held peaks. No clock, no sockets, no hardware.
@Suite struct SpectrumSourceTests {

    /// A clock the test moves by hand.
    final class Clock: @unchecked Sendable {
        private let lock = OSAllocatedUnfairLock(initialState: 1_000.0)
        func now() -> Double { lock.withLock { $0 } }
        func advance(_ seconds: Double) { lock.withLock { $0 += seconds } }
    }

    static let tuning = SpectrumTuning(dialHz: 14_100_000, rawMode: "CW", cwPitch: 600)

    static func source(_ clock: Clock, bins: Int = 1_024) -> SyntheticSpectrumSource {
        SyntheticSpectrumSource(bins: bins, framesPerSecond: 10, now: { clock.now() })
    }

    // MARK: - protocol defaults and registry

    @Test func aSourceThatImplementsOnlyTheLinesGetsSafeDefaults() throws {
        final class Plain: SpectrumSource {
            func latestFrame(tuning: SpectrumTuning) -> (frame: SpectrumFrame, serial: Int)? { nil }
            func waterfallRows() -> [[Float]] { [] }
            var secondsPerFrame: Double { 0.25 }
        }
        let plain = Plain()
        try plain.start()
        plain.stop()
        #expect(plain.lastError == nil)
        #expect(!plain.supportsSpan)
        #expect(plain.refreshHz == 4)
    }

    @Test func theRegistryHoldsTheShippedSourcesAndResolvesUnknownOnesToTheAudio() {
        var registry = SpectrumSourceRegistry.standard
        #expect(Array(registry.descriptors.map(\.kind).prefix(3)) == [.audio, .external, .synthetic])
        let shipped: Int = registry.descriptors.count
        #expect(registry.descriptors.map(\.kind).contains(.spyServer))
        #expect(registry.descriptor(for: .audio)?.carriesBand == false)
        #expect(registry.descriptor(for: .external)?.carriesBand == true)
        #expect(registry.descriptor(for: .audio)?.make == nil)
        #expect(registry.descriptor(for: .synthetic)?.make != nil)
        #expect(registry.resolve(.synthetic) == .synthetic)
        let later = SpectrumSourceKind(rawValue: "from-a-newer-version")
        #expect(registry.resolve(later) == .audio)
        registry.register(SpectrumSourceDescriptor(kind: later, title: "Newer", carriesBand: true))
        #expect(registry.resolve(later) == later)
        #expect(registry.descriptors.count == shipped + 1)
        // The same kind again replaces, it does not duplicate.
        registry.register(SpectrumSourceDescriptor(kind: later, title: "Newer 2", carriesBand: true))
        #expect(registry.descriptors.count == shipped + 1)
        #expect(registry.descriptor(for: later)?.title == "Newer 2")
    }

    @Test func theStoredSourceKeepsAnUnknownIdUntilTheRegistryResolvesIt() {
        var setup = SpectrumSetup()
        #expect(setup.source == .audio)
        setup.source = .synthetic
        #expect(setup.values["source"] == "synthetic")
        let reread = SpectrumSetup(setup.values)
        #expect(reread.source == .synthetic)
        #expect(SpectrumSetup(["source": "future"]).source.rawValue == "future")
        #expect(setup.spanKhz == 200)
        setup.spanKhz = 1
        #expect(setup.spanKhz == 10)
        setup.spanKhz = 99_999
        #expect(setup.spanKhz == 5_000)
    }

    // MARK: - the generated band

    @Test func theBandIsCentredOnTheDialAndSpansWhatWasAsked() throws {
        let clock = Clock()
        let source = Self.source(clock)
        try source.start()
        source.configure(spanHz: 400_000)
        let (frame, _) = try #require(source.latestFrame(tuning: Self.tuning))
        #expect(frame.count == 1_024)
        #expect(frame.startHz == 13_900_000)
        #expect(frame.stepHz == 400_000.0 / 1_024)
        // The dial frequency is at the middle bin, and every bin maps to the pixel and back.
        #expect(Swift.abs(frame.hz(atBin: 512) - 14_100_000) < 1e-6)
        #expect(frame.binInside(14_100_000) == 512)
        #expect(frame.binInside(13_899_000) == nil)
        for bin in [0, 1, 100, 511, 1_023] {
            #expect(frame.bin(ofHz: frame.hz(atBin: Double(bin))) == Double(bin))
        }
        // Without a dial frequency the demo band sits on its fallback.
        let silent = SpectrumTuning(dialHz: 0, rawMode: "", cwPitch: 600)
        let fallback = try #require(source.latestFrame(tuning: silent))
        #expect(fallback.frame.startHz == (SyntheticSpectrumSource.fallbackCenterHz - 200_000).rounded())
    }

    @Test func aCarrierStandsAboveTheNoiseAtItsFrequencyAndTheNoiseStaysWithinBounds() throws {
        // A slot that has a carrier at line 1 (the generated band is a pure function of the serial).
        let slot: Int = try #require((2_600...2_800).first { SyntheticSpectrumSource.carrier($0, serial: 1) != nil })
        let carrier = try #require(SyntheticSpectrumSource.carrier(slot, serial: 1))
        let hz: Double = Double(slot) * SyntheticSpectrumSource.carrierSpacingHz + carrier.offsetHz
        let frame = SyntheticSpectrumSource.frame(serial: 1, centerHz: hz, spanHz: 100_000, bins: 1_024)
        let center: Int = try #require(frame.binInside(hz))
        let noise: Double = SyntheticSpectrumSource.noiseDb
        #expect(frame.levelsDb[center] > noise + carrier.strengthDb * 0.8)
        // Far from the carrier the level is noise, within ±3 dB.
        #expect(frame.levelsDb[center] > frame.levelsDb[Swift.max(0, center - 80)] + 10)
        #expect(SpectrumTrace.median(frame.levelsDb) < noise + 3.1)
        #expect(SpectrumTrace.median(frame.levelsDb) > noise - 3.1)
        // The same line again is the same line.
        #expect(SyntheticSpectrumSource.frame(serial: 1, centerHz: hz, spanHz: 100_000, bins: 1_024) == frame)
        #expect(SyntheticSpectrumSource.frame(serial: 2, centerHz: hz, spanHz: 100_000, bins: 1_024) != frame)
    }

    @Test func detectionFindsTheGeneratedCarriersAtTheirFrequencies() throws {
        let frame = SyntheticSpectrumSource.frame(serial: 1, centerHz: 14_100_000, spanHz: 200_000, bins: 1_024)
        let floor: Double = SpectrumTrace.median(frame.levelsDb)
        let signals = SignalDetector.detect(levels: frame.levelsDb, axis: frame, thresholdDb: floor + 12)
        #expect(signals.count > 5)
        for signal in signals {
            // Each detected centre is within a bin or two of a generated carrier of the grid.
            let k: Int = Int((signal.centerHz / SyntheticSpectrumSource.carrierSpacingHz).rounded())
            let near: Bool = (k - 1...k + 1).contains { slot in
                guard let c = SyntheticSpectrumSource.carrier(slot, serial: 1) else { return false }
                return Swift.abs(Double(slot) * SyntheticSpectrumSource.carrierSpacingHz + c.offsetHz - signal.centerHz)
                    < 3 * frame.binWidthHz
            }
            #expect(near)
        }
    }

    @Test func linesComeFromTheInjectedClockAndStopWithTheSource() throws {
        let clock = Clock()
        let source = Self.source(clock)
        #expect(source.latestFrame(tuning: Self.tuning) == nil)
        try source.start()
        let first = try #require(source.latestFrame(tuning: Self.tuning))
        #expect(first.serial == 1)
        // Nothing new within the same tenth of a second.
        clock.advance(0.05)
        #expect(try #require(source.latestFrame(tuning: Self.tuning)).serial == 1)
        clock.advance(0.3)
        let later = try #require(source.latestFrame(tuning: Self.tuning))
        #expect(later.serial == 4)
        // The waterfall has a row per line, newest first, 0…1.
        let rows = source.waterfallRows()
        #expect(rows.count == 4)
        #expect(rows.allSatisfy { $0.count == 1_024 && $0.allSatisfy { (0...1).contains($0) } })
        #expect(rows.flatMap { $0 }.max() ?? 0 > 0.4)
        // A long pause makes a handful of lines, not thousands.
        clock.advance(3_600)
        _ = source.latestFrame(tuning: Self.tuning)
        #expect(source.waterfallRows().count <= 4 + 21)
        source.stop()
        #expect(source.latestFrame(tuning: Self.tuning) == nil)
        // Starting again starts the lines over.
        try source.start()
        #expect(source.latestFrame(tuning: Self.tuning)?.serial == 1)
    }

    @Test func aNewSpanRestartsTheWaterfallAndAnInvalidOneIsIgnored() throws {
        let clock = Clock()
        let source = Self.source(clock)
        try source.start()
        #expect(source.supportsSpan)
        _ = source.latestFrame(tuning: Self.tuning)
        source.configure(spanHz: -5)
        source.configure(spanHz: .nan)
        #expect(source.spanHz == 200_000)
        source.configure(spanHz: 50_000)
        #expect(source.waterfallRows().isEmpty)
        clock.advance(0.2)
        let frame = try #require(source.latestFrame(tuning: Self.tuning)).frame
        #expect(frame.stepHz * Double(frame.count) == 50_000)
    }

    // MARK: - peak hold

    @Test func thePeakKeepsTheHighestLevelUntilItIsCleared() throws {
        var trace = SpectrumTrace()
        func line(_ level: Double) -> SpectrumFrame {
            var levels = [Double](repeating: -100, count: 8)
            levels[3] = level
            return SpectrumFrame(startHz: 1_000, stepHz: 10, levelsDb: levels)
        }
        trace.add(line(-60), seconds: 0.1, decayDbPerSecond: 40, staticSensitivity: 0, resetOnRetune: false)
        trace.add(line(-80), seconds: 0.1, decayDbPerSecond: 40, staticSensitivity: 0, resetOnRetune: false)
        #expect(trace.peak[3] == -60)
        #expect(trace.instant[3] == -80)
        // The decaying line fell, the peak did not.
        #expect(trace.decayed[3] < -60)
        trace.resetPeak()
        #expect(trace.peak[3] == -80)
        trace.add(line(-70), seconds: 0.1, decayDbPerSecond: 40, staticSensitivity: 0, resetOnRetune: false)
        #expect(trace.peak[3] == -70)
    }

    @Test func thePictureCarriesTheVisiblePartOfThePeak() throws {
        let clock = Clock()
        let source = Self.source(clock)
        try source.start()
        let pipeline = SpectrumPipeline()
        var settings = SpectrumPipeline.Settings(zoom: 4, rxHz: 14_100_000)
        let first = try #require(pipeline.step(source, tuning: Self.tuning, settings: settings))
        #expect(first.peak.count == first.window.count)
        clock.advance(0.5)
        let next = try #require(pipeline.step(source, tuning: Self.tuning, settings: settings))
        // The peak is at least the instant level in every bin.
        #expect(zip(next.peak, next.instant).allSatisfy { $0 >= $1 })
        pipeline.resetPeak()
        settings.zoom = 1
        let cleared = try #require(pipeline.step(source, tuning: Self.tuning, settings: settings))
        #expect(cleared.peak == cleared.instant)
    }
}
