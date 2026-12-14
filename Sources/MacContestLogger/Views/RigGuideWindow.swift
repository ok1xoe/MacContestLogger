import AppKit
import MCLAppModel
import MCLCore
import SwiftUI

/// „Průvodce nastavením rádia" (MCL-149): 1. the radio (hamlib's list with a search; its serial line comes from hamlib,
/// MCL-145), 2. the serial port — or a rigctld that runs already —, 3. „Uložit a připojit" and the connection test
/// (MCL-147). It opens once at start while no rig is set up and from Settings → Hardware. Not reopened after a
/// restart (`WindowsModel.notPersisted`).
struct RigGuideWindowView: View {
    let host: AppHost

    /// `AppModel.rigGuideWindowId` (written out: the window registry test looks for the literal id).
    static let id: String = "rigGuide"

    @StateObject private var session = WindowSession(id: RigGuideWindowView.id, persistSize: true,
                                                     defaultSize: CGSize(width: 620, height: 640))
    @StateObject private var query = ViewState<String>("")
    @StateObject private var picked = ViewState<HamlibRigModel?>(nil)
    @StateObject private var device = ViewState<String>("")
    @StateObject private var line = ViewState<HamlibRigCaps.SerialLine?>(nil)
    @StateObject private var running = ViewState<Bool>(false)
    @StateObject private var host_ = ViewState<String>("localhost")
    @StateObject private var port = ViewState<String>("4532")
    @StateObject private var applied = ViewState<Bool>(false)

    private var binder: WindowGeometryBinder { session.binder }

    var body: some View {
        Group {
            if let app = host.model {
                content(app)
                    .navigationTitle(app.language.tr("Průvodce nastavením rádia"))
                    .onAppear {
                        binder.setStore(app.geometry)
                        app.settingsTools.openRigSheet()
                    }
                    .background(WindowAccessor { window in
                        binder.isTerminating = { host.isTerminating }
                        binder.onClose = { app.windows.setOpen(Self.id, false) }
                        binder.attach(window)
                    })
            } else {
                Color.clear
            }
        }
        .frame(minWidth: 480, minHeight: 480)
    }

    private func content(_ app: AppModel) -> some View {
        let language: LanguageModel = app.language
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(verbatim: app.features.launchesRigctld
                    ? language.tr("Tři kroky k připojenému rádiu: vyber rádio, port a ověř spojení. Vše jde později změnit v Nastavení → Hardware.")
                    : language.tr("Připoj se k běžícímu rigctld a ověř spojení. Vše jde později změnit v Nastavení → Hardware."))
                    .windowFont(12)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .trailingFontStepper(size: $session.fontSize, language: language)
                if app.features.launchesRigctld {
                    radioStep(app)
                    portStep(app)
                } else {
                    runningStep(app)
                }
                connectStep(app)
            }
            .padding(12)
        }
        .windowFont(13)
        .environment(\.windowFontSize, session.fontSize)
    }

    private func stepTitle(_ number: Int, _ text: String) -> some View {
        Text(verbatim: String(number) + ". " + text)
            .windowFont(15, weight: .semibold)
    }

    // MARK: - 1. the radio

    private func radioStep(_ app: AppModel) -> some View {
        let language: LanguageModel = app.language
        let tools: SettingsToolsModel = app.settingsTools
        let models: [HamlibRigModel] = tools.filtered(manufacturer: nil, query: query.value)
        return VStack(alignment: .leading, spacing: 6) {
            stepTitle(1, language.tr("Rádio"))
            TextField(text: $query.value) {
                Text(verbatim: language.tr("Hledat model (např. IC-7300, FT-991, TS-590)"))
            }
            .textFieldStyle(.roundedBorder)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(models.prefix(300).enumerated()), id: \.offset) { _, model in
                        let selected: Bool = picked.value?.number == model.number
                        Text(verbatim: model.description)
                            .windowFont(13, design: .monospaced)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(selected ? AnyShapeStyle(.tint.opacity(0.25)) : AnyShapeStyle(Color.clear))
                            .contentShape(Rectangle())
                            .onTapGesture { pick(model, app) }
                            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                    }
                }
            }
            .frame(height: 140)
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.35), lineWidth: 1))
            if tools.rigModels.isEmpty {
                Text(verbatim: language.tr("Načítám seznam rádií z Hamlibu…"))
                    .windowFont(12)
                    .foregroundStyle(.secondary)
            } else if let model = picked.value {
                Text(verbatim: language.tr("Vybráno: %s", .string(model.description)))
                    .windowFont(12, weight: .medium)
                if let line = line.value {
                    Text(verbatim: language.tr("Linka podle Hamlibu: %s Bd, %s", .string(String(line.minBaud) + "–"
                        + String(line.maxBaud)), .string(line.frame)))
                        .windowFont(12)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func pick(_ model: HamlibRigModel, _ app: AppModel) {
        picked.value = model
        line.value = nil
        applied.value = false
        Task {
            let found: HamlibRigCaps.SerialLine? = await app.settingsTools.serialLine(model: model.number)
            if picked.value?.number == model.number {
                line.value = found
            }
        }
    }

    // MARK: - 2. the port

    private func portStep(_ app: AppModel) -> some View {
        let language: LanguageModel = app.language
        let tools: SettingsToolsModel = app.settingsTools
        return VStack(alignment: .leading, spacing: 6) {
            stepTitle(2, language.tr("Připojení"))
            SettingsRadio(label: language.tr("Rádio na sériovém portu (rigctld spouští aplikace)"),
                          selected: !running.value) { running.value = false }
            if !running.value {
                SettingsDropdown(label: device.value.isEmpty ? language.tr("— vyber port —")
                                    : tools.portLabel(device.value),
                                 options: tools.serialPorts, language: language) { device.value = $0 }
                    .frame(maxWidth: 360, alignment: .leading)
                if tools.serialPortsListed && tools.serialPorts.isEmpty {
                    Text(verbatim: language.tr("Žádný sériový port nenalezen — připoj rádio (USB kabel), případně nainstaluj ovladač převodníku."))
                        .windowFont(12)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            SettingsRadio(label: language.tr("Připojit k běžícímu rigctld"), selected: running.value) {
                running.value = true
            }
            if running.value {
                HStack(spacing: 8) {
                    SettingsField(caption: "Host") { SettingsTextField(text: $host_.value) }
                        .frame(maxWidth: 220)
                    SettingsField(caption: "Port") { SettingsTextField(text: $port.value, filter: .digits(limit: 5)) }
                        .frame(width: 90)
                }
            }
        }
    }

    // MARK: - a running rigctld only (App Store build)

    private func runningStep(_ app: AppModel) -> some View {
        let language: LanguageModel = app.language
        return VStack(alignment: .leading, spacing: 6) {
            RunningRigctldNote(language: language)
            HStack(spacing: 8) {
                SettingsField(caption: "Host") { SettingsTextField(text: $host_.value) }
                    .frame(maxWidth: 220)
                SettingsField(caption: "Port") { SettingsTextField(text: $port.value, filter: .digits(limit: 5)) }
                    .frame(width: 90)
            }
        }
    }

    // MARK: - 3. save, connect, test

    private func connectStep(_ app: AppModel) -> some View {
        let language: LanguageModel = app.language
        let ready: Bool = app.features.launchesRigctld
            ? picked.value != nil && (running.value ? Int(port.value) != nil : !device.value.isEmpty)
            : Int(port.value) != nil
        return VStack(alignment: .leading, spacing: 6) {
            stepTitle(app.features.launchesRigctld ? 3 : 1, language.tr("Uložit, připojit a ověřit"))
            HStack(spacing: 8) {
                Button(language.tr("Uložit a připojit")) {
                    if !app.features.launchesRigctld {
                        app.applyRunningRigctld(host: KotlinStrings.nilIfBlank(host_.value) ?? "localhost",
                                                port: Int(port.value) ?? 4532)
                        applied.value = true
                        return
                    }
                    guard let model = picked.value else { return }
                    let runningAt: (host: String, port: Int)? = running.value
                        ? (KotlinStrings.nilIfBlank(host_.value) ?? "localhost", Int(port.value) ?? 4532) : nil
                    app.applyRigGuide(model: model, device: device.value, line: line.value, runningAt: runningAt)
                    applied.value = true
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!ready)
                if applied.value {
                    Text(verbatim: language.tr("Uloženo. Až se CAT připojí, ověř spojení testem."))
                        .windowFont(12)
                        .foregroundStyle(.secondary)
                }
            }
            CatConnectionTestView(app: app)
        }
    }
}
