import Foundation
import Testing
@testable import MCLCore

/// `WaterfallPalette.heat` against the real `WaterfallWindowKt.heat(float)` (probe `rig-keying`, `heat` — 1 021 values
/// incl. NaN, ±∞, −0 and the thresholds) and `WaterfallPixels.render` against `render` (`WaterfallWindow.kt:118-128`).
@Suite struct WaterfallPixelsTests {

    @Test func heatMatchesTheJvmBitForBit() throws {
        let rows = RigKeyingProbeTable.area("heat")
        #expect(rows.count == 1_021)
        for row in rows {
            let bits = try #require(UInt32(row.input, radix: 16))
            let expected = try #require(UInt32(row.result, radix: 16))
            #expect(WaterfallPalette.heat(Float(bitPattern: bits)) == expected, "\(row.input)")
        }
    }

    @Test func noiseIsDarkBlueAndStrongSignalWhite() {
        #expect(WaterfallPalette.heat(0) == 0x00003F)
        #expect(WaterfallPalette.heat(1) == 0xFFFFFF)
        #expect(WaterfallPalette.heat(.nan) == 0)
    }

    @Test func emptyModelRendersNothing() {
        #expect(WaterfallPixels.render(rows: []) == nil)
        #expect(WaterfallPixels.render(rows: [[]]) == nil)
    }

    /// The newest row (first) is on top; rows not yet filled stay black; the width is the bin count.
    @Test func newestRowOnTopAndTheRestBlack() throws {
        let image = try #require(WaterfallPixels.render(rows: [[1, 0, 0.5], [0, 0, 0]]))
        #expect(image.width == 3)
        #expect(image.height == 300)
        #expect(image.pixels.count == 900)
        #expect(Array(image.pixels[0..<3]) == [0xFFFFFF, 0x00003F, WaterfallPalette.heat(0.5)])
        #expect(Array(image.pixels[3..<6]) == [0x00003F, 0x00003F, 0x00003F])
        #expect(image.pixels[6...].allSatisfy { $0 == 0 })
    }

    @Test func rowsBeyondTheHeightAreNotDrawn() throws {
        let rows: [[Float]] = Array(repeating: [1], count: 5)
        let image = try #require(WaterfallPixels.render(rows: rows, height: 3))
        #expect(image.pixels == [0xFFFFFF, 0xFFFFFF, 0xFFFFFF])
    }

    /// The real model: 3 kHz at 12 kHz = 512 bins, newest first.
    @Test func realModelRendersAtTheBinWidth() throws {
        let model = Waterfall(sampleRate: 12_000, maxHz: WaterfallPixels.maxHz, rows: Int32(WaterfallPixels.rows))
        let tone: [Double] = (0..<4_096).map { sin(Double($0) * 2 * .pi * 1_000 / 12_000) * 0.5 }
        model.add(tone)
        let image = try #require(WaterfallPixels.render(rows: model.normalizedRows()))
        #expect(image.width == 512)
        #expect(image.height == 300)
    }

    @Test func hoverAndPitchLineScaleWithTheWidth() {
        #expect(WaterfallPixels.audioHz(x: 380, width: 760, maxHz: 3_000) == 1_500)
        #expect(WaterfallPixels.pitchLineX(pitchHz: 600, maxHz: 3_000, width: 760) == 152)
    }
}

/// The screen's palette and the axis labels (MCL-154).
@Suite struct WaterfallDisplayTests {

    /// Perceived brightness 0…255 of a `0x00RRGGBB` colour.
    static func luma(_ c: UInt32) -> Double {
        0.2126 * Double((c >> 16) & 0xFF) + 0.7152 * Double((c >> 8) & 0xFF) + 0.0722 * Double(c & 0xFF)
    }

    /// Noise is near black, white is kept for the strongest 3 %: the middle of the range is a saturated colour, not
    /// the pale tint of the v1.1.1 palette (which made a wide filter's band look white).
    @Test func noiseIsDarkAndOnlyTheTopIsWhite() {
        #expect(WaterfallPalette.display(0) == 0x00000F)
        #expect(WaterfallPalette.display(1) == 0xFFFFFF)
        #expect(WaterfallPalette.display(.nan) == WaterfallPalette.display(0))
        #expect(WaterfallPalette.display(-1) == WaterfallPalette.display(0))
        #expect(Self.luma(WaterfallPalette.display(0.2)) < 20)
        for v: Float in [0.5, 0.6, 0.7, 0.8, 0.9] {
            let c: UInt32 = WaterfallPalette.display(v)
            let channels: [UInt32] = [(c >> 16) & 0xFF, (c >> 8) & 0xFF, c & 0xFF]
            // Saturated: one channel well below the others (white has all three high).
            #expect(channels.min()! < 120, "\(v): \(String(c, radix: 16))")
        }
        // The v1.1.1 palette is already pale at 0.7.
        let java: UInt32 = WaterfallPalette.heat(0.7)
        #expect([(java >> 16) & 0xFF, (java >> 8) & 0xFF, java & 0xFF].min()! > 120)
    }

    @Test func renderTakesThePalette() throws {
        let image = try #require(WaterfallPixels.render(rows: [[1, 0]], colors: WaterfallPalette.display))
        #expect(Array(image.pixels[0..<2]) == [0xFFFFFF, 0x00000F])
    }

    @Test func axisStepsAreRound() {
        #expect(SpectrumAxisTicks.step(span: 3_000, maxCount: 8) == 500)
        #expect(SpectrumAxisTicks.step(span: 3_000, maxCount: 4) == 1_000)
        #expect(SpectrumAxisTicks.step(span: 750, maxCount: 8) == 100)
        #expect(SpectrumAxisTicks.step(span: 0, maxCount: 8) == 0)
        let audio = SpectrumAxisTicks.ticks(lowHz: 0, highHz: 3_000, maxCount: 6, band: false)
        #expect(audio.map(\.label) == ["0", "500", "1000", "1500", "2000", "2500", "3000"])
        let band = SpectrumAxisTicks.ticks(lowHz: 14_024_200, highHz: 14_026_900, maxCount: 6, band: true)
        #expect(band.map(\.label) == ["14024.5", "14025.0", "14025.5", "14026.0", "14026.5"])
        let wide = SpectrumAxisTicks.ticks(lowHz: 14_000_000, highHz: 14_100_000, maxCount: 5, band: true)
        #expect(wide.map(\.label) == ["14000", "14020", "14040", "14060", "14080", "14100"])
    }
}
