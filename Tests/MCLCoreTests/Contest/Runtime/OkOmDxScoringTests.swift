import Foundation
import Testing
@testable import MCLCore

/// The published OK-OM DX definitions score by the 2026 rules (MCL-175, okomdx.crk.cz rules 6 and 8): OK/OM stations
/// 2 / 3 / 5 points, other stations 10 for an OK/OM station and 1 / 3 / 5 otherwise; multipliers are the OK/OM
/// districts plus the DXCC and WAE countries, each per band.
@Suite struct OkOmDxScoringTests {

    /// A small `cty.dat`: the countries the tests work, plus the WAE entries (Sicily).
    static let cty: String = """
        Fed. Rep. of Germany:     14:  28:  EU:   51.00:   -10.00:    -1.0:  DL:
            DA,DB,DC,DD,DF,DG,DH,DJ,DK,DL,DM,DN,DO,DP,DQ,DR;
        France:                   14:  27:  EU:   46.00:    -2.00:    -1.0:  F:
            F,HW,HX,HY,TH,TM,TP,TQ,TV;
        Italy:                    15:  28:  EU:   42.82:   -12.58:    -1.0:  I:
            I;
        United States:            05:  08:  NA:   37.60:    91.87:     5.0:  K:
            AA,K,N,W;
        Czech Republic:           15:  28:  EU:   50.00:   -16.00:    -1.0:  OK:
            OK,OL;
        Slovak Republic:          15:  28:  EU:   49.00:   -20.00:    -1.0:  OM:
            OM;

        """ + WaeOverlay.builtinText

    let dxcc: any DxccLookup
    let registry: MultiplierSetRegistry
    let defs: [ContestDefinition]

    init() throws {
        dxcc = DxccSpecialCases(CtyDxccResolver.fromData(Data(Self.cty.utf8)))
        let root = PublishedContestDataTests.root
        registry = try MultiplierSetRegistry(dxcc: dxcc).loadDir(root.appendingPathComponent("multipliers"))
        defs = try ContestCatalog.fromDir(root.appendingPathComponent("contests"))
    }

    private func session(_ id: String, myCall: String) throws -> ContestSession {
        let d = try #require(defs.first { JavaText.equals(id, $0.id) })
        return ContestSession(definition: d, dxcc: dxcc, registry: registry, myCall: myCall, myGrid: nil)
    }

    private func okom(_ district: String) -> JavaLinkedMap<String> {
        SessionFixture.raw(("rst", "599"), ("district", district))
    }

    private func dx(_ nr: String) -> JavaLinkedMap<String> {
        SessionFixture.raw(("rst", "599"), ("nr", nr))
    }

    @Test(arguments: ["ok-om-dx-cw", "ok-om-dx-ssb"])
    func okOmStationScoresByRule61(_ id: String) throws {
        let s = try session(id, myCall: "OK1XOE")
        let mode = id.hasSuffix("cw") ? "CW" : "SSB"
        #expect(try s.log(call: "OK1ABC", band: "20m", mode: mode, receivedRaw: okom("BPZ")).points == 2)  // own country
        #expect(try s.log(call: "OM3ABC", band: "20m", mode: mode, receivedRaw: okom("NIT")).points == 3)  // OK-OM
        #expect(try s.log(call: "DL1ABC", band: "20m", mode: mode, receivedRaw: dx("1")).points == 3)      // Europe
        #expect(try s.log(call: "W1AW", band: "20m", mode: mode, receivedRaw: dx("2")).points == 5)        // other continent
    }

    @Test(arguments: ["ok-om-dx-cw", "ok-om-dx-ssb"])
    func otherStationScoresByRule62(_ id: String) throws {
        let s = try session(id, myCall: "DL1XYZ")
        let mode = id.hasSuffix("cw") ? "CW" : "SSB"
        #expect(try s.log(call: "OK1ABC", band: "20m", mode: mode, receivedRaw: okom("BPZ")).points == 10)
        #expect(try s.log(call: "OM3ABC", band: "20m", mode: mode, receivedRaw: okom("NIT")).points == 10)
        #expect(try s.log(call: "DL2ABC", band: "20m", mode: mode, receivedRaw: dx("1")).points == 1)  // own country
        #expect(try s.log(call: "F5ABC", band: "20m", mode: mode, receivedRaw: dx("2")).points == 3)   // own continent
        #expect(try s.log(call: "W1AW", band: "20m", mode: mode, receivedRaw: dx("3")).points == 5)    // other continent
    }

    /// Rule 6.3: a /MM station always scores 5 points and is no multiplier (MCL-177).
    @Test(arguments: ["ok-om-dx-cw", "ok-om-dx-ssb"])
    func maritimeMobileScoresFiveWithoutMultiplier(_ id: String) throws {
        let mode = id.hasSuffix("cw") ? "CW" : "SSB"
        for myCall in ["OK1XOE", "DL1XYZ"] {
            let s = try session(id, myCall: myCall)
            let r = try s.log(call: "DL2ABC/MM", band: "20m", mode: mode, receivedRaw: dx("1"))
            #expect(r.points == 5, "\(myCall)")
            #expect(try s.score().multTotal == 0, "\(myCall)")
            _ = try s.log(call: "DL2ABC", band: "20m", mode: mode, receivedRaw: dx("2"))
            #expect(try s.score().multTotal == 1, "\(myCall): the same call without /MM is a country")
        }
    }

    @Test func multipliersAreDistrictsPlusDxccAndWaeCountries() throws {
        let s = try session("ok-om-dx-cw", myCall: "DL1XYZ")
        _ = try s.log(call: "OK1ABC", band: "20m", mode: "CW", receivedRaw: okom("BPZ"))
        _ = try s.log(call: "OK2ABC", band: "20m", mode: "CW", receivedRaw: okom("GBM"))
        _ = try s.log(call: "OK1ABC", band: "40m", mode: "CW", receivedRaw: okom("BPZ"))
        _ = try s.log(call: "I2ABC", band: "20m", mode: "CW", receivedRaw: dx("1"))
        _ = try s.log(call: "IT9ABC", band: "20m", mode: "CW", receivedRaw: dx("2"))  // Sicily: a WAE country
        let score = try s.score()
        // districts: BPZ, GBM on 20 m, BPZ on 40 m; countries: OK on 20 and 40 m, Italy and Sicily on 20 m
        #expect(score.multTotal == 3 + 4)
        #expect(score.qsoPoints == 10 * 3 + 3 * 2)
        #expect(score.total == Int64(score.qsoPoints) * Int64(score.multTotal))
    }
}

/// `workedMaritimeMobile` (MCL-177): the worked call ends with `/MM`; CQ WW counts such a station only for its zone.
@Suite struct MaritimeMobileTests {

    @Test func recognisesMaritimeMobileCalls() {
        #expect(ConditionEvaluator.isMaritimeMobile("DL2ABC/MM"))
        #expect(ConditionEvaluator.isMaritimeMobile(" dl2abc/mm "))
        #expect(!ConditionEvaluator.isMaritimeMobile("DL2ABC/M"))
        #expect(!ConditionEvaluator.isMaritimeMobile("DL2ABC/P"))
        #expect(!ConditionEvaluator.isMaritimeMobile("MM0ABC"))
        #expect(!ConditionEvaluator.isMaritimeMobile(nil))
    }

    @Test func decodesTheKey() throws {
        let yes = try YamlDecoder.decode(ContestDefinition.Condition.self, from: "workedMaritimeMobile: true")
        #expect(yes?.workedMaritimeMobile == true)
        let none = try YamlDecoder.decode(ContestDefinition.Condition.self, from: "ownDxcc: true")
        #expect(none?.workedMaritimeMobile == nil)
    }

    @Test(arguments: ["cq-ww-cw", "cq-ww-ssb"])
    func cqWwCountsAMaritimeMobileOnlyForItsZone(_ id: String) throws {
        let t = try OkOmDxScoringTests()
        let d = try #require(t.defs.first { JavaText.equals(id, $0.id) })
        let s = ContestSession(definition: d, dxcc: t.dxcc, registry: t.registry, myCall: "OK1XOE", myGrid: nil)
        let mode = id.hasSuffix("cw") ? "CW" : "SSB"
        _ = try s.log(call: "W1AW/MM", band: "20m", mode: mode,
                      receivedRaw: SessionFixture.raw(("rst", mode == "CW" ? "599" : "59"), ("zone", "8")))
        #expect(try s.score().multTotal == 1, "zone 8 only")
    }
}
