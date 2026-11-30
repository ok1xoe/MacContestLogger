import Foundation
import Testing
@testable import MCLCore

/// `callMatches`, `ownCallMatches` and `sentMatches` (MCL-201): regexes on the worked call, my own call and my own
/// sent exchange, the whole value matched after trimming and upper-casing.
@Suite struct CallAndSentConditionTests {

    static let yaml: String = """
        schemaVersion: 1
        id: call-sent-test
        metadata: { name: "Call and sent test" }
        bands: [20m]
        modes: [CW]
        exchange:
          sent:
            - { id: rst, type: RST, source: AUTO_RST }
            - { id: exch, type: TEXT, source: FROM_STATION }
          received:
            - { id: rst, type: RST }
            - { id: nr, type: SERIAL }
        scoring:
          qsoPoints:
            mode: FIRST_MATCH
            default: 1
            rules:
              - { when: { callMatches: "RI1AN.*" }, value: { fixed: 10 } }
              - { when: { ownCallMatches: ".*/P" }, value: { fixed: 4 } }
              - { when: { sentMatches: { field: exch, regex: "DX" } }, value: { fixed: 3 } }
          total: "qsoPoints"
        dupe: { scope: ONCE }
        """

    private func points(myCall: String, call: String, sent: String?) throws -> Int32 {
        let s = try SessionFixture.session(Self.yaml, myCall: myCall)
        return try s.log(call: call, band: "20m", mode: "CW",
                         receivedRaw: SessionFixture.raw(("rst", "599"), ("nr", "1")), exchangeSent: sent).points
    }

    @Test func workedCall() throws {
        #expect(try points(myCall: "OK1XOE", call: " ri1anc ", sent: "599 OK") == 10)
        #expect(try points(myCall: "OK1XOE", call: "OK1RI1AN", sent: "599 OK") == 1)   // whole value
    }

    @Test func myOwnCall() throws {
        #expect(try points(myCall: "OK1XOE/p", call: "DL1ABC", sent: "599 OK") == 4)
        #expect(try points(myCall: "OK1XOE", call: "DL1ABC", sent: "599 OK") == 1)
    }

    @Test func mySentExchange() throws {
        #expect(try points(myCall: "OK1XOE", call: "DL1ABC", sent: "599 dx") == 3)
        #expect(try points(myCall: "OK1XOE", call: "DL1ABC", sent: "599 DXX") == 1)
        #expect(try points(myCall: "OK1XOE", call: "DL1ABC", sent: nil) == 1)        // no sent value: false
    }

    @Test func badRegexNeverMatches() {
        #expect(!ConditionEvaluator.wholeMatch("(", "ABC"))
        #expect(!ConditionEvaluator.wholeMatch(".*", nil))
        #expect(ConditionEvaluator.wholeMatch("A.C", " abc "))
    }

    /// `ownCategoryMatches` (MCL-201): the setup's Cabrillo category.
    @Test func myCategory() throws {
        let yaml = Self.yaml.replacingOccurrences(
            of: "- { when: { callMatches: \"RI1AN.*\" }, value: { fixed: 10 } }",
            with: "- { when: { ownCategoryMatches: { field: POWER, regex: \"QRP|LOW\" } }, value: { fixed: 10 } }")
        let s = try SessionFixture.session(yaml)
        func points(_ call: String) throws -> Int32 {
            try s.log(call: call, band: "20m", mode: "CW", receivedRaw: SessionFixture.raw(("rst", "599"), ("nr", "1")),
                      exchangeSent: "599 OK").points
        }
        #expect(try points("DL1AAA") == 1)                       // no category set
        s.setCategory(["CATEGORY-POWER": " qrp "])
        #expect(try points("DL2AAA") == 10)
        s.setCategory(["POWER": "HIGH", "OVERLAY": "ROOKIE"])
        #expect(try points("DL3AAA") == 1)
    }
}

/// `requires: { engine: N }` (MCL-201): a definition that needs a newer definition language is refused.
@Suite struct DefinitionRequiresTests {
    @Test func aHigherEngineLevelIsAnError() throws {
        let base = CallAndSentConditionTests.yaml
        let ok = base.replacingOccurrences(of: "schemaVersion: 1", with: "schemaVersion: 1\nrequires: { engine: 2 }")
        #expect(ContestValidator.validate(try SessionFixture.definition(ok)).errors.isEmpty)
        let newer = base.replacingOccurrences(of: "schemaVersion: 1", with: "schemaVersion: 1\nrequires: { engine: 99 }")
        let errors = ContestValidator.validate(try SessionFixture.definition(newer)).errors
        #expect(errors.contains { $0.contains("vyžaduje novější verzi aplikace") }, "\(errors)")
    }
}
