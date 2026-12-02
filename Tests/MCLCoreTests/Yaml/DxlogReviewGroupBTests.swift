import Foundation
import Testing
@testable import MCLCore

/// The review of the converted RSGB, UK and miscellaneous club definitions against the official rules (MCL-223):
/// the corrected rules are exercised here, the pinned sample scores stay in `dxlog-batch1-samples.json`.
@Suite struct DxlogReviewGroupBTests {

    typealias Batch = DxlogBatchOneDefinitionsTests

    static func definition(_ id: String) throws -> ContestDefinition {
        try ContestDefinitionLoader.loadFile(PublishedContestDataTests.root.appendingPathComponent("contests/\(id).yaml"))
    }

    /// RCWC RPX: 10 points for a Russian station, 5 for any other; only Russian prefixes are multipliers, once over
    /// all bands.
    @Test func rpxCountsOnlyRussianPrefixesAsMultipliers() throws {
        let s = try Batch.session("rcwc-rpx", own: "OK1XOE")
        func qso(_ call: String, _ band: String, _ minute: Int64) throws -> ContestSession.LogResult {
            try CalendarContestDefinitionsTests.log(s, call, [("nr", "12")], band: band, mode: "CW", minute: minute, sent: "599 1")
        }
        let russian = try qso("UA3ABC", "80m", 0)
        #expect(Int(russian.points) == 10 && SessionFixture.newMultipliers(russian) == 1)
        let samePrefix = try qso("UA3DEF", "80m", 1)
        #expect(Int(samePrefix.points) == 10 && SessionFixture.newMultipliers(samePrefix) == 0)
        let otherBand = try qso("UA3XYZ", "40m", 2)
        #expect(SessionFixture.newMultipliers(otherBand) == 0, "a prefix counts once over all bands")
        let foreign = try qso("W1AW", "80m", 3)
        #expect(Int(foreign.points) == 5 && SessionFixture.newMultipliers(foreign) == 0, "a foreign prefix is no multiplier")
        #expect(Int(try s.score().total) == (10 * 3 + 5) * 1)
    }

    /// Real-Time Contest: a station is worked once per band and mode (CW and SSB separately); a grid counts once per
    /// band, the own grid included.
    @Test func realTimeContestDupesAreScopedByBandAndMode() throws {
        let s = try Batch.session("real-time-contest", own: "OK1XOE")
        func qso(_ call: String, _ grid: String, mode: String, _ minute: Int64) throws -> ContestSession.LogResult {
            try CalendarContestDefinitionsTests.log(s, call, [("nr", "12"), ("grid", grid)], band: "40m", mode: mode,
                                                    minute: minute, sent: "1 JO70")
        }
        let first = try qso("W1AW", "FN31", mode: "CW", 0)
        #expect(!first.dupe && SessionFixture.newMultipliers(first) == 1)
        let otherMode = try qso("W1AW", "FN31", mode: "SSB", 1)
        #expect(!otherMode.dupe, "the same station on the other mode is valid")
        #expect(SessionFixture.newMultipliers(otherMode) == 0, "the grid counts once per band")
        let again = try qso("W1AW", "FN31", mode: "CW", 2)
        #expect(again.dupe && again.points == 0)
        let ownGrid = try qso("DL1ABC", "JO70", mode: "CW", 3)
        #expect(SessionFixture.newMultipliers(ownGrid) == 1, "the own grid is a multiplier like any other")
    }

    /// VK Shires: stations outside VK count the VK shires only; VK stations count shires and CQ zones.
    @Test func vkShiresCountZonesForVkStationsOnly() throws {
        let dx = try Batch.session("vk-shires", own: "OK1XOE")
        let shire = try CalendarContestDefinitionsTests.log(dx, "VK2ABC", [("exch", "CT1")], band: "40m", mode: "CW", minute: 0, sent: "599 14")
        #expect(Int(shire.points) == 1 && SessionFixture.newMultipliers(shire) == 1)
        let zone = try CalendarContestDefinitionsTests.log(dx, "W1AW", [("zone", "5")], band: "40m", mode: "CW", minute: 1, sent: "599 14")
        #expect(Int(zone.points) == 0 && SessionFixture.newMultipliers(zone) == 0, "a non-VK station gives a DX station nothing")

        let vk = try Batch.session("vk-shires", own: "VK2XYZ")
        let zoneForVk = try CalendarContestDefinitionsTests.log(vk, "W1AW", [("zone", "5")], band: "40m", mode: "CW", minute: 0, sent: "599 CT1")
        #expect(Int(zoneForVk.points) == 1 && SessionFixture.newMultipliers(zoneForVk) == 1, "a VK station counts CQ zones")
        let sameZone = try CalendarContestDefinitionsTests.log(vk, "DL1ABC", [("zone", "5")], band: "40m", mode: "CW", minute: 1, sent: "599 CT1")
        #expect(SessionFixture.newMultipliers(sameZone) == 0)
    }

    /// Border Guard Day: CW and SSB on 40-10 m; 3 points for a club member (PW number), 1 for any other station.
    @Test func borderGuardDayBandsModesAndPoints() throws {
        let definition = try Self.definition("border-guard-day")
        #expect(definition.modes == ["CW", "SSB"])
        #expect(definition.bands == ["40m", "20m", "15m", "10m"])
        let s = try Batch.session("border-guard-day", own: "OK1XOE")
        let member = try CalendarContestDefinitionsTests.log(s, "RA3ABC", [("exch", "PW19")], band: "40m", mode: "CW", minute: 0, sent: "599 001")
        #expect(Int(member.points) == 3 && SessionFixture.newMultipliers(member) == 1)
        let other = try CalendarContestDefinitionsTests.log(s, "DL1ABC", [("exch", "001")], band: "40m", mode: "CW", minute: 1, sent: "599 001")
        #expect(Int(other.points) == 1 && SessionFixture.newMultipliers(other) == 0)
    }

    /// WIA Remembrance Day: 1 point, 2 on 160 m and on 23 cm and above, doubled for CW and RTTY.
    @Test func remembranceDayPointsIncludeTheMicrowaveBands() throws {
        let s = try Batch.session("wia-remembrance-day", own: "VK2XYZ")
        func points(_ band: String, _ mode: String, _ minute: Int64) throws -> Int {
            Int(try CalendarContestDefinitionsTests.log(s, "VK3ABC", [("exch", "12")], band: band, mode: mode, minute: minute, sent: "59 20").points)
        }
        #expect(try points("2m", "SSB", 0) == 1)
        #expect(try points("2m", "CW", 1) == 2)
        #expect(try points("160m", "SSB", 2) == 2)
        #expect(try points("160m", "CW", 3) == 4)
        #expect(try points("23cm", "SSB", 4) == 2)
        #expect(try points("23cm", "CW", 5) == 4)
        #expect(try points("3cm", "FM", 6) == 2)
    }
}
