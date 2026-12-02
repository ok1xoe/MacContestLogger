import AppKit
import MCLAppModel
import MCLCore
import SwiftUI

/// „Rozložení oken": the gallery of the saved window layouts (Tools › Restore window layout). Each card shows a
/// schematic preview (the windows' rectangles, `WindowLayoutPreview`), the name, when and in which contest it was
/// saved; a click on the preview enlarges it. A layout can be applied to the current contest, renamed or deleted,
/// and the current layout saved under a new name. Not reopened after a restart (`WindowsModel.notPersisted`).
struct LayoutGalleryWindowView: View {
    let host: AppHost

    static let id: String = AppModel.layoutsWindowId

    @StateObject private var session = WindowSession(id: LayoutGalleryWindowView.id, persistSize: true,
                                                     defaultSize: CGSize(width: 760, height: 520))
    @StateObject private var form = DialogFormState()
    /// The enlarged layout, the one being renamed (with the edited name) and the one asked to be deleted.
    @StateObject private var enlarged = ViewState<String?>(nil)
    @StateObject private var renaming = ViewState<String?>(nil)
    @StateObject private var renameText = ViewState<String>("")
    @StateObject private var deleting = ViewState<String?>(nil)

    private var binder: WindowGeometryBinder { session.binder }

    var body: some View {
        Group {
            if let app = host.model {
                content(app)
                    .navigationTitle(app.language.tr("Rozložení oken"))
                    .onAppear { binder.setStore(app.geometry) }
                    .task { await app.profiles.refreshLayouts() }
                    .background(WindowAccessor { window in
                        binder.isTerminating = { host.isTerminating }
                        binder.onClose = { app.windows.setOpen(Self.id, false) }
                        binder.attach(window)
                    })
                    .sheet(isPresented: present(enlarged)) {
                        if let entry = entry(enlarged.value, app) {
                            LayoutPreviewSheet(app: app, entry: entry, actions: actions(app)) {
                                enlarged.value = nil
                            }
                        }
                    }
                    .sheet(isPresented: present(renaming)) {
                        RenameLayoutSheet(app: app, name: renaming.value ?? "", text: $renameText.value) {
                            renaming.value = nil
                        }
                    }
                    .alert(Text(verbatim: app.language.tr("Smazat rozložení oken „%s“?",
                                                          .string(deleting.value ?? ""))),
                           isPresented: present(deleting)) {
                        Button(app.language.tr("Smazat"), role: .destructive) {
                            guard let name = deleting.value else { return }
                            deleting.value = nil
                            Task { await app.profiles.deleteLayout(name: name) }
                        }
                        Button(app.language.tr("Zrušit"), role: .cancel) { deleting.value = nil }
                    }
            } else {
                Color.clear
            }
        }
        .frame(minWidth: 420, minHeight: 300)
    }

    private func present(_ state: ViewState<String?>) -> Binding<Bool> {
        Binding(get: { state.value != nil }, set: { if !$0 { state.value = nil } })
    }

    private func entry(_ name: String?, _ app: AppModel) -> WindowLayouts.Entry? {
        app.profiles.layouts.first { $0.name == name }
    }

    private func actions(_ app: AppModel) -> LayoutActions {
        LayoutActions(
            apply: { name in Task { await app.applyWindowLayout(name: name) } },
            rename: { name in
                renameText.value = name
                renaming.value = name
            },
            delete: { name in deleting.value = name },
            enlarge: { name in enlarged.value = name })
    }

    private func content(_ app: AppModel) -> some View {
        let language: LanguageModel = app.language
        return VStack(alignment: .leading, spacing: 8) {
            saveRow(app)
                .trailingFontStepper(size: $session.fontSize, language: language)
            Divider()
            if app.profiles.layouts.isEmpty {
                Text(verbatim: language.tr("Žádná uložená rozložení. Ulož aktuální rozložení oken výše."))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                LayoutGrid(app: app, actions: actions(app))
            }
        }
        .padding(8)
        .windowFont(13)
        .environment(\.windowFontSize, session.fontSize)
    }

    /// „Jméno rozložení" and „Uložit aktuální" (the operator's call when the field is blank).
    private func saveRow(_ app: AppModel) -> some View {
        let language: LanguageModel = app.language
        let form: DialogFormState = self.form
        return HStack(alignment: .bottom, spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: language.tr("Jméno rozložení"))
                    .windowFont(11)
                    .foregroundStyle(.secondary)
                TextField(text: $form.text) {
                    Text(verbatim: KotlinStrings.nilIfBlank(app.operating.operatorCall) ?? "MCL")
                }
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 260)
            }
            Button(language.tr("Uložit aktuální")) {
                let name: String = KotlinStrings.nilIfBlank(form.text)
                    ?? KotlinStrings.nilIfBlank(app.operating.operatorCall) ?? "MCL"
                form.text = ""
                Task { await app.saveWindowLayout(name: name) }
            }
            Spacer(minLength: 0)
        }
    }
}

/// What a card or the enlarged preview can do with a layout (by name).
struct LayoutActions {
    let apply: (String) -> Void
    let rename: (String) -> Void
    let delete: (String) -> Void
    let enlarge: (String) -> Void
}

/// The cards, as many per row as fit.
private struct LayoutGrid: View {
    let app: AppModel
    let actions: LayoutActions

    var body: some View {
        WindowFontReader { size in
            let width: CGFloat = WindowFont.size(230, windowSize: size)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: width, maximum: width * 1.6), spacing: 10)],
                          alignment: .leading, spacing: 10) {
                    ForEach(app.profiles.layouts) { entry in
                        LayoutCard(app: app, entry: entry, actions: actions)
                    }
                }
                .padding(2)
            }
        }
    }
}

/// One layout: the preview (a click enlarges it), the name, when and in which contest, the actions.
private struct LayoutCard: View {
    let app: AppModel
    let entry: WindowLayouts.Entry
    let actions: LayoutActions

    var body: some View {
        let language: LanguageModel = app.language
        VStack(alignment: .leading, spacing: 4) {
            Button {
                actions.enlarge(entry.name)
            } label: {
                LayoutThumbnail(layout: entry.layout, language: language, labels: false)
                    .frame(height: 120)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(language.tr("Klikni pro zvětšení"))
            LayoutCaption(app: app, entry: entry)
            HStack(spacing: 6) {
                Button(language.tr("Použít")) { actions.apply(entry.name) }
                    .help(language.tr("Použít rozložení na aktuální závod"))
                Button(language.tr("Přejmenovat…")) { actions.rename(entry.name) }
                Button(language.tr("Smazat…")) { actions.delete(entry.name) }
            }
            .controlSize(.small)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.3), lineWidth: 1))
    }
}

/// The name, „Uloženo …" and „Závod …" of a layout.
private struct LayoutCaption: View {
    let app: AppModel
    let entry: WindowLayouts.Entry

    var body: some View {
        let language: LanguageModel = app.language
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: entry.name)
                .windowFont(13, weight: .semibold)
                .lineLimit(1)
                .truncationMode(.middle)
            Text(verbatim: language.tr("Uloženo: %s", .string(LayoutDates.text(entry.savedAt))))
                .windowFont(11)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(verbatim: language.tr("Závod: %s", .string(entry.layout.contestName ?? "—")))
                .windowFont(11)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }
}

/// The saved time in the local time zone (`2026-11-29 20:51`); „—" when unknown.
@MainActor
enum LayoutDates {
    static func text(_ date: Date?) -> String {
        guard let date else { return "—" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }
}

/// The schematic preview: the windows' rectangles in their places, the main window highlighted; with `labels`,
/// each rectangle carries its window's title.
struct LayoutThumbnail: View {
    let layout: WindowLayout
    let language: LanguageModel
    let labels: Bool

    var body: some View {
        let preview = WindowLayoutPreview(layout)
        GeometryReader { proxy in
            let area: CGSize = Self.fitted(aspect: preview.aspectRatio, in: proxy.size)
            ZStack(alignment: .topLeading) {
                ForEach(Array(preview.items.enumerated()), id: \.offset) { _, item in
                    let main: Bool = item.id == "main"
                    let rect = CGRect(x: item.x * area.width, y: item.y * area.height,
                                      width: item.width * area.width, height: item.height * area.height)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(main ? Color.accentColor.opacity(0.35) : Color(nsColor: .windowBackgroundColor))
                        .overlay(RoundedRectangle(cornerRadius: 2)
                            .stroke(main ? Color.accentColor : Color.secondary, lineWidth: 1))
                        .overlay(alignment: .topLeading) {
                            if labels {
                                Text(verbatim: LayoutWindowTitles.title(item.id, language: language))
                                    .windowFont(10)
                                    .lineLimit(2)
                                    .padding(3)
                            }
                        }
                        .frame(width: max(rect.width, 2), height: max(rect.height, 2))
                        .offset(x: rect.minX, y: rect.minY)
                        .help(LayoutWindowTitles.title(item.id, language: language))
                }
            }
            .frame(width: area.width, height: area.height, alignment: .topLeading)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .background(RoundedRectangle(cornerRadius: 4).fill(Color.secondary.opacity(0.12)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: language.tr("Náhled rozložení: %s", .string(
            WindowLayoutPreview(layout).items.map { LayoutWindowTitles.title($0.id, language: language) }
                .joined(separator: ", ")))))
    }

    /// The largest area of `aspect` (width / height) inside `size`, with a small margin.
    static func fitted(aspect: Double, in size: CGSize) -> CGSize {
        let inner = CGSize(width: max(size.width - 8, 1), height: max(size.height - 8, 1))
        let ratio: CGFloat = CGFloat(aspect > 0 ? aspect : 1)
        if inner.width / inner.height > ratio {
            return CGSize(width: inner.height * ratio, height: inner.height)
        }
        return CGSize(width: inner.width, height: inner.width / ratio)
    }
}

/// The enlarged preview with the window titles and the actions.
private struct LayoutPreviewSheet: View {
    let app: AppModel
    let entry: WindowLayouts.Entry
    let actions: LayoutActions
    let close: () -> Void

    var body: some View {
        let language: LanguageModel = app.language
        VStack(alignment: .leading, spacing: 10) {
            LayoutCaption(app: app, entry: entry)
            LayoutThumbnail(layout: entry.layout, language: language, labels: true)
                .frame(minWidth: 640, idealWidth: 860, minHeight: 360, idealHeight: 480)
            HStack(spacing: 8) {
                Button(language.tr("Použít na aktuální závod")) {
                    actions.apply(entry.name)
                    close()
                }
                .keyboardShortcut(.defaultAction)
                Button(language.tr("Přejmenovat…")) {
                    close()
                    actions.rename(entry.name)
                }
                Button(language.tr("Smazat…")) {
                    close()
                    actions.delete(entry.name)
                }
                Spacer()
                Button(language.tr("Zavřít"), action: close)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(14)
    }
}

/// The new name of a layout.
private struct RenameLayoutSheet: View {
    let app: AppModel
    let name: String
    @Binding var text: String
    let close: () -> Void

    var body: some View {
        let language: LanguageModel = app.language
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: language.tr("Přejmenovat rozložení „%s“", .string(name)))
                .windowFont(13, weight: .semibold)
            TextField(text: $text) {
                Text(verbatim: language.tr("Jméno rozložení"))
            }
            .textFieldStyle(.roundedBorder)
            .frame(minWidth: 300)
            .onSubmit(submit)
            HStack {
                Spacer()
                Button(language.tr("Zrušit"), action: close)
                    .keyboardShortcut(.cancelAction)
                Button(language.tr("Přejmenovat"), action: submit)
                    .keyboardShortcut(.defaultAction)
                    .disabled(KotlinStrings.isBlank(text))
            }
        }
        .padding(14)
    }

    private func submit() {
        let newName: String = text
        guard !KotlinStrings.isBlank(newName) else { return }
        close()
        Task { await app.profiles.renameLayout(name, to: newName) }
    }
}

/// The titles of the windows in a preview (the scene titles); an unknown id (a plugin window, a later window) shows
/// as it is.
@MainActor
enum LayoutWindowTitles {
    static let keys: [String: String] = [
        "log": "Přehled spojení", "defeditor": "Editor definic závodů", "profiles": "Profily nastavení",
        "catLog": "CAT log", "rotator": "Rotátor", "keyboards": "Dvě klávesnice", "cwkeyboard": "CW z klávesnice",
        "cwreader": "CW Reader", "cwreader2": "CW Reader 2", "digitalinterface": "Digitální rozhraní",
        "digitalinterface2": "Digitální rozhraní 2", "waterfall": "Vodopád", "waterfall2": "Vodopád 2",
        "dxCluster": "DX Cluster", "bandmap": "Bandmapa", "availMult": "Dostupné multiplikátory",
        "availMult2": "Dostupné multiplikátory 2", "blacklist": "Blacklist", "netstatus": "Stav sítě",
        "chat": "Chat", "partner": "Partner", "wsjtxdecodes": "WSJT-X dekódy", "hamqthLog": "HamQTH log",
        "rate": "Info", "goals": "Cíle závodu", "goals-from-log": "Cíle z dřívějšího deníku",
        "statistics": "Statistiky", "score": "Skóre", "dupesheet": "Dupesheet VFO A", "dupesheet2": "Dupesheet VFO B",
        "check": "Check", "skeds": "Skedy", "qtc": "QTC", "simulator": "Simulátor pileupu",
        "bandnotes": "Poznámky k pásmům", "movemults": "Přesun násobičů", "propagation": "Předpověď šíření",
        "worldmap": "Mapa", "worldmap-dxcc": "Mapa", "gridmap": "Mapa lokátorových čtverců",
        "entry-vfob": "Zadávací okno — VFO B", "layouts": "Rozložení oken", "calendar": "Kalendář závodů",
    ]

    static func title(_ id: String, language: LanguageModel) -> String {
        if id == "main" {
            return "MacContestLogger"
        }
        if id.hasPrefix("mult:") {
            return MultGridLayout.title(kind: String(id.dropFirst("mult:".count)), translate: language.translator)
        }
        guard let key = keys[id] else { return id }
        return language.tr(key)
    }
}
