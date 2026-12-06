import Foundation
import os

/// A wide spectrum generated in software: a noise floor with carriers on a fixed grid of the band, some of them
/// keyed on and off, so the display, the tests and a demo have a band to show without a radio or an SDR. The span
/// is asked with `configure(spanHz:)` and the centre follows the rig's dial frequency. Lines are a pure function of
/// the line's serial (`frame(serial:…)`), the serial comes from an injected clock — no timers, nothing random.
public final class SyntheticSpectrumSource: SpectrumSource {

    public static let defaultBins = 1_024
    public static let defaultSpanHz = 200_000.0
    /// The centre when the rig reports no frequency.
    public static let fallbackCenterHz = 14_100_000.0
    /// Waterfall rows kept (as the audio waterfall).
    public static let rows = 300
    /// The grid of the generated carriers.
    public static let carrierSpacingHz = 5_300.0
    public static let noiseDb = -110.0

    private struct State {
        var spanHz = SyntheticSpectrumSource.defaultSpanHz
        var running = false
        var startSeconds: Double?
        var serial = 0
        var frame: SpectrumFrame?
        var history: [[Double]] = []
    }

    private let bins: Int
    private let framesPerSecond: Double
    private let now: @Sendable () -> Double
    private let state = OSAllocatedUnfairLock(initialState: State())

    /// `now` returns seconds on any steady scale; the line serial is the time since `start` in lines.
    public init(bins: Int = SyntheticSpectrumSource.defaultBins, framesPerSecond: Double = 10,
                now: @escaping @Sendable () -> Double = { Date().timeIntervalSinceReferenceDate }) {
        self.bins = Swift.max(8, bins)
        self.framesPerSecond = Swift.max(0.1, framesPerSecond)
        self.now = now
    }

    public func start() throws {
        let seconds: Double = now()
        state.withLock { s in
            s.running = true
            s.startSeconds = seconds
            s.serial = 0
            s.frame = nil
            s.history = []
        }
    }

    public func stop() {
        state.withLock { $0.running = false }
    }

    public var supportsSpan: Bool {
        true
    }

    public func configure(spanHz: Double) {
        guard spanHz.isFinite, spanHz > 0 else { return }
        state.withLock { s in
            if s.spanHz != spanHz {
                s.spanHz = spanHz
                s.history = []
            }
        }
    }

    public var spanHz: Double {
        state.withLock { $0.spanHz }
    }

    public var secondsPerFrame: Double {
        1 / framesPerSecond
    }

    public func latestFrame(tuning: SpectrumTuning) -> (frame: SpectrumFrame, serial: Int)? {
        let seconds: Double = now()
        let center: Double = tuning.dialHz > 0 ? Double(tuning.dialHz) : Self.fallbackCenterHz
        return state.withLock { s in
            guard s.running, let startSeconds = s.startSeconds else { return nil }
            let due: Int = Int(Swift.max(0, seconds - startSeconds) * framesPerSecond) + 1
            guard due > s.serial || s.frame == nil else { return s.frame.map { ($0, s.serial) } }
            // A long gap (the window was busy) makes a few lines, not thousands.
            let first: Int = Swift.max(s.serial + 1, due - 20)
            var latest: SpectrumFrame?
            for serial in first...due {
                let frame: SpectrumFrame = Self.frame(serial: serial, centerHz: center, spanHz: s.spanHz, bins: bins)
                s.history.insert(frame.levelsDb, at: 0)
                latest = frame
            }
            if s.history.count > Self.rows {
                s.history.removeLast(s.history.count - Self.rows)
            }
            s.serial = due
            s.frame = latest
            return latest.map { ($0, due) }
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

    // MARK: - the generated band

    /// The line `serial` of a band centred on `centerHz`: bin `i` at `centerHz − span / 2 + i × span / bins`.
    public static func frame(serial: Int, centerHz: Double, spanHz: Double, bins: Int) -> SpectrumFrame {
        let step: Double = spanHz / Double(bins)
        let start: Double = (centerHz - spanHz / 2).rounded()
        var levels = [Double](repeating: noiseDb, count: bins)
        for i in 0..<bins {
            levels[i] += noise(serial: serial, bin: i)
        }
        let low: Double = start
        let high: Double = start + spanHz
        var k: Int = Int((low / carrierSpacingHz).rounded(.down)) - 1
        while Double(k) * carrierSpacingHz <= high + carrierSpacingHz {
            if let carrier = carrier(k, serial: serial) {
                let hz: Double = Double(k) * carrierSpacingHz + carrier.offsetHz
                let width: Double = Swift.max(carrier.widthHz, step)
                let reach: Int = Int((3 * width / step).rounded(.up))
                let centerBin: Int = Int(((hz - start) / step).rounded())
                let lo: Int = Swift.max(0, centerBin - reach)
                let hi: Int = Swift.min(bins - 1, centerBin + reach)
                if lo <= hi {
                    for b in lo...hi {
                        let d: Double = (start + Double(b) * step - hz) / width
                        levels[b] = Swift.max(levels[b], noiseDb + carrier.strengthDb * exp(-d * d / 2))
                    }
                }
            }
            k += 1
        }
        return SpectrumFrame(startHz: start, stepHz: step, levelsDb: levels)
    }

    /// The carrier of grid slot `k` at `serial`, `nil` when the slot is empty or the carrier is keyed off.
    static func carrier(_ k: Int, serial: Int) -> (offsetHz: Double, widthHz: Double, strengthDb: Double)? {
        let h: UInt64 = mix(UInt64(bitPattern: Int64(k)) &* 0x9E37_79B9_7F4A_7C15)
        guard h % 10 < 6 else { return nil }
        let strength: Double = 18 + Double((h >> 8) % 32)
        let offset: Double = Double((h >> 16) % 2_000) - 1_000
        let width: Double = 60 + Double((h >> 28) % 90)
        // Roughly half of them are keyed: on and off every few lines.
        let period: Int = 2 + Int((h >> 40) % 5)
        let keyed: Bool = (h >> 48) % 2 == 0
        if keyed && (serial / period) % 2 == 1 { return nil }
        return (offset, width, strength)
    }

    /// ±3 dB of repeatable noise.
    static func noise(serial: Int, bin: Int) -> Double {
        let h: UInt64 = mix(UInt64(bitPattern: Int64(serial)) &* 0xD6E8_FEB8_6659_FD93 ^ UInt64(bitPattern: Int64(bin)))
        return Double(h % 6_001) / 1_000 - 3
    }

    private static func mix(_ value: UInt64) -> UInt64 {
        var z: UInt64 = value &+ 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
