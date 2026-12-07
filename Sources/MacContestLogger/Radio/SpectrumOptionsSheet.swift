import MCLAppModel
import MCLCore
import SwiftUI

/// The spectrum display's options (N1MM+: the right-click menu and the gear dialog's General Options): orientation,
/// reversed scale, the waterfall, the noise line, the instant levels, the decay speed, the background, the pane size,
/// smearing and snapping. Every change is saved at once.
struct SpectrumOptionsSheet: View {
    let model: WaterfallModel
    let language: LanguageModel
    let close: () -> Void

    @StateObject private var form = DialogFormState()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WindowTopBar(size: $form.fontSize, language: language) {
                Text(verbatim: language.tr("Volby spektra"))
                    .windowFont(15, weight: .semibold)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    sourceAndNetwork
                    display
                    signals
                    behaviour
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            DialogButtonRow {
                Button(language.tr("Zavřít")) {
                    close()
                }
                .keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(minWidth: 460, minHeight: 440)
        .environment(\.windowFontSize, form.fontSize)
    }

    private func flag(_ key: SpectrumSetup.Key, _ label: String, id: String) -> some View {
        Toggle(language.tr(label), isOn: Binding(
            get: { model.setup.flag(key) },
            set: { value in model.updateSetup { $0.set(key, flag: value) } }))
            .accessibilityIdentifier(id)
    }

    private var sourceAndNetwork: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: language.tr("Zdroj a síť")).windowFont(13, weight: .medium)
            Picker(language.tr("Zdroj spektra"), selection: Binding(
                get: { model.setup.source },
                set: { value in model.updateSetup { $0.source = value } })) {
                ForEach(model.sourceRegistry.descriptors, id: \.kind) { descriptor in
                    Text(verbatim: language.tr(descriptor.title)).tag(descriptor.kind)
                }
            }
            .accessibilityIdentifier("spectrum.source")
            if model.sourceSupportsSpan {
                Picker(language.tr("Rozpětí zdroje"), selection: Binding(
                    get: { model.setup.spanKhz },
                    set: { value in model.updateSetup { $0.spanKhz = value } })) {
                    ForEach([50, 100, 200, 500, 1_000, 2_000, 5_000], id: \.self) { khz in
                        Text(verbatim: String(khz) + " kHz").tag(khz)
                    }
                }
                .accessibilityIdentifier("spectrum.span")
            }
            if model.setup.source == .icomScope {
                icomScopeOptions
            }
            if model.setup.source == .flex {
                SpectrumCommitField(label: language.tr("Adresa rádia Flex (IP nebo IP:port)"),
                                    value: model.setup.text(.flexHost), width: 200) { text in
                    model.updateSetup { $0.set(.flexHost, text.trimmingCharacters(in: .whitespaces)) }
                }
            }
            if model.setup.source == .spyServer {
                HStack(spacing: 8) {
                    SpectrumCommitField(label: language.tr("Server SpyServer (host)"),
                                        value: model.setup.text(.spyServerHost), width: 200) { text in
                        model.updateSetup { $0.set(.spyServerHost, text.trimmingCharacters(in: .whitespaces)) }
                    }
                    SpectrumCommitField(label: language.tr("Port serveru"),
                                        value: model.setup.text(.spyServerPort), width: 70) { text in
                        model.updateSetup { $0.set(.spyServerPort, text.trimmingCharacters(in: .whitespaces)) }
                    }
                }
            }
            HStack(spacing: 8) {
                SpectrumCommitField(label: language.tr("Jméno zdroje (prázdné = první slyšený)"),
                                    value: model.setup.text(.externalName), width: 200) { text in
                    model.updateSetup { $0.set(.externalName, text) }
                }
                if !model.heardSources.isEmpty {
                    Menu(language.tr("Slyšené zdroje")) {
                        ForEach(model.heardSources, id: \.self) { name in
                            Button(name) {
                                model.updateSetup { $0.set(.externalName, name) }
                            }
                        }
                    }
                    .fixedSize()
                    .accessibilityIdentifier("spectrum.heard")
                }
            }
            flag(.udpReceive, "Přijímat spektrum přes UDP (N1MM, port 13064)", id: "spectrum.udpReceive")
            SpectrumCommitField(label: language.tr("Adresa příjmu (host:port)"), value: model.setup.text(.udpBind),
                                width: 200) { text in
                model.updateSetup { $0.set(.udpBind, text) }
            }
            flag(.relayEnabled, "Přeposílat zobrazené spektrum přes UDP", id: "spectrum.relay")
            HStack(spacing: 8) {
                SpectrumCommitField(label: language.tr("Cíle (host:port, oddělené čárkou)"),
                                    value: model.setup.text(.relayTargets), width: 220) { text in
                    model.updateSetup { $0.set(.relayTargets, text) }
                }
                SpectrumCommitField(label: language.tr("Jméno tohoto zdroje"), value: model.setup.text(.relayName),
                                    width: 120) { text in
                    model.updateSetup { $0.set(.relayName, text) }
                }
            }
        }
        .windowFont(12)
    }

    /// The Icom scope's own CI-V link: the serial port (not the CAT port), its speed and the radio's address.
    private var icomScopeOptions: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: language.tr("Scope se čte z vlastního CI-V portu rádia (ne z CAT portu, který drží rigctld). "
                + "Rozpětí se nastavuje na rádiu."))
                .windowFont(11)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                SpectrumCommitField(label: language.tr("Sériový port scope (druhý port rádia, ne CAT)"),
                                    value: model.setup.text(.civPort), width: 260) { text in
                    model.updateSetup { $0.set(.civPort, text) }
                }
                Menu(language.tr("Porty")) {
                    let ports: [String] = SerialPorts.available().filter { $0.contains("/cu.") }
                    if ports.isEmpty {
                        Text(verbatim: language.tr("Žádný port"))
                    }
                    ForEach(ports, id: \.self) { port in
                        Button(port) {
                            model.updateSetup { $0.set(.civPort, port) }
                        }
                    }
                }
                .fixedSize()
                .accessibilityIdentifier("spectrum.civPorts")
            }
            HStack(spacing: 8) {
                SpectrumCommitField(label: language.tr("Rychlost portu scope (baud)"),
                                    value: model.setup.text(.civBaud), width: 90) { text in
                    model.updateSetup { $0.set(.civBaud, text) }
                }
                SpectrumCommitField(label: language.tr("Adresa CI-V rádia (hex)"),
                                    value: model.setup.text(.civAddress), width: 50) { text in
                    model.updateSetup { $0.set(.civAddress, text) }
                }
                Menu(language.tr("Předvolba rádia")) {
                    ForEach(Self.civPresets, id: \.name) { preset in
                        Button(preset.name) {
                            model.updateSetup { setup in
                                setup.set(.civAddress, preset.address)
                                setup.set(.civBaud, "115200")
                            }
                        }
                    }
                }
                .fixedSize()
                .accessibilityIdentifier("spectrum.civPreset")
            }
        }
    }

    /// The CI-V address a radio has when it leaves the factory.
    private static let civPresets: [(name: String, address: String)] = [
        ("IC-7300", "94"), ("IC-7610", "98"), ("IC-7850 / IC-7851", "8E")
    ]

    private var display: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: language.tr("Zobrazení")).windowFont(13, weight: .medium)
            Picker(language.tr("Orientace"), selection: Binding(
                get: { model.setup.orientation },
                set: { value in model.updateSetup { $0.orientation = value } })) {
                Text(verbatim: language.tr("Automaticky")).tag(SpectrumOrientation.auto)
                Text(verbatim: language.tr("Vodorovně")).tag(SpectrumOrientation.horizontal)
                Text(verbatim: language.tr("Svisle (sloupce)")).tag(SpectrumOrientation.vertical)
            }
            .accessibilityIdentifier("spectrum.orientation")
            flag(.reverseScale, "Svisle: nízké frekvence nahoře", id: "spectrum.reverseScale")
            flag(.showWaterfall, "Zobrazit vodopád", id: "spectrum.showWaterfall")
            flag(.noiseAsLine, "Šum jako čára (vodorovně)", id: "spectrum.noiseAsLine")
            HStack(spacing: 8) {
                flag(.peakHold, "Držet špičky (oranžová čára)", id: "spectrum.peakHold")
                Button(language.tr("Smazat špičky")) {
                    model.clearPeaks()
                }
                .accessibilityIdentifier("spectrum.clearPeaks")
            }
            flag(.showInstant, "Zobrazit okamžité úrovně pod prahem", id: "spectrum.showInstant")
            Picker(language.tr("Doznívání signálu"), selection: Binding(
                get: { model.setup.decaySpeed },
                set: { value in model.updateSetup { $0.decaySpeed = value } })) {
                Text(verbatim: language.tr("Pomalé")).tag(SpectrumDecaySpeed.slow)
                Text(verbatim: language.tr("Střední")).tag(SpectrumDecaySpeed.medium)
                Text(verbatim: language.tr("Rychlé")).tag(SpectrumDecaySpeed.fast)
            }
            .accessibilityIdentifier("spectrum.decay")
            Picker(language.tr("Pozadí"), selection: Binding(
                get: { model.setup.background },
                set: { value in model.updateSetup { $0.background = value } })) {
                Text(verbatim: language.tr("Černé")).tag(SpectrumBackground.black)
                Text(verbatim: language.tr("Šedé")).tag(SpectrumBackground.gray)
                Text(verbatim: language.tr("Bílé")).tag(SpectrumBackground.white)
            }
            .accessibilityIdentifier("spectrum.background")
            HStack(spacing: 8) {
                Text(verbatim: language.tr("Velikost spektra")).windowFont(12)
                Slider(value: Binding(
                    get: { Double(model.setup.sizeFactor) },
                    set: { value in model.updateSetup { $0.sizeFactor = Int(value.rounded()) } }), in: 20...80, step: 5)
                    .frame(width: 180)
                    .accessibilityLabel(Text(verbatim: language.tr("Velikost spektra")))
                    .accessibilityIdentifier("spectrum.size")
                Text(verbatim: String(model.setup.sizeFactor) + " %").windowFont(12, design: .monospaced)
            }
        }
        .windowFont(12)
    }

    private var signals: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: language.tr("Signály a spoty")).windowFont(13, weight: .medium)
            flag(.showMarkers, "Červené značky signálů", id: "spectrum.markers")
            Picker(language.tr("Značit signály"), selection: Binding(
                get: { model.setup.markerFilter },
                set: { value in model.updateSetup { $0.markerFilter = value } })) {
                Text(verbatim: language.tr("Všechny")).tag(SpectrumMarkerFilter.all)
                Text(verbatim: language.tr("Kromě dupů a neplatných")).tag(SpectrumMarkerFilter.nonDupes)
                Text(verbatim: language.tr("Jen neznámé (bez spotu)")).tag(SpectrumMarkerFilter.unknown)
                Text(verbatim: language.tr("Jen násobiče")).tag(SpectrumMarkerFilter.mults)
            }
            .accessibilityIdentifier("spectrum.markerFilter")
            flag(.showSpots, "Zobrazit spoty nad spektrem", id: "spectrum.spots")
            flag(.onlyHeardSpots, "Jen spoty, které je slyšet", id: "spectrum.onlyHeard")
            flag(.unknownAsSpots, "Neznámé signály jako spoty @frekvence (bandmapa, Dostupné)",
                 id: "spectrum.unknownSpots")
            HStack(spacing: 8) {
                Text(verbatim: language.tr("Citlivost na statiku")).windowFont(12)
                Slider(value: Binding(
                    get: { Double(model.setup.staticSensitivity) },
                    set: { value in model.updateSetup { $0.staticSensitivity = Int(value.rounded()) } }),
                       in: 0...100, step: 5)
                    .frame(width: 180)
                    .accessibilityLabel(Text(verbatim: language.tr("Citlivost na statiku")))
                    .accessibilityIdentifier("spectrum.static")
                Text(verbatim: String(model.setup.staticSensitivity)).windowFont(12, design: .monospaced)
            }
        }
        .windowFont(12)
    }

    private var behaviour: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: language.tr("Chování")).windowFont(13, weight: .medium)
            flag(.snapToSignal, "Klik přichytí na signál (±2 kHz)", id: "spectrum.snap")
            flag(.reduceSmearing, "Při ladění vymazat spektrum (bez rozmazání)", id: "spectrum.smearing")
            Text(verbatim: language.tr("Kolečko nad spektrem: práh signálu; Cmd+kolečko: referenční úroveň; "
                + "Cmd+Shift+kolečko: rozsah dB. Kolečko nad vodopádem ladí (Shift/Cmd = větší krok)."))
                .windowFont(11)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .windowFont(12)
    }
}

/// A text option saved when Return is pressed or the field goes (a half-typed address is never applied).
private struct SpectrumCommitField: View {
    let label: String
    let value: String
    let width: CGFloat
    let commit: (String) -> Void

    @State private var text: String = ""
    @State private var loaded = false

    var body: some View {
        ToolField(label: label) {
            TextField("", text: $text)
                .textFieldStyle(.roundedBorder)
                .windowFont(12, design: .monospaced)
                .frame(width: width)
                .accessibilityLabel(Text(verbatim: label))
                .onSubmit { commit(KotlinStrings.trim(text)) }
                .onAppear {
                    if !loaded {
                        text = value
                        loaded = true
                    }
                }
                .onDisappear { commit(KotlinStrings.trim(text)) }
        }
    }
}
