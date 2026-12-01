import Foundation
import Testing
@testable import MCLCore

/// The SKCC contests (Weekend Sprintathon, Straight Key Sprint, QSO Party) and the Feld Hell Club Sprint (MCL-205):
/// points, multipliers once per event, dupes per band, and the once-per-event bonuses for Centurions (C), Tribunes (T)
/// and Senators (S) taken from the suffix of the received SKCC number.
@Suite struct SkccFeldHellDefinitionsTests {

    private static let at = Date(timeIntervalSince1970: 1_795_867_500)

    private static func session(_ id: String, myCall: String = "W1AW") throws -> ContestSession {
        let dxcc = try SessionFixture.dxcc()
        let root: URL = PublishedContestDataTests.root
        let registry = try MultiplierSetRegistry(dxcc: dxcc).loadDir(root.appendingPathComponent("multipliers"))
        let definition = try ContestDefinitionLoader.loadFile(root.appendingPathComponent("contests/\(id).yaml"))
        return ContestSession(definition: definition, dxcc: dxcc, registry: registry, myCall: myCall)
    }

    @discardableResult
    private static func log(_ session: ContestSession, _ call: String, _ fields: (String, String)...,
                            band: String = "40m", mode: String = "CW") throws -> ContestSession.LogResult {
        var raw = JavaLinkedMap<String>()
        for (key, value) in fields {
            raw.put(key, value)
        }
        return try session.log(call: call, band: band, mode: mode, receivedRaw: raw, at: at)
    }

    private static func skcc(_ session: ContestSession, _ call: String, _ spc: String, _ nr: String,
                             band: String = "40m") throws -> ContestSession.LogResult {
        try log(session, call, ("rst", "579"), ("spc", spc), ("name", "TOM"), ("nr", nr), band: band)
    }

    @Test func wesCountsQsosTimesSpcPlusCtsBonusesOncePerEvent() throws {
        let session = try Self.session("skcc-wes")
        try Self.skcc(session, "K1ABC", "CT", "1234C")
        // The same Centurion on another band: a new QSO point, no second bonus, no new multiplier.
        try Self.skcc(session, "K1ABC", "CT", "1234C", band: "20m")
        let dupe = try Self.skcc(session, "K1ABC", "CT", "1234C")
        #expect(dupe.dupe)
        try Self.skcc(session, "W2XYZ", "NY", "567T")
        try Self.skcc(session, "VE3AAA", "ON", "8901s")      // lower case suffix counts too
        try Self.skcc(session, "DL1ABC", "GER", "23456")     // plain member: no bonus
        try Self.skcc(session, "OK1ABC", "CZE", "NONE")      // non-member
        let score = try session.score()
        #expect(score.qsoPoints == 6)
        #expect(score.multByGroup["states"] == 3)            // CT, NY, ON
        #expect(score.multByGroup["countries"] == 2)         // Germany, Czech Republic
        #expect(score.multByGroup["centurions"] == 1)
        #expect(score.multByGroup["tribunes"] == 1)
        #expect(score.multByGroup["senators"] == 1)
        #expect(score.total == 6 * 5 + 5 + 10 + 15)
    }

    @Test func wesMultipliersAreOncePerEventNotPerBand() throws {
        let session = try Self.session("skcc-wes")
        try Self.skcc(session, "K1ABC", "CT", "1234")
        try Self.skcc(session, "K1XYZ", "CT", "1235", band: "80m")
        try Self.skcc(session, "DL1ABC", "GER", "NONE", band: "20m")
        try Self.skcc(session, "DL2ABC", "GER", "NONE", band: "15m")
        let score = try session.score()
        #expect(score.total == 4 * 2)
    }

    @Test func wesClubStationIsWorth25PointsPerBand() throws {
        let session = try Self.session("skcc-wes")
        // (The test DXCC data does not resolve KS1KCC, so the state comes from another station.)
        try Self.skcc(session, "KS1KCC", "MA", "NONE")
        try Self.skcc(session, "KS1KCC", "MA", "NONE", band: "20m")
        try Self.skcc(session, "W1MA", "MA", "NONE")
        let score = try session.score()
        #expect(score.bonusPoints == 50)
        #expect(score.total == 3 * 1 + 50)
    }

    @Test func skccNumberAcceptsTheAwardSuffixOnly() throws {
        let definition = try ContestDefinitionLoader.loadFile(
            PublishedContestDataTests.root.appendingPathComponent("contests/skcc-wes.yaml"))
        let field = try #require(definition.exchange?.received?.compactMap { $0 }.first { $0.id == "nr" })
        let regex = try #require(field.validation?.regex)
        for good in ["1", "12345", "12345C", "12345T", "12345S", "123t", "NONE", "none"] {
            #expect(good.range(of: regex, options: .regularExpression) != nil, "\(good)")
        }
        for bad in ["12345X", "C12345", "NM", "12345CT", ""] {
            #expect(bad.range(of: regex, options: .regularExpression) == nil, "\(bad)")
        }
    }

    @Test func sprintCountsTheDesignatedMemberPerBand() throws {
        let session = try Self.session("skcc-sks")
        session.setBonusStations(["K9SPC"])
        try Self.skcc(session, "K9SPC", "IL", "99S")
        try Self.skcc(session, "K9SPC", "IL", "99S", band: "20m")
        try Self.skcc(session, "K1ABC", "CT", "1234C")
        let score = try session.score()
        #expect(score.qsoPoints == 3)
        #expect(score.bonusPoints == 50)
        // 3 QSOs x 2 (IL, CT) + Senator 15 + Centurion 5 + special member 2 x 25
        #expect(score.total == 3 * 2 + 15 + 5 + 50)
    }

    @Test func qsoPartyAddsFivePointsPerGridSquare() throws {
        let session = try Self.session("skcc-qso-party")
        func qso(_ call: String, _ spc: String, _ grid: String, _ nr: String, band: String = "40m") throws {
            try Self.log(session, call, ("rst", "579"), ("spc", spc), ("name", "AL"), ("grid", grid), ("nr", nr),
                         band: band)
        }
        try qso("K1ABC", "CT", "FN31", "1234T")
        try qso("K1ABC", "CT", "FN31", "1234T", band: "20m")
        try qso("K1XYZ", "CT", "FN31pr", "1240")             // same 4-character grid square
        try qso("KS1KCC", "MA", "FN42", "NONE")
        try qso("W1MA", "MA", "FN42", "NONE")
        let score = try session.score()
        #expect(score.multByGroup["grids"] == 2)
        // 5 QSOs x 2 (CT, MA) + Tribune 10 + 2 grids x 5 + KS1KCC 25
        #expect(score.total == 5 * 2 + 10 + 10 + 25)
    }

    @Test func feldHellScoresMembersNonMembersAndQrp() throws {
        let session = try Self.session("feld-hell-sprint")
        func qso(_ call: String, _ nr: String, _ spc: String, _ pwr: String = "", band: String = "40m") throws {
            try Self.log(session, call, ("nr", nr), ("spc", spc), ("grid", "FN31"), ("pwr", pwr), band: band,
                         mode: "DIGITAL")
        }
        try qso("K1ABC", "1234", "CT")                        // member 3
        try qso("K1ABC", "1234", "CT", band: "20m")           // same station, other band: 3
        try qso("W2XYZ", "NONUM", "NY")                      // non-member 1
        try qso("DL1ABC", "4567", "GER", "QRP")               // member QRP 3 + 2
        try qso("OK1ABC/QRP", "NONUM", "CZE")                // non-member signing /QRP 1 + 2
        let dupe = try Self.log(session, "K1ABC", ("nr", "1234"), ("spc", "CT"), ("grid", "FN31"), band: "20m",
                                mode: "DIGITAL")
        #expect(dupe.dupe)
        let score = try session.score()
        #expect(score.qsoPoints == 3 + 3 + 1 + 5 + 3)
        // CT, NY, Germany, Czech Republic, each once
        #expect(score.multTotal == 4)
        #expect(score.total == 15 * 4)
    }
}
