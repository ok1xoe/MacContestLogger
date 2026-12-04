import Foundation
import Testing
@testable import MCLCore

/// Points by distance with a decimal logarithm and a fixed worked locator (MCL-267): `log10` in a formula,
/// `perKm.workedLocator`, and the UA1DZ Memorial Cup definition checked against the published regulation.
@Suite struct Ua1dzDistancePointsTests {

    typealias Batch = DxlogBatchTwoConstructTests

    // MARK: - the engine pieces

    @Test func log10IsTheDecimalLogarithm() throws {
        let none = JavaLinkedMap<ExpressionValue>()
        #expect(try Expression.eval("log10(1000)", none) == 3)
        #expect(try Expression.eval("round(10 * log10(1422.3))", none) == 32)
        #expect(try Expression.eval("max(10 * log10(0), 5)", none) == 5, "a zero distance is minus infinity")
    }

    @Test func theNewKeyIsAnEngineLevelTwoKey() {
        #expect(ContestDefinition.engineLevel2Keys.contains("workedLocator"))
        #expect(PublishedContestDataTests.rc1Incompatible.contains("contests/ua1dz.yaml"))
    }

    /// A fixed worked locator replaces the received value, which may not be a locator at all (an RDA code).
    @Test func workedLocatorReplacesTheReceivedValue() throws {
        let yaml = """
        schemaVersion: 1
        requires: { engine: 2 }
        id: fixed-locator-test
        metadata: { name: "Fixed locator test" }
        period: { durationHours: 24 }
        bands: [20m]
        modes: [CW]
        exchange:
          sent: [ { id: rst, type: RST, source: AUTO_RST } ]
          received:
            - { id: rst, type: RST, required: true }
            - { id: loc, type: TEXT, required: true }
        scoring:
          qsoPoints:
            mode: FIRST_MATCH
            default: 0
            rules:
              - { when: { fieldMatches: { field: loc, regex: "^SP[0-9]{2}$" } }, value: { perKm: { field: loc, workedLocator: KO59, factor: 0, formula: "10 * log10(km)" } } }
              - { value: { perKm: { field: loc, factor: 0, formula: "10 * log10(km)" } } }
          total: "qsoPoints"
        dupe: { scope: PER_BAND }
        """
        let definition = try ContestDefinitionLoader.load(Data(yaml.utf8))
        let s = ContestSession(definition: definition, dxcc: DxlogBatchOneDefinitionsTests.dxcc,
                               registry: DxlogBatchOneDefinitionsTests.registry, myCall: "OK1XOE", myGrid: "JO70")
        func log(_ call: String, _ loc: String) throws -> Int32 {
            var raw = JavaLinkedMap<String>()
            raw.put("rst", "599")
            raw.put("loc", loc)
            return try s.log(call: call, band: "20m", mode: "CW", receivedRaw: raw, atEpochSecond: 1_795_910_400,
                             exchangeSent: "599").points
        }
        #expect(try log("R1AAA", "SP12") == 32, "JO70 - KO59, 1422 km")
        #expect(try log("RA3ABC", "KO85") == 32, "JO70 - KO85, 1566 km")
        #expect(try log("RA0ABC", "PN13") == 39, "JO70 - PN13, 7465 km")
    }

    // MARK: - UA1DZ Memorial Cup

    static func log(_ s: ContestSession, _ call: String, _ loc: String, _ minute: Int64 = 0,
                    band: String = "80m", mode: String = "CW") throws -> ContestSession.LogResult {
        try PeriodLengthByModeTests.log(s, call, [("loc", loc)], band: band, mode: mode,
                                        at: PeriodLengthByModeTests.at(1, 1300) + minute * 60, sent: "599 JO70")
    }

    @Test func points() throws {
        let s = try Batch.session("ua1dz")
        // JO70 - KO68 is 1456 km: 10 log10 = 31.6 -> 32
        #expect(try Self.log(s, "RA3ABC", "KO68", 0).points == 32)
        // JO70 - PN13 is 7465 km: 38.7 -> 39
        #expect(try Self.log(s, "RA0ABC", "PN13", 1).points == 39)
        // JO70 - JO71 is 111 km: 20.5 -> 20
        #expect(try Self.log(s, "DL1ABC", "JO71", 2).points == 20)
        // inside my own large square: 5 points, not the 10 log10 of the distance between two centres
        #expect(try Self.log(s, "DL2ABC", "JO70", 3).points == 5)
        // a Perm station sending its locator LO31 (a call of another area): the distance, no bonus: 2224 km -> 33
        let perm = try Self.log(s, "RA9ABC", "LO31", 4)
        #expect(perm.points == 33 && SessionFixture.newMultipliers(perm) == 0, "\(perm.points)")
    }

    @Test func stationsOfStPetersburgAndTheLeningradOblast() throws {
        let s = try Batch.session("ua1dz")
        // St. Petersburg (SP12): KO59 is 1422 km = 32, plus 50, and the bonus of its RDA
        let sp = try Self.log(s, "R1AB", "SP12", 0)
        #expect(sp.points == 82 && SessionFixture.newMultipliers(sp) == 1, "\(sp.points)")
        // the same station again: a dupe; another station of the same RDA scores but is no second bonus
        let again = try Self.log(s, "R1AB", "SP12", 1)
        #expect(again.dupe, "the same band and mode")
        let other = try Self.log(s, "RA1AAB", "SP12", 2)
        #expect(other.points == 82 && SessionFixture.newMultipliers(other) == 0, "the RDA counts once for the contest")
        // the Leningrad Oblast (LO31) by a call of the call area 1
        let lo = try Self.log(s, "RA1ABC", "LO31", 3, band: "40m")
        #expect(lo.points == 82 && SessionFixture.newMultipliers(lo) == 1, "\(lo.points)")
        // the memorial station: 100 instead of 50
        let memorial = try Self.log(s, "R1DZ", "SP01", 4, band: "20m")
        #expect(memorial.points == 132 && SessionFixture.newMultipliers(memorial) == 1, "\(memorial.points)")
        // an RDA outside the list (SP11) is no bonus
        let unknown = try Self.log(s, "R1AC", "SP11", 5, band: "15m")
        #expect(SessionFixture.newMultipliers(unknown) == 0, "SP11 is no RDA")
        // score: QSO points 82 + 0 (dupe) + 82 + 82 + 132 + 82 (SP11 is no RDA but still a station of St. Petersburg) = 460, bonus 3 RDA (SP12, LO31, SP01) x 300
        let total = try s.score().total
        #expect(total == 460 + 900, "\(total)")
    }

    @Test func aStationInMyOwnSquareOfStPetersburgStillScoresFiveAtLeast() throws {
        // me in KO59: the distance to KO59 is zero, the formula gives the 5 points of a QSO inside a square
        let definition = try ContestDefinitionLoader.loadFile(
            PublishedContestDataTests.root.appendingPathComponent("contests/ua1dz.yaml"))
        let s = ContestSession(definition: definition, dxcc: DxlogBatchOneDefinitionsTests.dxcc,
                               registry: DxlogBatchOneDefinitionsTests.registry, myCall: "R1XYZ", myGrid: "KO59")
        var raw = JavaLinkedMap<String>()
        raw.put("rst", "599")
        raw.put("loc", "SP03")
        let result = try s.log(call: "R1AB", band: "80m", mode: "CW", receivedRaw: raw,
                               atEpochSecond: PeriodLengthByModeTests.at(1, 1300), exchangeSent: "599 KO59")
        #expect(result.points == 55, "\(result.points)")
    }

    @Test func dupesAreByBandAndMode() throws {
        let s = try Batch.session("ua1dz")
        #expect(try !Self.log(s, "RA3ABC", "KO68", 0).dupe)
        #expect(try Self.log(s, "RA3ABC", "KO68", 1).dupe)
        #expect(try !Self.log(s, "RA3ABC", "KO68", 2, mode: "SSB").dupe, "another mode")
        #expect(try !Self.log(s, "RA3ABC", "KO68", 3, band: "40m").dupe, "another band")
    }
}
