import Foundation
import Testing
@testable import MCLCore

/// Open Ukraine RTTY Championship, checked against the published rules: four rounds of three hours (the low bands on
/// Saturday 18:00-20:59 and 21:00-23:59, the high bands on Sunday 08:00-10:59 and 11:00-13:59), a station once per band
/// in every round, 2 points per QSO and 10 for each new region on each band in each round.
@Suite struct UrOpenRttyTests {

    typealias Batch = DxlogBatchTwoConstructTests

    /// 2027-03-06 00:00 UTC, a Saturday.
    static let saturday: Int64 = 1_804_291_200

    static func at(_ day: Int64, _ hhmm: Int64) -> Int64 {
        saturday + day * 86_400 + (hhmm / 100) * 3_600 + (hhmm % 100) * 60
    }

    static func log(_ s: ContestSession, _ call: String, _ region: String, _ day: Int64, _ hhmm: Int64,
                    band: String) throws -> ContestSession.LogResult {
        var raw = JavaLinkedMap<String>()
        raw.put("reg", region)
        raw.put("nr", "012")
        return try s.log(call: call, band: band, mode: "RTTY", receivedRaw: raw, atEpochSecond: at(day, hhmm),
                         exchangeSent: "PO 001")
    }

    @Test func lowBandRoundsAreWorkedAnew() throws {
        let s = try Batch.session("ur-open-r")
        let first = try Self.log(s, "UT1ABC", "KI", 0, 1800, band: "80m")
        #expect(first.points == 2 && SessionFixture.newMultipliers(first) == 1, "2 points and a new region: \(first.points)")
        #expect(try Self.log(s, "UT1ABC", "KI", 0, 2059, band: "80m").dupe, "the same round")
        let again = try Self.log(s, "UT1ABC", "KI", 0, 2100, band: "80m")
        #expect(!again.dupe && SessionFixture.newMultipliers(again) == 1, "the second round: the station and the region count anew")
        #expect(SessionFixture.newMultipliers(try Self.log(s, "UT2ABC", "KI", 0, 2110, band: "80m")) == 0, "already counted")
        #expect(SessionFixture.newMultipliers(try Self.log(s, "UT3ABC", "KI", 0, 2120, band: "160m")) == 1, "each band")
        #expect(try Self.log(s, "UT1ABC", "KI", 0, 2359, band: "80m").dupe)
    }

    @Test func highBandRoundsAreWorkedAnew() throws {
        let s = try Batch.session("ur-open-r")
        #expect(SessionFixture.newMultipliers(try Self.log(s, "DL1ABC", "NW", 1, 800, band: "20m")) == 1)
        #expect(try Self.log(s, "DL1ABC", "NW", 1, 1059, band: "20m").dupe)
        let second = try Self.log(s, "DL1ABC", "NW", 1, 1100, band: "20m")
        #expect(!second.dupe && second.points == 2 && SessionFixture.newMultipliers(second) == 1)
        #expect(!(try Self.log(s, "DL1ABC", "NW", 1, 1105, band: "15m")).dupe, "another band")
    }

    /// 40 m is in both parts: the Saturday round and the Sunday round are separate sessions.
    @Test func fortyMetersIsWorkedInBothParts() throws {
        let s = try Batch.session("ur-open-r")
        _ = try Self.log(s, "OK1ABC", "PR", 0, 2300, band: "40m")
        let sunday = try Self.log(s, "OK1ABC", "PR", 1, 800, band: "40m")
        #expect(!sunday.dupe && sunday.points == 2)
    }

    /// A QSO in a break, before or after the rounds, or on a band of the other part is logged but scores nothing.
    @Test func qsoOutsideTheRoundsScoresNothing() throws {
        let s = try Batch.session("ur-open-r")
        #expect(try Self.log(s, "UT1ABC", "KI", 0, 1759, band: "80m").points == 0, "before the first round")
        #expect(try Self.log(s, "UT1ABC", "KI", 0, 1900, band: "20m").points == 0, "a high band on Saturday")
        #expect(try Self.log(s, "UT1ABC", "KI", 1, 900, band: "80m").points == 0, "a low band on Sunday")
        #expect(try Self.log(s, "UT1ABC", "KI", 1, 700, band: "20m").points == 0, "before the high part")
        #expect(try Self.log(s, "UT1ABC", "KI", 1, 1400, band: "20m").points == 0, "after the last round")
        #expect(try s.score().total == 0)
    }

    @Test func scoreIsQsoPointsPlusTenPerNewRegion() throws {
        let s = try Batch.session("ur-open-r")
        _ = try Self.log(s, "UT1ABC", "KI", 0, 1805, band: "80m")      // new region
        _ = try Self.log(s, "UT2ABC", "ki", 0, 1810, band: "80m")      // the same region in lower case
        _ = try Self.log(s, "UT3ABC", "PO", 0, 1815, band: "80m")      // new region
        _ = try Self.log(s, "UT1ABC", "KI", 0, 2105, band: "80m")      // new region: the second round
        _ = try Self.log(s, "DL1ABC", "NW", 1, 805, band: "10m")       // new region
        // 5 QSOs x 2 points + 4 new regions x 10
        let score = try s.score()
        #expect(score.total == 10 + 40, "\(score.total)")
    }

    @Test func publishedDefinitionNamesTheRules() throws {
        let definition = try ContestDefinitionLoader.loadFile(
            PublishedContestDataTests.root.appendingPathComponent("contests/ur-open-r.yaml"))
        #expect(definition.cabrillo?.contestName == "UKR-CHAMP-RTTY")
        #expect(definition.modes?.compactMap { $0 } == ["RTTY"])
        #expect(definition.bands?.compactMap { $0 } == ["160m", "80m", "40m", "20m", "15m", "10m"])
        #expect(definition.metadata?.officialUrl == "http://krs.ho.ua/openrtty/Rules.html")
    }
}
