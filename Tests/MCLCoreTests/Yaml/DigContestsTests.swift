import Foundation
import Testing
@testable import MCLCore

/// The contests of the Diplom Interessen Gruppe (DIG), scored from the published definitions: the HF QSO Party
/// (member 10 points, non-member 1; every member once plus the countries on each band), the VHF QSO Party (1 point per
/// km times the members worked) and the 80 m Short Contests. A member is recognised by the received DIG number.
@Suite struct DigContestsTests {

    static let at = Date(timeIntervalSince1970: 1_804_258_800)   // 2027-03-06 13:00 UTC

    static func session(_ id: String, myCall: String = "OK1XOE", myGrid: String? = nil) throws -> ContestSession {
        let dxcc = try SessionFixture.dxcc()
        let root = PublishedContestDataTests.root
        let registry = try MultiplierSetRegistry(dxcc: dxcc).loadDir(root.appendingPathComponent("multipliers"))
        let definition = try ContestDefinitionLoader.loadFile(root.appendingPathComponent("contests/\(id).yaml"))
        return ContestSession(definition: definition, dxcc: dxcc, registry: registry, myCall: myCall, myGrid: myGrid)
    }

    @discardableResult
    static func log(_ session: ContestSession, _ call: String, _ mbr: String?, band: String = "20m",
                    mode: String = "CW") throws -> ContestSession.LogResult {
        try session.log(call: call, band: band, mode: mode,
                        receivedRaw: SessionFixture.raw(("rst", mode == "CW" ? "599" : "59"), ("mbr", mbr)), at: at)
    }

    // MARK: - HF QSO Party

    /// A member 10 points, a non-member 1; a member is a multiplier once across the bands, a country on each band;
    /// each station once per band.
    @Test(arguments: [("dig-qso-party-hf-cw", "CW"), ("dig-qso-party-hf-ssb", "SSB")])
    func hfPartyScoresMembersAndCountries(id: String, mode: String) throws {
        let session = try Self.session(id)
        let member = try Self.log(session, "DL1ABC", "1234", mode: mode)
        #expect(member.points == 10)
        #expect(SessionFixture.newMultipliers(member) == 2)          // member 1234 + Germany on 20 m
        let other = try Self.log(session, "DL2XYZ", nil, mode: mode)
        #expect(other.points == 1)
        #expect(SessionFixture.newMultipliers(other) == 0)           // Germany already counted on 20 m
        // The same member on 40 m: a new QSO and Germany again, but not the member again.
        let fortyMetres = try Self.log(session, "DL1ABC", "1234", band: "40m", mode: mode)
        #expect(fortyMetres.points == 10 && !fortyMetres.dupe)
        #expect(SessionFixture.newMultipliers(fortyMetres) == 1)
        // Each station once per band.
        let dupe = try Self.log(session, "DL1ABC", "1234", mode: mode)
        #expect(dupe.dupe && dupe.points == 0)
        #expect(SessionFixture.newMultipliers(try Self.log(session, "OK1ABC", nil, mode: mode)) == 1)
        let score = try session.score()
        #expect(score.qsoPoints == 22)
        #expect(score.multByGroup["members"] == 1)
        #expect(score.multByGroup["countries"] == 3)                 // DL 20 m, DL 40 m, OK 20 m
        #expect(score.total == 22 * 4)
    }

    /// Two different members are two multipliers; a non-member is never a member multiplier.
    @Test func hfPartyCountsDistinctMembers() throws {
        let session = try Self.session("dig-qso-party-hf-cw")
        try Self.log(session, "DL1ABC", "1234")
        try Self.log(session, "DL1ABC", "1234", band: "15m")
        try Self.log(session, "DL3QQQ", "77", band: "10m")
        try Self.log(session, "DL4NON", nil, band: "80m")
        let score = try session.score()
        #expect(score.multByGroup["members"] == 2)
        #expect(score.multByGroup["countries"] == 4)                 // Germany on 20, 15, 10 and 80 m
        #expect(score.qsoPoints == 31)
    }

    /// The member number is a number: written with leading zeros (as in the DIG list) it is the same member.
    @Test func memberNumberIgnoresLeadingZeros() throws {
        let session = try Self.session("dig-qso-party-hf-cw")
        #expect(SessionFixture.newMultipliers(try Self.log(session, "DL1ABC", "0042")) == 2)
        #expect(SessionFixture.newMultipliers(try Self.log(session, "DL1ABC", "42", band: "40m")) == 1)   // Germany
        #expect(try session.score().multByGroup["members"] == 1)
    }

    /// HF: the five contest bands (the published definition names no other band), a mode of its own each.
    @Test func hfPartyBandsAndModes() throws {
        for (id, mode) in [("dig-qso-party-hf-cw", "CW"), ("dig-qso-party-hf-ssb", "SSB")] {
            let definition = try Self.session(id).definition
            #expect(definition.bands == ["80m", "40m", "20m", "15m", "10m"], "\(id)")
            #expect(definition.modes == [mode], "\(id)")
        }
        let session = try Self.session("dig-qso-party-hf-cw")
        #expect(!(try Self.log(session, "DL1ABC", "1234", mode: "SSB")).counted)
    }

    // MARK: - Short Contests

    /// 80 m only, each station once; member 10, non-member 1; members and countries counted once.
    @Test(arguments: [("dig-short-cw", "CW"), ("dig-short-ssb", "SSB")])
    func shortContestScoresLikeTheParty(id: String, mode: String) throws {
        let session = try Self.session(id)
        #expect(session.definition.bands == ["80m"])
        let member = try Self.log(session, "DL1ABC", "1234", band: "80m", mode: mode)
        #expect(member.points == 10)
        #expect(SessionFixture.newMultipliers(member) == 2)
        let other = try Self.log(session, "OK1ABC", nil, band: "80m", mode: mode)
        #expect(other.points == 1)
        #expect(SessionFixture.newMultipliers(other) == 1)
        let dupe = try Self.log(session, "DL1ABC", "1234", band: "80m", mode: mode)
        #expect(dupe.dupe && dupe.points == 0)
        let score = try session.score()
        #expect(score.qsoPoints == 11)
        #expect(score.multTotal == 3)                                 // member 1234, Germany, Czech Republic
        #expect(score.total == 33)
    }

    // MARK: - VHF QSO Party

    /// 1 point per km (rounded up), multiplied by the members worked; each station once per band.
    @Test func vhfPartyScoresKilometresTimesMembers() throws {
        let session = try Self.session("dig-qso-party-vhf", myGrid: "JO70FD")
        func log(_ call: String, _ mbr: String?, _ loc: String) throws -> ContestSession.LogResult {
            try session.log(call: call, band: "2m", mode: "SSB",
                            receivedRaw: SessionFixture.raw(("rst", "59"), ("mbr", mbr), ("loc", loc)), at: Self.at)
        }
        let km1 = Int32(Maidenhead.distanceKm("JO70FD", "JO60LJ").rounded(.up))
        let km2 = Int32(Maidenhead.distanceKm("JO70FD", "JN79US").rounded(.up))
        #expect(km1 > 1 && km2 > 1)
        let member = try log("DL1ABC", "1234", "JO60LJ")
        #expect(member.points == km1)
        #expect(SessionFixture.newMultipliers(member) == 1)
        let other = try log("OK2XYZ", nil, "JN79US")
        #expect(other.points == km2)
        #expect(SessionFixture.newMultipliers(other) == 0)
        #expect(try log("OK1ZZZ", nil, "JO70FD").points == 1)        // the same square
        let dupe = try log("DL1ABC", "1234", "JO60LJ")
        #expect(dupe.dupe && dupe.points == 0)
        let score = try session.score()
        #expect(score.qsoPoints == Int64(km1 + km2 + 1))
        #expect(score.multTotal == 1)
        #expect(score.total == Int64(km1 + km2 + 1))
    }
}
