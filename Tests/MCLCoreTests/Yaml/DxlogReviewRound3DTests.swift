import Foundation
import Testing
@testable import MCLCore

/// Round 3 of the review of the converted definitions against the official rules (MCL-226), group D: the corrected
/// rules are exercised here, the pinned sample scores stay in `dxlog-batch1-samples.json`.
@Suite struct DxlogReviewRound3DTests {

    typealias Batch = DxlogBatchOneDefinitionsTests

    static func definition(_ id: String) throws -> ContestDefinition {
        try ContestDefinitionLoader.loadFile(PublishedContestDataTests.root.appendingPathComponent("contests/\(id).yaml"))
    }

    /// The definitions checked against the organizer's rules and the length of their period.
    static let periods: [(String, Int)] = [
        ("ural-cup", 4), ("ukrainian-dx-classic-rtty", 24), ("wapc-dx", 24), ("yb-dx-ssb", 24),
        ("yu-ukt-aktiviti", 5), ("vhf-kup-srrs", 24), ("tesla-memorial-vushf", 24), ("rlp-activity-2m", 2),
        ("rlp-activity-80-10m", 2), ("ref-thf", 24), ("uska-field-day", 24),
    ]

    static let verified = [
        "r3r-wolf-hunt", "ural-cup", "ukrainian-dx-classic-rtty", "wapc-dx", "yb-dx-ssb", "yu-ukt-aktiviti",
        "vhf-kup-srrs", "tesla-memorial-vushf", "rlp-activity-2m", "rlp-activity-70cm", "rlp-activity-80-10m",
        "ref-thf", "uska-field-day", "uska-christmas",
    ]

    @Test(arguments: periods)
    func periodsFollowTheRules(id: String, hours: Int) throws {
        #expect(try Self.definition(id).period?.durationHours == hours, "\(id)")
    }

    @Test(arguments: verified)
    func verifiedDefinitionsNameTheirOrganizerAndDescribeTheRules(id: String) throws {
        let metadata = try #require(try Self.definition(id).metadata)
        #expect(metadata.organizer?.isEmpty == false, "\(id): organizer")
        #expect(metadata.officialUrl?.hasPrefix("http") == true, "\(id): official URL")
        let description = metadata.description ?? ""
        #expect(description.count > 200 && !description.contains("Score: QSO points times multipliers"), "\(id): description")
    }

    /// Ural Cup: the exchange is the two-letter sector and a serial number, there is no signal report; every station
    /// is worth 10 more points on each band, sectors count once per band.
    @Test func uralCupExchangeHasNoReportAndBonusPerStationAndBand() throws {
        let definition = try Self.definition("ural-cup")
        #expect(definition.exchange?.received?.compactMap { $0?.id } == ["exch", "nr"])
        let s = try Batch.session("ural-cup", own: "OK1XOE")
        func qso(_ call: String, _ sector: String, _ band: String, _ minute: Int64) throws -> ContestSession.LogResult {
            try CalendarContestDefinitionsTests.log(s, call, [("exch", sector), ("nr", "12")], band: band, mode: "CW", minute: minute, sent: "QX 1")
        }
        let first = try qso("UA9AAA", "MO", "40m", 0)
        #expect(Int(first.points) == 1 && SessionFixture.newMultipliers(first) == 2, "the sector and the station bonus")
        let sameSector = try qso("UA9BBB", "MO", "40m", 1)
        #expect(SessionFixture.newMultipliers(sameSector) == 1, "the sector counts once per band, the new station gives its bonus")
        let otherBand = try qso("UA9AAA", "MO", "20m", 2)
        #expect(!otherBand.dupe && SessionFixture.newMultipliers(otherBand) == 2, "sector and station count again on another band")
        // 3 QSO points x 2 sectors (one per band) + 3 station bonuses x 10
        #expect(Int(try s.score().total) == 3 * 2 + 3 * 10)
    }

    /// WAPC: a station may be worked once in CW and once in SSB on the same band.
    @Test func wapcDupesAreScopedByBandAndMode() throws {
        let s = try Batch.session("wapc-dx", own: "OK1XOE")
        func qso(_ mode: String, _ minute: Int64) throws -> ContestSession.LogResult {
            try CalendarContestDefinitionsTests.log(s, "BY1ABC", [("exch", "BJ")], band: "40m", mode: mode, minute: minute, sent: "599 001")
        }
        #expect(try !qso("CW", 0).dupe)
        #expect(try !qso("SSB", 1).dupe, "the other mode is a new QSO")
        #expect(try qso("CW", 2).dupe)
    }

    /// Tesla Memorial: the kilometres are worth 1 point up to 1.3 GHz, 2 on 2.3 GHz, 5 on 5.7 GHz and 10 on 10 GHz
    /// and above.
    @Test func teslaMemorialPointsPerKilometreGrowWithTheBand() throws {
        let s = try Batch.session("tesla-memorial-vushf", own: "OK1XOE")
        func points(_ band: String, _ minute: Int64) throws -> Int {
            Int(try CalendarContestDefinitionsTests.log(s, "YU1ABC", [("nr", "12"), ("grid", "KN04")], band: band, mode: "CW", minute: minute, sent: "599 1").points)
        }
        let base = try points("2m", 0)
        #expect(base > 100)
        #expect(try points("23cm", 1) == base)
        #expect(try points("13cm", 2) == 2 * base)
        #expect(try points("6cm", 3) == 5 * base)
        #expect(try points("3cm", 4) == 10 * base)
        #expect(try points("1.25cm", 5) == 10 * base)
    }

    /// REF THF (French championship): foreign stations score with French stations only.
    @Test func refThfForeignStationsWorkFrenchStationsOnly() throws {
        let foreign = try Batch.session("ref-thf", own: "OK1XOE")
        let french = try CalendarContestDefinitionsTests.log(foreign, "F6ABC", [("nr", "12"), ("grid", "JN18")], band: "2m", mode: "CW", minute: 0, sent: "599 1")
        #expect(Int(french.points) > 0, "a French station is worth 1 point per km to a foreign one")
        let other = try CalendarContestDefinitionsTests.log(foreign, "DL1ABC", [("nr", "13"), ("grid", "JO62")], band: "2m", mode: "CW", minute: 1, sent: "599 2")
        #expect(Int(other.points) == 0, "a foreign station does not count for a foreign one")

        let home = try Batch.session("ref-thf", own: "F5ABC")
        let abroad = try CalendarContestDefinitionsTests.log(home, "DL1ABC", [("nr", "13"), ("grid", "JO62")], band: "2m", mode: "CW", minute: 0, sent: "599 1")
        let domestic = try CalendarContestDefinitionsTests.log(home, "F6ABC", [("nr", "12"), ("grid", "JO62")], band: "2m", mode: "CW", minute: 1, sent: "599 2")
        #expect(Int(abroad.points) > 0)
        #expect(Int(domestic.points) >= 4 * Int(abroad.points) - 3 && Int(domestic.points) <= 4 * Int(abroad.points), "a French station is worth 4 points per km")
    }
}
