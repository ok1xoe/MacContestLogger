import Foundation
import Testing
@testable import MCLContestCalendar

/// Unifying entries of several sources (MCL-180): the same occurrence becomes one event that keeps every source,
/// different contests and different years stay apart, disagreements are reported for review.
@Suite struct CalendarMergeTests {

    @Test func namesNormalise() {
        #expect(ContestNames.normalised("CQ World Wide DX Contest, CW 2026") == "cq ww dx cw")
        #expect(ContestNames.normalised("CQ WW DX CW") == "cq ww dx cw")
        #expect(ContestNames.normalised("CQ Worldwide DX - CW") == "cq ww dx cw")
        #expect(ContestNames.normalised("The 57th Example DX contest - CW 2026") == "example dx cw")
        #expect(ContestNames.normalised("Provozní Aktiv") == "provozni aktiv")
        #expect(ContestNames.normalised("Bands & Modes Sprint") == ContestNames.normalised("Bands and Modes Sprint"))
        // A number that is not a year or an ordinal tells contests apart.
        #expect(ContestNames.normalised("Example 160 Contest") == "example 160")
        #expect(ContestNames.normalised("Example 160 Contest") != ContestNames.normalised("Example 80 Contest"))
        #expect(ContestNames.normalised("Кубок").allSatisfy { $0.isASCII })
    }

    @Test func sameOccurrenceFromTwoSourcesBecomesOneEvent() throws {
        let result = CalendarMerge.merge([CalendarFixtures.exampleFromCalendarA(),
                                          CalendarFixtures.exampleFromOrganiser()],
                                         priority: CalendarFixtures.priority)
        #expect(result.events.count == 1)
        let event = try #require(result.events.first)
        // Single values from the most authoritative source…
        #expect(event.id == "example-dx-cw-20261128")
        #expect(event.name == "Example DX Contest, CW")
        #expect(event.organiser == "Example Radio Club")
        #expect(event.rules?.version == "2026")
        #expect(event.definitionId == "example-dx-cw")
        // …a value only the other source has…
        #expect(event.sponsor == "Example Magazine")
        // …lists united, every source kept.
        #expect(event.modes == ["CW"])
        #expect(event.bands == ["10m", "15m", "160m", "20m", "40m", "6m", "80m"])
        #expect(event.categories == ["SO-AB-HIGH", "SO-AB-LOW"])
        #expect(event.sources.map(\.source) == ["calendar-a", "organiser"])
        #expect(event.sources.first?.externalId == "1234")
        // Same dates and rules URL; a value only one source states (the version) is no disagreement.
        #expect(result.conflicts.isEmpty)
    }

    @Test func resultDoesNotDependOnInputOrder() {
        let events = [CalendarFixtures.czechContest(), CalendarFixtures.exampleFromCalendarA(),
                      CalendarFixtures.exampleFromOrganiser()]
        let forward = CalendarMerge.merge(events, priority: CalendarFixtures.priority)
        let backward = CalendarMerge.merge(events.reversed(), priority: CalendarFixtures.priority)
        #expect(forward == backward)
        #expect(forward.events.map(\.id) == ["example-dx-cw-20261128", "provozni-aktiv-20261220"])
    }

    @Test func priorityDecidesWhichValuesWin() throws {
        // With calendar A first, its id and name lead; the organiser's values still fill what A lacks.
        let result = CalendarMerge.merge([CalendarFixtures.exampleFromOrganiser(),
                                          CalendarFixtures.exampleFromCalendarA()],
                                         priority: ["calendar-a", "organiser"])
        let event = try #require(result.events.first)
        #expect(event.id == "a-1234")
        #expect(event.name == "The 57th Example DX contest - CW 2026")
        #expect(event.organiser == "Example Radio Club")
        #expect(event.rules?.version == nil)   // A's rules entry wins as a whole
    }

    @Test func differentYearsStayApart() {
        var nextYear = CalendarFixtures.exampleFromCalendarA()
        nextYear.id = "a-2027"
        nextYear.intervals = [CalendarFixtures.interval("2027-11-27T00:00:00Z", "2027-11-29T00:00:00Z")]
        let result = CalendarMerge.merge([CalendarFixtures.exampleFromOrganiser(), nextYear],
                                         priority: CalendarFixtures.priority)
        #expect(result.events.count == 2)
    }

    @Test func touchingIntervalsAreNotAnOverlap() {
        var following = CalendarFixtures.exampleFromCalendarA()
        following.intervals = [CalendarFixtures.interval("2026-11-30T00:00:00Z", "2026-11-30T02:00:00Z")]
        #expect(!CalendarMerge.sameOccurrence(CalendarFixtures.exampleFromOrganiser(), following))
    }

    @Test func differentDefinitionsAreNeverMerged() {
        var other = CalendarFixtures.exampleFromCalendarA()
        other.definitionId = "example-dx-ssb"
        #expect(!CalendarMerge.sameOccurrence(CalendarFixtures.exampleFromOrganiser(), other))
        // The same definition merges even under unrelated names.
        other.definitionId = "example-dx-cw"
        other.name = "EXDX-CW"
        #expect(CalendarMerge.sameOccurrence(CalendarFixtures.exampleFromOrganiser(), other))
    }

    @Test func differentContestsOnTheSameWeekendStayApart() {
        var other = CalendarFixtures.exampleFromCalendarA()
        other.name = "Another Sprint"
        let result = CalendarMerge.merge([CalendarFixtures.exampleFromOrganiser(), other],
                                         priority: CalendarFixtures.priority)
        #expect(result.events.count == 2)
    }

    @Test func disagreementsAreReported() throws {
        var shifted = CalendarFixtures.exampleFromCalendarA()
        shifted.intervals = [CalendarFixtures.interval("2026-11-28T00:00:00Z", "2026-11-29T23:59:00Z")]
        shifted.rules = RulesRef(url: "https://example.org/rules-old", sha256: String(repeating: "b", count: 64))
        let result = CalendarMerge.merge([CalendarFixtures.exampleFromOrganiser(), shifted],
                                         priority: CalendarFixtures.priority)
        #expect(result.events.count == 1)
        #expect(result.conflicts.map(\.field) == ["intervals", "rules.sha256", "rules.url"])
        let dates = try #require(result.conflicts.first)
        #expect(dates.eventId == "example-dx-cw-20261128")
        #expect(dates.values["organiser"] == "2026-11-28T00:00:00Z/2026-11-30T00:00:00Z")
        #expect(dates.values["calendar-a"] == "2026-11-28T00:00:00Z/2026-11-29T23:59:00Z")
        // The organiser's dates are the ones published.
        #expect(result.events[0].intervals == CalendarFixtures.exampleFromOrganiser().intervals)
    }

    @Test func mergedCalendarValidates() throws {
        let merged = CalendarMerge.merge([CalendarFixtures.exampleFromCalendarA(),
                                          CalendarFixtures.exampleFromOrganiser(),
                                          CalendarFixtures.czechContest()],
                                         priority: CalendarFixtures.priority)
        let calendar = ContestCalendar(sources: [CalendarFixtures.organiserSource, CalendarFixtures.calendarA],
                                       events: merged.events)
        #expect(calendar.problems().isEmpty)
        #expect(try ContestCalendar.decode(try calendar.encoded()) == calendar.canonicalised())
    }
}
