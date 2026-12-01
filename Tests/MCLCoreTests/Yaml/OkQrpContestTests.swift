import Foundation
import Testing
@testable import MCLCore

/// The OK QRP contest (Memoriál OK1AIJ), scored from the published definition: 1 point per QSO, 2 with an OK QRP club
/// member (recognised by the member number in the exchange), multipliers are the different districts worked, foreign
/// stations give points but no multiplier, each station once, 80 m CW only.
@Suite struct OkQrpContestTests {

    static let at = Date(timeIntervalSince1970: 1_771_740_000)   // 2026-02-22 06:00 UTC

    static func session(myCall: String = "OK1XOE") throws -> ContestSession {
        let dxcc = try SessionFixture.dxcc()
        let root = PublishedContestDataTests.root
        let registry = try MultiplierSetRegistry(dxcc: dxcc).loadDir(root.appendingPathComponent("multipliers"))
        let definition = try ContestDefinitionLoader.loadFile(root.appendingPathComponent("contests/ok-qrp.yaml"))
        return ContestSession(definition: definition, dxcc: dxcc, registry: registry, myCall: myCall)
    }

    /// Logs a QSO; `district` nil = a foreign station (no district sent), `mbr` nil = not a club member.
    @discardableResult
    static func log(_ session: ContestSession, _ call: String, pwr: String = "10", district: String?,
                    mbr: String? = nil, band: String = "80m", mode: String = "CW",
                    at: Date = at) throws -> ContestSession.LogResult {
        var pairs: [(String?, String?)] = [("rst", "599"), ("pwr", pwr)]
        if let district { pairs.append(("district", district)) }
        if let mbr { pairs.append(("nr", mbr)) }
        return try session.log(call: call, band: band, mode: mode, receivedRaw: JavaLinkedMap(pairs), at: at)
    }

    static func field(_ id: String) throws -> ContestDefinition.ExchangeField {
        let definition = try session().definition
        return try #require(definition.exchange?.received?.compactMap { $0 }.first { $0.id == id })
    }

    /// A member QSO is worth 2 points, any other 1; the score is QSO points x districts.
    @Test func memberTwoPointsOthersOne() throws {
        let session = try Self.session()
        let member = try Self.log(session, "OK1AIJ", district: "FCR", mbr: "007")
        #expect(member.points == 2)
        #expect(SessionFixture.newMultipliers(member) == 1)
        let other = try Self.log(session, "OK1ABC", pwr: "08", district: "BPV")
        #expect(other.points == 1)
        #expect(SessionFixture.newMultipliers(other) == 1)
        let score = try session.score()
        #expect(score.qsoPoints == 3)
        #expect(score.multTotal == 2)
        #expect(score.total == 6)
    }

    /// Each district counts once; a second station from the same district gives points but no new multiplier.
    @Test func districtsCountOnce() throws {
        let session = try Self.session()
        try Self.log(session, "OK1AAA", district: "FCR")
        let again = try Self.log(session, "OK1BBB", district: "FCR", mbr: "012")
        #expect(again.points == 2)
        #expect(SessionFixture.newMultipliers(again) == 0)
        // an OM district (the DXCC test fixture knows OK, W, VE and DL only, so the call is an OK one)
        #expect(SessionFixture.newMultipliers(try Self.log(session, "OK2CCC", district: "BAA")) == 1)
        let score = try session.score()
        #expect(score.qsoPoints == 4)
        #expect(score.multTotal == 2)
        #expect(score.total == 8)
    }

    /// Foreign stations send RST + power (+ member number): they give points, a member 2, but no multiplier.
    @Test func foreignStationsGivePointsButNoMultiplier() throws {
        let session = try Self.session()
        try Self.log(session, "OK1AIJ", district: "FCR")
        let dl = try Self.log(session, "DL1ABC", pwr: "02", district: nil)
        #expect(dl.workable && dl.points == 1)
        #expect(SessionFixture.newMultipliers(dl) == 0)
        let gMember = try Self.log(session, "G3ABC", pwr: "09", district: nil, mbr: "688")
        #expect(gMember.points == 2)
        #expect(SessionFixture.newMultipliers(gMember) == 0)
        let score = try session.score()
        #expect(score.qsoPoints == 4)
        #expect(score.multTotal == 1)
        #expect(score.total == 4)
    }

    /// Each station only once: a repeat is a dupe worth nothing.
    @Test func eachStationOnce() throws {
        let session = try Self.session()
        try Self.log(session, "OK1AIJ", district: "FCR", mbr: "007")
        let dupe = try Self.log(session, "OK1AIJ", district: "FCR", mbr: "007")
        #expect(dupe.dupe)
        #expect(dupe.points == 0)
        #expect(SessionFixture.newMultipliers(dupe) == 0)
        let score = try session.score()
        #expect(score.qsoPoints == 2)
        #expect(score.multTotal == 1)
    }

    /// 80 m CW only: an SSB QSO is not counted and the definition names only 80 m.
    @Test func eightyMetresCwOnly() throws {
        let session = try Self.session()
        #expect(session.definition.bands == ["80m"])
        #expect(session.definition.modes == ["CW"])
        let ssb = try Self.log(session, "OK1DEF", district: "APA", mode: "SSB")
        #expect(!ssb.counted)
        let score = try session.score()
        #expect(score.qsoPoints == 0)
        #expect(score.multTotal == 0)
    }

    /// OK/OM stations are asked for the district, foreign stations are not; the power has one or two digits and the
    /// member number up to three.
    @Test func exchangeValidation() throws {
        let definition = try Self.session().definition
        let engine = ExchangeEngine()
        #expect(engine.activeReceivedFields(definition, "okom").map(\.id) == ["rst", "pwr", "district", "nr"])
        #expect(engine.activeReceivedFields(definition, "dx").map(\.id) == ["rst", "pwr", "nr"])
        #expect(try Self.field("district").required == true)
        #expect(try Self.field("nr").required == false)
        let pwr = try Self.field("pwr")
        for good in ["10", "08", "2"] {
            #expect(try engine.parse(pwr, good).valid, "\(good)")
        }
        for bad in ["100", "5W", "FCR"] {
            #expect(try !engine.parse(pwr, bad).valid, "\(bad)")
        }
        let mbr = try Self.field("nr")
        for good in ["012", "7", "688"] {
            #expect(try engine.parse(mbr, good).valid, "\(good)")
        }
        for bad in ["FCR/012", "1234", "A12"] {
            #expect(try !engine.parse(mbr, bad).valid, "\(bad)")
        }
    }

    /// A local member list (calls and numbers, which a list converted by `mcl-lists` gives as Exch1) fills only the
    /// member number field, not the power or the district.
    @Test func memberListFillsOnlyTheMemberNumber() throws {
        let definition = try Self.session().definition
        let history = CallHistory.parse(["!!Order!!,Call,Exch1", "OK1AIJ,007"])
        let received = ExchangeEngine().activeReceivedFields(definition, "okom")
        let filled = history.prefill("OK1AIJ", received)
        #expect(filled["nr"] == "007")
        #expect(filled["pwr"] == nil)
        #expect(filled["district"] == nil)
    }

    /// The Cabrillo contest name from the rules (`CONTEST: OK-QRP`).
    /// The contest runs 0600-0730 UTC: a QSO at 07:29 counts, one at 07:30 scores nothing.
    @Test func qsosAfterTheEndScoreNothing() throws {
        let session = try Self.session()
        #expect(try Self.log(session, "OK1ABC", district: "BPV", at: Self.at + 89 * 60).points == 1)
        let late = try Self.log(session, "OK1DEF", district: "FCR", at: Self.at + 90 * 60)
        #expect(!late.workable && late.points == 0)
        #expect(SessionFixture.newMultipliers(late) == 0)
    }

    @Test func cabrilloName() throws {
        let definition = try Self.session().definition
        #expect(definition.cabrillo?.contestName == "OK-QRP")
        #expect(definition.cabrillo?.receivedOrder == ["rst", "pwr", "district", "nr"])
    }
}
