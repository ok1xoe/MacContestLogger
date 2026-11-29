import AppKit
import MCLAppModel
import MCLCore
import SwiftUI

/// Kotlin `WaterfallWindow` (`waterfall` 760×380, `WaterfallWindow.kt:48-116`) grown into N1MM+'s Spectrum Display:
/// the info line (the audio error, the frequency under the pointer, or the mode and CW pitch) and the stats box above
/// the spectrum pane and the waterfall of the receiver audio 0–3 kHz. A press tunes the rig to the frequency under
/// the pointer (in the spectrum snapped to the nearest signal), Cmd+press sets the split transmit frequency, the
/// wheel moves the levels over the spectrum and tunes over the waterfall, `−` / `+` zoom. The window holds the
/// receiver audio while it is open.
///
/// `radio` 1 (`waterfall2`, N1MM's spectrum window with an associated radio): radio 2 / VFO B — its frequency, its
/// clicks and, in SO2R, radio 2's audio input.
struct WaterfallWindowView: View {
    static let id = "waterfall"
    static let id2 = "waterfall2"

    let host: AppHost
    let radio: Int

    @StateObject private var session: WindowSession

    init(host: AppHost, radio: Int = 0) {
        self.host = host
        self.radio = radio
        _session = StateObject(wrappedValue: WindowSession(id: radio == 1 ? Self.id2 : Self.id, persistSize: true,
                                                           defaultSize: CGSize(width: 760, height: 380)))
    }

    private var windowId: String { radio == 1 ? Self.id2 : Self.id }
    @StateObject private var holder = WindowModelHolder<WaterfallModel>()
    @State private var showingOptions = false

    var body: some View {
        Group {
            if let app = host.model {
                let model: WaterfallModel = holder.model { radio == 1 ? app.makeWaterfall2() : app.makeWaterfall() }
                content(app, model)
                    .modifier(RadioWindowChrome(host: host, app: app, id: windowId,
                                                title: radio == 1 ? "Vodopád 2" : "Vodopád",
                                                binder: session.binder))
                    .task { await model.open() }
                    .onDisappear { model.close() }
            } else {
                Color.clear
            }
        }
        .frame(minWidth: 320, minHeight: 200)
    }

    private func content(_ app: AppModel, _ model: WaterfallModel) -> some View {
        let language: LanguageModel = app.language
        let info: (text: EntryStatus, isError: Bool) = model.infoLine
        let infoText: String = info.text.text(language.translator, decimalSeparator: language.decimalSeparator)
        return VStack(alignment: .leading, spacing: 6) {
            let radio2Row: Bool = radio == 1 && app.rig.vfo.so2r
            if radio2Row {
                Radio2InputRow(app: app) {
                    model.close()
                    Task { await model.open() }
                }
                .trailingFontStepper(size: $session.fontSize, language: language)
            }
            HStack(spacing: 8) {
                Text(verbatim: infoText)
                    .windowFont(12)
                    .foregroundStyle(info.isError ? AnyShapeStyle(Color(domain: DomainColors.dupe))
                                                  : AnyShapeStyle(.secondary))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let stats = model.statsLine {
                    Text(verbatim: stats.text(language.translator, decimalSeparator: language.decimalSeparator))
                        .windowFont(11, design: .monospaced)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if model.picture?.isStatic == true {
                    Text(verbatim: language.tr("Statika"))
                        .windowFont(11, weight: .semibold)
                        .foregroundStyle(Color(domain: DomainColors.dupe))
                        .accessibilityLabel(Text(verbatim: language.tr("Statika potlačena")))
                }
                Button(model.cqFrequencies.isEmpty ? "CQ" : language.tr("Zrušit")) {
                    model.toggleCqFrequencies()
                }
                .windowFont(11)
                .help(language.tr("Nejtišší frekvence pro CQ (průměr 60 s); Shift+šipky mezi nimi skáčou"))
                .accessibilityLabel(Text(verbatim: language.tr("Nejtišší frekvence pro CQ")))
                .accessibilityIdentifier("spectrum.cq")
                IconButton(symbol: "minus.magnifyingglass", label: language.tr("Oddálit spektrum")) {
                    model.zoom(by: -1)
                }
                .disabled(model.zoom <= 1)
                Text(verbatim: "×" + String(model.zoom))
                    .windowFont(11, design: .monospaced)
                    .accessibilityLabel(Text(verbatim: language.tr("Zvětšení") + " " + String(model.zoom)))
                IconButton(symbol: "plus.magnifyingglass", label: language.tr("Přiblížit spektrum")) {
                    model.zoom(by: 1)
                }
                .disabled(model.zoom >= (SpectrumZoom.levels.last ?? 1))
                IconButton(symbol: "slider.horizontal.3", label: language.tr("Volby spektra")) {
                    showingOptions = true
                }
            }
            .trailingFontStepper(size: $session.fontSize, language: language, shown: !radio2Row)
            panes(model, language: language, infoText: infoText)
        }
        .padding(8)
        .environment(\.windowFontSize, session.fontSize)
        .sheet(isPresented: $showingOptions) {
            SpectrumOptionsSheet(model: model, language: language) { showingOptions = false }
        }
    }

    private func lines(_ model: WaterfallModel) -> [SpectrumLine] {
        var lines: [SpectrumLine] = []
        if let rx = model.pitchLine {
            lines.append(SpectrumLine(fraction: rx, color: DomainColors.pitchLine))
        }
        if let tx = model.txLine {
            lines.append(SpectrumLine(fraction: tx, color: .systemRed))
        }
        if let other = model.otherVfoLine {
            // N1MM SO2V: the second VFO in the skin's highlight colour.
            lines.append(SpectrumLine(fraction: other, color: .controlAccentColor))
        }
        return lines
    }

    private func panes(_ model: WaterfallModel, language: LanguageModel, infoText: String) -> some View {
        let setup: SpectrumSetup = model.setup
        let axis = SpectrumAxisLayout(vertical: !model.isHorizontal, binZeroAtBottom: !setup.flag(.reverseScale))
        let lines: [SpectrumLine] = lines(model)
        let share: CGFloat = setup.flag(.showWaterfall) ? CGFloat(setup.sizeFactor) / 100 : 1
        let markers: [Double] = model.markers.compactMap { model.fraction(ofHz: $0.centerHz) }
        let spectrum = ZStack {
            SpectrumPaneView(picture: model.picture, setup: setup, axis: axis, lines: lines, markers: markers,
                             cqMarkers: model.cqMarkers)
            SpectrumPointerArea(
                axis: axis,
                onHover: { model.hover(fraction: $0) },
                onExit: { model.hoverEnded() },
                onPress: { fraction, flags in
                    model.press(fraction: fraction, command: flags.contains(.command), inSpectrum: true)
                },
                onWheel: { steps, flags in
                    let target: SpectrumScale.WheelTarget = flags.contains(.command)
                        ? (flags.contains(.shift) ? .range : .reference) : .threshold
                    model.wheelLevels(steps, target: target)
                },
                accessibilityText: language.tr("Spektrum"),
                accessibilityValueText: infoText)
            SpectrumSpotLabels(model: model, axis: axis, language: language)
            SpectrumAxisLabels(model: model, axis: axis, onWhite: setup.background == .white)
        }
        let waterfall = WaterfallLayerView(
            image: model.image,
            lines: lines,
            axis: axis,
            onHover: { model.hover(fraction: $0) },
            onExit: { model.hoverEnded() },
            onPress: { fraction, flags in
                model.press(fraction: fraction, command: flags.contains(.command), inSpectrum: false)
            },
            onWheel: { steps, flags in
                model.wheelTune(steps, large: flags.contains(.shift) || flags.contains(.command))
            },
            accessibilityText: language.tr("Vodopád"),
            accessibilityValueText: infoText)
        return GeometryReader { geometry in
            let size: CGSize = geometry.size
            Group {
                if !setup.flag(.showWaterfall) {
                    spectrum
                } else if axis.vertical {
                    HStack(spacing: 2) {
                        waterfall.frame(width: Swift.max(0, size.width * (1 - share) - 2))
                        spectrum
                    }
                } else {
                    VStack(spacing: 2) {
                        spectrum.frame(height: Swift.max(0, size.height * share - 2))
                        waterfall
                    }
                }
            }
            .onAppear { model.layout(width: size.width, height: size.height) }
            .onChange(of: size) { _, new in model.layout(width: new.width, height: new.height) }
            .onChange(of: setup.orientation) { _, _ in model.layout(width: size.width, height: size.height) }
        }
    }
}

/// The spots over the spectrum pane (N1MM): the call at its frequency, coloured by dupe / new multiplier, the tuned
/// one framed; a click goes to the spot.
private struct SpectrumSpotLabels: View {
    let model: WaterfallModel
    let axis: SpectrumAxisLayout
    let language: LanguageModel

    var body: some View {
        GeometryReader { geometry in
            let size: CGSize = geometry.size
            ForEach(Array(model.overlaySpots.enumerated()), id: \.offset) { index, item in
                if let along = model.fraction(ofHz: item.spot.freqHz) {
                    Button {
                        model.tuneToSpot(item.spot)
                    } label: {
                        Text(verbatim: item.spot.call)
                            .windowFont(10, design: .monospaced)
                            .foregroundStyle(color(item))
                            .padding(.horizontal, 2)
                            .overlay(RoundedRectangle(cornerRadius: 2)
                                .stroke(item.tuned ? Color.yellow : Color.clear, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .help(item.spot.call)
                    .accessibilityLabel(Text(verbatim: language.tr("Spot") + " " + item.spot.call))
                    .position(position(along, index: index, size: size))
                }
            }
        }
    }

    private func color(_ item: SpectrumOverlaySpot) -> Color {
        if item.spot.dupe { return .gray }
        if item.spot.mult { return Color(domain: DomainColors.callMult) }
        return item.heard ? .white : Color(white: 0.75)
    }

    /// Staggered over three rows near the top (horizontal), or along the right edge (vertical).
    private func position(_ along: Double, index: Int, size: CGSize) -> CGPoint {
        if axis.vertical {
            let down: Double = axis.binZeroAtBottom ? 1 - along : along
            return CGPoint(x: size.width - 40, y: down * Double(size.height))
        }
        return CGPoint(x: along * Double(size.width), y: 10 + Double(index % 3) * 14)
    }
}

/// The frequency labels of the spectrum (MCL-154): short ticks with round values along the frequency axis, at the
/// bottom edge (horizontal) or the left edge (vertical); as many as fit, kHz on the band, Hz on the audio axis.
private struct SpectrumAxisLabels: View {
    let model: WaterfallModel
    let axis: SpectrumAxisLayout
    /// The spectrum's background is white (dark labels).
    let onWhite: Bool

    var body: some View {
        GeometryReader { geometry in
            let size: CGSize = geometry.size
            let extent: CGFloat = axis.vertical ? size.height : size.width
            // A label too near the edge would be cut: it is left out.
            let margin: CGFloat = axis.vertical ? 8 : 34
            let ticks: [(fraction: Double, label: String)] = model.axisTicks(
                maxCount: Swift.max(2, Int(extent / (axis.vertical ? 36 : 80))))
                .filter { CGFloat($0.fraction) * extent >= margin && CGFloat($0.fraction) * extent <= extent - margin }
            ZStack(alignment: .topLeading) {
                ForEach(Array(ticks.enumerated()), id: \.offset) { _, tick in
                    let along: CGFloat = CGFloat(axis.vertical && axis.binZeroAtBottom ? 1 - tick.fraction
                                                                                        : tick.fraction) * extent
                    if axis.vertical {
                        HStack(spacing: 2) {
                            Rectangle().frame(width: 5, height: 1)
                            Text(verbatim: tick.label)
                                .windowFont(10, design: .monospaced)
                        }
                        .fixedSize()
                        .position(x: 30, y: along)
                    } else {
                        VStack(spacing: 1) {
                            Rectangle().frame(width: 1, height: 5)
                            Text(verbatim: tick.label)
                                .windowFont(10, design: .monospaced)
                        }
                        .fixedSize()
                        .position(x: along, y: size.height - 9)
                    }
                }
            }
            .foregroundStyle(onWhite ? Color.black.opacity(0.7) : Color.white.opacity(0.75))
            .shadow(color: onWhite ? .white : .black, radius: 1)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
