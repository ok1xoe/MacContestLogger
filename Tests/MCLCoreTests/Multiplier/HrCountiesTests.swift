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

/// The RDA districts and RDXC oblasts (MCL-191): enumerated from the official lists.
@Suite struct RdaListsTests {

    @Test func listsTheRdaDistricts() throws {
        let set = try HrCountiesTests.registry().get("rda_districts")
        #expect(set.enumerable)
        #expect(set.values.count == 2788)
        #expect(set.values.first { $0.key == "AD01" }?.label == "MAIKOP")
        #expect(set.values.first { $0.key == "AD01" }?.attributes["region"] == "Republic of Adygeya")
        #expect(set.isExpected("TB02"))
        #expect(set.isExpected("DO00"))      // a control number of the RDA Contest
        #expect(!set.isExpected("AB01"))     // a deleted district
        #expect(!set.isExpected("TB-02"))
    }

    @Test func listsTheRdxcOblasts() throws {
        let set = try HrCountiesTests.registry().get("rda_oblasts")
        #expect(set.enumerable)
        #expect(set.values.count == 91)
        #expect(set.values.first { $0.key == "MA" }?.label == "Moscow city")
        #expect(set.isExpected("SP") && set.isExpected("FJ"))
        #expect(!set.isExpected("AB"))       // Aginsky Buryat AO, merged in 2008
    }
}

/// The SP DX RTTY poviats (MCL-189): the 380 two-letter codes of the official list.
@Suite struct SpPoviatsTests {

    @Test func listsTheOfficialPoviats() throws {
        let set = try HrCountiesTests.registry().get("sp_poviats")
        #expect(set.enumerable)
        #expect(set.values.count == 380)
        #expect(set.values.first { $0.key == "AB" }?.label == "Wałbrzych (ziemski)")
        #expect(set.values.first { $0.key == "SP" }?.label == "Słupca")
        #expect(set.isExpected("WA"))
        #expect(!set.isExpected("ABC"))
    }
}

/// The Mexican states (MCL-193): the ARRL abbreviations, and the FMRE ones for the XE RTTY Contest.
@Suite struct XeStatesTests {

    @Test func arrlAndFmreListsDiffer() throws {
        let registry = try HrCountiesTests.registry()
        let arrl = try registry.get("xe_states")
        let fmre = try registry.get("xe_states_fmre")
        #expect(arrl.enumerable && fmre.enumerable)
        #expect(arrl.values.count == 32 && fmre.values.count == 32)
        for (a, f) in [("BAC", "BC"), ("CHI", "CHS"), ("CMX", "CDMX"), ("NLE", "NL"), ("QUI", "QTR"), ("TAM", "TMS")] {
            #expect(arrl.isExpected(a) && !arrl.isExpected(f), "\(a)")
            #expect(fmre.isExpected(f) && !fmre.isExpected(a), "\(f)")
        }
        #expect(arrl.values.first { $0.key == "CMX" }?.label == "Ciudad de México")
    }

    @Test func xeRttyUsesTheFmreList() throws {
        let text = try String(contentsOf: PublishedContestDataTests.root.appendingPathComponent("contests/xe-rtty.yaml"),
                              encoding: .utf8)
        #expect(text.contains("set: xe_states_fmre"))
    }
}
