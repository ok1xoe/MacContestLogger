import Foundation
import Testing
@testable import MCLCore

/// The contests of the Veterán Radio Klub (VRK) Brno, scored from the published definitions: the main contest
/// (1 point per QSO, a multiplier for every member worked on each mode), the St. Martin CW contest and the straight
/// key contest (member 3 points, others 1, no multipliers). A member is recognised by the received `VRK` + number.
@Suite struct VrkContestsTests {

    static let at = Date(timeIntervalSince1970: 1_773_554_400)   // 2026-03-15 06:00 UTC

    static func session(_ id: String, myCall: String = "OK1XOE") throws -> ContestSession {
        let dxcc = try SessionFixture.dxcc()
        let root = PublishedContestDataTests.root
        let registry = try MultiplierSetRegistry(dxcc: dxcc).loadDir(root.appendingPathComponent("multipliers"))
        let definition = try ContestDefinitionLoader.loadFile(root.appendingPathComponent("contests/\(id).yaml"))
        return ContestSession(definition: definition, dxcc: dxcc, registry: registry, myCall: myCall)
    }

    @discardableResult
    static func log(_ session: ContestSession, _ call: String, _ exch: String, band: String = "80m",
                    mode: String = "CW") throws -> ContestSession.LogResult {
        try session.log(call: call, band: band, mode: mode,
                        receivedRaw: SessionFixture.raw(("rst", mode == "CW" ? "599" : "59"), ("exch", exch)), at: at)
    }

    // MARK: - Main contest

    /// 1 point per QSO; every member is a multiplier on CW and again on SSB; a non-member is no multiplier.
    @Test func mainContestCountsMembersPerMode() throws {
        let session = try Self.session("vrk-main")
        #expect(SessionFixture.newMultipliers(try Self.log(session, "OK2BGW", "VRK001")) == 1)
        #expect(SessionFixture.newMultipliers(try Self.log(session, "OK1ABC", "VRK023")) == 1)
        #expect(SessionFixture.newMultipliers(try Self.log(session, "OK1XYZ", "005")) == 0)
        // The same members on SSB: new QSOs and new multipliers (CW and SSB multipliers add up).
        #expect(SessionFixture.newMultipliers(try Self.log(session, "OK2BGW", "VRK001", mode: "SSB")) == 1)
        let ssb = try Self.log(session, "OK1ABC", "VRK023", mode: "SSB")
        #expect(ssb.points == 1 && !ssb.dupe)
        #expect(SessionFixture.newMultipliers(ssb) == 1)
        let score = try session.score()
        #expect(score.qsoPoints == 5)
        #expect(score.multTotal == 4)
        #expect(score.total == 20)
    }

    /// Each station once per mode: a repeat on the same mode scores nothing and adds no multiplier.
    @Test func mainContestDupeIsPerMode() throws {
        let session = try Self.session("vrk-main")
        try Self.log(session, "OK2BGW", "VRK001")
        let dupe = try Self.log(session, "OK2BGW", "VRK001")
        #expect(dupe.dupe)
        #expect(dupe.points == 0)
        #expect(SessionFixture.newMultipliers(dupe) == 0)
        let score = try session.score()
        #expect(score.qsoPoints == 1)
        #expect(score.multTotal == 1)
    }

    /// Members work from anywhere, other stations only from OK/OM; a mode outside CW/SSB is not counted.
    @Test func mainContestWorkableStationsAndModes() throws {
        let session = try Self.session("vrk-main")
        #expect(try Self.log(session, "DL1ABC", "VRK100").workable)
        let foreigner = try Self.log(session, "DL2XYZ", "012")
        #expect(!foreigner.workable)
        #expect(foreigner.points == 0)
        #expect(try Self.log(session, "OK1ABC", "007").workable)
        let ft8 = try Self.log(session, "OK1DEF", "VRK002", mode: "FT8")
        #expect(!ft8.counted)
        let score = try session.score()
        #expect(score.qsoPoints == 2)
        #expect(score.multTotal == 1)
    }

    /// The member exchange is recognised regardless of case; a serial is accepted, other text is not.
    @Test func mainContestExchangeValidation() throws {
        let definition = try Self.session("vrk-main").definition
        let field = try #require(definition.exchange?.received?.compactMap { $0 }.first { $0.id == "exch" })
        let regex = try #require(field.validation?.regex)
        for good in ["VRK023", "vrk7", "001", "1234"] {
            #expect(good.range(of: regex, options: .regularExpression) != nil, "\(good)")
        }
        for bad in ["VRK", "OK1ABC", "VRK12345", "ABC"] {
            #expect(bad.range(of: regex, options: .regularExpression) == nil, "\(bad)")
        }
        let session = try Self.session("vrk-main")
        #expect(SessionFixture.newMultipliers(try Self.log(session, "OK2BGW", "vrk001")) == 1)
    }

    // MARK: - St. Martin CW contest and straight key contest

    /// A member 3 points, a non-member 1; no multipliers; each station once; CW only.
    @Test(arguments: ["vrk-martinsky", "vrk-straight-key"])
    func memberThreePointsOthersOne(id: String) throws {
        let session = try Self.session(id)
        #expect(try Self.log(session, "OK2BGW", "VRK001").points == 3)
        #expect(try Self.log(session, "OK1XYZ", "014").points == 1)
        #expect(try Self.log(session, "DL1ABC", "VRK100").points == 3)
        let foreigner = try Self.log(session, "DL2XYZ", "003")
        #expect(!foreigner.workable && foreigner.points == 0)
        let dupe = try Self.log(session, "OK2BGW", "VRK001")
        #expect(dupe.dupe && dupe.points == 0)
        let ssb = try Self.log(session, "OK1QQQ", "VRK050", mode: "SSB")
        #expect(!ssb.counted)
        let score = try session.score()
        #expect(score.qsoPoints == 7, "\(id)")
        #expect(score.multTotal == 0, "\(id)")
        #expect(score.total == 7, "\(id)")
    }

    /// The published definitions name only 80 m.
    @Test(arguments: ["vrk-main", "vrk-martinsky", "vrk-straight-key"])
    func onlyEightyMetres(id: String) throws {
        let definition = try Self.session(id).definition
        #expect(definition.bands == ["80m"])
    }
}
