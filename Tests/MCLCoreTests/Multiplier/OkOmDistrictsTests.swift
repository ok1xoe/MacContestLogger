import Foundation
import Testing
@testable import MCLCore

/// The published OK-OM DX district list (MCL-3): every OK and OM district code, no placeholder left.
@Suite struct OkOmDistrictsTests {

    static func published() throws -> any MultiplierSet {
        let dir = PublishedContestDataTests.root.appendingPathComponent("multipliers")
        return try MultiplierSetRegistry(dxcc: DxccMultiplierSetTests.Lookup()).loadDir(dir).get("ok_om_districts")
    }

    @Test func listsEveryOkAndOmDistrict() throws {
        let set = try Self.published()
        let keys: [String] = set.values.compactMap(\.key)
        #expect(keys.count == 165)  // 76 Czech districts + Prague 1-10 + 79 Slovak districts
        #expect(Set(keys).count == keys.count)
        #expect(keys.allSatisfy { $0.count == 3 && $0.allSatisfy(\.isUppercase) })
        #expect(set.values.allSatisfy { !($0.label ?? "").isEmpty })
    }

    @Test func knowsTheCodesOfBothCountries() throws {
        let set = try Self.published()
        for code in ["APA", "APJ", "BPZ", "GBM", "HOS", "BAA", "KEA", "NIT", "ZIL", "LEV"] {
            #expect(set.isExpected(code), "\(code)")
        }
        #expect(!set.isExpected("XXX"))
        #expect(set.values.first { $0.key == "BPZ" }?.label == "Praha-západ")
        #expect(set.values.first { $0.key == "NIT" }?.label == "Nitra")
    }

    /// The table is complete (`closed: true`, MCL-208): an unknown code does not count. Other sets keep counting it.
    @Test func theListIsClosed() throws {
        #expect(try Self.published().countsUnknownValues == false)
        let dir = PublishedContestDataTests.root.appendingPathComponent("multipliers")
        let registry = try MultiplierSetRegistry(dxcc: DxccMultiplierSetTests.Lookup()).loadDir(dir)
        #expect(try registry.get("it_provinces").countsUnknownValues)
    }

    /// Names by the official table of the contest rules (MCL-178): pairs that are easy to swap.
    @Test func namesFollowTheOfficialTable() throws {
        let set = try Self.published()
        let expected: [String: String] = [
            "GBR": "Břeclav", "GBV": "Brno-venkov", "LEV": "Levoča", "LVC": "Levice", "SEN": "Senec", "SEA": "Senica",
            "BAA": "Bratislava 1", "KED": "Košice 4",
        ]
        for (code, name) in expected {
            #expect(set.values.first { $0.key == code }?.label == name, "\(code)")
        }
    }

    @Test func noPlaceholderIsLeft() throws {
        let dir = PublishedContestDataTests.root.appendingPathComponent("multipliers")
        for file in ["ok_om_districts.csv", "ok_om_districts.yaml"] {
            let text = try String(contentsOf: dir.appendingPathComponent(file), encoding: .utf8)
            #expect(!text.localizedCaseInsensitiveContains("placeholder"), "\(file)")
        }
    }
}
