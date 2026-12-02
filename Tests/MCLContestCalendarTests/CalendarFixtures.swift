import Foundation
@testable import MCLContestCalendar

/// Synthetic calendar data. The sources, contests and URLs are made up (`example.org`); nothing here is read from,
/// or sent to, the network.
enum CalendarFixtures {

    static func at(_ stamp: String) -> Date { UtcStamp.date(stamp)! }

    static func interval(_ start: String, _ end: String) -> UtcInterval { UtcInterval(start, end)! }

    static let organiserSource = CalendarSource(
        id: "organiser", name: "Organisers' own pages", url: "https://example.org/organisers",
        terms: "Rules pages read by hand from each organiser.", attribution: "Contest organisers")
    static let calendarA = CalendarSource(
        id: "calendar-a", name: "Calendar A", url: "https://a.example.org/",
        terms: "Written permission of the calendar's owner, 2026-11-01.", attribution: "Calendar A")
    static let calendarB = CalendarSource(
        id: "calendar-b", name: "Calendar B", url: "https://b.example.org/",
        terms: "Public iCal feed; its terms allow reuse with attribution.", attribution: "Calendar B")

    static let priority = ["organiser", "calendar-a", "calendar-b"]

    /// "Example DX Contest, CW" 2026 as the organiser publishes it.
    static func exampleFromOrganiser() -> ContestEvent {
        ContestEvent(
            id: "example-dx-cw-20261128", name: "Example DX Contest, CW", organiser: "Example Radio Club",
            intervals: [interval("2026-11-28T00:00:00Z", "2026-11-30T00:00:00Z")],
            recurrence: Recurrence(frequency: .annual, month: 11, weekday: .SAT, ordinal: -1, fullWeekend: true,
                                   startTime: "0000", durationMinutes: 2880, text: "Last full weekend of November"),
            modes: ["CW"], bands: ["160m", "80m", "40m", "20m", "15m", "10m"], categories: ["SO-AB-HIGH"],
            exchange: "RST + zone", multipliers: "Zones and countries per band",
            rules: RulesRef(url: "https://example.org/rules", version: "2026",
                            sha256: String(repeating: "a", count: 64), checkedOn: "2026-11-01"),
            definitionId: "example-dx-cw",
            lists: [ListRef(id: "example_zones", kind: .CODES, url: "https://example.org/zones.yml")],
            sources: [SourceRef(source: "organiser", url: "https://example.org/rules", retrievedOn: "2026-11-01")])
    }

    /// The same occurrence in calendar A: another spelling, a year in the name, an extra category, its own id.
    static func exampleFromCalendarA() -> ContestEvent {
        ContestEvent(
            id: "a-1234", name: "The 57th Example DX contest - CW 2026", sponsor: "Example Magazine",
            intervals: [interval("2026-11-28T00:00:00Z", "2026-11-30T00:00:00Z")],
            modes: ["cw"], bands: ["160m", "6m"], categories: ["SO-AB-LOW"],
            rules: RulesRef(url: "https://example.org/rules"),
            sources: [SourceRef(source: "calendar-a", externalId: "1234", url: "https://a.example.org/c/1234",
                                retrievedOn: "2026-11-20")])
    }

    /// A Czech contest with diacritics.
    static func czechContest() -> ContestEvent {
        ContestEvent(
            id: "provozni-aktiv-20261220", name: "Provozní aktiv", organiser: "Example club",
            intervals: [interval("2026-12-20T08:00:00Z", "2026-12-20T11:00:00Z")],
            modes: ["CW", "SSB"], bands: ["2m", "70cm"],
            sources: [SourceRef(source: "organiser", url: "https://example.org/aktiv")])
    }

    static func calendar() -> ContestCalendar {
        ContestCalendar(generatedAt: "2026-12-01T06:00:00Z",
                        sources: [calendarB, organiserSource, calendarA],
                        events: [czechContest(), exampleFromOrganiser()])
    }
}
