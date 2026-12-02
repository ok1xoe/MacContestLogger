import Foundation
import Testing
@testable import MCLContestCalendar

/// The JSON form of the calendar (MCL-180): a pinned layout, canonical bytes whatever the build order, the version
/// check before decoding, and tolerance of fields a newer producer adds.
@Suite struct ContestCalendarCodingTests {

    static func text(_ calendar: ContestCalendar) throws -> String {
        String(decoding: try calendar.encoded(), as: UTF8.self)
    }

    @Test func layoutIsPinned() throws {
        let calendar = ContestCalendar(
            sources: [CalendarFixtures.organiserSource],
            events: [ContestEvent(
                id: "example-sprint-20260105", name: "Example Sprint",
                intervals: [CalendarFixtures.interval("2026-01-05T19:00:00Z", "2026-01-05T20:00:00Z")],
                modes: ["SSB", "CW"], rules: RulesRef(url: "https://example.org/sprint"),
                sources: [SourceRef(source: "organiser")])])
        let expected = """
        {
          "events" : [
            {
              "id" : "example-sprint-20260105",
              "intervals" : [
                {
                  "end" : "2026-01-05T20:00:00Z",
                  "start" : "2026-01-05T19:00:00Z"
                }
              ],
              "modes" : [
                "CW",
                "SSB"
              ],
              "name" : "Example Sprint",
              "rules" : {
                "url" : "https://example.org/sprint"
              },
              "sources" : [
                {
                  "source" : "organiser"
                }
              ]
            }
          ],
          "schemaVersion" : 1,
          "sources" : [
            {
              "attribution" : "Contest organisers",
              "id" : "organiser",
              "name" : "Organisers' own pages",
              "terms" : "Rules pages read by hand from each organiser.",
              "url" : "https://example.org/organisers"
            }
          ]
        }

        """
        #expect(try Self.text(calendar) == expected)
    }

    @Test func roundTripKeepsEverything() throws {
        let calendar = CalendarFixtures.calendar()
        let decoded = try ContestCalendar.decode(try calendar.encoded())
        #expect(decoded == calendar.canonicalised())
        #expect(try decoded.encoded() == (try calendar.encoded()))
    }

    @Test func bytesDoNotDependOnBuildOrder() throws {
        let calendar = CalendarFixtures.calendar()
        var shuffled = calendar
        shuffled.sources.reverse()
        shuffled.events.reverse()
        shuffled.events = shuffled.events.map { event in
            var copy = event
            copy.bands.reverse()
            copy.modes = copy.modes.reversed().map { $0.lowercased() }
            copy.sources = copy.sources + copy.sources
            return copy
        }
        #expect(try shuffled.encoded() == (try calendar.encoded()))
        // Falsifiable: a real change does change the bytes.
        var changed = calendar
        changed.events[0].bands.append("6m")
        #expect(try changed.encoded() != (try calendar.encoded()))
    }

    @Test func eventsAreOrderedByStartThenId() throws {
        let calendar = CalendarFixtures.calendar().canonicalised()
        #expect(calendar.events.map(\.id) == ["example-dx-cw-20261128", "provozni-aktiv-20261220"])
        #expect(calendar.sources.map(\.id) == ["calendar-a", "calendar-b", "organiser"])
    }

    @Test func versionIsCheckedFirst() throws {
        let newer = Data(#"{"schemaVersion": 2, "events": "anything"}"#.utf8)
        #expect(throws: ContestCalendar.Failure.unsupportedSchemaVersion(2)) { try ContestCalendar.decode(newer) }
        let zero = Data(#"{"schemaVersion": 0, "sources": [], "events": []}"#.utf8)
        #expect(throws: ContestCalendar.Failure.unsupportedSchemaVersion(0)) { try ContestCalendar.decode(zero) }
        let missing = Data(#"{"sources": [], "events": []}"#.utf8)
        #expect(throws: ContestCalendar.Failure.missingSchemaVersion) { try ContestCalendar.decode(missing) }
        #expect(throws: ContestCalendar.Failure.self) { try ContestCalendar.decode(Data("not json".utf8)) }
    }

    @Test func unknownFieldsAreIgnoredAndMissingListsAreEmpty() throws {
        let json = """
        {"schemaVersion": 1, "futureField": {"x": 1}, "sources": [],
         "events": [{"id": "e-20260101", "name": "E", "laterField": true,
                     "intervals": [{"start": "2026-01-01T00:00:00Z", "end": "2026-01-01T01:00:00Z"}]}]}
        """
        let calendar = try ContestCalendar.decode(Data(json.utf8))
        let event = try #require(calendar.events.first)
        #expect(event.modes.isEmpty && event.bands.isEmpty && event.lists.isEmpty && event.sources.isEmpty)
        #expect(event.intervals.first?.durationMinutes == 60)
    }

    @Test func onlyUtcStampsAreAccepted() throws {
        #expect(UtcInterval("2026-01-01T00:00:00Z", "2026-01-01T01:00:00Z") != nil)
        #expect(UtcInterval("2026-01-01T00:00:00+01:00", "2026-01-01T01:00:00Z") == nil)
        #expect(UtcInterval("2026-01-01", "2026-01-02") == nil)
        let local = """
        {"schemaVersion": 1, "sources": [], "events": [{"id": "e", "name": "E",
         "intervals": [{"start": "2026-01-01T00:00:00", "end": "2026-01-01T01:00:00Z"}]}]}
        """
        #expect(throws: ContestCalendar.Failure.self) { try ContestCalendar.decode(Data(local.utf8)) }
        #expect(UtcStamp.isDay("2026-02-28"))
        #expect(!UtcStamp.isDay("2026-02-30"))
        #expect(!UtcStamp.isDay("2026-2-28"))
    }

    @Test func windowSelectsOverlappingEvents() {
        let calendar = CalendarFixtures.calendar()
        let december = CalendarFixtures.interval("2026-12-01T00:00:00Z", "2027-01-01T00:00:00Z")
        #expect(calendar.events(overlapping: december).map(\.id) == ["provozni-aktiv-20261220"])
        // The window's end is exclusive: a contest starting exactly then is not in it.
        let november = CalendarFixtures.interval("2026-11-01T00:00:00Z", "2026-11-28T00:00:00Z")
        #expect(calendar.events(overlapping: november).isEmpty)
    }

    @Test func idsComeFromTheNormalisedNameAndTheStartDay() {
        let start = CalendarFixtures.at("2026-11-28T00:00:00Z")
        #expect(ContestEvent.makeId(name: "CQ World Wide DX Contest, CW", start: start) == "cq-ww-dx-cw-20261128")
        #expect(ContestEvent.makeId(name: "Provozní aktiv", start: start) == "provozni-aktiv-20261128")
        let russian = ContestEvent.makeId(name: "Кубок Победы", start: start)
        #expect(ContestCalendar.isSlug(russian))
        #expect(russian.hasSuffix("-20261128") && russian.count > "-20261128".count)
    }

    /// MCL-217: the template of an event without a definition follows `definitionId` in the file, round-trips, and a
    /// file without it still reads.
    @Test func templateDefinitionIdRoundTripsAndIsOptional() throws {
        var event = ContestEvent(id: "example-sprint-20260105", name: "Example Sprint",
                                 intervals: [CalendarFixtures.interval("2026-01-05T19:00:00Z", "2026-01-05T20:00:00Z")],
                                 sources: [SourceRef(source: "organiser")])
        let plain = try Self.text(ContestCalendar(sources: [CalendarFixtures.organiserSource], events: [event]))
        #expect(!plain.contains("templateDefinitionId"))
        let old = try ContestCalendar.decode(Data(plain.utf8))
        #expect(old.events[0].templateDefinitionId == nil)

        event.templateDefinitionId = "dx-serial"
        let calendar = ContestCalendar(sources: [CalendarFixtures.organiserSource], events: [event])
        let text = try Self.text(calendar)
        #expect(text.contains("\"templateDefinitionId\" : \"dx-serial\""))
        #expect(try ContestCalendar.decode(Data(text.utf8)).events[0].templateDefinitionId == "dx-serial")
        // Canonical: the same bytes after another round trip.
        #expect(try Self.text(try ContestCalendar.decode(Data(text.utf8))) == text)
    }

    @Test func aChangedTemplateIsAChangeAndABadOneIsAProblem() {
        var before = ContestEvent(id: "e-20260105", name: "E",
                                  intervals: [CalendarFixtures.interval("2026-01-05T19:00:00Z", "2026-01-05T20:00:00Z")],
                                  sources: [SourceRef(source: "organiser")])
        var after = before
        after.templateDefinitionId = "dx-serial"
        #expect(CalendarChanges.fields(before, after).contains("templateDefinitionId"))
        before.templateDefinitionId = "Not A Slug"
        let calendar = ContestCalendar(sources: [CalendarFixtures.organiserSource], events: [before])
        #expect(calendar.problems().contains { $0.code == .badDefinitionId })
    }
}
