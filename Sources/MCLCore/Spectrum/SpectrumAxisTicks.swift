import Foundation

/// The frequency labels along the spectrum's axis (MCL-154): round values at a step of 1, 2 or 5 × 10ⁿ Hz chosen so
/// that at most `maxCount` fit the shown span. On the band (the rig's frequency known) they read in kHz with as
/// many decimals as the step needs (`14025`, `14025.5`); on the audio axis in Hz (`1500`).
public enum SpectrumAxisTicks {

    /// One label: its frequency (Hz) and text.
    public struct Tick: Equatable, Sendable {
        public let hz: Double
        public let label: String
    }

    /// The step (Hz) for `span` Hz and at most `maxCount` labels: the smallest of 1, 2, 5 × 10ⁿ (from 1 Hz) that
    /// keeps the count under the limit.
    public static func step(span: Double, maxCount: Int) -> Double {
        guard span > 0, maxCount > 0 else { return 0 }
        var magnitude: Double = 1
        while true {
            for factor in [1.0, 2.0, 5.0] {
                let step: Double = factor * magnitude
                if span / step <= Double(maxCount) {
                    return step
                }
            }
            magnitude *= 10
        }
    }

    /// The labels between `lowHz` and `highHz` (in either order); `band` = the axis is the band (kHz labels).
    public static func ticks(lowHz: Double, highHz: Double, maxCount: Int, band: Bool) -> [Tick] {
        let low: Double = Swift.min(lowHz, highHz)
        let high: Double = Swift.max(lowHz, highHz)
        let step: Double = step(span: high - low, maxCount: maxCount)
        guard step > 0, low.isFinite, high.isFinite else { return [] }
        var out: [Tick] = []
        var value: Double = (low / step).rounded(.up) * step
        while value <= high + step * 1e-9 {
            out.append(Tick(hz: value, label: label(value, step: step, band: band)))
            value += step
        }
        return out
    }

    /// `14025.5` (kHz, decimals as the step needs, at most three) on the band, `1500` (Hz) on the audio axis.
    static func label(_ hz: Double, step: Double, band: Bool) -> String {
        guard band else {
            return String(Int64(hz.rounded()))
        }
        let stepKHz: Double = step / 1000
        let decimals: Int = stepKHz >= 1 ? 0 : stepKHz >= 0.1 ? 1 : stepKHz >= 0.01 ? 2 : 3
        return String(format: "%.\(decimals)f", locale: Locale(identifier: "en_US_POSIX"), hz / 1000)
    }
}
