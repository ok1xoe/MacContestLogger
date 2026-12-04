import Foundation
import Testing
@testable import MCLCore

/// Definitions translated from the DXLog.net drafts that were still open after round 3 (MCL-257), checked against the
/// organizers' published rules.
@Suite struct DxlogReviewRound4Tests {

    static let ids: [String] = ["es-ll-kv"]

    typealias Batch = DxlogBatchTwoConstructTests

    @discardableResult
    static func log(_ s: ContestSession, _ call: String, band: String = "80m", mode: String = "CW", minute: Int64 = 0,
                    sent: String = "599 001") throws -> ContestSession.LogResult {
        try CalendarContestDefinitionsTests.log(s, call, [], band: band, mode: mode, minute: minute, sent: sent)
    }

    /// Loads through the production loader, passes the editor's check against the published sets, names an
    /// organizer and an official URL, and carries no leftovers of the draft.
    @Test(arguments: ids) func definitionLoads(id: String) throws {
        let url = PublishedContestDataTests.root.appendingPathComponent("contests/\(id).yaml")
        let text = try String(contentsOf: url, encoding: .utf8)
        let definition = try ContestDefinitionLoader.loadFile(url)
        #expect(definition.id == id)
        let organizer: String = definition.metadata?.organizer ?? ""
        #expect(!organizer.isEmpty, "\(id): organizer")
        let officialUrl: String = definition.metadata?.officialUrl ?? ""
        #expect(officialUrl.hasPrefix("http"), "\(id): official URL")
        let description: String = definition.metadata?.description ?? ""
        #expect(!description.isEmpty, "\(id): description")
        let cabrilloName: String = definition.cabrillo?.contestName ?? ""
        #expect(!cabrilloName.isEmpty, "\(id): Cabrillo name")
        #expect(!text.contains("TODO") && !text.contains("Imported from") && !text.localizedCaseInsensitiveContains("dxlog"),
                "\(id): no leftovers of the draft")
        let known: [String] = DefinitionEditing.knownSets(PublishedContestDataTests.root.appendingPathComponent("multipliers"))
        let check = DefinitionEditing.check(text, fileId: id, knownSets: known)
        #expect(!check.hasErrors, "\(id): \(check.issues.filter { $0.severity == .error }.map(\.message))")
    }

    /// ES LL-KV: CW 2 and SSB 1 with Estonian stations (and ES calls abroad), none with others; a station is worked
    /// once per 15-minute period in each mode.
    @Test func esLlKvPointsAndPeriodDupes() throws {
        let s = try Self.Batch.session("es-ll-kv", own: "ES1XOE")
        let cw = try Self.log(s, "ES2ABC", minute: 0)
        #expect(cw.points == 2, "points \(cw.points)")
        let ssb = try Self.log(s, "ES2ABC", mode: "SSB", minute: 1)
        #expect(ssb.points == 1 && !ssb.dupe, "the same station in the other mode in the same period")
        let again = try Self.log(s, "ES2ABC", minute: 2)
        #expect(again.dupe, "same period and mode")
        let nextPeriod = try Self.log(s, "ES2ABC", minute: 16)
        #expect(!nextPeriod.dupe && nextPeriod.points == 2, "the next period starts anew")
        let abroad = try Self.log(s, "OH/ES1TP", minute: 17)
        #expect(abroad.points == 2, "an ES call holder abroad")
        let foreign = try Self.log(s, "DL1ABC", minute: 18)
        #expect(foreign.points == 0, "a station outside Estonia")
        #expect(Int(try s.score().total) == 2 + 1 + 2 + 2)
    }
}
