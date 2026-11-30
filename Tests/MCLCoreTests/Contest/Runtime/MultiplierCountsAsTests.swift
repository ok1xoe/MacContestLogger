import Foundation
import Testing
@testable import MCLCore

/// `countsAs` and `value` on a multiplier binding (MCL-201, DXLog `MULTn_EXCEPTION`): an exception binding counts
/// into another multiplier, and a fixed value makes every matching QSO the same multiplier (`DX`).
@Suite struct MultiplierCountsAsTests {

    static let yaml: String = """
        schemaVersion: 1
        id: counts-as-test
        metadata: { name: "Counts-as test" }
        bands: [20m]
        modes: [CW]
        exchange:
          sent:
            - { id: rst, type: RST, source: AUTO_RST }
          received:
            - { id: rst, type: RST }
            - { id: district, type: DISTRICT }
        scoring:
          qsoPoints: { mode: FIRST_MATCH, default: 1 }
          total: "qsoPoints * mult.districts"
        multipliers:
          - { id: districts, set: ok_om_districts, from: district, scope: PER_BAND, when: { fieldMatches: { field: district, regex: "[A-Z]{3}" } } }
          - { id: dx, countsAs: districts, set: ok_om_districts, value: DX, scope: PER_BAND,
              when: { not: { fieldMatches: { field: district, regex: "[A-Z]{3}" } } } }
        dupe: { scope: PER_BAND }
        """

    private func log(_ s: ContestSession, _ call: String, _ district: String) throws -> ContestSession.LogResult {
        try s.log(call: call, band: "20m", mode: "CW", receivedRaw: SessionFixture.raw(("rst", "599"), ("district", district)))
    }

    @Test func exceptionCountsIntoTheMultiplier() throws {
        let s = try SessionFixture.session(Self.yaml)
        #expect(SessionFixture.newMultipliers(try log(s, "OK1AAA", "APA")) == 1)
        let dl = try log(s, "DL1AAA", "001")
        #expect(SessionFixture.newMultipliers(dl) == 1, "\(dl.multipliers)")   // a number: the multiplier DX
        #expect(SessionFixture.newMultipliers(try log(s, "W1AW", "002")) == 0)     // DX again
        let score = try s.score()
        #expect(score.multTotal == 2)
        #expect(score.total == 6)    // 3 points × mult.districts (APA + DX)
    }

    @Test func validatorChecksTheNewKeys() throws {
        let bad = Self.yaml.replacingOccurrences(of: "countsAs: districts", with: "countsAs: nothing")
        let report = ContestValidator.validate(try SessionFixture.definition(bad))
        #expect(report.errors.contains { $0.contains("countsAs='nothing'") }, "\(report.errors)")
        let good = ContestValidator.validate(try SessionFixture.definition(Self.yaml))
        #expect(good.errors.isEmpty, "\(good.errors)")
    }
}
