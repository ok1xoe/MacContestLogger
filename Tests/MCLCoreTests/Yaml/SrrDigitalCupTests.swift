import Foundation
import Testing
@testable import MCLCore

/// SRR Digital Cup (RTTY45, regulation of 2025): two rounds, a station once per band and round, points by the
/// distance to the worked locator (to 1 km), 100 points for each large square on each band.
@Suite struct SrrDigitalCupTests {

    typealias Batch = DxlogBatchTwoConstructTests

    /// 2026-11-28 00:00 UTC, a Saturday; `day` 1 is the Sunday.
    static let saturday: Int64 = 1_795_824_000

    static func at(_ day: Int64, _ hhmm: Int64) -> Int64 {
        saturday + day * 86_400 + (hhmm / 100) * 3_600 + (hhmm % 100) * 60
    }

    /// The station sits in JO70.
    static func session() throws -> ContestSession {
        try Batch.session("srr-cup")
    }

    @discardableResult
    static func log(_ s: ContestSession, _ call: String, _ loc: String, _ day: Int64 = 0, _ hhmm: Int64 = 1500,
                    band: String = "80m") throws -> ContestSession.LogResult {
        var raw = JavaLinkedMap<String>()
        raw.put("nr", "012")
        raw.put("loc", loc)
        return try s.log(call: call, band: band, mode: "RTTY", receivedRaw: raw, atEpochSecond: at(day, hhmm),
                         exchangeSent: "001JO70")
    }

    /// The points follow the table of the rules; the distances from JO70 are given in the comments.
    @Test(arguments: [
        ("JO62", 31),    // 262 km
        ("KO85", 35),    // 1566 km
        ("LP68", 38),    // 2849 km
        ("MO06", 42),    // 3054 km
        ("MN87", 47),    // 4402 km
        ("OO22", 52),    // 5810 km
        ("FN31", 57),    // 6464 km
        ("PN13", 62),    // 7465 km
    ] as [(String, Int)])
    func pointsByDistance(loc: String, points: Int) throws {
        let s = try Self.session()
        #expect(Int(try Self.log(s, "RA3ABC", loc).points) == points, "\(loc)")
    }

    /// The distance is determined to 1 km: 1000.3 km is "1000 and less", 1000.8 km is 1001 km.
    @Test func distanceIsRoundedToAKilometre() throws {
        let s = try Self.session()
        #expect(Int(try Self.log(s, "RA3ABC", "JN42").points) == 31, "1000.3 km")
        #expect(Int(try Self.log(s, "RA3DEF", "JN71").points) == 35, "1000.8 km")
    }

    /// Two rounds (Saturday 15:00-18:59 and Sunday 06:00-09:59): a station once per band and round, a QSO outside
    /// the rounds scores nothing, a large square counts once per band for the whole contest.
    @Test func roundsAndDupes() throws {
        let s = try Self.session()
        let first = try Self.log(s, "RA3ABC", "KO85", 0, 1505)
        #expect(first.points == 35 && SessionFixture.newMultipliers(first) == 1)
        #expect(try Self.log(s, "RA3ABC", "KO85", 0, 1859).dupe, "the same round")
        #expect(!(try Self.log(s, "RA3ABC", "KO85", 0, 1600, band: "40m")).dupe, "another band")
        #expect(try Self.log(s, "RA3ABC", "KO85", 0, 1459).points == 0, "before the first round")
        #expect(try Self.log(s, "RA3ABC", "KO85", 0, 1900).points == 0, "after the first round")
        #expect(try Self.log(s, "RA3ABC", "KO85", 1, 559).points == 0, "before the second round")
        let second = try Self.log(s, "RA3ABC", "KO85", 1, 600)
        #expect(!second.dupe && second.points == 35, "the second round: the station again")
        #expect(SessionFixture.newMultipliers(second) == 0, "a large square counts once per band for the whole contest")
        #expect(try Self.log(s, "RA3ABC", "KO85", 1, 1000).points == 0, "after the second round")
        let score = try s.score()
        // points 35 (80 m) + 35 (40 m) + 35 (80 m, second round); large squares KO on 80 m and on 40 m
        #expect(score.total == 105 + 200, "\(score.total)")
    }

    /// The definition names the organizer and the rules, and needs the engine level 2 (`inPeriods`), so rc1 does
    /// not list it.
    @Test func definitionIsPublishedForTheNewEngineOnly() throws {
        let definition = try ContestDefinitionLoader.loadFile(
            PublishedContestDataTests.root.appendingPathComponent("contests/srr-cup.yaml"))
        #expect(definition.metadata?.organizer?.isEmpty == false)
        #expect(definition.metadata?.officialUrl?.contains("srr.ru") == true)
        #expect(PublishedContestDataTests.rc1Incompatible.contains("contests/srr-cup.yaml"))
    }
}
