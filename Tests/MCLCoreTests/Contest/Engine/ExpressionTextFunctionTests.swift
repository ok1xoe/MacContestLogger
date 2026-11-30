import Foundation
import Testing
@testable import MCLCore

/// The text functions of the expression language (MCL-202) and the multiplier `key` expression.
@Suite struct ExpressionTextFunctionTests {

    private func text(_ expression: String, value: String = "", call: String = "") throws -> String {
        var variables = JavaLinkedMap<ExpressionValue>()
        variables.put("value", .text(value))
        variables.put("call", .text(call))
        return try Expression.evalText(expression, variables)
    }

    @Test func functions() throws {
        #expect(try text("left(value, 4)", value: "JN79AB") == "JN79")
        #expect(try text("right(value, 2)", value: "JN79AB") == "AB")
        #expect(try text("skip(value, 2)", value: "JN79AB") == "79AB")
        #expect(try text("left(skip(value, 2), 2)", value: "JN79AB") == "79")
        #expect(try text("left(value, 10)", value: "JN79") == "JN79")
        #expect(try text("pad(value, 3)", value: "7") == "007")
        #expect(try text("pad(value, 2)", value: "123") == "123")
        #expect(try text("pad(value, 3)", value: "AB") == "AB")      // not a number: unchanged
        #expect(try text("alias(value, 'NF=NL;LB=NL')", value: "lb") == "NL")
        #expect(try text("alias(value, 'NF=NL;LB=NL')", value: "ELBE") == "ELBE")
        #expect(try text("upper(value)", value: "abc") == "ABC")
        #expect(try text("lastLetter(value)", value: "OK1ABC/P") == "C")
        #expect(try text("lastLetter(value)", value: "PA/OK1XYZ") == "Z")
        #expect(try text("digits(value)", value: "R1-23") == "123")
        #expect(try text("concat('0', value)", value: "12") == "012")
        #expect(try text("callArea(call)", call: "W6ABC") == "6")
        #expect(try text("callArea(call)", call: "VE3XYZ/P") == "3")
        #expect(try text("callArea(call)", call: "2E0ABC") == "0")
    }

    @Test func numbersStillWork() throws {
        #expect(try Expression.eval("max(1, 3) + 2", [:]) == 5)
        #expect(try text("1 + 2") == "3")
        #expect(try text("") == "")
    }

    static let yaml: String = """
        schemaVersion: 1
        id: key-test
        metadata: { name: "Key test" }
        bands: [2m]
        modes: [CW]
        exchange:
          sent:
            - { id: rst, type: RST, source: AUTO_RST }
          received:
            - { id: rst, type: RST }
            - { id: grid, type: TEXT }
        scoring:
          qsoPoints: { mode: FIRST_MATCH, default: 1 }
          total: "qsoPoints * multTotal"
        multipliers:
          - { id: squares, set: ok_om_districts, from: grid, scope: PER_BAND, key: "left(value, 4)" }
          - { id: letters, set: ok_om_districts, from: callsign, scope: PER_BAND, key: "lastLetter(value)" }
        dupe: { scope: PER_BAND }
        """

    @Test func multiplierKeyExpression() throws {
        let s = try SessionFixture.session(Self.yaml)
        func log(_ call: String, _ grid: String) throws -> ContestSession.LogResult {
            try s.log(call: call, band: "2m", mode: "CW", receivedRaw: SessionFixture.raw(("rst", "599"), ("grid", grid)))
        }
        let first = try log("OK1AAA", "JN79AB")
        #expect(first.multipliers.map(\.key) == ["JN79", "A"])
        let second = try log("OK1AAB", "JN79XY")
        #expect(second.multipliers.map(\.isNew) == [false, true])
        #expect(try s.score().multTotal == 3)
    }

    /// A received field's `normalize` expression rewrites the value before it is checked and scored.
    @Test func fieldNormalize() throws {
        let yaml = Self.yaml.replacingOccurrences(of: "- { id: grid, type: TEXT }",
                                                  with: "- { id: grid, type: TEXT, normalize: \"alias(value, 'JN=JO')\" }")
            .replacingOccurrences(of: "  - { id: letters, set: ok_om_districts, from: callsign, scope: PER_BAND, key: \"lastLetter(value)\" }\n", with: "")
        let s = try SessionFixture.session(yaml)
        let result = try s.log(call: "OK1AAA", band: "2m", mode: "CW",
                               receivedRaw: SessionFixture.raw(("rst", "599"), ("grid", "jn")))
        #expect(result.multipliers.map(\.key) == ["JO"])
    }
}
