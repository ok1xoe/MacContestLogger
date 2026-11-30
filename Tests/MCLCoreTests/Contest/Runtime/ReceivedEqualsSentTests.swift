import Foundation
import Testing
@testable import MCLCore

/// `receivedEqualsSent` (MCL-199): my own district — the value of my sent exchange — is no multiplier, as in the
/// OK CW / OM CW contests and DXLog's `OWN_MULT_VALID=NO`.
@Suite struct ReceivedEqualsSentTests {

    static let yaml: String = """
        schemaVersion: 1
        id: own-district-test
        metadata: { name: "Own district test" }
        bands: [80m]
        modes: [CW]
        exchange:
          sent:
            - { id: rst, type: RST, source: AUTO_RST }
            - { id: out, type: TEXT, source: FROM_STATION }
          received:
            - { id: rst, type: RST }
            - { id: district, type: DISTRICT }
        scoring:
          qsoPoints: { default: 1 }
          total: "qsoPoints * multTotal"
        multipliers:
          - { id: districts, set: ok_om_districts, from: district, scope: PER_BAND,
              when: { not: { receivedEqualsSent: { field: district, sent: out } } } }
        dupe: { scope: PER_BAND }
        """

    private func rcvd(_ district: String) -> JavaLinkedMap<String> {
        SessionFixture.raw(("rst", "599"), ("district", district))
    }

    @Test func myOwnDistrictIsNoMultiplier() throws {
        let s = try SessionFixture.session(Self.yaml)
        let own = try s.log(call: "OK1AAA", band: "80m", mode: "CW", receivedRaw: rcvd("apb"), exchangeSent: "599 APB")
        #expect(SessionFixture.newMultipliers(own) == 0)
        #expect(own.points == 1)
        let other = try s.log(call: "OK1BBB", band: "80m", mode: "CW", receivedRaw: rcvd("APA"), exchangeSent: "599 APB")
        #expect(SessionFixture.newMultipliers(other) == 1)
    }

    @Test func withoutMySentValueTheConditionDoesNotHold() throws {
        let s = try SessionFixture.session(Self.yaml)
        // No sent exchange (an old QSO): the district counts, as before MCL-199.
        let r = try s.log(call: "OK1AAA", band: "80m", mode: "CW", receivedRaw: rcvd("APB"))
        #expect(SessionFixture.newMultipliers(r) == 1)
        let s2 = try SessionFixture.session(Self.yaml)
        let dash = try s2.log(call: "OK1AAA", band: "80m", mode: "CW", receivedRaw: rcvd("APB"), exchangeSent: "599 -")
        #expect(SessionFixture.newMultipliers(dash) == 1)
    }

    @Test func sentFromFlatMapsTheSentFields() throws {
        let s = try SessionFixture.session(Self.yaml)
        let sent = s.sentFromFlat("  599   apb ")
        #expect(sent["rst"] == "599")
        #expect(sent["out"] == "APB")
        #expect(s.sentFromFlat("599 -")["out"] == nil)
        #expect(s.sentFromFlat(nil).count == 0)
    }

    @Test func replayUsesTheStoredSentExchange() throws {
        let s = try SessionFixture.session(Self.yaml)
        let r = try s.replayLogged(call: "OK1AAA", band: "80m", mode: "CW", exchangeRcvdFlat: "599 APB",
                                   serialRcvd: nil, exchangeSent: "599 APB")
        #expect(SessionFixture.newMultipliers(r) == 0)
    }

    @Test func cabrilloSentTokensFollowTheDefinitionOrder() throws {
        var definition = try SessionFixture.definition(Self.yaml)
        definition.cabrillo = ContestDefinition.Cabrillo(contestName: "OK-CW", sentOrder: ["out", "rst"],
                                                         receivedOrder: ["rst", "district"])
        #expect(ScoreCheck.sentFlat(definition, ["APB", "599"]) == "599 APB")
        #expect(ScoreCheck.sentFlat(definition, ["APB"]) == "- APB")
    }
}
