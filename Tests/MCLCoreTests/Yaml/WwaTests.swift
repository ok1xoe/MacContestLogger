import Foundation
import Testing
@testable import MCLCore

/// World Wide Award (the rules of 2027): points by mode on each band, each special station once a UTC day on each
/// band and mode, no multipliers, the score is the sum of the points.
@Suite struct WwaTests {

    static let day1 = Date(timeIntervalSince1970: 1_798_848_000 + 12 * 3600)   // 2027-01-02 12:00 UTC
    static let day2 = day1.addingTimeInterval(24 * 3600)

    private func log(_ s: ContestSession, _ call: String, _ band: String, _ mode: String,
                     at: Date = day1) throws -> ContestSession.LogResult {
        try s.log(call: call, band: band, mode: mode, receivedRaw: SessionFixture.raw(("rst", "59")), at: at)
    }

    /// 10 for CW, 5 for SSB, RTTY and PSK, 2 for FT8, FT4 and FT2 (each pinned from the rules).
    @Test func pointsFollowTheMode() throws {
        let s = try ArrlVhfContestsTests.session("wwa", myGrid: "JN89AA")
        let expected: [(String, Int)] = [("CW", 10), ("SSB", 5), ("RTTY", 5), ("PSK", 5),
                                         ("FT8", 2), ("FT4", 2), ("FT2", 2)]
        for (mode, points) in expected {
            let qso = try log(s, "II1WWA", "20m", mode)
            #expect(Int(qso.points) == points, Comment(rawValue: mode))
        }
    }

    /// The same station is worth the points again on another band, and the score is the plain sum (no multiplier).
    @Test func scoreIsTheSumOfThePoints() throws {
        let s = try ArrlVhfContestsTests.session("wwa", myGrid: "JN89AA")
        _ = try log(s, "II1WWA", "20m", "CW")
        _ = try log(s, "II1WWA", "40m", "CW")
        _ = try log(s, "DU0WWA", "40m", "SSB")
        let score = try s.score()
        #expect(score.total == 25 && score.qsoPoints == 25 && score.multTotal == 0)
    }

    /// Once a day on each band and mode: a repeat on the same day is a dupe, the next UTC day and another mode or
    /// band are not.
    @Test func dupesArePerDayBandAndMode() throws {
        let s = try ArrlVhfContestsTests.session("wwa", myGrid: "JN89AA")
        // the app starts the sessions of the definition (UTC days) when it opens the contest
        s.setTour(Tour.fromDefinition(s.definition))
        let first = try log(s, "II1WWA", "20m", "CW")
        let again = try log(s, "II1WWA", "20m", "CW")
        let otherMode = try log(s, "II1WWA", "20m", "SSB")
        let otherBand = try log(s, "II1WWA", "15m", "CW")
        let nextDay = try log(s, "II1WWA", "20m", "CW", at: Self.day2)
        #expect(!first.dupe && first.points == 10)
        #expect(again.dupe && again.points == 0)
        #expect(!otherMode.dupe && !otherBand.dupe)
        #expect(!nextDay.dupe && nextDay.points == 10)
    }

    /// Falsifiable twin: without the sessions of the definition the next day's repeat is a dupe, so the sessions are
    /// what lets the same station count once a day.
    @Test func withoutSessionsTheNextDayIsADupe() throws {
        let s = try ArrlVhfContestsTests.session("wwa", myGrid: "JN89AA")
        _ = try log(s, "II1WWA", "20m", "CW")
        let nextDay = try log(s, "II1WWA", "20m", "CW", at: Self.day2)
        #expect(nextDay.dupe)
    }

    /// The definition names the HF bands of the rules only (not 30, 17 and 12 m) and the 31 days of January.
    @Test func bandsAndPeriodMatchTheRules() throws {
        let root = PublishedContestDataTests.root
        let def = try ContestDefinitionLoader.loadFile(root.appendingPathComponent("contests/wwa.yaml"))
        #expect(def.bands?.compactMap { $0 } == ["80m", "40m", "20m", "15m", "10m"])
        #expect(def.period?.durationHours == 31 * 24)
        // published for rc1 too: it uses no level-2 key
        #expect(!PublishedContestDataTests.rc1Incompatible.contains("contests/wwa.yaml"))
    }
}
