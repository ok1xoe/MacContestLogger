import Foundation
import Testing
@testable import MCLCore

/// UA1DZ Memorial Cup, the version for stations of St. Petersburg and the Leningrad Oblast (2026 regulation, sections
/// 6 to 8): the distance is measured from `KO59` whatever my own grid is, 5 points for a QSO with another station of
/// St. Petersburg or the Leningrad Oblast, the score is the sum of points times the multipliers.
@Suite struct Ua1dzSploTests {

    static func session(myGrid: String) throws -> ContestSession {
        let definition = try ContestDefinitionLoader.loadFile(
            PublishedContestDataTests.root.appendingPathComponent("contests/ua1dz-splo.yaml"))
        let s = ContestSession(definition: definition, dxcc: DxlogBatchOneDefinitionsTests.dxcc,
                               registry: DxlogBatchOneDefinitionsTests.registry, myCall: "R1XYZ", myGrid: myGrid)
        s.setTour(Tour.fromDefinition(definition))
        return s
    }

    static func log(_ s: ContestSession, _ call: String, _ loc: String, _ minute: Int64 = 0,
                    band: String = "80m", mode: String = "CW") throws -> ContestSession.LogResult {
        try PeriodLengthByModeTests.log(s, call, [("loc", loc)], band: band, mode: mode,
                                        at: PeriodLengthByModeTests.at(1, 1300) + minute * 60, sent: "599 LO31")
    }

    @Test func theKeyIsAnEngineLevelTwoKey() {
        #expect(ContestDefinition.engineLevel2Keys.contains("ownLocator"))
        #expect(PublishedContestDataTests.rc1Incompatible.contains("contests/ua1dz-splo.yaml"))
    }

    /// The distance counts from KO59 for every own grid: a station of the Leningrad Oblast sitting far from the
    /// centre of KO59 scores the same as one in it. Without `ownLocator` the own grid decides (the contrast).
    @Test func theDistanceIsMeasuredFromKo59WhateverMyGridIs() throws {
        for grid in ["KO59", "KP50", "KO48", "JO70"] {
            let s = try Self.session(myGrid: grid)
            // KO59 - JO70 is 1422 km: 10 log10 = 31.5 -> 32
            #expect(try Self.log(s, "RA3ABC", "JO70", 0).points == 32, "own grid \(grid)")
            // KO59 - PN13 is 6064 km: 37.8 -> 38
            #expect(try Self.log(s, "RA0ABC", "PN13", 1).points == 38, "own grid \(grid)")
            // KO59 - KO68 is 160 km: 22.0 -> 22
            #expect(try Self.log(s, "RA3ABD", "KO68", 2).points == 22, "own grid \(grid)")
        }
        let yaml = """
        schemaVersion: 1
        requires: { engine: 2 }
        id: own-locator-test
        metadata: { name: "Own locator test" }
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
              - { value: { perKm: { field: loc, factor: 0, formula: "10 * log10(km)", min: 0 } } }
          total: "qsoPoints"
        dupe: { scope: PER_BAND }
        """
        let plain = ContestSession(definition: try ContestDefinitionLoader.load(Data(yaml.utf8)),
                                   dxcc: DxlogBatchOneDefinitionsTests.dxcc,
                                   registry: DxlogBatchOneDefinitionsTests.registry, myCall: "R1XYZ", myGrid: "JO70")
        var raw = JavaLinkedMap<String>()
        raw.put("rst", "599")
        raw.put("loc", "KO68")
        let result = try plain.log(call: "RA3ABC", band: "20m", mode: "CW", receivedRaw: raw,
                                   atEpochSecond: 1_795_910_400, exchangeSent: "599")
        #expect(result.points == 32, "from JO70 the QSO is worth 32, from KO59 22: only ownLocator fixes KO59")
    }

    @Test func aQsoInsideTheLargeSquareIsFivePoints() throws {
        let s = try Self.session(myGrid: "KO59")
        // a station outside St. Petersburg in the large square KO59: the distance is zero, the 5 points of a square
        #expect(try Self.log(s, "RA3ABC", "KO59", 0).points == 5)
        // an invalid locator is no distance
        #expect(try Self.log(s, "RA3ABD", "PN", 1).points == 0)
    }

    @Test func aStationOfStPetersburgOrTheLeningradOblastIsFivePoints() throws {
        let s = try Self.session(myGrid: "KO59")
        #expect(try Self.log(s, "R1AB", "SP12", 0).points == 5)
        #expect(try Self.log(s, "RA1ABC", "LO31", 1).points == 5, "a call of the call area 1 with an RDA code")
        // a station of the Leningrad Oblast outside it sends LO73, a station of St. Petersburg SP73
        #expect(try Self.log(s, "UA1AAB", "LO73", 2).points == 5)
        #expect(try Self.log(s, "RA1AAB", "SP73", 3).points == 5)
        // the same LO31 from a call of another area is a locator in the Volga region: the distance, 1338 km -> 31
        #expect(try Self.log(s, "RA9ABC", "LO31", 4).points == 31)
    }

    @Test func theScoreIsPointsTimesTheMultipliersPerBand() throws {
        let s = try Self.session(myGrid: "KO59")
        // European Russia on 80 m: the first is a multiplier, the second one is not
        let first = try Self.log(s, "RA3ABC", "KO68", 0)
        #expect(first.points == 22 && SessionFixture.newMultipliers(first) == 1)
        let second = try Self.log(s, "RA3ABD", "KO68", 1)
        #expect(second.points == 22 && SessionFixture.newMultipliers(second) == 0)
        // the same country on 40 m is a new multiplier, another country on 80 m too
        let band = try Self.log(s, "RA3ABE", "KO68", 2, band: "40m")
        #expect(SessionFixture.newMultipliers(band) == 1)
        let dl = try Self.log(s, "DL1ABC", "JO70", 3)
        #expect(dl.points == 32 && SessionFixture.newMultipliers(dl) == 1)
        // a maritime mobile station is no multiplier
        let mm = try Self.log(s, "DL2ABC/MM", "JO70", 4, band: "20m")
        #expect(SessionFixture.newMultipliers(mm) == 0)
        // 22 + 22 + 22 + 32 + 32 = 130 points; 3 multipliers: Russia on 80 m and on 40 m, Germany on 80 m
        let score = try s.score()
        #expect(score.total == 130 * 3, "\(score.total)")
    }

    @Test func dupesAreByBandAndMode() throws {
        let s = try Self.session(myGrid: "KO59")
        #expect(try !Self.log(s, "RA3ABC", "KO68", 0).dupe)
        #expect(try Self.log(s, "RA3ABC", "KO68", 1).dupe)
        #expect(try !Self.log(s, "RA3ABC", "KO68", 2, mode: "SSB").dupe, "another mode")
        #expect(try !Self.log(s, "RA3ABC", "KO68", 3, band: "40m").dupe, "another band")
    }
}
