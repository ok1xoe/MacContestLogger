import Foundation
import Testing
@testable import MCLCore

/// The prefix area (DXLog `PFX_AREA`, MCL-202): the main DXCC prefix, `.` and the call area digit.
@Suite struct PrefixAreaTests {

    let dxcc: any DxccLookup = DxccSpecialCases(CtyDxccResolver.fromData(Data(OkOmDxScoringTests.cty.utf8)))

    @Test func areas() {
        #expect(ConditionEvaluator.prefixArea(dxcc.resolve("OK1ABC"), "OK1ABC") == "OK.1")
        #expect(ConditionEvaluator.prefixArea(dxcc.resolve("W6ABC"), "W6ABC") == "K.6")
        #expect(ConditionEvaluator.prefixArea(dxcc.resolve("DL0ABC/P"), "dl0abc/p") == "DL.0")
        #expect(ConditionEvaluator.prefixArea(nil, "W6ABC") == nil)
        #expect(ConditionEvaluator.prefixArea(dxcc.resolve("OKABC"), "OKABC") == nil)
    }

    static let yaml: String = """
        schemaVersion: 1
        id: area-test
        metadata: { name: "Area test" }
        bands: [20m]
        modes: [CW]
        exchange:
          sent:
            - { id: rst, type: RST, source: AUTO_RST }
          received:
            - { id: rst, type: RST }
        scoring:
          qsoPoints:
            mode: FIRST_MATCH
            default: 1
            rules:
              - { when: { prefixAreaMatches: "K\\\\.[67]" }, value: { fixed: 5 } }
              - { when: { ownPrefixAreaMatches: "OK\\\\.1" }, value: { fixed: 2 } }
          total: "qsoPoints * multTotal"
        multipliers:
          - { id: areas, set: ok_om_districts, from: callsign, scope: PER_BAND, key: prefixArea }
          - { id: continents, set: ok_om_districts, from: callsign, scope: ONCE, key: continent }
        dupe: { scope: PER_BAND }
        """

    @Test func conditionsAndKeys() throws {
        let definition = try SessionFixture.definition(Self.yaml)
        let s = ContestSession(definition: definition, dxcc: dxcc, registry: try SessionFixture.registry(dxcc),
                               myCall: "OK1XOE", myGrid: nil)
        func log(_ call: String) throws -> ContestSession.LogResult {
            try s.log(call: call, band: "20m", mode: "CW", receivedRaw: SessionFixture.raw(("rst", "599")))
        }
        let w6 = try log("W6ABC")
        #expect(w6.points == 5)
        #expect(w6.multipliers.map(\.key) == ["K.6", "NA"])
        let dl = try log("DL1ABC")
        #expect(dl.points == 2)          // my own area OK.1
        #expect(dl.multipliers.map(\.key) == ["DL.1", "EU"])
        #expect(try log("W7ABC").multipliers.map(\.isNew) == [true, false])
    }
}
