import Foundation
import Testing
@testable import MCLCore

/// The 9A DX counties (MCL-188): the 34 licence-plate areas of the official rules, read from a YAML list.
@Suite struct HrCountiesTests {

    static func registry() throws -> MultiplierSetRegistry {
        try MultiplierSetRegistry(dxcc: DxccMultiplierSetTests.Lookup())
            .loadDir(PublishedContestDataTests.root.appendingPathComponent("multipliers"))
    }

    @Test func listsTheOfficialAreas() throws {
        let set = try Self.registry().get("hr_counties")
        let keys: [String] = set.values.compactMap(\.key)
        #expect(set.enumerable)
        #expect(keys.count == 34)
        #expect(keys.contains("ZG") && keys.contains("SK") && keys.contains("DJ"))
        #expect(set.values.first { $0.key == "SB" }?.label == "Slavonski Brod")
        #expect(set.values.first { $0.key == "CK" }?.label == "Čakovec")
        #expect(set.isExpected("ST"))
        #expect(!set.isExpected("XX"))
    }

    /// 9A stations count the DXCC and WAE countries (the rules' multipliers).
    @Test func nineADxCountsDxccAndWaeCountries() throws {
        let text = try String(contentsOf: PublishedContestDataTests.root.appendingPathComponent("contests/9a-dx.yaml"),
                              encoding: .utf8)
        #expect(text.contains("set: cqww_countries"))
        #expect(!text.contains("set: dxcc_entities"))
    }
}

/// The UN DX KDA districts (MCL-190): the 212 codes of the official list, read from a YAML list.
@Suite struct KdaDistrictsTests {

    @Test func listsTheOfficialDistricts() throws {
        let set = try HrCountiesTests.registry().get("kda_districts")
        let keys: [String] = set.values.compactMap(\.key)
        #expect(set.enumerable)
        #expect(keys.count == 212)
        #expect(set.values.first { $0.key == "A01" }?.label == "Beyneuskiy")
        #expect(set.values.first { $0.key == "Q17" }?.label == "Taldykorgan city")
        #expect(set.isExpected("L17"))
        #expect(!set.isExpected("Z99"))
    }
}
