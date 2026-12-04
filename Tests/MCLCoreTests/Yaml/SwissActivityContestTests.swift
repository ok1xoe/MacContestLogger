import Foundation
import Testing
@testable import MCLCore

/// Swiss Activity Contest, checked against the organizer's rules of 2027: the bands (50 to 1296 MHz), the modes,
/// the three mode groups of the dupe check, the optional canton and the three kinds of bonus.
@Suite struct SwissActivityContestTests {

    typealias Batch = CalendarContestDefinitionsTests

    static let noon: Int64 = 1_795_867_200

    static func session() throws -> ContestSession {
        try Batch.session("swiss-activity-contest", myCall: "OK1XOE", myGrid: "JN47AA")
    }

    @discardableResult
    static func log(_ s: ContestSession, _ call: String, _ grid: String, _ canton: String? = nil,
                    band: String = "6m", mode: String = "CW", _ minute: Int64 = 0) throws -> ContestSession.LogResult {
        var raw = JavaLinkedMap<String>()
        raw.put("rst", "59")
        raw.put("grid", grid)
        if let canton { raw.put("exch", canton) }
        return try s.log(call: call, band: band, mode: mode, receivedRaw: raw, atEpochSecond: noon + minute * 60,
                         exchangeSent: "59 1")
    }

    @Test func bandsAndModesFollowTheRules() throws {
        let definition = try ContestDefinitionLoader.loadFile(
            PublishedContestDataTests.root.appendingPathComponent("contests/swiss-activity-contest.yaml"))
        let bands: [String] = definition.bands?.compactMap { $0 } ?? []
        let modes: [String] = definition.modes?.compactMap { $0 } ?? []
        #expect(bands == ["6m", "2m", "70cm", "23cm"])
        #expect(modes == ["CW", "SSB", "FM", "RTTY", "PSK"])
    }

    @Test func theAreaSetUsesTheCantonCodes() throws {
        let csv = try String(contentsOf: PublishedContestDataTests.root
            .appendingPathComponent("multipliers/swiss_activity_contest_areas.csv"), encoding: .utf8)
        let codes = csv.split(separator: "\n").filter { !$0.hasPrefix("#") }.map { $0.split(separator: ",")[0] }
        #expect(codes == ["VS", "TI", "UR", "GR"])
    }

    /// 250 for the first QSO with each of the eight squares, 250 for each of the four cantons, a further 1000 for
    /// JN56 and JN35; every one of them once.
    @Test func bonusesCountTheFirstQsoOnly() throws {
        let s = try Self.session()
        let both = try Self.log(s, "HB9AAA", "JN56AA", "VS", 0)
        #expect(SessionFixture.newMultipliers(both) == 3, "canton, square and the extra bonus")
        let square = try Self.log(s, "HB9BBB", "JN45AA", "BE", 1)
        #expect(SessionFixture.newMultipliers(square) == 1, "a square of the list, a canton outside it")
        let extra = try Self.log(s, "HB9CCC", "JN35BB", "TI", 2)
        #expect(SessionFixture.newMultipliers(extra) == 3)
        let again = try Self.log(s, "HB9DDD", "JN56CC", "VS", 3)
        #expect(SessionFixture.newMultipliers(again) == 0, "the same square and canton again")
        let outside = try Self.log(s, "HB9EEE", "JN48AA", "ZH", 4)
        #expect(SessionFixture.newMultipliers(outside) == 0, "JN48 is no bonus square")
        let otherBand = try Self.log(s, "HB9AAA", "JN56AA", "VS", band: "2m", 5)
        #expect(SessionFixture.newMultipliers(otherBand) == 3, "the bonuses are per band")
        let score = try s.score()
        // canton bonuses VS, TI (6 m) and VS (2 m); squares JN56, JN45, JN35 (6 m) and JN56 (2 m); extra JN56, JN35, JN56
        #expect(score.multTotal == 3 + 4 + 3, "\(score)")
        #expect(Int64(score.total) - Int64(score.qsoPoints) == 3 * 250 + 4 * 250 + 3 * 1000, "\(score)")
    }

    @Test func aForeignStationSendsNoCantonAndScoresNoBonus() throws {
        let s = try Self.session()
        let result = try Self.log(s, "DL1ABC", "JN58AA", nil, 0)
        #expect(!result.dupe && SessionFixture.newMultipliers(result) == 0 && result.points > 0)
        let squareOfAForeigner = try Self.log(s, "DL2ABC", "JN56AA", nil, 1)
        #expect(SessionFixture.newMultipliers(squareOfAForeigner) == 0, "a bonus needs a Swiss station")
    }

    /// The rules ask for the six-character locator; the canton is optional.
    @Test func theLocatorHasSixCharactersAndTheCantonIsOptional() throws {
        let definition = try Self.session().definition
        let engine = ExchangeEngine()
        let grid = try #require(definition.exchange?.received?.compactMap { $0 }.first { $0.id == "grid" })
        let canton = try #require(definition.exchange?.received?.compactMap { $0 }.first { $0.id == "exch" })
        #expect(try engine.parse(grid, "JN45LX").valid)
        #expect(try engine.parse(grid, "jn45lx").valid)
        #expect(try !engine.parse(grid, "JN45").valid, "four characters")
        #expect(canton.required == false)
    }

    /// Once per band in each of CW, phone and digital (RTTY and PSK are one group).
    @Test func dupeCountsTheThreeModeGroupsOnEachBand() throws {
        let s = try Self.session()
        #expect(try !Self.log(s, "HB9AAA", "JN47BB", "ZH", mode: "CW", 0).dupe)
        #expect(try Self.log(s, "HB9AAA", "JN47BB", "ZH", mode: "CW", 1).dupe)
        #expect(try !Self.log(s, "HB9AAA", "JN47BB", "ZH", mode: "SSB", 2).dupe)
        #expect(try Self.log(s, "HB9AAA", "JN47BB", "ZH", mode: "FM", 3).dupe, "FM is phone")
        #expect(try !Self.log(s, "HB9AAA", "JN47BB", "ZH", mode: "RTTY", 4).dupe)
        #expect(try Self.log(s, "HB9AAA", "JN47BB", "ZH", mode: "PSK", 5).dupe, "RTTY and PSK are one group")
        #expect(try !Self.log(s, "HB9AAA", "JN47BB", "ZH", band: "2m", mode: "CW", 6).dupe)
    }

    @Test func theDefinitionIsInTheLevelTwoIndexOnly() throws {
        let root = PublishedContestDataTests.root
        let v2 = try String(contentsOf: root.appendingPathComponent("index-v2.txt"), encoding: .utf8)
        let v1 = try String(contentsOf: root.appendingPathComponent("index.txt"), encoding: .utf8)
        #expect(v2.contains("contests/swiss-activity-contest.yaml\n"))
        #expect(!v1.contains("contests/swiss-activity-contest.yaml"))
        #expect(PublishedContestDataTests.rc1Incompatible.contains("contests/swiss-activity-contest.yaml"))
    }
}
