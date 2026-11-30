import Foundation
import Testing
@testable import MCLCore

/// Points by a formula of the distance (`perKm.formula`) and the `distanceMatches` condition (MCL-202, DXLog
/// `POINTS_CALC_F`).
@Suite struct DistanceFormulaTests {

    static let yaml: String = """
        schemaVersion: 1
        id: distance-test
        metadata: { name: "Distance test" }
        bands: [160m]
        modes: [CW]
        exchange:
          sent:
            - { id: rst, type: RST, source: AUTO_RST }
          received:
            - { id: grid, type: LOCATOR }
        scoring:
          qsoPoints:
            mode: FIRST_MATCH
            default: 0
            rules:
              - { when: { distanceMatches: { field: grid, expr: "km < 100" } }, value: { fixed: 7 } }
              - { when: {}, value: { perKm: { field: grid, factor: 1, formula: "1 + floor(km / 500)" } } }
          total: "qsoPoints"
        dupe: { scope: PER_BAND }
        """

    @Test func formulaAndCondition() throws {
        let s = try SessionFixture.session(Self.yaml, myGrid: "JO70")
        func points(_ call: String, _ grid: String) throws -> Int32 {
            try s.log(call: call, band: "160m", mode: "CW", receivedRaw: SessionFixture.raw(("grid", grid))).points
        }
        let far = Maidenhead.distanceKm("JO70", "IO91")
        #expect(far > 500)
        #expect(try points("G4AAA", "IO91") == Int32(1 + Int((far / 500).rounded(.down))))
        #expect(try points("OK1AAA", "JO70") == 7)            // the same square: under 100 km
        #expect(try points("OK2AAA", "") == 0)                // no distance: min (0)
    }
}
