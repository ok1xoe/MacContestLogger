import Foundation
import Testing
@testable import MCLCore

/// SCRY RTTYops WW DX RTTY Contest, checked against the organizer's rules: two periods with a break between them,
/// QSO points by band, own country, continent and the Scandinavian and Baltic call areas, the licence year as
/// multiplier 1 and the prefixes of that area (for stations outside it) as multiplier 2, both once per band and period.
@Suite struct RttyopsWwTests {

    typealias Periods = PeriodLengthByModeTests

    static func session() throws -> ContestSession {
        try Periods.Batch.session("rttyops-ww")
    }

    /// `day` -1 is the Friday of the contest weekend, 0 the Saturday, 1 the Sunday, 2 the Monday.
    @discardableResult
    static func log(_ s: ContestSession, _ call: String, _ year: String, _ day: Int64, _ hhmm: Int64,
                    band: String = "80m") throws -> ContestSession.LogResult {
        try Periods.log(s, call, [("year", year)], band: band, mode: "RTTY", at: Periods.at(day, hhmm), sent: "599 1990")
    }

    @Test func theRulesArePinned() throws {
        let d = try Self.session().definition
        #expect(d.requires?.engine == 2)
        #expect(d.bands?.compactMap { $0 } == ["160m", "80m", "40m", "20m", "15m", "10m"])
        #expect(d.modes?.compactMap { $0 } == ["RTTY"])
        #expect(d.workable?.inPeriods?.compactMap { $0 } == ["FRI 2200-SAT 1159", "SUN 1200-SUN 2359"])
        #expect(d.cabrillo?.sentOrder == ["rst", "year"])
        #expect(d.metadata?.organizer == "RTTYops")
    }

    /// The points of the rules' table for a Czech station: own country, own continent, other continents and the
    /// Scandinavian and Baltic call areas (SP1 and SP2 only) on the three groups of bands.
    @Test func pointsFollowTheRulesTable() throws {
        let expected: [(call: String, band: String, points: Int)] = [
            ("OK2ABC", "160m", 5), ("OK2ABC", "40m", 6), ("OK2ABC", "15m", 1),
            ("DL1ABC", "80m", 5), ("DL1ABC", "40m", 6), ("DL1ABC", "10m", 2),
            ("K1ABC", "160m", 15), ("K1ABC", "40m", 10), ("K1ABC", "20m", 3),
            ("OH2ABC", "80m", 8), ("OH2ABC", "40m", 8), ("OH2ABC", "20m", 5),
            ("SQ1ABC", "160m", 8), ("SQ2ABC", "20m", 5), ("SQ3ABC", "80m", 5), ("SQ3ABC", "20m", 2),
        ]
        for (index, row) in expected.enumerated() {
            let s = try Self.session()
            let qso = try Self.log(s, row.call, "1990", -1, 2230 + Int64(index), band: row.band)
            #expect(Int(qso.points) == row.points, Comment(rawValue: "\(row.call) \(row.band)"))
        }
    }

    /// Every prefix of the Scandinavian and Baltic list, written with its own country, scores 5 points on 20 m,
    /// a neighbour that is not on the list scores 2.
    @Test func scandinavianAndBalticAreaIsTheListedCountries() throws {
        let inside = ["ES1ABC", "JW5ABC", "JX7ABC", "LA1ABC", "LY1ABC", "OH2ABC", "OH0ABC", "OJ0ABC", "OX3ABC",
                      "OY1ABC", "OZ1ABC", "SM5ABC", "TF3ABC", "YL2ABC", "SQ1ABC", "SN2ABC"]
        let outside = ["DL1ABC", "SQ3ABC", "UA1ABC", "G3ABC", "EA3ABC"]
        let s = try Self.session()
        for (index, call) in (inside + outside).enumerated() {
            let qso = try Self.log(s, call, "1990", -1, 2230 + Int64(index), band: "20m")
            #expect(Int(qso.points) == (inside.contains(call) ? 5 : 2), Comment(rawValue: call))
        }
    }

    /// Two periods, each with its own dupes and multipliers; a QSO between them and outside them scores nothing.
    @Test func periodsCountSeparately() throws {
        let s = try Self.session()
        let a = try Self.log(s, "DL1ABC", "1990", -1, 2230)
        #expect(a.points == 5 && SessionFixture.newMultipliers(a) == 1, "the year; a German prefix is no multiplier")
        let b = try Self.log(s, "OH2ABC", "1990", -1, 2300)
        #expect(b.points == 8 && SessionFixture.newMultipliers(b) == 1, "the year is known, the prefix OH2 is new")
        #expect(try Self.log(s, "OH2ABC", "1990", -1, 2310).dupe, "the same band in the same period")
        let c = try Self.log(s, "OH2ABC", "1990", -1, 2320, band: "40m")
        #expect(c.points == 8 && SessionFixture.newMultipliers(c) == 2, "year and prefix again on another band")
        let d = try Self.log(s, "K1ABC", "1985", 0, 30)
        #expect(d.points == 15 && SessionFixture.newMultipliers(d) == 1, "after midnight, still the first period")
        let e = try Self.log(s, "SQ1ABC", "1970", 0, 1130)
        #expect(e.points == 8 && SessionFixture.newMultipliers(e) == 2, "SP1 is Scandinavian: year and prefix")
        let f = try Self.log(s, "SQ3ABC", "1970", 0, 1159)
        #expect(f.points == 5 && SessionFixture.newMultipliers(f) == 0, "SP3 is not: no prefix multiplier")
        let g = try Self.log(s, "OK2ABC", "2001", 0, 1100, band: "20m")
        #expect(g.points == 1 && SessionFixture.newMultipliers(g) == 1, "a Czech station is outside the area")
        // the break between the periods
        let between = try Self.log(s, "DL2ABC", "1990", 0, 1300)
        #expect(between.points == 0 && !between.workable)
        #expect(!(try Self.log(s, "DL3ABC", "1990", 1, 1159)).workable, "a minute before the second period")
        // the second period: everything counts anew
        let h = try Self.log(s, "OH2ABC", "1990", 1, 1230)
        #expect(!h.dupe && h.points == 8 && SessionFixture.newMultipliers(h) == 2, "year and prefix anew")
        let i = try Self.log(s, "DL1ABC", "1990", 1, 2359)
        #expect(!i.dupe && i.points == 5 && SessionFixture.newMultipliers(i) == 0, "the last minute counts")
        #expect(!(try Self.log(s, "DL4ABC", "1990", 2, 0)).workable, "after the second period")
        #expect(!(try Self.log(s, "DL5ABC", "1990", -1, 2159)).workable, "before the first period")
        // QSO points 5 + 8 + 8 + 15 + 8 + 5 + 1 + 8 + 5 = 63; multipliers 1 + 1 + 2 + 1 + 2 + 0 + 1 + 2 + 0 = 10
        let score = try s.score()
        #expect(score.qsoPoints == 63 && score.multTotal == 10 && score.total == 630, "\(score)")
    }

    /// A station in the Scandinavian and Baltic area gets no prefix multiplier, only the years; for a station outside
    /// it the prefix of a Norwegian station is one.
    @Test func prefixMultiplierIsForStationsOutsideTheArea() throws {
        for (own, expected) in [("LA1XYZ", 1), ("SM5XYZ", 1), ("OK1XOE", 2), ("W1AW", 2)] {
            let s = try CalendarContestDefinitionsTests.session("rttyops-ww", myCall: own)
            let qso = try Self.log(s, "OH2ABC", "1990", -1, 2230, band: "20m")
            #expect(SessionFixture.newMultipliers(qso) == expected, Comment(rawValue: own))
            #expect(qso.points == 5, Comment(rawValue: own))
        }
    }
}
