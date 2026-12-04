import Foundation
import MCLContestCalendar
import MCLCore
import Observation

/// The contest calendar (`docs/contest-server.md`, window `calendar`): the published `calendar/calendar.json` next to
/// the contest definitions, downloaded with `If-None-Match` at most once a day at start (when „Kontrolovat kalendář
/// závodů" is on, the default) or when the user asks, and kept in the data directory (`ContestCalendarStore`), so the
/// window works offline with the last good copy.
///
/// - A missing file (HTTP 404) is an empty calendar, not an error: the calendar is not published yet.
/// - A body that cannot be read, another status or a transfer error keeps the copy that was there.
/// - Without a transport (`MCL_INERT_NETWORK`, tests) nothing is downloaded; the stored copy is still shown.
/// - A refresh compares the stored and the new calendar (`CalendarChanges`): a changed date or rules of a contest the
///   user has open or has a log for becomes an alert (window, status line and the Info window's messages); a rules
///   change offers the definition update.
///
/// File work runs on `BlockingQueue`, the download is awaited off the main actor: nothing blocks the UI.
@Observable @MainActor
public final class ContestCalendarModel {

    /// The window id (`config.openWindows`).
    public static let windowId = "calendar"
    /// The published calendar: `calendar/calendar.json` under the definitions' `contest-data/` on `main`.
    public static let defaultURL: URL = DefinitionUpdater.defaultBase.appendingPathComponent("calendar/calendar.json")
    /// How long the start-up check waits after the last answer of the server.
    public static let checkInterval: TimeInterval = 86_400

    /// The calendar shown (`nil` until the stored copy is read, or when there is none).
    public private(set) var calendar: ContestCalendar?
    /// A download is running.
    public private(set) var refreshing: Bool = false
    /// The result of the last refresh in this session.
    public private(set) var result: ContestMessage?
    /// When the server last answered.
    public private(set) var checkedAt: Date?
    /// Changes of followed contests found by the refreshes of this session, newest first; dismissed one by one.
    public private(set) var alerts: [CalendarAlert] = []
    /// The window's filters.
    public var filter = CalendarFilter()
    /// The event shown in the detail.
    public var selectedId: String?

    /// The contest definitions the app has (the „Vytvořit závod" button needs one).
    @ObservationIgnored public var knownDefinitions: @MainActor () -> Set<String> = { [] }
    /// The definitions of the open contest and of the contests in the log (the alerts follow them).
    @ObservationIgnored public var followedDefinitions: @MainActor () async -> Set<String> = { [] }
    /// Opens the new-contest window for a definition and the event's start and end (wired by the app model).
    @ObservationIgnored public var onCreateContest: @MainActor (_ definitionId: String, _ start: Date?, _ end: Date?)
        -> Void = { _, _, _ in }
    /// The display names of the definitions the app has, by id (the template hint of an event without a definition).
    @ObservationIgnored public var definitionNames: @MainActor () -> [String: String] = { [:] }
    /// Opens the definition editor with a new definition for an event that has none (wired by the app model); the
    /// editor calls `linkDefinition` when the user saves it.
    @ObservationIgnored public var onOpenDefinitionEditor: @MainActor (_ request: CalendarDefinitionRequest) -> Void =
        { _ in }
    /// Opens the definition editor with an existing definition (its id) loaded (wired by the app model).
    @ObservationIgnored public var onViewDefinition: @MainActor (_ id: String) -> Void = { _ in }
    /// Runs the definition update (wired by the app model to Tools → „Aktualizovat definice z internetu").
    @ObservationIgnored public var onUpdateDefinitions: @MainActor () -> Void = {}
    /// Runs the definition update of one contest (the definition id): only its file and the files it needs.
    @ObservationIgnored public var onUpdateDefinition: @MainActor (String) -> Void = { _ in }
    /// Opens a URL in the browser.
    @ObservationIgnored public var openUrl: @MainActor (String) -> Void = { _ in }

    @ObservationIgnored private let config: ConfigModel
    @ObservationIgnored private let status: StatusModel
    @ObservationIgnored private let language: LanguageModel
    @ObservationIgnored private let messages: MessagesModel
    @ObservationIgnored private let store: ContestCalendarStore
    @ObservationIgnored private let transport: (any CalendarTransport)?
    @ObservationIgnored private let url: URL
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private var loaded = false
    @ObservationIgnored private var task: Task<Void, Never>?

    public init(config: ConfigModel, status: StatusModel, language: LanguageModel, messages: MessagesModel, dataDir: URL,
                transport: (any CalendarTransport)?, url: URL = ContestCalendarModel.defaultURL,
                now: @escaping @Sendable () -> Date = Date.init) {
        self.config = config
        self.status = status
        self.language = language
        self.messages = messages
        self.store = ContestCalendarStore(dataDir: dataDir)
        self.transport = transport
        self.url = url
        self.now = now
    }

    // MARK: - settings

    /// „Kontrolovat kalendář závodů" (on by default): the daily check at start.
    public var checksCalendar: Bool {
        get { config.config.checkContestCalendar }
        set {
            config.config.checkContestCalendar = newValue
            config.save(failureKey: "Uložení nastavení selhalo (%s)")
        }
    }

    /// No transport: `MCL_INERT_NETWORK` (the window says so instead of downloading).
    public var networkDisabled: Bool {
        transport == nil
    }

    // MARK: - loading and refreshing

    /// Reads the stored copy once (off the main thread).
    public func load() async {
        guard !loaded else { return }
        loaded = true
        let store: ContestCalendarStore = self.store
        let stored: (calendar: ContestCalendar?, state: ContestCalendarStore.State)? = try? await BlockingQueue.run {
            (store.loadCalendar(), store.loadState())
        }
        if calendar == nil {
            calendar = stored?.calendar
        }
        if checkedAt == nil {
            checkedAt = stored?.state.checkedAt
        }
    }

    /// At start: the stored copy, then a download when the check is on, the network is there and the server was not
    /// asked in the last day.
    public func startIfEnabled() {
        track { model in
            await model.load()
            guard model.checksCalendar, model.transport != nil else { return }
            if let last = model.checkedAt, model.now().timeIntervalSince(last) < Self.checkInterval,
               last <= model.now() {
                return
            }
            await model.download(manual: false)
        }
    }

    /// The window's „Zkontrolovat nyní": always asks the server (an ETag still saves the body).
    public func refresh() {
        guard transport != nil else {
            result = ContestMessage("Síť je vypnutá (MCL_INERT_NETWORK)")
            status.show("Síť je vypnutá (MCL_INERT_NETWORK)")
            return
        }
        guard !refreshing else { return }
        track { model in
            await model.load()
            await model.download(manual: true)
        }
    }

    private func download(manual: Bool) async {
        guard let transport, !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        if manual {
            status.show("Stahuji kalendář závodů…")
        }
        let store: ContestCalendarStore = self.store
        let state: ContestCalendarStore.State = (try? await BlockingQueue.run { store.loadState() })
            ?? ContestCalendarStore.State()
        // An ETag without the copy it belongs to would only bring a 304 with nothing to show.
        let etag: String? = calendar == nil ? nil : state.etag
        let target: URL = url
        let response: CalendarResponse
        do {
            response = try await transport.fetch(target, ifNoneMatch: etag)
        } catch {
            finish(ContestMessage("Kalendář závodů nelze stáhnout: %s (zůstává dosavadní kalendář)",
                                parts: [.message(.runtime(ErrorText.message(error)))]), manual: manual)
            return
        }
        let answered: Date = now()
        switch response.status {
        case 200:
            await accept(response, state: state, answered: answered, manual: manual)
        case 304:
            checkedAt = answered
            var next: ContestCalendarStore.State = state
            next.checkedAt = answered
            let saved: ContestCalendarStore.State = next
            _ = try? await BlockingQueue.run { try store.saveState(saved) }
            finish(ContestMessage("Kalendář závodů je beze změny"), manual: manual)
        case 404:
            checkedAt = answered
            calendar = ContestCalendar(sources: [], events: [])
            _ = try? await BlockingQueue.run { try store.removeCalendar(checkedAt: answered) }
            finish(ContestMessage("Kalendář závodů zatím není zveřejněn"), manual: manual)
        default:
            finish(ContestMessage("Kalendář závodů nelze stáhnout: %s (zůstává dosavadní kalendář)",
                                parts: [.message(.verbatim("HTTP " + String(response.status)))]), manual: manual)
        }
    }

    /// A 200: read, compared with the stored copy, stored with its ETag; an unreadable body keeps the stored copy.
    private func accept(_ response: CalendarResponse, state: ContestCalendarStore.State, answered: Date,
                        manual: Bool) async {
        let fresh: ContestCalendar
        do {
            fresh = try ContestCalendar.decode(response.data)
        } catch {
            finish(ContestMessage("Kalendář závodů nelze načíst: %s (zůstává dosavadní kalendář)",
                                parts: [.message(.verbatim(String(describing: error)))]), manual: manual)
            return
        }
        let store: ContestCalendarStore = self.store
        let data: Data = response.data
        let next = ContestCalendarStore.State(etag: response.etag, checkedAt: answered)
        do {
            try await BlockingQueue.run { try store.save(calendar: data, state: next) }
        } catch {
            finish(ContestMessage("Kalendář závodů nelze uložit: %s",
                                parts: [.message(.runtime(ErrorText.message(error)))]), manual: manual)
            // The download itself is good: show it for this session.
        }
        let previous: ContestCalendar? = calendar
        calendar = fresh
        checkedAt = answered
        var found: [CalendarAlert] = []
        if let previous, !previous.events.isEmpty {
            let changes: CalendarChanges = CalendarChanges.between(previous, fresh)
            let followed: Set<String> = await followedDefinitions()
            found = CalendarListing.alerts(changes, new: fresh, followed: followed, now: answered)
        }
        finish(ContestMessage("Kalendář závodů aktualizován: %s závodů", .int(fresh.events.count)), manual: manual)
        // After the result, so the alert has the last word in the status line.
        report(found)
    }

    /// New alerts replace older ones of the same event; the status line and the Info window's messages say so.
    private func report(_ found: [CalendarAlert]) {
        guard !found.isEmpty else { return }
        let ids: Set<String> = Set(found.map(\.eventId))
        alerts = found + alerts.filter { !ids.contains($0.eventId) }
        let translator: Translator = language.translator
        let at: Date = now()
        messages.add(found.map { alert in
            Self.alertText(alert).text(translator)
        }, at: at)
        status.show("Kalendář závodů: změny u sledovaných závodů: %s", .int(found.count))
    }

    /// The line of an alert in the window and the messages.
    public static func alertText(_ alert: CalendarAlert) -> ContestMessage {
        if alert.datesChanged && alert.rulesChanged {
            return ContestMessage("Kalendář závodů: %s — změnil se termín i pravidla", .string(alert.name))
        }
        if alert.datesChanged {
            return ContestMessage("Kalendář závodů: %s — změnil se termín", .string(alert.name))
        }
        return ContestMessage("Kalendář závodů: %s — změnila se pravidla", .string(alert.name))
    }

    private func finish(_ message: ContestMessage, manual: Bool) {
        result = message
        if manual {
            status.show(message)
        }
    }

    // MARK: - the window

    /// The events the window lists.
    public var visibleEvents: [ContestEvent] {
        CalendarListing.events(calendar, filter: filter, now: now())
    }

    public var bandChoices: [String] {
        CalendarListing.bands(calendar)
    }

    public var modeChoices: [String] {
        CalendarListing.modes(calendar)
    }

    /// The event of the detail (it may be filtered out of the list and still be shown).
    public var selectedEvent: ContestEvent? {
        guard let selectedId else { return nil }
        return calendar?.events.first { $0.id == selectedId }
    }

    public func attributions(_ event: ContestEvent) -> [String] {
        CalendarListing.attributions(event, in: calendar)
    }

    /// The definition the event is logged with: the published `definitionId` when the app has it, else the one the
    /// user defined from the calendar (`config.calendarDefinitionLinks`) when the app has that.
    public func definitionId(_ event: ContestEvent) -> String? {
        let known: Set<String> = knownDefinitions()
        if let id = event.definitionId {
            return known.contains(id) ? id : nil
        }
        if let id = localLink(event), known.contains(id) {
            return id
        }
        return nil
    }

    /// The id the user linked to the event's name, whether or not the definition is still there.
    func localLink(_ event: ContestEvent) -> String? {
        config.config.calendarDefinitionLinks[ContestNames.normalised(event.name)]
    }

    /// „Vytvořit závod" is possible: the app has the event's definition.
    public func canCreateContest(_ event: ContestEvent) -> Bool {
        definitionId(event) != nil
    }

    /// „Vytvořit závod": the new-contest window with the event's definition, start and end.
    public func createContest(_ event: ContestEvent) {
        guard let id = definitionId(event) else { return }
        onCreateContest(id, event.start, event.intervals.map(\.end).max())
    }

    /// No published definition and none the user defined (a link to a definition that is gone does not count): the
    /// window offers to define the contest.
    public func needsDefinition(_ event: ContestEvent) -> Bool {
        guard event.definitionId == nil else { return false }
        return definitionId(event) == nil
    }

    /// The generic definition the rules of an event without a definition correspond to (`nil` when none is known or
    /// the app does not have it).
    public func templateId(_ event: ContestEvent) -> String? {
        guard event.definitionId == nil, let id = event.templateDefinitionId,
              knownDefinitions().contains(id) else { return nil }
        return id
    }

    /// The template's name for the hint („DXSERIAL — generic serial number contest").
    public func templateName(_ event: ContestEvent) -> String? {
        guard let id = templateId(event) else { return nil }
        return definitionNames()[id] ?? id
    }

    /// „Otevřít definici závodu": the definition editor with a new definition made from the template (or the
    /// editor's own template without one), named after the event.
    public func openDefinitionEditor(_ event: ContestEvent) {
        guard needsDefinition(event) else { return }
        onOpenDefinitionEditor(CalendarDefinitionRequest(
            eventName: event.name, templateId: templateId(event), suggestedId: CalendarDefinitionRequest.slug(event.name),
            bands: event.bands, modes: event.modes))
    }

    /// The contest has a definition the editor can show: the id of its file (`nil` without one).
    public func viewableDefinitionId(_ event: ContestEvent) -> String? {
        definitionId(event)
    }

    /// „Zobrazit / upravit definici": the definition editor with the contest's existing definition open (no new one).
    public func viewDefinition(_ event: ContestEvent) {
        guard let id = viewableDefinitionId(event) else { return }
        onViewDefinition(id)
    }

    /// The user saved the definition `id` made for the event called `eventName`: remembered, so that this event and
    /// every later occurrence of the contest can be created from it.
    public func linkDefinition(eventName: String, id: String) {
        let key: String = ContestNames.normalised(eventName)
        guard !key.isEmpty, config.config.calendarDefinitionLinks[key] != id else { return }
        config.config.calendarDefinitionLinks[key] = id
        config.save(failureKey: "Uložení nastavení selhalo (%s)")
    }

    /// The event names a definition the app does not have: the definition update may bring it.
    public func offersDefinitionUpdate(_ event: ContestEvent) -> Bool {
        guard event.definitionId != nil else { return false }
        return !canCreateContest(event)
    }

    /// Some alert is about changed rules: a newer definition may be published, the update is offered.
    public var offersUpdateForRules: Bool {
        alerts.contains { $0.rulesChanged }
    }

    public func updateDefinitions() {
        onUpdateDefinitions()
    }

    /// The detail's „Aktualizovat definice z internetu": downloads only the definition of this event (and what it
    /// refers to), not every definition.
    public func updateDefinition(for event: ContestEvent) {
        guard let id = event.definitionId else { return }
        onUpdateDefinition(id)
    }

    public func openRules(_ event: ContestEvent) {
        guard let url = CalendarListing.rulesUrl(event) else { return }
        openUrl(url.absoluteString)
    }

    public func dismiss(_ alert: CalendarAlert) {
        alerts.removeAll { $0.eventId == alert.eventId }
    }

    public func dismissAllAlerts() {
        alerts = []
    }

    // MARK: - tasks

    private func track(_ body: @escaping @MainActor (ContestCalendarModel) async -> Void) {
        let previous: Task<Void, Never>? = task
        task = Task { [weak self] in
            await previous?.value
            guard let self else { return }
            await body(self)
        }
    }

    /// Waits for the load and the download in flight (tests).
    public func settle() async {
        while let current = task {
            await current.value
            if task == current {
                return
            }
        }
    }
}

/// What the definition editor needs to start a definition for a calendar event.
public struct CalendarDefinitionRequest: Equatable, Sendable {
    public var eventName: String
    /// The generic definition to start from (`nil`: the editor's own template).
    public var templateId: String?
    public var suggestedId: String
    /// Band and mode names the event lists (empty: the template's).
    public var bands: [String]
    public var modes: [String]

    public init(eventName: String, templateId: String?, suggestedId: String, bands: [String] = [],
                modes: [String] = []) {
        self.eventName = eventName
        self.templateId = templateId
        self.suggestedId = suggestedId
        self.bands = bands
        self.modes = modes
    }

    /// A definition id for a contest name: lower-case ASCII letters and digits joined by single hyphens
    /// (`4 States QRP Group Second Sunday Sprint` → `4-states-qrp-group-second-sunday-sprint`).
    public static func slug(_ name: String) -> String {
        let latin: String = name.applyingTransform(.toLatin, reverse: false) ?? name
        let folded: String = latin.folding(options: [.diacriticInsensitive, .caseInsensitive],
                                           locale: Locale(identifier: "en_US_POSIX")).lowercased()
        let spaced = String(folded.unicodeScalars.map { scalar -> Character in
            scalar.isASCII && CharacterSet.alphanumerics.contains(scalar) ? Character(scalar) : " "
        })
        return spaced.split(separator: " ").joined(separator: "-")
    }
}
