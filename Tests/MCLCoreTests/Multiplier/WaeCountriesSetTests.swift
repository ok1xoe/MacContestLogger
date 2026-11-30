import Foundation
import Testing
@testable import MCLCore

/// CQ WW's countries (MCL-174): the DXCC entities plus the WAE entities, whatever the DXCC source.
@Suite struct WaeCountriesSetTests {

    static let italy = DxccEntity(
        entityCode: 248, name: "Italy", countryCode: "I", continents: ["EU"],
        cq: [15], itu: [28], lat: 42, lon: 12, primaryPrefix: "I", adifDxcc: 248)
    static let scotland = DxccEntity(
        entityCode: 279, name: "Scotland", countryCode: "GM", continents: ["EU"],
        cq: [14], itu: [27], lat: 56, lon: -4, primaryPrefix: "GM", adifDxcc: 279)

    /// A DXCC-only source like `dxcc.json`: Sicily and Shetland resolve to their DXCC entities.
    struct DxccOnly: DxccLookup {
        func resolve(_ callsign: String?) -> DxccEntity? {
            guard let callsign else { return nil }
            if callsign.hasPrefix("I") { return WaeCountriesSetTests.italy }
            if callsign.hasPrefix("GM") || callsign.hasPrefix("MM") { return WaeCountriesSetTests.scotland }
            return nil
        }

        func entities() -> [DxccEntity] { [WaeCountriesSetTests.italy, WaeCountriesSetTests.scotland] }
    }

    let set = WaeCountriesSet(id: "cqww_countries", resolver: DxccOnly(), wae: .builtin)

    @Test func builtinOverlayHoldsTheSixWaeEntities() {
        #expect(WaeOverlay.builtin.codes == ["IT9", "GM/s", "JW/b", "4U1V", "IG9", "TA1"])
        #expect(WaeOverlay.builtin.entity(of: "IT9ABC")?.name == "Sicily")
        #expect(WaeOverlay.builtin.entity(of: "IH9R")?.countryCode == "IG9")
        #expect(WaeOverlay.builtin.entity(of: "GM3ZET")?.countryCode == "GM/s")  // an exact call
        #expect(WaeOverlay.builtin.entity(of: "GM3ZZZ") == nil)                  // mainland Scotland
        #expect(WaeOverlay.builtin.entity(of: "I2ABC") == nil)
        #expect(WaeOverlay.builtin.entity(of: nil) == nil)
    }

    @Test func waeCallsCountUnderTheirWaeEntity() {
        #expect(set.deriveFromCallsign("IT9ABC") == .valid("WAE-IT9"))
        #expect(set.deriveFromCallsign("IW9XYZ", at: Date()) == .valid("WAE-IT9"))
        #expect(set.deriveFromCallsign("GM3ZET") == .valid("WAE-GM/s"))
        #expect(set.deriveFromCallsign("TA1AB") == .valid("WAE-TA1"))
    }

    @Test func otherCallsCountUnderTheirDxccEntity() {
        #expect(set.deriveFromCallsign("I2ABC") == .valid("248"))
        #expect(set.deriveFromCallsign("GM3ZZZ") == .valid("279"))
        #expect(set.deriveFromCallsign("K1ABC") == .invalid("neznámá DXCC entita: K1ABC"))
        #expect(set.normalize("IT9") == .unsupported)
    }

    @Test func listsDxccAndWaeEntities() {
        let keys: [String] = set.values.compactMap(\.key)
        #expect(keys.prefix(2) == ["248", "279"])
        #expect(Set(keys.dropFirst(2)) == ["WAE-IT9", "WAE-GM/s", "WAE-JW/b", "WAE-4U1V", "WAE-IG9", "WAE-TA1"])
        #expect(set.isExpected("WAE-IT9"))
        #expect(set.isExpected("248"))
        #expect(!set.isExpected("WAE-XX"))
        #expect(!set.isExpected(nil))
        #expect(set.enumerable)
    }

    /// With `cty.dat` (WAE entities of its own) each WAE entity is listed once, under its WAE key.
    @Test func ctySourceListsEachWaeEntityOnce() throws {
        let cty = Data(WaeOverlay.builtinText.utf8)
        let overlay = try #require(WaeOverlay.fromCty(cty))
        let set = WaeCountriesSet(id: "c", resolver: CtyDxccResolver.fromData(cty), wae: overlay)
        let keys: [String] = set.values.compactMap(\.key)
        #expect(keys.count == 6)
        #expect(keys.allSatisfy { $0.hasPrefix("WAE-") })
        #expect(set.deriveFromCallsign("IT9ABC") == .valid("WAE-IT9"))
    }

    @Test func overlayIsReadFromAnyCtyDat() {
        #expect(WaeOverlay.fromCty(Data("Italy: 15: 28: EU: 42.0: -12.0: -1.0: I:\n    I,IK;".utf8)) == nil)
        #expect(WaeOverlay.fromCty(Data()) == nil)
    }

    /// A set file with `provider.wae: true` builds CQ WW's countries; without it the plain DXCC set (MCL-174).
    @Test func registryBuildsTheWaeSetOnlyWhenAsked() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let set: (String, String) = ("wae", "provider: { type: cty, data: x, wae: true }")
        let plain: (String, String) = ("plain", "provider: { type: cty, data: x }")
        for (id, provider) in [set, plain] {
            try """
                schemaVersion: 1
                id: \(id)
                kind: EXTERNAL_DATA
                keyType: TEXT
                \(provider)
                """.write(to: dir.appendingPathComponent("\(id).yaml"), atomically: true, encoding: .utf8)
        }
        let registry = try MultiplierSetRegistry(dxcc: DxccOnly()).loadDir(dir)
        #expect((try registry.get("wae")).deriveFromCallsign("IT9ABC") == .valid("WAE-IT9"))
        #expect((try registry.get("plain")).deriveFromCallsign("IT9ABC") == .valid("248"))
    }

    /// The published CQ WW definitions count countries with the WAE set.
    @Test func publishedCqWwDefinitionsUseTheWaeSet() throws {
        let root = PublishedContestDataTests.root
        let registry = try MultiplierSetRegistry(dxcc: DxccOnly()).loadDir(root.appendingPathComponent("multipliers"))
        #expect((try registry.get("cqww_countries")).deriveFromCallsign("IT9ABC") == .valid("WAE-IT9"))
        for file in ["cq-ww-cw", "cq-ww-ssb", "cq-ww-rtty"] {
            let text = try String(contentsOf: root.appendingPathComponent("contests/\(file).yaml"), encoding: .utf8)
            #expect(text.contains("set: cqww_countries"), "\(file)")
            #expect(!text.contains("set: dxcc_entities"), "\(file)")
        }
    }
}
