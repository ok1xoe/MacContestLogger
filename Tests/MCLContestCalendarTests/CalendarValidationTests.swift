import Foundation
import Testing
@testable import MCLContestCalendar

/// Validation and change detection of the calendar (MCL-180). Each check is shown to fire on a broken copy of a
/// calendar that passes.
@Suite struct CalendarValidationTests {

    static func codes(_ calendar: ContestCalendar) -> [CalendarProblem.Code] { calendar.problems().map(\.code) }

    static func withEvent(_ change: (inout ContestEvent) -> Void) -> ContestCalendar {
        var calendar = CalendarFixtures.calendar()
        let index = calendar.events.firstIndex { $0.id == "example-dx-cw-20261128" }!
        change(&calendar.events[index])
        return calendar
    }

    @Test func fixtureIsClean() {
        #expect(CalendarFixtures.calendar().problems().isEmpty)
        #expect(CalendarFixtures.calendar().isPublishable)
    }

    @Test func calendarAndSourceChecks() {
        var calendar = CalendarFixtures.calendar()
        calendar.schemaVersion = 2
        calendar.generatedAt = "yesterday"
        calendar.sources.append(CalendarFixtures.calendarA)
        calendar.sources.append(CalendarSource(id: "Bad Id", name: " ", url: "ftp://example.org", terms: "",
                                               attribution: ""))
        #expect(Self.codes(calendar) == [.unsupportedSchemaVersion, .badGeneratedAt, .duplicateSourceId, .badSourceId,
                                         .emptySourceName, .badSourceUrl, .emptySourceTerms, .emptyAttribution])
        #expect(!calendar.isPublishable)
    }

    @Test func eventIdentityAndDates() {
        let broken = Self.withEvent { event in
            event.id = "Example_DX"
            event.name = ""
            event.intervals = [CalendarFixtures.interval("2026-11-28T00:00:00Z", "2026-11-28T00:00:00Z"),
                               CalendarFixtures.interval("2026-11-28T00:00:00Z", "2026-12-20T00:00:00Z"),
                               CalendarFixtures.interval("2026-12-01T00:00:00Z", "2026-12-02T00:00:00Z")]
        }
        #expect(Self.codes(broken) == [.badEventId, .emptyName, .emptyInterval, .longInterval, .overlappingIntervals])
        let noDates = Self.withEvent { $0.intervals = [] }
        #expect(Self.codes(noDates) == [.noIntervals])
        var duplicate = CalendarFixtures.calendar()
        duplicate.events.append(CalendarFixtures.czechContest())
        #expect(Self.codes(duplicate) == [.duplicateEventId])
    }

    @Test func longIntervalIsOnlyAWarning() {
        let long = Self.withEvent {
            $0.intervals = [CalendarFixtures.interval("2026-11-01T00:00:00Z", "2026-11-30T00:00:00Z")]
        }
        #expect(long.problems().map(\.severity) == [.warning])
        #expect(long.isPublishable)
    }

    @Test func recurrenceModesAndBands() {
        let broken = Self.withEvent { event in
            event.recurrence = Recurrence(frequency: .annual, month: 13, ordinal: 0, startTime: "2460",
                                          durationMinutes: 0)
            event.modes.append("CW-ish")
            event.bands.append("11m")
        }
        let problems = broken.problems()
        #expect(problems.map(\.code) == [.badRecurrence, .badRecurrence, .badRecurrence, .badRecurrence,
                                         .unknownMode, .unknownBand])
        #expect(problems.filter { $0.severity == .warning }.map(\.code) == [.unknownMode, .unknownBand])
        let lastOrdinal = Self.withEvent { $0.recurrence?.ordinal = -1 }
        #expect(lastOrdinal.problems().isEmpty)
    }

    @Test func rulesDefinitionAndLists() {
        let broken = Self.withEvent { event in
            event.rules = RulesRef(url: "example.org/rules", sha256: "ABC", checkedOn: "1.11.2026")
            event.definitionId = "Example DX"
            event.lists = [ListRef(id: "Zones!", kind: .CODES, url: "file:///zones.yml", sha256: String(repeating: "A", count: 64)),
                           ListRef(id: "Zones!", kind: .CODES, url: "https://example.org/z.yml")]
        }
        #expect(Self.codes(broken) == [.badRulesUrl, .badHash, .badDay, .badDefinitionId,
                                       .badListId, .badListUrl, .badHash, .badListId, .duplicateList])
    }

    @Test func sourcesOfEvents() {
        let broken = Self.withEvent { event in
            event.sources = [SourceRef(source: "nowhere", url: "mailto:someone@example.org", retrievedOn: "today")]
        }
        #expect(Self.codes(broken) == [.unknownSource, .badSourceRefUrl, .badDay])
        let none = Self.withEvent { $0.sources = [] }
        #expect(Self.codes(none) == [.noSources])
    }

    @Test func problemsReadWell() throws {
        let broken = Self.withEvent { $0.bands.append("11m") }
        let problem = try #require(broken.problems().first)
        #expect(problem.description == "warning: example-dx-cw-20261128: unknown band '11m' [unknownBand]")
    }

    // MARK: Changes

    @Test func changesBetweenCalendars() {
        let old = CalendarFixtures.calendar()
        var new = old
        new.events.removeAll { $0.id == "provozni-aktiv-20261220" }
        new.events.append(ContestEvent(id: "new-sprint-20261205", name: "New Sprint",
                                       intervals: [CalendarFixtures.interval("2026-12-05T18:00:00Z",
                                                                             "2026-12-05T19:00:00Z")],
                                       sources: [SourceRef(source: "organiser")]))
        let index = new.events.firstIndex { $0.id == "example-dx-cw-20261128" }!
        new.events[index].rules?.sha256 = String(repeating: "c", count: 64)
        new.events[index].bands.append("6m")
        let changes = CalendarChanges.between(old, new)
        #expect(changes.added == ["new-sprint-20261205"])
        #expect(changes.removed == ["provozni-aktiv-20261220"])
        #expect(changes.changed == [.init(id: "example-dx-cw-20261128", fields: ["bands", "rules"])])
        #expect(changes.rulesChanged == ["example-dx-cw-20261128"])
    }

    @Test func reorderingIsNoChange() {
        let old = CalendarFixtures.calendar()
        var new = old
        new.events.reverse()
        new.events = new.events.map { event in
            var copy = event
            copy.bands.reverse()
            return copy
        }
        #expect(CalendarChanges.between(old, new).isEmpty)
        #expect(!CalendarChanges.between(old, Self.withEvent { $0.name = "Renamed" }).isEmpty)
    }
}
