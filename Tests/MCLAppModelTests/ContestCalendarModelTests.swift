import Foundation
@testable import MCLAppModel
import MCLContestCalendar
@testable import MCLCore
import Testing

/// A scripted calendar server: answers in order (the last answer repeats) and records the ETag of every request.
final class ScriptedCalendarTransport: CalendarTransport, @unchecked Sendable {
    enum Answer {
        case response(CalendarResponse)
        case failure(URLError.Code)
    }

    private let lock = NSLock()
    private var answers: [Answer]
    private var sent: [String?] = []
    private var urls: [URL] = []

    init(_ answers: [Answer]) {
        self.answers = answers
    }

    func push(_ answer: Answer) {
        lock.lock()
        answers.append(answer)
        lock.unlock()
    }

    /// The `If-None-Match` of each request (`nil` = none).
    var etags: [String?] {
        lock.lock()
        defer { lock.unlock() }
        return sent
    }

    var requested: [URL] {
        lock.lock()
        defer { lock.unlock() }
        return urls
    }

    func fetch(_ url: URL, ifNoneMatch etag: String?) async throws -> CalendarResponse {
        let answer: Answer? = lock.withLock {
            sent.append(etag)
            urls.append(url)
            return answers.count > 1 ? answers.removeFirst() : answers.first
        }
        switch answer {
        case .response(let response)?:
            return response
        case .failure(let code)?:
            throw URLError(code)
        case nil:
            throw URLError(.notConnectedToInternet)
        }
    }
}

/// Synthetic calendars (no real contest data, no network).
enum CalendarSamples {
    static let now: Date = MCLContestCalendar.UtcStamp.date("2026-11-01T12:00:00Z")!

    static func event(_ id: String, name: String, start: String, end: String, definition: String? = nil,
                      bands: [String] = ["20m", "40m"], modes: [String] = ["CW"], organiser: String? = nil,
                      rulesHash: String? = nil, sources: [String] = ["organiser"]) -> ContestEvent {
        ContestEvent(id: id, name: name, organiser: organiser, intervals: [UtcInterval(start, end)!], modes: modes,
                     bands: bands,
                     rules: RulesRef(url: "https://example.org/rules/" + id, version: "2026", sha256: rulesHash),
                     definitionId: definition, sources: sources.map { SourceRef(source: $0) })
    }

    static let sources: [CalendarSource] = [
        CalendarSource(id: "organiser", name: "Organisers' own pages", url: "https://example.org",
                       terms: "Public rules pages.", attribution: "Contest organisers"),
        CalendarSource(id: "maintainer", name: "Maintainer", url: "https://example.org/m",
                       terms: "Our own work.", attribution: "MacContestLogger"),
    ]

    static func calendar(_ events: [ContestEvent]) -> ContestCalendar {
        ContestCalendar(generatedAt: "2026-11-01T06:00:00Z", sources: sources, events: events)
    }

    static func bytes(_ calendar: ContestCalendar) throws -> Data {
        try calendar.encoded()
    }

    static let hashA = String(repeating: "a", count: 64)
    static let hashB = String(repeating: "b", count: 64)

    /// CQ WW CW (followed when the CQ WW CW log is open), a 2 m contest, a past one and one far ahead.
    static func base(cqwwStart: String = "2026-11-28T00:00:00Z", cqwwEnd: String = "2026-11-30T00:00:00Z",
                     cqwwHash: String = hashA) -> ContestCalendar {
        calendar([
            event("cq-ww-dx-cw-20261128", name: "CQ World Wide DX Contest, CW", start: cqwwStart, end: cqwwEnd,
                  definition: "cq-ww-cw", bands: ["160m", "80m", "40m", "20m", "15m", "10m"],
                  organiser: "CQ Magazine", rulesHash: cqwwHash, sources: ["organiser", "maintainer"]),
            event("vhf-test-20261107", name: "Example VHF Contest", start: "2026-11-07T14:00:00Z",
                  end: "2026-11-08T14:00:00Z", definition: "example-vhf", bands: ["2m", "70cm"],
                  modes: ["CW", "SSB"], organiser: "Český radioklub"),
            event("past-20261025", name: "Past Contest", start: "2026-10-25T00:00:00Z",
                  end: "2026-10-26T00:00:00Z", definition: "cq-ww-cw"),
            event("far-20270601", name: "Far Ahead Contest", start: "2027-06-01T00:00:00Z",
                  end: "2027-06-02T00:00:00Z", bands: ["20m"], modes: ["SSB"]),
        ])
    }
}

@MainActor @Suite struct ContestCalendarModelTests {

    /// A calendar model over a fresh data directory and `transport`, with the app's config, status and messages.
    private func make(_ app: TestApp, transport: (any CalendarTransport)?, dataDir: URL? = nil,
                      now: TestNow = TestNow(CalendarSamples.now)) -> ContestCalendarModel {
        ContestCalendarModel(config: app.model.config, status: app.model.status, language: app.model.language,
                             messages: app.model.messages, dataDir: dataDir ?? app.dir.child("calendar-data"),
                             transport: transport, url: URL(string: "http://127.0.0.1:9/calendar/calendar.json")!,
                             now: { now.date })
    }

    private static func ok(_ calendar: ContestCalendar, etag: String?) throws -> ScriptedCalendarTransport.Answer {
        .response(CalendarResponse(status: 200, data: try CalendarSamples.bytes(calendar), etag: etag))
    }

    @Test func publishedUrlIsNextToTheDefinitions() {
        #expect(ContestCalendarModel.defaultURL.absoluteString
            == "https://raw.githubusercontent.com/ok1xoe/MacContestLogger/main/contest-data/calendar/calendar.json")
        #expect(ContestCalendarModel.defaultURL.absoluteString.hasPrefix(DefinitionUpdater.defaultBase.absoluteString))
    }

    /// 200 stores the copy and its ETag; the next check sends `If-None-Match`, a 304 keeps the copy.
    @Test func downloadsStoresAndSendsTheEtag() async throws {
        let app = try await TestApp.make(fixedNow: CalendarSamples.now)
        let transport = ScriptedCalendarTransport([try Self.ok(CalendarSamples.base(), etag: "\"v1\""),
                                                   .response(CalendarResponse(status: 304, etag: "\"v1\""))])
        let model = make(app, transport: transport)
        model.refresh()
        await model.settle()
        #expect(model.calendar?.events.count == 4)
        #expect(model.result == ContestMessage("Kalendář závodů aktualizován: %s závodů", .int(4)))
        #expect(model.checkedAt == CalendarSamples.now)
        let store = ContestCalendarStore(dataDir: app.dir.child("calendar-data"))
        #expect(store.loadState().etag == "\"v1\"")
        #expect(store.loadCalendar() == model.calendar)

        model.refresh()
        await model.settle()
        #expect(transport.etags == [nil, "\"v1\""])
        #expect(model.result == ContestMessage("Kalendář závodů je beze změny"))
        #expect(model.calendar?.events.count == 4)
        #expect(transport.requested.allSatisfy { $0.host == "127.0.0.1" })

        // A new model (the next start) reads the stored copy and still sends the stored ETag.
        let again = make(app, transport: transport)
        await again.load()
        #expect(again.calendar == model.calendar)
        again.refresh()
        await again.settle()
        #expect(transport.etags.last == "\"v1\"")
    }

    /// A missing file is an empty calendar, not an error; the stored copy goes.
    @Test func notFoundIsAnEmptyCalendar() async throws {
        let app = try await TestApp.make(fixedNow: CalendarSamples.now)
        let transport = ScriptedCalendarTransport([try Self.ok(CalendarSamples.base(), etag: "\"v1\""),
                                                   .response(CalendarResponse(status: 404))])
        let model = make(app, transport: transport)
        model.refresh()
        await model.settle()
        model.refresh()
        await model.settle()
        #expect(model.calendar == ContestCalendar(sources: [], events: []))
        #expect(model.result == ContestMessage("Kalendář závodů zatím není zveřejněn"))
        #expect(model.alerts.isEmpty)
        let store = ContestCalendarStore(dataDir: app.dir.child("calendar-data"))
        #expect(store.loadCalendar() == nil)
        #expect(store.loadState().etag == nil)
        #expect(model.visibleEvents.isEmpty)
    }

    /// A body that is not a calendar, a server error and a transfer error keep the last good copy and its ETag.
    @Test func badAnswersKeepTheLastGoodCopy() async throws {
        let app = try await TestApp.make(fixedNow: CalendarSamples.now)
        let transport = ScriptedCalendarTransport([
            try Self.ok(CalendarSamples.base(), etag: "\"v1\""),
            .response(CalendarResponse(status: 200, data: Data("{ not json".utf8), etag: "\"broken\"")),
            .response(CalendarResponse(status: 200, data: Data("{\"schemaVersion\": 99}".utf8), etag: "\"v99\"")),
            .response(CalendarResponse(status: 500)),
            .failure(.timedOut),
        ])
        let model = make(app, transport: transport)
        model.refresh()
        await model.settle()
        let good: ContestCalendar? = model.calendar
        let store = ContestCalendarStore(dataDir: app.dir.child("calendar-data"))
        for _ in 0..<4 {
            model.refresh()
            await model.settle()
            #expect(model.calendar == good)
            #expect(store.loadCalendar() == good)
            #expect(store.loadState().etag == "\"v1\"")
        }
        #expect(transport.etags == [nil, "\"v1\"", "\"v1\"", "\"v1\"", "\"v1\""])
        #expect(model.result?.key == "Kalendář závodů nelze stáhnout: %s (zůstává dosavadní kalendář)")
        let text: String = app.model.status.message
        #expect(text.contains("kalendář"), "\(text)")
    }

    @Test func malformedBodyIsReported() async throws {
        let app = try await TestApp.make(fixedNow: CalendarSamples.now)
        let transport = ScriptedCalendarTransport([
            .response(CalendarResponse(status: 200, data: Data("[]".utf8), etag: "\"x\"")),
        ])
        let model = make(app, transport: transport)
        model.refresh()
        await model.settle()
        #expect(model.calendar == nil)
        #expect(model.result?.key == "Kalendář závodů nelze načíst: %s (zůstává dosavadní kalendář)")
        #expect(ContestCalendarStore(dataDir: app.dir.child("calendar-data")).loadState().etag == nil)
    }

    /// Without a transport (`MCL_INERT_NETWORK`) nothing is asked; the stored copy is still shown.
    @Test func inertNetworkNeverDownloads() async throws {
        let app = try await TestApp.make(fixedNow: CalendarSamples.now)
        #expect(app.model.contestCalendar.networkDisabled)
        let dataDir: URL = app.dir.child("calendar-data")
        let store = ContestCalendarStore(dataDir: dataDir)
        try store.save(calendar: try CalendarSamples.bytes(CalendarSamples.base()), state: .init(etag: "\"v1\""))
        let model = make(app, transport: nil, dataDir: dataDir)
        model.startIfEnabled()
        await model.settle()
        #expect(model.calendar?.events.count == 4)
        #expect(model.checkedAt == nil)
        model.refresh()
        await model.settle()
        #expect(model.result == ContestMessage("Síť je vypnutá (MCL_INERT_NETWORK)"))
        #expect(app.model.status.message == app.model.language.tr("Síť je vypnutá (MCL_INERT_NETWORK)"))
        // The production ports under the switch carry no calendar transport; the live ones do.
        var live: NetworkPorts = NetworkPorts.inert
        live.contestCalendar = ScriptedCalendarTransport([])
        #expect(NetworkPorts.production(environment: ["MCL_INERT_NETWORK": "1"], live: live).contestCalendar == nil)
        #expect(NetworkPorts.production(environment: [:], live: live).contestCalendar != nil)
        #expect(NetworkPorts.inert.contestCalendar == nil)
    }

    /// At start: at most once a day, and only with the switch on (default on, persisted).
    @Test func startCheckIsDailyAndSwitchable() async throws {
        let now = TestNow(CalendarSamples.now)
        let app = try await TestApp.make(now: now)
        #expect(app.model.config.config.checkContestCalendar)
        let transport = ScriptedCalendarTransport([try Self.ok(CalendarSamples.base(), etag: "\"v1\"")])
        let model = make(app, transport: transport, now: now)
        model.startIfEnabled()
        await model.settle()
        #expect(transport.etags.count == 1)

        let next = make(app, transport: transport, now: now)
        now.advance(seconds: 3_600)
        next.startIfEnabled()
        await next.settle()
        #expect(transport.etags.count == 1)

        now.advance(seconds: 86_400)
        let later = make(app, transport: transport, now: now)
        later.checksCalendar = false
        later.startIfEnabled()
        await later.settle()
        #expect(transport.etags.count == 1)
        #expect(await app.savedConfigFlushed().checkContestCalendar == false)
        // The manual check works with the switch off.
        later.refresh()
        await later.settle()
        #expect(transport.etags.count == 2)

        later.checksCalendar = true
        let tomorrow = make(app, transport: transport, now: now)
        now.advance(seconds: 86_400 + 1)
        tomorrow.startIfEnabled()
        await tomorrow.settle()
        #expect(transport.etags.count == 3)
    }

    @Test func filtersBandModeSearchAndDays() throws {
        let calendar: ContestCalendar = CalendarSamples.base()
        let now: Date = CalendarSamples.now
        func ids(_ filter: CalendarFilter) -> [String] {
            CalendarListing.events(calendar, filter: filter, now: now).map(\.id)
        }
        // Past events are gone; by start; 30 days by default.
        #expect(ids(CalendarFilter()) == ["vhf-test-20261107", "cq-ww-dx-cw-20261128"])
        #expect(ids(CalendarFilter(days: 0)) == ["vhf-test-20261107", "cq-ww-dx-cw-20261128", "far-20270601"])
        #expect(ids(CalendarFilter(days: 7)) == ["vhf-test-20261107"])
        #expect(ids(CalendarFilter(band: "2m", days: 0)) == ["vhf-test-20261107"])
        #expect(ids(CalendarFilter(band: "20M", days: 0)) == ["cq-ww-dx-cw-20261128", "far-20270601"])
        #expect(ids(CalendarFilter(mode: "ssb", days: 0)) == ["vhf-test-20261107", "far-20270601"])
        #expect(ids(CalendarFilter(band: "20m", mode: "SSB", days: 0)) == ["far-20270601"])
        // Name, organiser (diacritics ignored), id and definition.
        #expect(ids(CalendarFilter(search: "world wide", days: 0)) == ["cq-ww-dx-cw-20261128"])
        #expect(ids(CalendarFilter(search: "cesky", days: 0)) == ["vhf-test-20261107"])
        #expect(ids(CalendarFilter(search: "CQ-WW-CW", days: 0)) == ["cq-ww-dx-cw-20261128"])
        #expect(ids(CalendarFilter(search: "nothing like this", days: 0)).isEmpty)
        // A running contest is still listed.
        let during: Date = MCLContestCalendar.UtcStamp.date("2026-11-29T00:00:00Z")!
        #expect(CalendarListing.events(calendar, filter: CalendarFilter(), now: during).map(\.id)
            == ["cq-ww-dx-cw-20261128"])
        #expect(CalendarListing.events(nil, filter: CalendarFilter(), now: now).isEmpty)
        // The choices: bands by wavelength, modes sorted.
        #expect(CalendarListing.bands(calendar) == ["160m", "80m", "40m", "20m", "15m", "10m", "2m", "70cm"])
        #expect(CalendarListing.modes(calendar) == ["CW", "SSB"])
    }

    @Test func detailTextsAttributionAndRules() throws {
        let calendar: ContestCalendar = CalendarSamples.base()
        let cqww: ContestEvent = try #require(calendar.events.first { $0.definitionId == "cq-ww-cw" && $0.id.hasPrefix("cq") })
        #expect(CalendarListing.attributions(cqww, in: calendar) == ["Contest organisers", "MacContestLogger"])
        var unknown: ContestEvent = cqww
        unknown.sources = [SourceRef(source: "other"), SourceRef(source: "organiser"), SourceRef(source: "organiser")]
        #expect(CalendarListing.attributions(unknown, in: calendar) == ["other", "Contest organisers"])
        let utc = TimeZone(identifier: "UTC")!
        #expect(CalendarListing.periods(cqww, timeZone: utc) == ["2026-11-28 00:00 – 2026-11-30 00:00"])
        let prague = TimeZone(identifier: "Europe/Prague")!
        #expect(CalendarListing.periods(cqww, timeZone: prague) == ["2026-11-28 01:00 – 2026-11-30 01:00"])
        #expect(CalendarListing.formStamp(cqww.start!) == "2026-11-28 00:00")
        #expect(CalendarListing.rulesUrl(cqww)?.absoluteString == "https://example.org/rules/cq-ww-dx-cw-20261128")
        var local: ContestEvent = cqww
        local.rules = RulesRef(url: "file:///etc/passwd")
        #expect(CalendarListing.rulesUrl(local) == nil)
    }

    /// A changed date or rules of the open contest's definition is an alert (window, status, messages); other
    /// changes, other definitions and the first download are not.
    @Test func alertsForTheOpenContest() async throws {
        let transport = ScriptedCalendarTransport([
            try Self.ok(CalendarSamples.base(), etag: "\"v1\""),
            try Self.ok(CalendarSamples.base(cqwwStart: "2026-11-28T06:00:00Z", cqwwHash: CalendarSamples.hashB),
                        etag: "\"v2\""),
        ])
        let app = try await TestApp.make(fixedNow: CalendarSamples.now, adjust: { environment in
            environment.network.contestCalendar = transport
        })
        let model: ContestCalendarModel = app.model.contestCalendar
        #expect(!model.networkDisabled)
        try await app.startCqWwCw()
        await model.settle()
        // The start-up check ran (switch on, never checked): the first copy brings no alerts.
        #expect(transport.etags == [nil])
        #expect(model.alerts.isEmpty)
        #expect(await app.model.contest.followedDefinitionIds().contains("cq-ww-cw"))

        model.refresh()
        await model.settle()
        #expect(transport.etags == [nil, "\"v1\""])
        #expect(model.alerts == [CalendarAlert(eventId: "cq-ww-dx-cw-20261128", name: "CQ World Wide DX Contest, CW",
                                               definitionId: "cq-ww-cw", datesChanged: true, rulesChanged: true)])
        #expect(model.offersUpdateForRules)
        #expect(app.model.status.message == app.model.language.tr(
            "Kalendář závodů: změny u sledovaných závodů: %s", .int(1)))
        let lines: String = app.model.messages.lines.map(\.text).joined(separator: "\n")
        #expect(lines.contains("CQ World Wide DX Contest, CW"), "\(lines)")
        model.dismiss(model.alerts[0])
        #expect(model.alerts.isEmpty)
        #expect(!model.offersUpdateForRules)
    }

    @Test func alertRules() throws {
        let old: ContestCalendar = CalendarSamples.base()
        var renamed: ContestCalendar = CalendarSamples.base(cqwwEnd: "2026-11-30T06:00:00Z")
        renamed.events[1].name = "Example VHF Contest (renamed)"
        renamed.events[1].intervals = [UtcInterval("2026-11-14T14:00:00Z", "2026-11-15T14:00:00Z")!]
        let changes: CalendarChanges = CalendarChanges.between(old, renamed)
        // Only followed definitions.
        let followed: [CalendarAlert] = CalendarListing.alerts(changes, new: renamed, followed: ["cq-ww-cw"],
                                                               now: CalendarSamples.now)
        #expect(followed.map(\.eventId) == ["cq-ww-dx-cw-20261128"])
        #expect(followed.first?.datesChanged == true)
        #expect(followed.first?.rulesChanged == false)
        let both: [CalendarAlert] = CalendarListing.alerts(changes, new: renamed,
                                                           followed: ["cq-ww-cw", "example-vhf"],
                                                           now: CalendarSamples.now)
        #expect(both.count == 2)
        // A contest that is over raises nothing.
        let after: Date = MCLContestCalendar.UtcStamp.date("2026-12-15T00:00:00Z")!
        #expect(CalendarListing.alerts(changes, new: renamed, followed: ["cq-ww-cw", "example-vhf"], now: after)
            .isEmpty)
        // A change of other fields only (a summary) raises nothing.
        var summary: ContestCalendar = CalendarSamples.base()
        summary.events[0].exchange = "RST + zone"
        #expect(CalendarListing.alerts(CalendarChanges.between(old, summary), new: summary, followed: ["cq-ww-cw"],
                                       now: CalendarSamples.now).isEmpty)
        #expect(ContestCalendarModel.alertText(followed[0])
            == ContestMessage("Kalendář závodů: %s — změnil se termín", .string("CQ World Wide DX Contest, CW")))
    }

    /// „Vytvořit závod" opens the new-contest window with the definition and the UTC dates; without a known
    /// definition it is off and the definition update is offered.
    @Test func createContestPrefillsTheNewContestWindow() async throws {
        let app = try await TestApp.make(fixedNow: CalendarSamples.now)
        let model: ContestCalendarModel = app.model.contestCalendar
        let calendar: ContestCalendar = CalendarSamples.base()
        let cqww: ContestEvent = calendar.events[0]
        let vhf: ContestEvent = calendar.events[1]
        let far: ContestEvent = calendar.events[3]
        #expect(model.canCreateContest(cqww))
        #expect(!model.canCreateContest(vhf))
        #expect(!model.canCreateContest(far))
        #expect(model.offersDefinitionUpdate(vhf))
        #expect(!model.offersDefinitionUpdate(far))
        #expect(!model.offersDefinitionUpdate(cqww))

        model.createContest(vhf)
        #expect(app.model.dialogs.newContest == nil)
        model.createContest(cqww)
        let window: NewContestModel = try #require(app.model.dialogs.newContest)
        #expect(window.definition?.id == "cq-ww-cw")
        #expect(window.form.startedAt == "2026-11-28 00:00")
        #expect(window.form.endedAt == "2026-11-30 00:00")
        #expect(app.model.dialogs.isOpen(.newContest))
    }

    // MARK: - contests without a definition

    private func eventWithoutDefinition(template: String? = "dx-serial") -> ContestEvent {
        var event = CalendarSamples.event("sprint-20261203", name: "Wake-Up! QRP Sprint", start: "2026-12-03T00:00:00Z",
                                          end: "2026-12-03T01:00:00Z", bands: ["40m"], modes: ["CW"])
        event.templateDefinitionId = template
        return event
    }

    @Test func aContestWithoutADefinitionNeedsOneAndNamesItsTemplate() async throws {
        let app = try await TestApp.make(fixedNow: CalendarSamples.now)
        let model: ContestCalendarModel = app.model.contestCalendar
        model.knownDefinitions = { ["dx-serial", "cq-ww-cw"] }
        model.definitionNames = { ["dx-serial": "DXSERIAL — generic serial number contest"] }
        let event = eventWithoutDefinition()
        #expect(model.needsDefinition(event))
        #expect(!model.canCreateContest(event))
        #expect(model.templateId(event) == "dx-serial")
        #expect(model.templateName(event) == "DXSERIAL — generic serial number contest")
        // A published definition, known or not, is never a „define it" case.
        let cqww: ContestEvent = CalendarSamples.base().events[0]
        #expect(!model.needsDefinition(cqww))
        #expect(model.templateId(cqww) == nil)
        let unknown: ContestEvent = CalendarSamples.base().events[1]
        #expect(!model.needsDefinition(unknown))
        // Without a template, or with one the app does not have, only the neutral text applies.
        #expect(model.templateId(eventWithoutDefinition(template: nil)) == nil)
        #expect(model.templateId(eventWithoutDefinition(template: "no-such-template")) == nil)
        #expect(model.templateName(eventWithoutDefinition(template: nil)) == nil)
        #expect(model.needsDefinition(eventWithoutDefinition(template: nil)))
    }

    @Test func openingTheEditorAsksForANewDefinitionFromTheTemplate() async throws {
        let app = try await TestApp.make(fixedNow: CalendarSamples.now)
        let model: ContestCalendarModel = app.model.contestCalendar
        model.knownDefinitions = { ["dx-serial"] }
        var requests: [CalendarDefinitionRequest] = []
        model.onOpenDefinitionEditor = { requests.append($0) }
        model.openDefinitionEditor(CalendarSamples.base().events[0])
        #expect(requests.isEmpty, "a contest with a definition is not defined again")
        model.openDefinitionEditor(eventWithoutDefinition())
        #expect(requests == [CalendarDefinitionRequest(eventName: "Wake-Up! QRP Sprint", templateId: "dx-serial",
                                                       suggestedId: "wake-up-qrp-sprint", bands: ["40m"],
                                                       modes: ["CW"])])
    }

    @Test func aContestWithADefinitionCanOpenItInTheEditor() async throws {
        let app = try await TestApp.make(fixedNow: CalendarSamples.now)
        let model: ContestCalendarModel = app.model.contestCalendar
        let withDefinition: ContestEvent = CalendarSamples.base().events[0]
        let id: String = try #require(withDefinition.definitionId)
        model.knownDefinitions = { [id] }
        var opened: [String] = []
        var requests: [CalendarDefinitionRequest] = []
        model.onViewDefinition = { opened.append($0) }
        model.onOpenDefinitionEditor = { requests.append($0) }

        #expect(model.viewableDefinitionId(withDefinition) == id)
        model.viewDefinition(withDefinition)
        #expect(opened == [id])
        #expect(requests.isEmpty, "no new definition is made")

        // Without a definition there is nothing to view; the other button defines it.
        let without = eventWithoutDefinition()
        #expect(model.viewableDefinitionId(without) == nil)
        model.viewDefinition(without)
        #expect(opened == [id])

        // A definition the app does not have (yet, before the update) cannot be opened either.
        model.knownDefinitions = { [] }
        #expect(model.viewableDefinitionId(withDefinition) == nil)
        model.viewDefinition(withDefinition)
        #expect(opened == [id])

        // A definition the user linked to a contest without one is viewable too.
        model.knownDefinitions = { ["dx-serial"] }
        model.linkDefinition(eventName: without.name, id: "dx-serial")
        #expect(model.viewableDefinitionId(without) == "dx-serial")
    }

    @Test func aSavedDefinitionLinkEnablesCreateContestAndIsPersisted() async throws {
        let app = try await TestApp.make(fixedNow: CalendarSamples.now)
        let model: ContestCalendarModel = app.model.contestCalendar
        var known: Set<String> = ["dx-serial"]
        model.knownDefinitions = { known }
        var created: [String] = []
        model.onCreateContest = { id, _, _ in created.append(id) }
        let event = eventWithoutDefinition()
        // Another occurrence of the same contest, as the next month's.
        var next = eventWithoutDefinition()
        next.id = "sprint-20270103"

        model.linkDefinition(eventName: event.name, id: "wake-up-qrp-sprint")
        #expect(model.needsDefinition(event), "the link is ignored while the definition is unknown")
        #expect(!model.canCreateContest(event))
        model.createContest(event)
        #expect(created.isEmpty)

        known.insert("wake-up-qrp-sprint")
        #expect(!model.needsDefinition(event))
        #expect(model.canCreateContest(event))
        #expect(model.canCreateContest(next))
        model.createContest(event)
        #expect(created == ["wake-up-qrp-sprint"])

        let saved = await app.savedConfigFlushed()
        #expect(saved.calendarDefinitionLinks == [ContestNames.normalised("Wake-Up! QRP Sprint"): "wake-up-qrp-sprint"])
    }

    @Test func aPublishedDefinitionWinsOverALocalLink() async throws {
        let app = try await TestApp.make(fixedNow: CalendarSamples.now)
        let model: ContestCalendarModel = app.model.contestCalendar
        model.knownDefinitions = { ["cq-ww-cw", "mine"] }
        let cqww: ContestEvent = CalendarSamples.base().events[0]
        model.linkDefinition(eventName: cqww.name, id: "mine")
        #expect(model.definitionId(cqww) == "cq-ww-cw")
    }

    @Test func slugsOfContestNamesAreValidDefinitionIds() {
        #expect(CalendarDefinitionRequest.slug("4 States QRP Group Second Sunday Sprint")
            == "4-states-qrp-group-second-sunday-sprint")
        #expect(CalendarDefinitionRequest.slug("Wake-Up! QRP Sprint") == "wake-up-qrp-sprint")
        #expect(CalendarDefinitionRequest.slug("VHF-UHF FT8 Activity Contest-NA") == "vhf-uhf-ft8-activity-contest-na")
        #expect(DefinitionEditing.isValidId(CalendarDefinitionRequest.slug("Łódź Šprint 2026")))
    }

    @Test func menuItemOpensTheCalendarWindow() async throws {
        let app = try await TestApp.make(fixedNow: CalendarSamples.now)
        #expect(app.model.menu.isImplemented("contest.calendar"))
        #expect(MenuActions.perform("contest.calendar", app: app.model) == nil)
        #expect(app.model.windows.isOpen(ContestCalendarModel.windowId))
        #expect(await app.savedConfigFlushed().openWindows.contains("calendar"))
    }
}
