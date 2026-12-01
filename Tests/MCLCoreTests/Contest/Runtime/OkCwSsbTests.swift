import Foundation
import Testing
@testable import MCLCore

/// OK CW / OK SSB závod (MCL-186): 1 point per QSO, districts per band and stage, each station once per band and stage.
@Suite struct OkCwSsbTests {

    /// 04:00 UTC on a Saturday.
    static let start: Int64 = 1_776_484_800

    static func session(_ id: String) throws -> ContestSession {
        let t = try OkOmDxScoringTests()
        let d = try #require(t.defs.first { JavaText.equals(id, $0.id) })
        let s = ContestSession(definition: d, dxcc: t.dxcc, registry: t.registry, myCall: "OK1XOE", myGrid: nil)
        s.setTour(Tour.fromDefinition(d))
        return s
    }

    static func log(_ s: ContestSession, _ call: String, _ district: String, band: String, mode: String,
                    at: Int64, myDistrict: String = "APB") throws -> ContestSession.LogResult {
        try s.log(call: call, band: band, mode: mode,
                  receivedRaw: SessionFixture.raw(("rst", mode == "CW" ? "599" : "59"), ("nr", "1"), ("district", district)),
                  atEpochSecond: at, exchangeSent: (mode == "CW" ? "599" : "59") + " 001 " + myDistrict)
    }

    @Test(arguments: [("ok-cw", "CW"), ("ok-ssb", "SSB")])
    func districtsCountPerBandAndStage(_ id: String, _ mode: String) throws {
        let s = try Self.session(id)
        #expect(try Self.log(s, "OK1ABC", "APA", band: "80m", mode: mode, at: Self.start).points == 1)
        _ = try Self.log(s, "OM3ABC", "NIT", band: "80m", mode: mode, at: Self.start + 60)
        _ = try Self.log(s, "OK2ABC", "APA", band: "80m", mode: mode, at: Self.start + 120)     // APA again: no new mult
        _ = try Self.log(s, "OK1ABC", "APA", band: "160m", mode: mode, at: Self.start + 180)    // other band
        _ = try Self.log(s, "OK1ABC", "APA", band: "80m", mode: mode, at: Self.start + 3_700)   // second stage
        let score = try s.score()
        #expect(score.qsoPoints == 5)
        #expect(score.multTotal == 4)   // 80 m: APA, NIT; 160 m: APA; stage 2 80 m: APA
        #expect(score.total == 20)
    }

    @Test(arguments: ["ok-cw", "ok-ssb"])
    func myOwnDistrictIsNoMultiplier(_ id: String) throws {
        let s = try Self.session(id)
        let mode = id == "ok-cw" ? "CW" : "SSB"
        let own = try Self.log(s, "OK1ABC", "APB", band: "80m", mode: mode, at: Self.start)
        #expect(own.points == 1)
        #expect(SessionFixture.newMultipliers(own) == 0)
        let other = try Self.log(s, "OK1DEF", "APA", band: "80m", mode: mode, at: Self.start + 60)
        #expect(SessionFixture.newMultipliers(other) == 1)
        #expect(try s.score().multTotal == 1)
    }

    /// A made-up district (QQQ) is flagged unknown and is no multiplier (MCL-208); a Slovak district counts.
    @Test(arguments: [("ok-cw", "CW"), ("ok-ssb", "SSB")])
    func unknownDistrictIsNoMultiplier(_ id: String, _ mode: String) throws {
        let s = try Self.session(id)
        let unknown = try Self.log(s, "OK1ABC", "QQQ", band: "80m", mode: mode, at: Self.start)
        #expect(unknown.points == 1)
        #expect(SessionFixture.newMultipliers(unknown) == 0)
        #expect(unknown.multipliers.map(\.state) == [.unknownAccepted])
        #expect(SessionFixture.newMultipliers(try Self.log(s, "OM3ABC", "ZIL", band: "80m", mode: mode,
                                                           at: Self.start + 60)) == 1)
        #expect(SessionFixture.newMultipliers(try Self.log(s, "OK1DEF", "QQQ", band: "160m", mode: mode,
                                                           at: Self.start + 120)) == 0)
        #expect(try s.score().multTotal == 1)
    }

    @Test func aStationOncePerBandAndStage() throws {
        let s = try Self.session("ok-cw")
        _ = try Self.log(s, "OK1ABC", "APA", band: "80m", mode: "CW", at: Self.start)
        let dupe = try Self.log(s, "OK1ABC", "APA", band: "80m", mode: "CW", at: Self.start + 600)
        #expect(dupe.dupe)
    }

    /// `sessions.resetDupes: false` (MCL-201): the sessions reset the multipliers, but a station stays a dupe.
    @Test func sessionsCanKeepTheDupeCheck() throws {
        let t = try OkOmDxScoringTests()
        var d = try #require(t.defs.first { JavaText.equals("ok-cw", $0.id) })
        d.period?.sessions?.resetDupes = false
        let s = ContestSession(definition: d, dxcc: t.dxcc, registry: t.registry, myCall: "OK1XOE", myGrid: nil)
        s.setTour(Tour.fromDefinition(d))
        _ = try Self.log(s, "OK1ABC", "APA", band: "80m", mode: "CW", at: Self.start)
        _ = try Self.log(s, "OK3XYZ", "BBN", band: "80m", mode: "CW", at: Self.start + 60)
        let again = try Self.log(s, "OK1ABC", "APA", band: "80m", mode: "CW", at: Self.start + 3_700)
        #expect(again.dupe)
        let other = try Self.log(s, "OK2ABC", "BBN", band: "80m", mode: "CW", at: Self.start + 3_760)
        #expect(SessionFixture.newMultipliers(other) == 1)   // multipliers still reset in the second stage
    }
}
