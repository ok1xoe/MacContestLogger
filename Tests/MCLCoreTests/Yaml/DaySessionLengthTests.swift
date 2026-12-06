import Foundation
import Testing
@testable import MCLCore

/// `period.sessions.minutes` is read as `hhmm` when it has four digits, so a session of a UTC day is `2400`; `1440`
/// is 14 hours 40 minutes (MCL-289). The published definitions that dupe-check once a day use `2400`.
@Suite struct DaySessionLengthTests {

    static let ids = ["cncw", "cn-sufijos", "eucw-160", "sp-qrp-memorial-sp9dt", "concurso-nacional-fonia", "wwa"]

    /// 2027-01-03 00:00 UTC.
    static let midnight: Int64 = 1_798_848_000 + 86_400

    private func load(_ id: String) throws -> ContestDefinition {
        try ContestDefinitionLoader.loadFile(
            PublishedContestDataTests.root.appendingPathComponent("contests/\(id).yaml"))
    }

    /// Each session is exactly one UTC day: the start of the day and its last second are one session, the next
    /// midnight is the next one. With `1440` the length would be 880 minutes and the day would split in two.
    @Test func sessionsAreUtcDays() throws {
        for id in Self.ids {
            let tour = try #require(Tour.fromDefinition(try load(id)), Comment(rawValue: id))
            #expect(tour.durationMinutes == 1440, Comment(rawValue: id))
            let start = tour.session(epochSecond: Self.midnight)
            #expect(tour.session(epochSecond: Self.midnight + 86_399) == start, Comment(rawValue: id))
            #expect(tour.session(epochSecond: Self.midnight + 86_400) == start + 1, Comment(rawValue: id))
            #expect(tour.session(epochSecond: Self.midnight - 1) == start - 1, Comment(rawValue: id))
        }
    }

    /// Falsifiable twin: the old value 1440 gives 880-minute sessions, which split one UTC day.
    @Test func theOldLengthSplitsTheDay() throws {
        let old = try #require(Tour.parse("0000/1440"))
        #expect(old.durationMinutes == 880)
        #expect(old.session(epochSecond: Self.midnight + 60) != old.session(epochSecond: Self.midnight + 86_340))
        let fixed = try #require(Tour.parse("0000/2400"))
        #expect(fixed.session(epochSecond: Self.midnight + 60) == fixed.session(epochSecond: Self.midnight + 86_340))
    }

    /// A station is a dupe within a UTC day (also from 00:01 to 23:59) and counts again the next day.
    @Test func dupesAreOncePerUtcDay() throws {
        let s = try ArrlVhfContestsTests.session("wwa", myGrid: "JN89AA")
        s.setTour(Tour.fromDefinition(s.definition))
        func qso(at second: Int64) throws -> ContestSession.LogResult {
            try s.log(call: "II1WWA", band: "20m", mode: "CW", receivedRaw: SessionFixture.raw(("rst", "59")),
                      at: Date(timeIntervalSince1970: TimeInterval(second)))
        }
        let first = try qso(at: Self.midnight + 60)
        let sameDay = try qso(at: Self.midnight + 86_340)
        let nextDay = try qso(at: Self.midnight + 86_400 + 60)
        #expect(!first.dupe)
        #expect(sameDay.dupe)
        #expect(!nextDay.dupe)
    }
}
