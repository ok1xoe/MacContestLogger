import Foundation
import Testing
@testable import MCLCore

/// The definitions made from the N1MM user defined contest archive (MCL-220): every definition loads through the
/// production loader and passes the editor's check, and a sample log of up to six QSOs scores as pinned in
/// `Fixtures/udc-samples.json`. The samples are a regression guard: they pin what the engine scored when the
/// definitions were published (own call, received fields and sent exchange are listed in the fixture, the calls were
/// chosen from a pool of stations of many countries so that points and multipliers are exercised). A change of a
/// definition, of a multiplier set or of the scoring engine that moves a score shows up here by contest id.
@Suite struct UdcDefinitionsTests {

    struct Sample: Codable, Sendable, CustomTestStringConvertible {
        var id: String
        var band: String
        var mode: String
        var rs: Bool
        var own: String
        var sent: String
        var fields: [String: String]
        var calls: [String]
        /// Received fields that differ from `fields` for a call (member or not, another grid...).
        var byCall: [String: [String: String]]?
        var points: [Int]
        var mults: [Int]
        var score: [Int]
        var testDescription: String { id }
    }

    static let fixtureURL: URL = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures/udc-samples.json")

    static let samples: [Sample] = {
        let data = (try? Data(contentsOf: fixtureURL)) ?? Data()
        return (try? JSONDecoder().decode([Sample].self, from: data)) ?? []
    }()

    static let dxcc: any DxccLookup = {
        // `try!`: a missing pinned country file is a broken checkout, and every test of the suite fails with it.
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/scorecheck-reference/dxcc-json/dxcc.json")
        return try! DxccResolver.fromData(Data(contentsOf: url))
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

    /// Scores one sample as the engine does now (what the fixture pins).
    static func run(_ sample: Sample) throws -> (points: [Int], mults: [Int], score: [Int]) {
        let s = try session(sample.id, own: sample.own)
        var points: [Int] = []
        var mults: [Int] = []
        for (index, call) in sample.calls.enumerated() {
            var merged: [String: String] = sample.fields
            for (key, value) in sample.byCall?[call] ?? [:] {
                merged[key] = value
            }
            var fields: [(String, String)] = merged.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
            fields.append(("rst", sample.rs ? "59" : "599"))
            let result = try CalendarContestDefinitionsTests.log(s, call, fields, band: sample.band, mode: sample.mode,
                                                                 minute: Int64(index), sent: sample.sent)
            points.append(Int(result.points))
            mults.append(SessionFixture.newMultipliers(result))
        }
        let score = try s.score()
        return (points, mults, [Int(score.qsoPoints), Int(score.multTotal), Int(score.total)])
    }

    /// Maintenance helper: with `UDC_SAMPLES_WRITE=1` the pinned points, multipliers and scores of every sample of the
    /// fixture are recomputed and written back (review the diff before committing).
    @Test func regenerateFixtureOnRequest() throws {
        guard ProcessInfo.processInfo.environment["UDC_SAMPLES_WRITE"] == "1" else { return }
        var out: [Sample] = []
        for var sample in Self.samples {
            let result = try Self.run(sample)
            sample.points = result.points
            sample.mults = result.mults
            sample.score = result.score
            out.append(sample)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var text = "[\n"
        text += try out.map { "  " + String(decoding: try encoder.encode($0), as: UTF8.self) }.joined(separator: ",\n")
        text += "\n]\n"
        try text.write(to: Self.fixtureURL, atomically: true, encoding: .utf8)
    }

    @Test func fixtureHoldsEveryDefinitionOnce() {
        #expect(!Self.samples.isEmpty, "the fixture is readable")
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
        #expect(!text.contains("Imported from") && !text.contains("# UDC:"), "\(id): no leftovers of the draft")
        let known: [String] = DefinitionEditing.knownSets(PublishedContestDataTests.root.appendingPathComponent("multipliers"))
        let check = DefinitionEditing.check(text, fileId: id, knownSets: known)
        let errors = check.issues.filter { $0.severity == .error }.map(\.message)
        #expect(!check.hasErrors, "\(id): \(errors)")
    }

    /// The sample QSOs score as pinned: points and new multipliers of each QSO, and the final score.
    @Test(arguments: samples) func sampleQsosScoreAsPinned(sample: Sample) throws {
        let id = sample.id
        #expect(sample.calls.count == sample.points.count && sample.calls.count == sample.mults.count, "\(id): fixture shape")
        guard sample.calls.count == sample.points.count && sample.calls.count == sample.mults.count else { return }
        let result = try Self.run(sample)
        for (index, call) in sample.calls.enumerated() {
            #expect(result.points[index] == sample.points[index], "\(id): points of \(call)")
            #expect(result.mults[index] == sample.mults[index], "\(id): new multipliers of \(call)")
        }
        #expect(result.score == sample.score, "\(id): final score")
        #expect(sample.points.contains { $0 != 0 }, "\(id): the sample exercises the point rules")
    }
}
