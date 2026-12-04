import AppKit
import MCLAppModel
import MCLContestCalendar
import MCLCore
import SwiftUI

/// The contest calendar (`calendar` 900×560, Contest → „Kalendář závodů…"): the contests ahead by UTC start with
/// band, mode, text and days-ahead filters on the left, the chosen contest on the right (dates in UTC and local time,
/// organiser, rules link, the sources it came from, „Vytvořit závod"), the alerts of changed followed contests above,
/// and the check switch and „Zkontrolovat nyní" in the top bar beside the font stepper.
struct ContestCalendarWindowView: View {
    static let id = "calendar"

    let host: AppHost

    var body: some View {
        ToolWindowShell(host: host, id: Self.id, title: { $0.language.tr("Kalendář závodů") },
                        size: CGSize(width: 900, height: 560), minSize: CGSize(width: 640, height: 360),
                        appeared: { app in
                            let calendar: ContestCalendarModel = app.contestCalendar
                            Task { await calendar.load() }
                        },
                        leading: { app in CalendarTopBar(model: app.contestCalendar, language: app.language) },
                        content: { app, _ in
                            CalendarContent(model: app.contestCalendar, language: app.language)
                                .modifier(DefinitionUpdateWindowOpener(dataTools: app.dataTools))
                        })
    }
}

/// The check switch, the manual check and the state of the last check.
private struct CalendarTopBar: View {
    let model: ContestCalendarModel
    let language: LanguageModel

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Toggle(isOn: Binding(get: { model.checksCalendar }, set: { model.checksCalendar = $0 })) {
                Text(verbatim: language.tr("Kontrolovat kalendář závodů")).windowFont(12)
            }
            .toggleStyle(.checkbox)
            .accessibilityIdentifier("calendar.check")
            Button {
                model.refresh()
            } label: {
                Text(verbatim: language.tr("Zkontrolovat nyní")).windowFont(12)
            }
            .disabled(model.refreshing)
            .accessibilityIdentifier("calendar.refresh")
            if model.refreshing {
                ProgressView().controlSize(.small)
            }
            Text(verbatim: stateLine)
                .windowFont(11)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
        }
        .padding(.trailing, 8)
    }

    private var stateLine: String {
        if model.networkDisabled {
            return language.tr("Síť je vypnutá (MCL_INERT_NETWORK)")
        }
        if let result = model.result {
            return result.text(language.translator)
        }
        if let checked = model.checkedAt {
            return language.tr("Naposledy zkontrolováno: %s",
                               .string(CalendarListing.text(checked, timeZone: .current)))
        }
        return ""
    }
}

/// The alerts, the filters, the list and the detail.
private struct CalendarContent: View {
    let model: ContestCalendarModel
    let language: LanguageModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !model.alerts.isEmpty {
                CalendarAlerts(model: model, language: language)
            }
            CalendarFilters(model: model, language: language)
            Divider()
            HStack(alignment: .top, spacing: 0) {
                CalendarList(model: model, language: language)
                    .frame(minWidth: 280, idealWidth: 380, maxWidth: 460)
                Divider()
                CalendarDetail(model: model, language: language)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }
}

/// The non-modal notices of changed followed contests (dismissed one by one), with the definition update when the
/// rules of one changed.
private struct CalendarAlerts: View {
    let model: ContestCalendarModel
    let language: LanguageModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(model.alerts) { alert in
                HStack(alignment: .center, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .accessibilityHidden(true)
                    Button {
                        model.selectedId = alert.eventId
                    } label: {
                        Text(verbatim: ContestCalendarModel.alertText(alert).text(language.translator))
                            .windowFont(12)
                            .multilineTextAlignment(.leading)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("calendar.alert.\(alert.eventId)")
                    Spacer(minLength: 0)
                    IconButton(symbol: "xmark", label: language.tr("Skrýt upozornění"),
                               size: CGSize(width: 22, height: 22)) {
                        model.dismiss(alert)
                    }
                    .buttonStyle(.plain)
                }
            }
            if model.offersUpdateForRules {
                HStack(spacing: 6) {
                    Text(verbatim: language.tr("Pravidla se změnila — může být k dispozici novější definice závodu."))
                        .windowFont(11)
                        .foregroundStyle(.secondary)
                    Button {
                        model.updateDefinitions()
                    } label: {
                        Text(verbatim: language.tr("Aktualizovat definice z internetu")).windowFont(11)
                    }
                    .accessibilityIdentifier("calendar.updateDefinitions")
                }
            }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.orange.opacity(0.12)))
        .accessibilityElement(children: .contain)
    }
}

/// Band, mode, days ahead and the search.
private struct CalendarFilters: View {
    let model: ContestCalendarModel
    let language: LanguageModel

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            ToolField(label: language.tr("Pásmo")) {
                Picker(selection: Binding(get: { model.filter.band ?? "" },
                                          set: { model.filter.band = $0.isEmpty ? nil : $0 })) {
                    Text(verbatim: language.tr("Všechna pásma")).tag("")
                    ForEach(model.bandChoices, id: \.self) { band in
                        Text(verbatim: band).tag(band)
                    }
                } label: {
                    EmptyView()
                }
                .labelsHidden()
                .frame(width: 140)
                .accessibilityIdentifier("calendar.band")
            }
            ToolField(label: language.tr("Mód")) {
                Picker(selection: Binding(get: { model.filter.mode ?? "" },
                                          set: { model.filter.mode = $0.isEmpty ? nil : $0 })) {
                    Text(verbatim: language.tr("Všechny módy")).tag("")
                    ForEach(model.modeChoices, id: \.self) { mode in
                        Text(verbatim: mode).tag(mode)
                    }
                } label: {
                    EmptyView()
                }
                .labelsHidden()
                .frame(width: 130)
                .accessibilityIdentifier("calendar.mode")
            }
            ToolField(label: language.tr("Období")) {
                Picker(selection: Binding(get: { model.filter.days }, set: { model.filter.days = $0 })) {
                    ForEach(CalendarFilter.dayChoices, id: \.self) { days in
                        Text(verbatim: days == 0 ? language.tr("Vše") : language.tr("Příštích %s dní", .int(days)))
                            .tag(days)
                    }
                } label: {
                    EmptyView()
                }
                .labelsHidden()
                .frame(width: 150)
                .accessibilityIdentifier("calendar.days")
            }
            ToolField(label: language.tr("Hledat")) {
                TextField("", text: Binding(get: { model.filter.search }, set: { model.filter.search = $0 }))
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel(language.tr("Hledat"))
                    .accessibilityIdentifier("calendar.search")
            }
        }
        .windowFont(12)
    }
}

/// The contests ahead, by UTC start.
private struct CalendarList: View {
    let model: ContestCalendarModel
    let language: LanguageModel

    var body: some View {
        let events: [ContestEvent] = model.visibleEvents
        Group {
            if events.isEmpty {
                Text(verbatim: emptyText)
                    .windowFont(12)
                    .foregroundStyle(.secondary)
                    .padding(8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                List(selection: Binding(get: { model.selectedId }, set: { model.selectedId = $0 })) {
                    ForEach(events) { event in
                        CalendarRow(event: event)
                            .tag(event.id)
                    }
                }
                .listStyle(.plain)
                .accessibilityIdentifier("calendar.list")
            }
        }
    }

    private var emptyText: String {
        guard let calendar = model.calendar, !calendar.events.isEmpty else {
            return language.tr("Kalendář závodů zatím není k dispozici.")
        }
        return language.tr("Filtru neodpovídá žádný závod.")
    }
}

/// One contest: its UTC start, name, bands and modes.
private struct CalendarRow: View {
    let event: ContestEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: event.name)
                .windowFont(13, weight: .semibold)
                .lineLimit(1)
            Text(verbatim: summary)
                .windowFont(11, design: .monospaced)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var summary: String {
        let utc: TimeZone = TimeZone(identifier: "UTC") ?? .gmt
        var parts: [String] = []
        if let start = event.start {
            parts.append(CalendarListing.text(start, timeZone: utc) + "Z")
        }
        if !event.modes.isEmpty {
            parts.append(event.modes.joined(separator: " "))
        }
        if !event.bands.isEmpty {
            parts.append(event.bands.joined(separator: " "))
        }
        return parts.joined(separator: "  ")
    }
}

/// The chosen contest.
private struct CalendarDetail: View {
    let model: ContestCalendarModel
    let language: LanguageModel

    var body: some View {
        if let event = model.selectedEvent {
            ScrollView {
                details(event)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        } else {
            Text(verbatim: language.tr("Vyberte závod v seznamu."))
                .windowFont(12)
                .foregroundStyle(.secondary)
                .padding(10)
        }
    }

    private func details(_ event: ContestEvent) -> some View {
        let utc: TimeZone = TimeZone(identifier: "UTC") ?? .gmt
        return VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: event.name)
                .windowFont(16, weight: .bold)
                .textSelection(.enabled)
            group(language.tr("Termín (UTC)"), CalendarListing.periods(event, timeZone: utc))
            group(language.tr("Termín (místní čas, %s)", .string(TimeZone.current.identifier)),
                  CalendarListing.periods(event, timeZone: .current))
            if let organiser = event.organiser {
                line(language.tr("Pořadatel: %s", .string(organiser)))
            }
            if let sponsor = event.sponsor {
                line(language.tr("Sponzor: %s", .string(sponsor)))
            }
            if let text = event.recurrence?.text {
                line(language.tr("Opakování: %s", .string(text)))
            }
            if !event.bands.isEmpty {
                line(language.tr("Pásma: %s", .string(event.bands.joined(separator: ", "))))
            }
            if !event.modes.isEmpty {
                line(language.tr("Druhy provozu: %s", .string(event.modes.joined(separator: ", "))))
            }
            if let exchange = event.exchange {
                line(language.tr("Výměna: %s", .string(exchange)))
            }
            if let multipliers = event.multipliers {
                line(language.tr("Násobiče: %s", .string(multipliers)))
            }
            if let version = event.rules?.version {
                line(language.tr("Verze pravidel: %s", .string(version)))
            }
            let sources: [String] = model.attributions(event)
            if !sources.isEmpty {
                line(language.tr("Zdroj: %s", .string(sources.joined(separator: ", "))))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("calendar.attribution")
            }
            actions(event)
        }
    }

    private func actions(_ event: ContestEvent) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.needsDefinition(event) {
                missingDefinition(event)
            }
            actionButtons(event)
        }
        .padding(.top, 4)
    }

    /// The contest has no definition: what the rules correspond to, and the editor to define it.
    private func missingDefinition(_ event: ContestEvent) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: missingText(event))
                .windowFont(12)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("calendar.noDefinition")
            Button {
                model.openDefinitionEditor(event)
            } label: {
                Text(verbatim: language.tr("Otevřít definici závodu")).windowFont(12)
            }
            .help(language.tr("Otevře editor definic s novou definicí tohoto závodu; po uložení půjde závod vytvořit."))
            .accessibilityIdentifier("calendar.defineContest")
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.12)))
        .accessibilityElement(children: .contain)
    }

    private func missingText(_ event: ContestEvent) -> String {
        if let template = model.templateName(event) {
            return language.tr("Pro tento závod zatím nemáme definici. Podle pravidel odpovídá typu: %s.",
                               .string(template))
        }
        return language.tr("Pro tento závod zatím nemáme definici. Můžete ji vytvořit v editoru definic.")
    }

    private func actionButtons(_ event: ContestEvent) -> some View {
        HStack(spacing: 8) {
            if CalendarListing.rulesUrl(event) != nil {
                Button {
                    model.openRules(event)
                } label: {
                    Text(verbatim: language.tr("Otevřít pravidla")).windowFont(12)
                }
                .accessibilityIdentifier("calendar.rules")
            }
            let canCreate: Bool = model.canCreateContest(event)
            Button {
                model.createContest(event)
            } label: {
                Text(verbatim: language.tr("Vytvořit závod")).windowFont(12)
            }
            .disabled(!canCreate)
            .help(canCreate ? "" : language.tr("Program pro tento závod nemá definici."))
            .accessibilityIdentifier("calendar.create")
            if model.viewableDefinitionId(event) != nil {
                Button {
                    model.viewDefinition(event)
                } label: {
                    Text(verbatim: language.tr("Zobrazit / upravit definici")).windowFont(12)
                }
                .help(language.tr("Otevře editor definic s definicí tohoto závodu."))
                .accessibilityIdentifier("calendar.viewDefinition")
            }
            if model.offersDefinitionUpdate(event) {
                Button {
                    model.updateDefinition(for: event)
                } label: {
                    Text(verbatim: language.tr("Aktualizovat definice z internetu")).windowFont(12)
                }
                .accessibilityIdentifier("calendar.detailUpdateDefinitions")
            }
        }
    }

    private func group(_ title: String, _ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: title)
                .windowFont(11)
                .foregroundStyle(.secondary)
            ForEach(Array(lines.enumerated()), id: \.offset) { _, text in
                Text(verbatim: text)
                    .windowFont(12, design: .monospaced)
                    .textSelection(.enabled)
            }
        }
    }

    private func line(_ text: String) -> some View {
        Text(verbatim: text)
            .windowFont(12)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }
}
