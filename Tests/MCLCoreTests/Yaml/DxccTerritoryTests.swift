import Foundation
import Testing
@testable import MCLCore

/// What the territory conditions of the published definitions mean (MCL-290). `dxccIn` compares the primary prefix of
/// the worked entity in the country file (`K` is the 48 contiguous states, `KL` Alaska, `KH6` Hawaii, `VE` Canada,
/// `UA` European Russia, `UA2` Kaliningrad, `UA9` Asiatic Russia, `R1FJ` Franz Josef Land); `entityIn` compares the
/// DXCC (ADIF) number, which the country file only gets from the code index built from `dxcc.json`.
@Suite struct DxccTerritoryTests {

    private static let fixtures: URL = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Fixtures/scorecheck-reference")

    /// The pinned country file of the score checker with the DXCC numbers of the pinned `dxcc.json`, as the app loads
    /// them.
    static func dxcc() throws -> CtyDxccResolver {
        let codes = try DxccCodeIndex.fromData(Data(contentsOf: fixtures.appendingPathComponent("dxcc-json/dxcc.json")))
        return CtyDxccResolver.fromData(try Data(contentsOf: fixtures.appendingPathComponent("cty/cty.dat")),
                                        codes: codes)
    }

    private static func session(_ id: String, myCall: String, section: String? = nil) throws -> ContestSession {
        let dxcc = try Self.dxcc()
        let root: URL = PublishedContestDataTests.root
        let registry = try MultiplierSetRegistry(dxcc: dxcc).loadDir(root.appendingPathComponent("multipliers"))
        let definition = try ContestDefinitionLoader.loadFile(root.appendingPathComponent("contests/\(id).yaml"))
        let session = ContestSession(definition: definition, dxcc: dxcc, registry: registry, myCall: myCall,
                                     mySection: section)
        session.setTour(Tour.fromDefinition(definition))
        return session
    }

    /// The text of every published definition, by file name.
    private static func definitionTexts() throws -> [(name: String, text: String)] {
        let dir = PublishedContestDataTests.root.appendingPathComponent("contests")
        return try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasSuffix(".yaml") }.sorted()
            .map { ($0, try String(contentsOf: dir.appendingPathComponent($0), encoding: .utf8)) }
    }

    /// The token lists of every `key: [a, b, "c/d"]` in a definition.
    private static func lists(_ key: String, in text: String) -> [[String]] {
        var found: [[String]] = []
        var rest = Substring(text)
        while let at = rest.range(of: "\(key): [") {
            let tail = rest[at.upperBound...]
            guard let end = tail.firstIndex(of: "]") else { break }
            found.append(tail[..<end].split(separator: ",").map {
                $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\"", with: "")
            })
            rest = tail[end...]
        }
        return found
    }

    // MARK: - What the tokens and numbers name

    @Test func theTokensOfTheUnitedStatesCanadaAndRussiaAreTheirPrimaryPrefixes() throws {
        let dxcc = try Self.dxcc()
        func entity(_ call: String) throws -> DxccEntity { try #require(dxcc.resolve(call)) }
        // K is the 48 contiguous states only: Alaska, Hawaii and the territories have their own codes.
        #expect(try entity("W1AW").countryCode == "K" && entity("W1AW").adifDxcc == 291)
        #expect(try entity("KL7AA").countryCode == "KL" && entity("KL7AA").adifDxcc == 6)
        #expect(try entity("KH6AA").countryCode == "KH6" && entity("KH6AA").adifDxcc == 110)
        #expect(try entity("KP4AA").countryCode != "K")
        #expect(try entity("VE3AA").countryCode == "VE" && entity("VE3AA").adifDxcc == 1)
        // The Russian entities: the number of the ADIF list and the code of the country file go together.
        #expect(try entity("UA3AA").countryCode == "UA" && entity("UA3AA").adifDxcc == 54)
        #expect(try entity("UA9AA").countryCode == "UA9" && entity("UA9AA").adifDxcc == 15)
        #expect(try entity("UA2AA").countryCode == "UA2" && entity("UA2AA").adifDxcc == 126)
        #expect(try entity("RI1FJ").countryCode == "R1FJ" && entity("RI1FJ").adifDxcc == 61)
    }

    /// Every number of `entityIn` / `ownEntityIn` in a published definition names an existing DXCC entity of the pinned
    /// `dxcc.json` (151, Maly Vysotsky, is deleted but harmless in the default power table of ARRL DX).
    @Test func everyEntityNumberNamesAnEntity() throws {
        let file = Self.fixtures.appendingPathComponent("dxcc-json/dxcc.json")
        let root = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        let entries = try #require(root["dxcc"] as? [[String: Any]])
        let live = Set(entries.filter { ($0["deleted"] as? Bool) == false }.compactMap { $0["entityCode"] as? Int })
        var unknown: [String] = []
        for (name, text) in try Self.definitionTexts() {
            for key in ["entityIn", "ownEntityIn"] {
                for list in Self.lists(key, in: text) {
                    for token in list {
                        guard let number = Int(token) else { unknown.append("\(name): \(token)"); continue }
                        if !live.contains(number) && number != 151 { unknown.append("\(name): \(number)") }
                    }
                }
            }
        }
        #expect(unknown.isEmpty, "\(unknown)")
    }

    /// A `dxccIn` list none of whose tokens is a primary prefix of the country file matches no station at all.
    @Test func noCountryListIsDeadWithTheCountryFile() throws {
        let cty = try String(contentsOf: Self.fixtures.appendingPathComponent("cty/cty.dat"), encoding: .utf8)
        var prefixes: Set<String> = []
        for line in cty.components(separatedBy: .newlines) where !line.hasPrefix(" ") {
            let parts = line.split(separator: ":", omittingEmptySubsequences: false)
            if parts.count >= 9 {
                prefixes.insert(parts[7].trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "*", with: ""))
            }
        }
        var dead: [String] = []
        for (name, text) in try Self.definitionTexts() {
            for key in ["dxccIn", "ownDxccIn"] {
                for list in Self.lists(key, in: text) where !list.contains(where: prefixes.contains) {
                    dead.append("\(name): \(list)")
                }
            }
        }
        #expect(dead.isEmpty, "\(dead)")
    }

    /// Russia is one country for these rules: its list names Franz Josef Land (R1FJ) wherever it names Asiatic Russia.
    @Test func russiaListsNameFranzJosefLand() throws {
        let names = ["baltic-open-vushf", "es-open-championship", "es-ull-kv", "moscow-cup-cw", "r3a-cup-digi",
                     "dig-r-activity-day"]
        var missing: [String] = []
        for (name, text) in try Self.definitionTexts() where names.contains(String(name.dropLast(5))) {
            let russian = Self.lists("dxccIn", in: text).filter { $0.contains("UA9") }
            #expect(!russian.isEmpty, "\(name)")
            missing += russian.filter { !$0.contains("R1FJ") }.map { "\(name): \($0)" }
        }
        #expect(missing.isEmpty, "\(missing)")
    }

    // MARK: - Behaviour

    /// Baltic Contest: no QSO with Russia (all four entities) or Belarus counts.
    @Test func balticContestDoesNotCountAnyRussianEntity() throws {
        let s = try Self.session("baltic-contest", myCall: "LY1ABC")
        func workable(_ call: String, _ minute: Int64) throws -> Bool {
            try CalendarContestDefinitionsTests.log(s, call, [("nr", "1")], band: "80m", minute: minute).workable
        }
        #expect(try !workable("UA3AA", 0), "European Russia")
        #expect(try !workable("UA9AA", 1), "Asiatic Russia")
        #expect(try !workable("UA2AA", 2), "Kaliningrad")
        #expect(try !workable("RI1FJ", 3), "Franz Josef Land")
        #expect(try !workable("EW1AA", 4), "Belarus")
        #expect(try workable("DL1AA", 5))
    }

    /// Russian WW RTTY: the four Russian entities are Russian stations (10 points from abroad, an oblast is received),
    /// everybody else is served by a serial number.
    @Test func russianWwRttyKnowsTheFourRussianEntities() throws {
        let s = try Self.session("russian-ww-rtty", myCall: "OK1XOE")
        for (i, call) in ["UA3AA", "UA9AA", "UA2AA", "RI1FJ"].enumerated() {
            let r = try CalendarContestDefinitionsTests.log(s, call, [("oblast", "MA")], band: "20m", mode: "RTTY",
                                                            minute: Int64(i))
            #expect(r.points == 10, "\(call)")
        }
        let other = try CalendarContestDefinitionsTests.log(s, "DL1AA", [("nr", "1")], band: "20m", mode: "RTTY",
                                                            minute: 9)
        #expect(other.points == 3)
    }

    /// Maryland-DC QSO Party: Maryland and DC stations count the other states (Alaska and Hawaii too) and the provinces,
    /// everything else is a country. With the country file the codes are K, KL, KH6 and VE.
    @Test func mdqpStatesAndProvincesAreRecognisedWithTheCountryFile() throws {
        let s = try Self.session("mdqp", myCall: "W3VPR", section: "MDC")
        func log(_ call: String, _ qth: String, _ band: String) throws -> ContestSession.LogResult {
            try s.log(call: call, band: band, mode: "CW", receivedRaw: SessionFixture.raw(("qth", qth)),
                      at: Date(timeIntervalSince1970: 1_786_201_200))
        }
        let news = try [log("K1ABC", "CT", "20m"), log("W2XYZ", "NY", "20m"), log("KH6ABC", "HI", "20m"),
                        log("KL7ABC", "AK", "20m"), log("VE3ABC", "ON", "20m"),
                        log("DL1ABC", "GERMANY", "20m")].map(SessionFixture.newMultipliers)
        // two US stations of one country count twice, as states; Hawaii and Alaska as states; Canada as a province
        #expect(news == [1, 1, 1, 1, 1, 1], "\(news)")
        #expect(try s.score().multTotal == 6)
        // the fifth state of the same country is no new country: the multiplier is the state
        let again = try log("W5ABC", "TX", "40m")
        #expect(SessionFixture.newMultipliers(again) == 1)
    }
}
