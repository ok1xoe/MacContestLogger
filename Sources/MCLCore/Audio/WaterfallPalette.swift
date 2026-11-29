/// The waterfall colour of v1.1.1 (`WaterfallWindow.kt:130-136`, `heat(v: Float)`): noise dark blue, signal through
/// yellow to white. Kotlin `Float` arithmetic and `coerceIn` (NaN passes through and ends as 0), `(255 * x).toInt()`
/// truncation; the result is a `TYPE_INT_RGB` pixel `0x00RRGGBB`.
public enum WaterfallPalette {

    public static func heat(_ v: Float) -> UInt32 {
        let t = coerce01(v)
        let r = channel(t * 2 - 0.6)
        let g = channel(t * 1.6 - 0.3)
        let b = channel(0.25 + t * 1.5)
        return (r << 16) | (g << 8) | b
    }

    /// The screen's colours (MCL-154): black-blue noise, then blue → cyan → yellow → orange → red, and white only
    /// for the top 3 % — so the strength of a signal reads from its colour and a wide filter does not turn the band
    /// white (`heat` keeps the v1.1.1 colours, which are pale from the middle of the range up). NaN is noise.
    public static func display(_ v: Float) -> UInt32 {
        let t: Float = v.isNaN ? 0 : coerce01(v)
        var index = 0
        while index < displayStops.count - 2 && t > displayStops[index + 1].at {
            index += 1
        }
        let low = displayStops[index]
        let high = displayStops[index + 1]
        let f: Float = (t - low.at) / Swift.max(high.at - low.at, 1e-6)
        func channel(_ a: Float, _ b: Float) -> UInt32 {
            UInt32(Swift.max(0, Swift.min(255, ((a + (b - a) * f) * 255).rounded())))
        }
        return channel(low.r, high.r) << 16 | channel(low.g, high.g) << 8 | channel(low.b, high.b)
    }

    /// The colour stops of `display`: position 0…1 and red, green, blue 0…1.
    static let displayStops: [(at: Float, r: Float, g: Float, b: Float)] = [
        (0.00, 0.00, 0.00, 0.06), (0.25, 0.00, 0.05, 0.35), (0.45, 0.00, 0.35, 0.75), (0.60, 0.00, 0.75, 0.85),
        (0.75, 0.95, 0.90, 0.10), (0.90, 1.00, 0.35, 0.00), (0.97, 1.00, 0.10, 0.10), (1.00, 1.00, 1.00, 1.00),
    ]

    /// `(255 * x.coerceIn(0f, 1f)).toInt()`.
    static func channel(_ x: Float) -> UInt32 {
        let scaled: Float = 255 * coerce01(x)
        return UInt32(truncatingIfNeeded: JavaMath.f2i(scaled))
    }

    /// Kotlin `Float.coerceIn(0f, 1f)`: `if (this < min) min else if (this > max) max else this` — NaN stays NaN.
    static func coerce01(_ x: Float) -> Float {
        if x < 0 { return 0 }
        if x > 1 { return 1 }
        return x
    }
}
