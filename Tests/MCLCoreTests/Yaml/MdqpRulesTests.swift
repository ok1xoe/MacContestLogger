import Foundation
import Testing
@testable import MCLCore

/// Maryland-DC QSO Party (rules revised 6 August 2024): CW 3 / phone 1 points, power and station category factors,
/// the 25 jurisdictions as a multiplier for everybody, states, provinces and countries for Maryland and DC stations,
/// a bonus of 50 for W3VPR and 250 / 500 for 13 / 25 jurisdictions added after the multiplication (MCL-282).
@Suite struct MdqpRulesTests {

    /// 2026-08-08 15:00 UTC, the second Saturday of August.
    private static let at = Date(timeIntervalSince1970: 1_786_201_200)

    private static func session(myCall: String, section: String) throws -> ContestSession {
        let dxcc = try SessionFixture.dxcc()
        let root: URL = PublishedContestDataTests.root
        let registry = try MultiplierSetRegistry(dxcc: dxcc).loadDir(root.appendingPathComponent("multipliers"))
        let definition = try ContestDefinitionLoader.loadFile(root.appendingPathComponent("contests/mdqp.yaml"))
        return ContestSession(definition: definition, dxcc: dxcc, registry: registry, myCall: myCall,
                              mySection: section)
    }

    @discardableResult
    private static func log(_ s: ContestSession, _ call: String, _ qth: String, band: String = "20m",
                            mode: String = "CW") throws -> ContestSession.LogResult {
        try s.log(call: call, band: band, mode: mode, receivedRaw: SessionFixture.raw(("qth", qth)), at: at)
    }

    private static let jurisdictions = ["ALY", "ANA", "BAL", "BCT", "CLV", "CLN", "CRL", "CEC", "CHS", "DRC", "FRD", "GAR",
                                        "HFD", "HWD", "KEN", "MON", "PGE", "QAN", "STM", "SMR", "TAL", "WAS", "WIC", "WRC",
                                        "WDC"]

    @Test func theCountySetHasTheTwentyFiveJurisdictions() throws {
        let registry = try MultiplierSetRegistry(dxcc: try SessionFixture.dxcc())
            .loadDir(PublishedContestDataTests.root.appendingPathComponent("multipliers"))
        #expect(try registry.get("mdqp_counties").values.compactMap(\.key) == Self.jurisdictions)
    }

    /// An outside station: CW 3, phone 1, only MDC stations count, power and station factors, counties only.
    @Test func outOfStateStationScoresMdcContactsOnly() throws {
        let s = try Self.session(myCall: "K1TTT", section: "CT")
        s.setCategory(["POWER": "QRP", "STATION": "ROVER"])
        let cw = try Self.log(s, "W3AAA", "ANA")
        let phone = try Self.log(s, "W3BBB", "BAL", mode: "SSB")
        let other = try Self.log(s, "W1AW", "CT")
        #expect(cw.points == 3 * 3 * 4 && phone.points == 1 * 3 * 4)
        #expect(other.points == 0, "an outside station works MDC only")
        let score = try s.score()
        #expect(score.multTotal == 2)
        #expect(score.total == (36 + 12) * 2)
    }

    /// A Maryland station counts states (Hawaii yes, Maryland no), provinces and countries.
    @Test func mdcStationCountsStatesProvincesAndCountries() throws {
        let s = try Self.session(myCall: "W3VPR", section: "MDC")
        s.setCategory(["POWER": "LOW", "STATION": "FIXED"])
        let news = try [Self.log(s, "K1ABC", "CT"), Self.log(s, "K6XYZ", "HI", band: "40m"),
                        Self.log(s, "VE3ABC", "ON"), Self.log(s, "DL1ABC", "GERMANY"), Self.log(s, "W3AAA", "ANA"),
                        Self.log(s, "W3BBB", "MD")].map(SessionFixture.newMultipliers)
        #expect(news == [1, 1, 1, 1, 1, 0], "\(news)")
        let again = try Self.log(s, "K1ABC", "CT", band: "40m")
        #expect(again.points == 3 * 2)
        let score = try s.score()
        #expect(score.multTotal == 5, "CT, HI, ON, Germany, ANA")
        #expect(score.qsoPoints == 7 * 6)
        #expect(score.total == 42 * 5)
    }

    @Test func bonusesAreAddedAfterTheMultiplication() throws {
        let s = try Self.session(myCall: "K1TTT", section: "CT")
        try Self.log(s, "W3VPR", "ANA")
        var score = try s.score()
        #expect(score.total == 3 * 1 + 50)
        for (i, county) in Self.jurisdictions.enumerated() where i < 13 {
            try Self.log(s, "W3A\(i)Z", county)
        }
        score = try s.score()
        #expect(score.multTotal == 13)
        #expect(score.total == 14 * 3 * 13 + 50 + 250)
        for (i, county) in Self.jurisdictions.enumerated() where i >= 13 {
            try Self.log(s, "W3A\(i)Z", county)
        }
        score = try s.score()
        #expect(score.multTotal == 25)
        #expect(score.total == 26 * 3 * 25 + 50 + 500)
    }

    /// Once per band and mode group; a rover in another jurisdiction is a new station.
    @Test func dupesArePerBandAndModeGroup() throws {
        let s = try Self.session(myCall: "K1TTT", section: "CT")
        let first = try Self.log(s, "W3AAA", "ANA", mode: "SSB")
        let again = try Self.log(s, "W3AAA", "ANA", mode: "FM")
        let cw = try Self.log(s, "W3AAA", "ANA")
        let rover = try Self.log(s, "W3AAA", "BAL", mode: "SSB")
        #expect(first.points == 1 && again.dupe && !cw.dupe && !rover.dupe)
    }
}
