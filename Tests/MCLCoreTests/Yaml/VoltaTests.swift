import Foundation
import Testing
@testable import MCLCore

/// Alessandro Volta RTTY DX Contest (the rules of November 2025 and the organizers' Exchange Points Table): the
/// points come from the 40 x 40 table of the two CQ zones and are doubled outside the own continent on 80 and 10 m;
/// a QSO within the own country, or within the own call area of AU, CA, JA, NZ and US, is not valid; the multipliers
/// are the DXCC countries and, instead of the main country of JA, W, VE, VK and ZL, their call areas.
@Suite struct VoltaTests {

    typealias Batch = DxlogBatchTwoConstructTests

    private static func log(_ s: ContestSession, _ call: String, _ zone: String, band: String = "40m",
                            minute: Int64, nr: String = "001") throws -> ContestSession.LogResult {
        try Batch.log(s, call, [("nr", nr), ("zone", zone)], band: band, mode: "RTTY", minute: minute,
                      sent: "599 001 15")
    }

    private static func table() throws -> ContestDefinition.PointsTable {
        let definition = try ContestDefinitionLoader.loadFile(
            PublishedContestDataTests.root.appendingPathComponent("contests/volta.yaml"))
        return try #require(definition.scoring?.qsoPoints?.rules?.first??.value?.pointsTable)
    }

    /// The published table is the organizers' one: complete, symmetrical, 2 within a zone, and spot cells read from it.
    @Test func theTableIsTheOrganizersExchangePointsTable() throws {
        let table = try Self.table()
        #expect(table.columnKeys == (1...40).map(String.init))
        var sum = 0
        for own in 1...40 {
            for worked in 1...40 {
                let points = table.points(ownValue: String(own), worked: String(worked))
                #expect(points == table.points(ownValue: String(worked), worked: String(own)), "\(own) <-> \(worked)")
                if own == worked { #expect(points == 2, "zone \(own) within itself") }
                sum += points
            }
        }
        #expect(sum == 42698)
        #expect(table.points(ownValue: "1", worked: "2") == 14)
        #expect(table.points(ownValue: "15", worked: "14") == 3)
        #expect(table.points(ownValue: "15", worked: "5") == 20)
        #expect(table.points(ownValue: "15", worked: "25") == 27)
        #expect(table.points(ownValue: "40", worked: "39") == 32)
        #expect(table.points(ownValue: "40", worked: "1") == 15)
        #expect(table.points(ownValue: "41", worked: "1") == 0)
    }

    /// My zone 15 (sent) against the worked zone; doubled with another continent on 80 and 10 m only.
    @Test func pointsFollowTheZoneTableAndDoubleOutsideTheContinentOn80And10() throws {
        let s = try Batch.session("volta")
        #expect(try Self.log(s, "DL1AAA", "14", band: "40m", minute: 0).points == 3, "same continent, 40 m")
        #expect(try Self.log(s, "DL1BBB", "14", band: "80m", minute: 1).points == 3, "same continent, 80 m: not doubled")
        #expect(try Self.log(s, "W1AAA", "5", band: "40m", minute: 2).points == 20, "other continent, 40 m")
        #expect(try Self.log(s, "W1BBB", "5", band: "20m", minute: 3).points == 20, "other continent, 20 m")
        #expect(try Self.log(s, "W1CCC", "5", band: "80m", minute: 4).points == 40, "other continent, 80 m: doubled")
        #expect(try Self.log(s, "W1DDD", "5", band: "10m", minute: 5).points == 40, "other continent, 10 m: doubled")
        #expect(try Self.log(s, "JA1AAA", "25", band: "15m", minute: 6).points == 27)
    }

    /// Falsifiable: a QSO within the own DXCC country is not valid, it is logged but gives no points or multiplier.
    @Test func aQsoWithinTheOwnCountryIsNotValid() throws {
        let s = try Batch.session("volta")
        let own = try Self.log(s, "OK2ABC", "15", minute: 0)
        #expect(!own.workable && own.points == 0 && SessionFixture.newMultipliers(own) == 0)
        let other = try Self.log(s, "OM3ABC", "15", minute: 1)
        #expect(other.workable && other.points == 2 && SessionFixture.newMultipliers(other) == 1)
    }

    /// Within AU, CA, JA, NZ and US only the same call area is invalid.
    @Test(arguments: [("K1TTT", "W1AAA", "W2AAA"), ("JA1XOE", "JA1ABC", "JA2ABC"), ("VK2XOE", "VK2ABC", "VK3ABC"),
                      ("ZL1XOE", "ZL1ABC", "ZL2ABC"), ("VE3XOE", "VE3ABC", "VE7ABC")])
    func theSameCallAreaIsNotValid(own: String, same: String, other: String) throws {
        let s = try Batch.session("volta", own: own)
        let a = try Self.log(s, same, "5", minute: 0)
        #expect(!a.workable && a.points == 0 && SessionFixture.newMultipliers(a) == 0, "\(own) -> \(same)")
        let b = try Self.log(s, other, "5", minute: 1)
        #expect(b.workable && b.points > 0 && SessionFixture.newMultipliers(b) == 1, "\(own) -> \(other)")
    }

    /// DXCC countries and the call areas of JA, W, VE, VK and ZL, each once per band; the main country of those five
    /// is no multiplier.
    @Test func multipliersAreCountriesAndCallAreas() throws {
        let s = try Batch.session("volta")
        #expect(SessionFixture.newMultipliers(try Self.log(s, "DL1AAA", "14", minute: 0)) == 1, "a country")
        #expect(SessionFixture.newMultipliers(try Self.log(s, "DL2AAA", "14", minute: 1)) == 0, "the same country")
        #expect(SessionFixture.newMultipliers(try Self.log(s, "W1AAA", "5", minute: 2)) == 1, "call area 1")
        #expect(SessionFixture.newMultipliers(try Self.log(s, "W1BBB", "5", minute: 3)) == 0, "call area 1 again")
        #expect(SessionFixture.newMultipliers(try Self.log(s, "W2AAA", "5", minute: 4)) == 1, "call area 2")
        #expect(SessionFixture.newMultipliers(try Self.log(s, "JA1AAA", "25", minute: 5)) == 1, "JA call area 1")
        #expect(SessionFixture.newMultipliers(try Self.log(s, "JA2AAA", "25", minute: 6)) == 1, "JA call area 2")
        #expect(SessionFixture.newMultipliers(try Self.log(s, "W1CCC", "5", band: "20m", minute: 7)) == 1, "per band")
        // DL, W1, W2, JA1, JA2 on 40 m and W1 on 20 m
        let score = try s.score()
        #expect(score.multTotal == 6, "\(score)")
        #expect(score.total == score.qsoPoints * 6)
    }

    /// A station is worked once per band; the same station on another band is a new QSO.
    @Test func dupesArePerBand() throws {
        let s = try Batch.session("volta")
        #expect(try Self.log(s, "DL1AAA", "14", minute: 0).points == 3)
        #expect(try Self.log(s, "DL1AAA", "14", minute: 1).dupe)
        let again = try Self.log(s, "DL1AAA", "14", band: "20m", minute: 2)
        #expect(!again.dupe && again.points == 3)
    }

    /// The 6-hour class: off times longer than 60 minutes, 18 of the 24 hours off.
    @Test func theSixHourClassHasTheOffTimeRule() throws {
        let definition = try ContestDefinitionLoader.loadFile(
            PublishedContestDataTests.root.appendingPathComponent("contests/volta.yaml"))
        let rule = try #require(definition.operating?.rules?.compactMap { $0 }.first)
        #expect(rule.offTime?.minimumMinutes == 61 && rule.offTime?.requiredMinutes == 1080)
    }
}
