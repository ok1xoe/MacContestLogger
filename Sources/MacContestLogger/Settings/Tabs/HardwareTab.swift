import MCLAppModel
import MCLCore
import SwiftUI

/// Kotlin `HardwareTab` (`HW:80-187`): the radio mode, row 1 = the real rig (port, model, line; „Set" opens the
/// „Nastavení TCVR" sheet), the foot switch, the transverters and, in SO2R, rig 2 and the OTRSP controller. The mock
/// multi-radio rows and row 1's Digi/CW check boxes are left out. The serial ports are listed
/// when the tab opens.
struct HardwareTab: View {
    let app: AppModel
    @Binding var draft: ConfigurerDraft

    @StateObject private var showRigState = ViewState<Bool>(false)
    private var showRig: Bool {
        get { showRigState.value }
        nonmutating set { showRigState.value = newValue }
    }
    /// „Uložit a připojit" saved: Settings close once the sheet is gone (see `closeAfterSheet`).
    @StateObject private var closeSettingsState = ViewState<Bool>(false)

    private var language: LanguageModel { app.language }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                SettingsCaption(language.tr("Řádek 1 = tvůj rig. Klikni na Set pro kompletní nastavení TRX."))
                Spacer(minLength: 0)
                // MCL-149: the first-run guide, any time.
                SettingsButton(language.tr("Průvodce nastavením rádia…")) { app.openRigGuide() }
            }
            radioModes
            HardwareGridHeader(language: language)
            rigRow
            RigctldInstancesGroup(app: app, draft: $draft)
            FootswitchGroup(app: app, draft: $draft)
            TransvertersGroup(app: app, draft: $draft)
            if draft.radioMode == "SO2R" {
                So2rGroup(app: app, draft: $draft)
            }
        }
        .onAppear {
            app.settingsTools.loadSerialPorts()
            // The daemons on this Mac are looked for at once (reading only); the local network only on a click.
            app.settingsTools.searchRigctld(network: false)
        }
        .sheet(isPresented: $showRigState.value, onDismiss: closeAfterSheet) {
            RigConfigSheet(app: app, draft: $draft) { closeSettings in
                closeSettingsState.value = closeSettings
                showRig = false
            }
        }
    }

    /// The Settings window is closed only after the sheet has been dismissed. Dropping the draft while the sheet
    /// still hung on the window left the window open (the dismissal did not take) with no draft, so it showed a
    /// progress view forever.
    private func closeAfterSheet() {
        guard closeSettingsState.value else { return }
        closeSettingsState.value = false
        app.settings.cancel()
    }

    private var radioModes: some View {
        HStack(spacing: 16) {
            Spacer(minLength: 0)
            ForEach(["SO1V", "SO2V", "SO2R"], id: \.self) { mode in
                SettingsRadio(label: mode, selected: draft.radioMode == mode) { draft.radioMode = mode }
            }
        }
    }

    private var rigRow: some View {
        HStack(spacing: 8) {
            HardwareCell(text: HardwareSummary.cell(app.settingsTools.portLabel(draft.device)))
                .frame(minWidth: HardwareGridHeader.portMin, idealWidth: HardwareGridHeader.port,
                       maxWidth: HardwareGridHeader.port)
            HardwareCell(text: HardwareSummary.cell(draft.rigModelLabel))
                .frame(minWidth: HardwareGridHeader.radioMin, idealWidth: HardwareGridHeader.radio,
                       maxWidth: HardwareGridHeader.radio)
            Color.clear
                .frame(width: HardwareGridHeader.digi, height: 1)
            Color.clear
                .frame(width: HardwareGridHeader.cw, height: 1)
            Button {
                showRig = true
            } label: {
                Text(verbatim: "Set")
                    .windowFont(13)
            }
            .buttonStyle(.link)
            .frame(width: HardwareGridHeader.action, alignment: .leading)
            Text(verbatim: HardwareSummary.line(
                mode: app.features.launchesRigctld ? draft.rigMode : .connectRunning, host: draft.host, port: draft.rigPort, baud: draft.baud, parity: draft.parity,
                dataBits: draft.dataBits, stopBits: draft.stopBits))
                .windowFont(11, design: .monospaced)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The column captions of the N1MM grid (`HW:96-103`, widths of `HW:68-72`).
private struct HardwareGridHeader: View {
    let language: LanguageModel
    static let port: CGFloat = 150
    static let radio: CGFloat = 180
    /// The port and radio columns shrink to these in a narrow window (the grid never overflows the detail area).
    static let portMin: CGFloat = 70
    static let radioMin: CGFloat = 80
    static let digi: CGFloat = 40
    static let cw: CGFloat = 64
    static let action: CGFloat = 56

    var body: some View {
        HStack(spacing: 8) {
            SettingsCaption("Port")
                .frame(minWidth: Self.portMin, idealWidth: Self.port, maxWidth: Self.port, alignment: .leading)
            SettingsCaption("Radio")
                .frame(minWidth: Self.radioMin, idealWidth: Self.radio, maxWidth: Self.radio, alignment: .leading)
            SettingsCaption("Digi").frame(width: Self.digi, alignment: .leading)
            SettingsCaption("CW/Other").frame(width: Self.cw, alignment: .leading)
            SettingsCaption("Details").frame(width: Self.action, alignment: .leading)
            SettingsCaption(language.tr("Linka / IP")).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// `DisplayCell`: a read-only value of the grid.
private struct HardwareCell: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .windowFont(13, design: .monospaced)
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.6), lineWidth: 1))
    }
}

/// „rigctld v síti": the running `rigctld` daemons found on this Mac (looked for when the tab opens) and, on a
/// click, in the local network; „Připojit" sets row 1 to connect to the chosen one (saved with the settings).
private struct RigctldInstancesGroup: View {
    let app: AppModel
    @Binding var draft: ConfigurerDraft

    static let address: CGFloat = 170
    static let frequency: CGFloat = 110
    static let mode: CGFloat = 70
    static let action: CGFloat = 90

    var body: some View {
        let language: LanguageModel = app.language
        let tools: SettingsToolsModel = app.settingsTools
        SettingsGroup(title: language.tr("rigctld v síti")) {
            SettingsCaption(language.tr(
                "Běžící rigctld na tomto Macu a v lokální síti. Připojit = řádek 1 se připojí k vybrané instanci (režim Připojit k běžícímu); platí po uložení nastavení. Aby byl rigctld vidět z jiného počítače, spusť ho s -T 0.0.0.0."))
            HStack(spacing: 8) {
                SettingsButton(language.tr("Hledat znovu")) { tools.searchRigctld(network: false) }
                    .disabled(tools.rigctldSearch != .idle)
                SettingsButton(language.tr("Prohledat lokální síť")) { tools.searchRigctld(network: true) }
                    .disabled(tools.rigctldSearch != .idle)
                    .help(language.tr("Zkusí porty 4532 a 4534 na ostatních počítačích lokální sítě (jen čtení)"))
                if tools.rigctldSearch != .idle {
                    ProgressView()
                        .controlSize(.small)
                }
                Text(verbatim: tools.rigctldMessage)
                    .windowFont(11)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            if !tools.rigctldInstances.isEmpty {
                header(language)
                ForEach(tools.rigctldInstances) { instance in
                    row(instance, language: language)
                }
            }
        }
    }

    private func header(_ language: LanguageModel) -> some View {
        HStack(spacing: 8) {
            SettingsCaption(language.tr("Adresa")).frame(width: Self.address, alignment: .leading)
            SettingsCaption(language.tr("Rádio")).frame(maxWidth: .infinity, alignment: .leading)
            SettingsCaption(language.tr("Kmitočet")).frame(width: Self.frequency, alignment: .trailing)
            SettingsCaption(language.tr("Mód")).frame(width: Self.mode, alignment: .leading)
            Color.clear.frame(width: Self.action, height: 1)
        }
    }

    private func row(_ instance: RigctldInstance, language: LanguageModel) -> some View {
        let chosen: Bool = draft.rigMode == .connectRunning && RigctldChoice.matches(instance, host: draft.host,
                                                                                     port: draft.rigPort)
        return HStack(spacing: 8) {
            Text(verbatim: instance.id)
                .windowFont(12, design: .monospaced)
                .lineLimit(1)
                .frame(width: Self.address, alignment: .leading)
            Text(verbatim: instance.model ?? "—")
                .windowFont(12)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: RigctldChoice.kHz(instance.freqHz))
                .windowFont(12, design: .monospaced)
                .frame(width: Self.frequency, alignment: .trailing)
            Text(verbatim: instance.mode)
                .windowFont(12, design: .monospaced)
                .lineLimit(1)
                .frame(width: Self.mode, alignment: .leading)
            Group {
                if chosen {
                    Text(verbatim: "✓ " + language.tr("Nastaveno"))
                        .windowFont(12)
                        .foregroundStyle(.secondary)
                } else {
                    SettingsButton(language.tr("Připojit")) {
                        RigctldChoice.apply(instance, to: &draft)
                    }
                }
            }
            .frame(width: Self.action, alignment: .leading)
        }
        .accessibilityElement(children: .contain)
    }
}

/// What „Připojit" does to the draft and how a found daemon is shown.
enum RigctldChoice {
    /// Row 1 connects to the running daemon (Kotlin `CONNECT_RUNNING`) at its host and port.
    static func apply(_ instance: RigctldInstance, to draft: inout ConfigurerDraft) {
        draft.rigMode = .connectRunning
        draft.host = instance.host == "127.0.0.1" ? "localhost" : instance.host
        draft.rigPort = String(instance.port)
    }

    /// The draft already points at this daemon (`localhost` and `127.0.0.1` are the same host).
    static func matches(_ instance: RigctldInstance, host: String, port: String) -> Bool {
        func local(_ text: String) -> Bool { text == "localhost" || text == "127.0.0.1" }
        let trimmed: String = host.trimmingCharacters(in: .whitespaces)
        let sameHost: Bool = trimmed == instance.host || (local(trimmed) && local(instance.host))
        return sameHost && port.trimmingCharacters(in: .whitespaces) == String(instance.port)
    }

    /// `14025.00 kHz`: kHz with two decimals.
    static func kHz(_ freqHz: Int64) -> String {
        String(format: "%.2f kHz", Double(freqHz) / 1000.0)
    }
}

/// „Nožní spínač (footswitch)" (`HW:123-139`).
private struct FootswitchGroup: View {
    let app: AppModel
    @Binding var draft: ConfigurerDraft

    var body: some View {
        let language: LanguageModel = app.language
        SettingsGroup(title: language.tr("Nožní spínač (footswitch)")) {
            SettingsCaption(language.tr(
                "Spínač na USB-RS232 převodníku: propojí RTS→CTS (nebo DTR→DSR / DCD). Akce: PTT drží vysílač po dobu sešlápnutí, ENTER = jako Enter (s ESM pošle zprávu), F1 = CQ."))
            SettingsCaption(language.tr(
                "F2–F4, F11, F12 = jako funkční klávesy, ESC = zastavit vysílání, SWITCH_RADIOS = druhé zadávací okno (SO2V / SO2R, jako \\). PTT spínače hlídá síťový Interlock jako každé vysílání (první vyhrává, zámek pásma)."))
            HStack(alignment: .top, spacing: 8) {
                SettingsField(caption: "Port") {
                    SettingsDropdown(label: ifBlank(app.settingsTools.portLabel(draft.footswitchPort), "—"),
                                     options: app.settingsTools.serialPortsWithNone, language: language) { picked in
                        draft.footswitchPort = picked == "—" ? "" : picked
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                SettingsField(caption: language.tr("Vodič")) {
                    SettingsDropdown(label: draft.footswitchPin, options: ConfigurerCatalogs.footswitchPins,
                                     language: language) { draft.footswitchPin = $0 }
                }
                .frame(width: 110)
                SettingsField(caption: language.tr("Akce")) {
                    SettingsDropdown(label: draft.footswitchAction, options: ConfigurerCatalogs.footswitchActions,
                                     language: language) { draft.footswitchAction = $0 }
                }
                .frame(width: 120)
            }
            MissingPortNote(app: app, port: draft.footswitchPort)
        }
    }
}

/// „Transvertory" (`HW:140-155`).
private struct TransvertersGroup: View {
    let app: AppModel
    @Binding var draft: ConfigurerDraft

    var body: some View {
        let language: LanguageModel = app.language
        SettingsGroup(title: language.tr("Transvertory")) {
            SettingsCaption(language.tr(
                "Rig na mezifrekvenci (IF) + offset = skutečná frekvence. Příklad 2 m přes 10 m: IF 28000–30000 kHz, offset 116000 kHz. Frekvence v IF rozsahu zapnutého transvertoru se v deníku, bandmapě i při ladění přepočítávají."))
            ForEach($draft.transverters) { $row in
                TransverterRow(language: language, row: $row) {
                    draft.transverters.removeAll { $0.id == row.id }
                }
            }
            SettingsButton(language.tr("Přidat transvertor")) {
                let entry = TransverterEntry(name: "2m", ifLowKHz: 28_000, ifHighKHz: 30_000, offsetKHz: 116_000,
                                             enabled: true)
                draft.transverters.append(TransverterDraft(entry))
            }
        }
    }
}

private struct TransverterRow: View {
    let language: LanguageModel
    @Binding var row: TransverterDraft
    let onDelete: () -> Void

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            Toggle(isOn: $row.enabled) { EmptyView() }
                .toggleStyle(.checkbox)
                .labelsHidden()
            SettingsField(caption: language.tr("Název")) {
                SettingsTextField(text: $row.name)
            }
            .frame(maxWidth: .infinity)
            SettingsField(caption: language.tr("IF od (kHz)")) {
                SettingsTextField(text: $row.ifLow, filter: .digits(limit: nil))
            }
            .frame(width: 110)
            SettingsField(caption: language.tr("IF do (kHz)")) {
                SettingsTextField(text: $row.ifHigh, filter: .digits(limit: nil))
            }
            .frame(width: 110)
            SettingsField(caption: "Offset (kHz)") {
                SettingsTextField(text: $row.offset, filter: .digitsAnd(extra: "-"))
            }
            .frame(width: 120)
            SettingsButton(language.tr("Smazat"), borderless: true, action: onDelete)
        }
    }
}

/// „SO2R — rig 2 a kontrolér" (`HW:156-174`), shown in SO2R only.
private struct So2rGroup: View {
    let app: AppModel
    @Binding var draft: ConfigurerDraft

    var body: some View {
        let language: LanguageModel = app.language
        SettingsGroup(title: language.tr("SO2R — rig 2 a kontrolér")) {
            SettingsCaption(language.tr(
                "Rig 2 se připojuje k běžícímu rigctld (spusť druhou instanci, např. rigctld -m <model> -r <port> -t 4534). OTRSP kontrolér (SO2RDuino, YCCC Box, microHAM v OTRSP) přepíná vysílání a sluchátka podle aktivního okna; „\\“ přepne okno, „`“ stereo."))
            HStack(alignment: .top, spacing: 8) {
                SettingsField(caption: language.tr("rigctld rigu 2 (host)")) {
                    SettingsTextField(text: $draft.rig2Host)
                }
                .frame(maxWidth: .infinity)
                SettingsField(caption: "Port") {
                    SettingsTextField(text: $draft.rig2Port, filter: .digits(limit: nil))
                }
                .frame(width: 110)
                SettingsField(caption: language.tr("OTRSP port (sériový)")) {
                    SettingsDropdown(label: ifBlank(app.settingsTools.portLabel(draft.otrspPort), "—"),
                                     options: app.settingsTools.serialPortsWithNone, language: language) { picked in
                        draft.otrspPort = picked == "—" ? "" : picked
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            MissingPortNote(app: app, port: draft.otrspPort)
            SettingsField(caption: language.tr("Protokol SO2R kontroléru")) {
                SettingsDropdown(label: so2rControllerLabel(draft.so2rController, language),
                                 options: So2rSetup.Controller.allCases.map { so2rControllerLabel($0.rawValue, language) },
                                 language: language) { picked in
                    draft.so2rController = So2rSetup.Controller.allCases
                        .first { so2rControllerLabel($0.rawValue, language) == picked }?.rawValue
                        ?? So2rSetup.Controller.otrsp.rawValue
                }
            }
            SettingsCheckbox(label: language.tr("Reverzní CW (CW-R) na rigu 2"), isOn: $draft.rig2ReverseCw)
        }
    }
}

/// N1MM's asterisk on the COM port list: a configured port that cannot be found now gets a warning line.
struct MissingPortNote: View {
    let app: AppModel
    let port: String

    var body: some View {
        if app.settingsTools.portMissing(port) {
            Text(verbatim: app.language.tr(
                "* Nastavený port %s teď není k dispozici (odpojený USB převodník?)", .string(port)))
                .windowFont(11)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The drop-down text of a SO2R controller protocol (`So2rSetup.Controller.rawValue`).
@MainActor private func so2rControllerLabel(_ raw: String, _ language: LanguageModel) -> String {
    raw == So2rSetup.Controller.microham.rawValue ? language.tr("microHAM (MK2R přes USB)") : "OTRSP"
}
