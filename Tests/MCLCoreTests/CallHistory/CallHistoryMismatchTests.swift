import Foundation
import Testing
@testable import MCLCore

/// MCL-207: the received exchange checked against the call history (a member number given to the wrong call).
@Suite struct CallHistoryMismatchTests {

    static func field(_ id: String, _ type: ContestDefinition.FieldType = .TEXT) -> ContestDefinition.ExchangeField {
        ContestDefinition.ExchangeField(id: id, type: type, required: true, source: nil, appliesWhen: nil,
                                        validation: nil, estimate: nil)
    }

    /// CWT: `name` and `exch`; the member list has calls and numbers only.
    static let cwt: [ContestDefinition.ExchangeField] = [field("name"), field("exch")]
    static let members = CallHistory.parse(["!!Order!!,Call,Exch1", "W1AW,123", "DL1ABC,456", "OK1XOE,789"])

    static func check(_ call: String, _ pairs: [(String, String)],
                      _ fields: [ContestDefinition.ExchangeField] = cwt,
                      _ history: CallHistory = members) -> [CallHistoryMismatch] {
        CallHistoryMismatch.of(call, JavaLinkedMap(pairs.map { ($0.0, $0.1) }), fields, in: history)
    }

    @Test func theListedNumberIsNoMismatch() {
        #expect(Self.check("W1AW", [("name", "HIRAM"), ("exch", "123")]) == [])
        #expect(Self.check("w1aw", [("exch", " 123 ")]) == [])
        // nothing typed, a blank call or no fields: nothing to check
        #expect(Self.check("W1AW", [("exch", "")]) == [])
        #expect(Self.check("", [("exch", "456")]) == [])
        #expect(CallHistoryMismatch.of("W1AW", JavaLinkedMap([("exch", "456")]), nil, in: Self.members) == [])
    }

    @Test func anotherCallsNumberIsReported() {
        #expect(Self.check("W1AW", [("exch", "456")])
                == [CallHistoryMismatch(field: "exch", typed: "456", listed: "123", owners: ["DL1ABC"])])
        // a number nobody has: only the listed one
        #expect(Self.check("W1AW", [("exch", "999")])
                == [CallHistoryMismatch(field: "exch", typed: "999", listed: "123", owners: [])])
    }

    @Test func aCallNotInTheListWithAMembersNumberIsReported() {
        #expect(Self.check("K1ZZ", [("exch", "123")])
                == [CallHistoryMismatch(field: "exch", typed: "123", listed: nil, owners: ["W1AW"])])
        // a number nobody has, or a text value (a name): no warning for an unlisted call
        #expect(Self.check("K1ZZ", [("exch", "999")]) == [])
        #expect(Self.check("K1ZZ", [("name", "HIRAM")]) == [])
    }

    @Test func otherFieldsFollowPrefillsRules() {
        let history = CallHistory.parse(["!!Order!!,Call,Name,CQZone", "DL1ABC,Hans,14", "W1AW,Hiram,5"])
        let fields = [Self.field("rst", .RST), Self.field("zone", .CQ_ZONE), Self.field("name")]
        #expect(Self.check("DL1ABC", [("rst", "599"), ("zone", "14"), ("name", "HANS")], fields, history) == [])
        // the report is never checked; a wrong zone and name are, the zone with its owner
        #expect(Self.check("DL1ABC", [("rst", "339"), ("zone", "5"), ("name", "Karl")], fields, history) == [
            CallHistoryMismatch(field: "zone", typed: "5", listed: "14", owners: ["W1AW"]),
            CallHistoryMismatch(field: "name", typed: "KARL", listed: "HANS", owners: []),
        ])
    }

    @Test func atMostThreeOwnersAreListed() {
        let lines = ["!!Order!!,Call,Exch1"] + (1...5).map { "K\($0)AA,7" }
        let owners = Self.check("W1AW", [("exch", "7")], Self.cwt, CallHistory.parse(lines)).first?.owners
        #expect(owners == ["K1AA", "K2AA", "K3AA"])
    }
}
