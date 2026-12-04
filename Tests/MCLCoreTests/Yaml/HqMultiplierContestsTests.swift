import Foundation
import Testing
@testable import MCLCore

/// WRTC 2014, 2018, 2022 and 2026 and the Black Sea Cup International: multipliers by headquarters stations (IARU
/// member society HQ stations, BSCC members) next to the DXCC countries or ITU zones, written with the existing rule
/// language (the `iaru_hq` set, `when` on the exchange), checked against the organizers' published rules (MCL-266).
@Suite struct HqMultiplierContestsTests {

    static let ids: [String] = ["bscc", "wrtc2014", "wrtc2018", "wrtc2022", "wrtc2026"]

    /// Any instant: the definitions have only a length (24 hours), no start.
    private static let noon: Int64 = 1_795_867_200

    private static func session(_ id: String) throws -> ContestSession {
        let dxcc = try CalendarContestDefinitionsTests.dxcc()
        let root: URL = PublishedContestDataTests.root
        let registry = try MultiplierSetRegistry(dxcc: dxcc).loadDir(root.appendingPathComponent("multipliers"))
        let definition = try ContestDefinitionLoader.loadFile(root.appendingPathComponent("contests/\(id).yaml"))
        // OK1XOE: Europe, ITU zone 28
        return ContestSession(definition: definition, dxcc: dxcc, registry: registry, myCall: "OK1XOE", myItuZone: "28")
    }

    @discardableResult
    private static func log(_ s: ContestSession, _ call: String, _ exch: String, _ band: String = "20m",
                            _ mode: String = "CW", _ minute: Int64 = 0) throws -> ContestSession.LogResult {
        var raw = JavaLinkedMap<String>()
        raw.put("rst", "59")
        raw.put("exch", exch)
        return try s.log(call: call, band: band, mode: mode, receivedRaw: raw, atEpochSecond: noon + minute * 60)
    }

    private static func fresh(_ r: ContestSession.LogResult) -> Int {
        SessionFixture.newMultipliers(r)
    }

    @Test func theDefinitionsAreInBothPublishedIndexes() throws {
        for id in Self.ids {
            #expect(try PublishedContestDataTests.indexEntries("index-v2.txt").contains("contests/\(id).yaml"))
            let definition = try ContestDefinitionLoader.loadFile(
                PublishedContestDataTests.root.appendingPathComponent("contests/\(id).yaml"))
            #expect(definition.id == id)
            #expect(definition.dupe?.scope == .PER_BAND_MODE)
        }
    }

    // MARK: - WRTC 2022: the DXCC countries plus the HQ stations, once per band for both modes

    @Test func wrtc2022CountsCountriesAndHqStationsPerBandAndIgnoresTheMode() throws {
        let s = try Self.session("wrtc2022")
        let a = try Self.log(s, "DL1ABC", "28", "20m", "CW", 0)
        #expect(a.points == 2, "CW within Europe")
        #expect(Self.fresh(a) == 1, "a zone exchange: the country counts, no HQ")
        let b = try Self.log(s, "DL1ABC", "28", "20m", "SSB", 1)
        #expect(!b.dupe)
        #expect(b.points == 3, "SSB within Europe")
        #expect(Self.fresh(b) == 0, "the country counts once per band regardless of the mode")
        let c = try Self.log(s, "W1AW", "ARRL", "20m", "CW", 2)
        #expect(c.points == 5, "CW outside Europe")
        #expect(Self.fresh(c) == 1, "an HQ station is one multiplier, and no country (W)")
        #expect(try s.score().multTotal == 2)
        let d = try Self.log(s, "W1AW", "ARRL", "20m", "SSB", 3)
        #expect(d.points == 6, "SSB outside Europe")
        #expect(Self.fresh(d) == 0)
        let e = try Self.log(s, "W1AW", "ARRL", "40m", "CW", 4)
        #expect(Self.fresh(e) == 1, "the HQ station again on another band")
        // a competitor in the same country the HQ station is from is its own multiplier
        let f = try Self.log(s, "K1ABC", "5", "20m", "CW", 5)
        #expect(Self.fresh(f) == 1)
        #expect(try s.score().multTotal == 4)
        let score = try s.score()
        #expect(score.qsoPoints == 2 + 3 + 5 + 6 + 5 + 5)
        #expect(score.total == Int64(score.qsoPoints) * Int64(score.multTotal))
    }

    @Test func theFourIaruOfficialsAreFourMultipliersPerBand() throws {
        let s = try Self.session("wrtc2022")
        var fresh = 0
        for (i, official) in ["AC", "R1", "R2", "R3"].enumerated() {
            fresh += Self.fresh(try Self.log(s, "LA2RR", official, "20m", "CW", Int64(i) + 10))
        }
        #expect(fresh == 4)
        // the same official again, on SSB: no new multiplier
        #expect(Self.fresh(try Self.log(s, "LA2RR", "AC", "20m", "SSB", 20)) == 0)
    }

    @Test func anHqExchangeNeverCountsAsACountryAndAZoneNeverAsHq() throws {
        let s = try Self.session("wrtc2022")
        let hq = try Self.log(s, "DL0HQ", "DARC", "20m", "CW", 0)
        #expect(Self.fresh(hq) == 1, "only the HQ multiplier, not Germany")
        // the first German competitor is then a country multiplier: Germany was not taken by the HQ station
        let zone = try Self.log(s, "DL1ABC", "28", "20m", "CW", 1)
        #expect(Self.fresh(zone) == 1)
        #expect(try s.score().multTotal == 2)
    }

    // MARK: - WRTC 2018 and 2026: 2 points within Europe, 5 outside, both modes

    @Test(arguments: ["wrtc2018", "wrtc2026"]) func europeIsTwoPointsAndTheRestFive(id: String) throws {
        let s = try Self.session(id)
        #expect(try Self.log(s, "DL1ABC", "28", "20m", "CW", 0).points == 2)
        #expect(try Self.log(s, "DL1ABC", "28", "20m", "SSB", 1).points == 2)
        #expect(try Self.log(s, "JA1AAA", "25", "20m", "CW", 2).points == 5)
        #expect(try Self.log(s, "W1AW", "ARRL", "20m", "SSB", 3).points == 5)
        #expect(try Self.log(s, "DL0HQ", "DARC", "20m", "SSB", 4).points == 2, "an HQ station in Europe")
        #expect(try s.score().multTotal == 4, "Germany, Japan, ARRL, DARC")
    }

    // MARK: - WRTC 2014

    @Test func wrtc2014ScoresByTheZoneOfTheStation() throws {
        let s = try Self.session("wrtc2014")
        #expect(try Self.log(s, "W1AW", "8", "20m", "CW", 0).points == 2, "ITU zone 8")
        #expect(try Self.log(s, "W3AAA", "08", "20m", "CW", 1).points == 2, "zone 08")
        #expect(try Self.log(s, "W6AAA", "6", "20m", "CW", 2).points == 3, "North America, another zone")
        #expect(try Self.log(s, "DL1ABC", "28", "20m", "CW", 3).points == 5, "outside North America")
        #expect(try Self.log(s, "W1AW", "ARRL", "20m", "SSB", 4).points == 2, "an HQ station")
        #expect(try Self.log(s, "DL0HQ", "DARC", "20m", "SSB", 5).points == 2, "an HQ station outside North America")
        let score = try s.score()
        // W (1 country: the second W is the same), DL, ARRL, DARC
        #expect(score.multTotal == 4)
        #expect(score.qsoPoints == 2 + 2 + 3 + 5 + 2 + 2)
    }

    // MARK: - Black Sea Cup International

    @Test func bsccPointsByMemberHqCountryAndZone() throws {
        let s = try Self.session("bscc")
        #expect(try Self.log(s, "UA1AAA", "BS17", "20m", "CW", 0).points == 10, "a BSCC member")
        #expect(try Self.log(s, "LZ1ABC", "ABG", "20m", "CW", 1).points == 1, "an HQ station")
        #expect(try Self.log(s, "DL1ABC", "28", "20m", "CW", 2).points == 10, "a Black Sea country")
        #expect(try Self.log(s, "SM5AAA", "18", "20m", "CW", 3).points == 3, "another zone of my continent")
        #expect(try Self.log(s, "SM5BBB", "28", "20m", "CW", 4).points == 1, "my own zone")
        #expect(try Self.log(s, "W1AW", "8", "20m", "CW", 5).points == 5, "another continent")
        #expect(try Self.log(s, "EW1AA", "29", "20m", "SSB", 6).points == 10, "Belarus")
        #expect(try Self.log(s, "RA3XYZ", "16", "20m", "SSB", 7).points == 10, "European Russia")
        #expect(try Self.log(s, "IS0AAA", "28", "20m", "SSB", 8).points == 1, "Sardinia is not the continental part of Italy")
    }

    @Test func bsccHasFourMultipliersAndHqAndMembersAreNoZone() throws {
        let s = try Self.session("bscc")
        // a member: the member multiplier and the country (Ukraine), no zone
        let member = try Self.log(s, "UR5AAA", "BS17", "20m", "CW", 0)
        #expect(Self.fresh(member) == 2)
        // an HQ station of a Black Sea country: the HQ multiplier and the country (Bulgaria), no zone
        let hq = try Self.log(s, "LZ1ABC", "ABG", "20m", "CW", 1)
        #expect(Self.fresh(hq) == 2)
        // a zone exchange from outside the Black Sea countries: the zone only
        let zone = try Self.log(s, "SM5AAA", "18", "20m", "CW", 2)
        #expect(Self.fresh(zone) == 1)
        // the same member, HQ, zone on another mode: nothing new (once per band)
        #expect(Self.fresh(try Self.log(s, "UR5AAA", "BS17", "20m", "SSB", 3)) == 0)
        #expect(Self.fresh(try Self.log(s, "LZ1ABC", "ABG", "20m", "SSB", 4)) == 0)
        // another band counts anew
        #expect(Self.fresh(try Self.log(s, "UR5AAA", "BS17", "40m", "CW", 5)) == 2)
        // a second member is another multiplier, a second HQ station too
        #expect(Self.fresh(try Self.log(s, "SM5CCC", "BS18", "20m", "CW", 6)) == 1)
        #expect(Self.fresh(try Self.log(s, "SM5DDD", "UARL", "20m", "CW", 7)) == 1)
        #expect(try s.score().multTotal == 2 + 2 + 1 + 2 + 1 + 1)
    }

    @Test func aMemberNumberIsAMemberOnlyWithBsAndADigitOtherThanZero() throws {
        let s = try Self.session("bscc")
        // not a member number: nothing counts as a member
        let r = try Self.log(s, "SM5AAA", "BS0", "20m", "CW", 0)
        #expect(Self.fresh(r) == 0)
    }
}
