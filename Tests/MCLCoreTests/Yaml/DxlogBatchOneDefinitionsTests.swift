import Foundation
import Testing
@testable import MCLCore

/// The definitions converted from DXLog.net contest files in batch 1 (MCL-218): every definition loads through the
/// production loader and passes the editor's check, and a sample log of up to six QSOs scores as pinned in
/// `Fixtures/dxlog-batch1-samples.json`. The samples are a regression guard: they pin what the engine scored when
/// the definitions were published (own call, received fields and sent exchange are listed in the fixture, the calls
/// were chosen from a pool of stations of many countries so that points and multipliers are exercised). A change of
/// a definition, of a multiplier set or of the scoring engine that moves a score shows up here by contest id.
@Suite struct DxlogBatchOneDefinitionsTests {

    struct Sample: Decodable, Sendable, CustomTestStringConvertible {
        var id: String
        var band: String
        var mode: String
        var rs: Bool
        var own: String
        var sent: String
        var fields: [String: String]
        var calls: [String]
        var points: [Int]
        var mults: [Int]
        var score: [Int]
        var testDescription: String { id }
    }

    static let fixtureURL: URL = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures/dxlog-batch1-samples.json")

    static let samples: [Sample] = {
        let data = (try? Data(contentsOf: fixtureURL)) ?? Data()
        return (try? JSONDecoder().decode([Sample].self, from: data)) ?? []
    }()

    static let dxcc: any DxccLookup = {
        // `try!`: a missing pinned country file is a broken checkout, and every test of the suite fails with it.
        try! CalendarContestDefinitionsTests.dxcc()
    }()

    static let registry: MultiplierSetRegistry = {
        try! MultiplierSetRegistry(dxcc: dxcc).loadDir(PublishedContestDataTests.root.appendingPathComponent("multipliers"))
    }()

    static func session(_ id: String, own: String) throws -> ContestSession {
        let definition = try ContestDefinitionLoader.loadFile(
            PublishedContestDataTests.root.appendingPathComponent("contests/\(id).yaml"))
        let session = ContestSession(definition: definition, dxcc: dxcc, registry: registry, myCall: own, myGrid: "JO70")
        session.setTour(Tour.fromDefinition(definition))
        return session
    }

    @Test func fixtureListsEveryDefinitionOfTheBatch() {
        #expect(Self.samples.count == 213, "the fixture holds one sample per definition of the batch")
        #expect(Set(Self.samples.map(\.id)).count == Self.samples.count, "no id twice")
    }

    /// Loads through the production loader, passes the editor's check against the published sets, and carries no
    /// leftovers of the conversion.
    @Test(arguments: samples) func definitionLoads(sample: Sample) throws {
        let id = sample.id
        let url = PublishedContestDataTests.root.appendingPathComponent("contests/\(id).yaml")
        let text = try String(contentsOf: url, encoding: .utf8)
        let definition = try ContestDefinitionLoader.loadFile(url)
        #expect(definition.id == id, "\(id): id equals the file name")
        let name: String = definition.metadata?.name ?? ""
        #expect(!name.isEmpty, "\(id): has a name")
        let description: String = definition.metadata?.description ?? ""
        #expect(!description.isEmpty, "\(id): has a description")
        let cabrilloName: String = definition.cabrillo?.contestName ?? ""
        #expect(!cabrilloName.isEmpty, "\(id): has a Cabrillo name")
        let received: Int = definition.exchange?.received?.count ?? 0
        #expect(received > 0, "\(id): names its received exchange")
        #expect(!text.contains("TODO") && !text.contains("Imported from") && !text.localizedCaseInsensitiveContains("dxlog"),
                "\(id): no leftovers of the draft")
        let known: [String] = DefinitionEditing.knownSets(PublishedContestDataTests.root.appendingPathComponent("multipliers"))
        let check = DefinitionEditing.check(text, fileId: id, knownSets: known)
        let errors = check.issues.filter { $0.severity == .error }.map(\.message)
        #expect(!check.hasErrors, "\(id): \(errors)")
    }

    /// The sample QSOs score as pinned: points and new multipliers of each QSO, and the final score.
    @Test(arguments: samples) func sampleQsosScoreAsPinned(sample: Sample) throws {
        let id = sample.id
        let s = try Self.session(id, own: sample.own)
        var fields: [(String, String)] = sample.fields.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
        fields.append(("rst", sample.rs ? "59" : "599"))
        #expect(sample.calls.count == sample.points.count && sample.calls.count == sample.mults.count, "\(id): fixture shape")
        for (index, call) in sample.calls.enumerated() {
            let result = try CalendarContestDefinitionsTests.log(s, call, fields, band: sample.band, mode: sample.mode,
                                                                 minute: Int64(index), sent: sample.sent)
            #expect(Int(result.points) == sample.points[index], "\(id): points of \(call)")
            #expect(SessionFixture.newMultipliers(result) == sample.mults[index], "\(id): new multipliers of \(call)")
        }
        let score = try s.score()
        #expect([Int(score.qsoPoints), Int(score.multTotal), Int(score.total)] == sample.score, "\(id): final score")
        #expect(sample.points.contains { $0 != 0 },
                "\(id): the sample exercises the point rules")
    }

    /// Vermont QSO Party: points per mode (CW 3, RTTY 2, phone 1) and the power multiplier of the own category
    /// (high x1, low x1.5, QRP x2) on the product of points and multipliers; an out-of-state station scores
    /// Vermont stations only.
    @Test func vermontScoresPointsPerModeAndPowerCategory() throws {
        func score(_ category: [String: String], sent: String, mode: String, calls: [(String, String)]) throws -> (Int, Int) {
            let s = try Self.session("vermont-qso-party", own: "W1XYZ")
            s.setPowerCategory(category["POWER"])
            var points = 0
            for (index, entry) in calls.enumerated() {
                let r = try CalendarContestDefinitionsTests.log(s, entry.0, [("exch", entry.1)], band: "40m", mode: mode,
                                                                minute: Int64(index), sent: sent)
                points += Int(r.points)
            }
            return (points, Int(try s.score().total))
        }
        // In-state station: CW 3 points, multipliers CT (state) + Germany (country) = 2; 3 QSOs x 3 = 9; 9 x 2 / 2.
        let inState = [("W1AW", "CT"), ("DL1ABC", "CT"), ("W6ABC", "CT")]
        #expect(try score(["POWER": "HIGH"], sent: "599 CHI", mode: "CW", calls: inState).0 == 9)
        #expect(try score(["POWER": "HIGH"], sent: "599 CHI", mode: "CW", calls: inState).1 == 18)
        #expect(try score(["POWER": "LOW"], sent: "599 CHI", mode: "CW", calls: inState).1 == 27)
        #expect(try score(["POWER": "QRP"], sent: "599 CHI", mode: "CW", calls: inState).1 == 36)
        #expect(try score(["POWER": "HIGH"], sent: "599 CHI", mode: "RTTY", calls: inState).0 == 6)
        #expect(try score(["POWER": "HIGH"], sent: "599 CHI", mode: "SSB", calls: inState).0 == 3)
        // Out-of-state station: a county station scores, another state's station does not.
        let out = try score(["POWER": "HIGH"], sent: "599 NY", mode: "CW", calls: [("W1AW", "ADD"), ("W6ABC", "CA")])
        #expect(out.0 == 3)
    }

    /// The review against the official rules (MCL-222): the PODXS sprints and the RTTYops Weeksprint send no signal
    /// report, and the Triple Play counts each state, province and country once over all bands.
    @Test func sentExchangesFollowTheOfficialRules() throws {
        func sentIds(_ id: String) throws -> [String] {
            let definition = try ContestDefinitionLoader.loadFile(
                PublishedContestDataTests.root.appendingPathComponent("contests/\(id).yaml"))
            return (definition.exchange?.sent ?? []).compactMap { $0?.id }
        }
        for id in ["podxs-40m-firecracker-sprint", "podxs-80m-jay-hudak-sprint", "podxs-160m-great-pumpkin-sprint",
                   "podxs-st-patricks-day", "podxs-three-day-weekend", "podxs-pskfest", "podxs-triple-play"] {
            #expect(try sentIds(id) == ["exch"], "\(id): the state/province/country (or 070 number) only")
        }
        #expect(try sentIds("podxs-valentine-sprint") == ["exch", "exch2"])
        #expect(try sentIds("rttyops-weeksprint") == ["nr", "name"])

        let s = try Self.session("podxs-triple-play", own: "OK1XOE")
        let first = try CalendarContestDefinitionsTests.log(s, "W1AW", [("exch", "CT")], band: "80m", mode: "PSK", minute: 0, sent: "DX")
        let again = try CalendarContestDefinitionsTests.log(s, "W6ABC", [("exch", "CT")], band: "40m", mode: "PSK", minute: 1, sent: "DX")
        #expect(SessionFixture.newMultipliers(first) > 0)
        #expect(SessionFixture.newMultipliers(again) == 0, "CT counts once over all bands")
        #expect(Int(first.points) == 2 && Int(again.points) == 1, "80 m 2 points, 40 m 1 point")
    }
}
