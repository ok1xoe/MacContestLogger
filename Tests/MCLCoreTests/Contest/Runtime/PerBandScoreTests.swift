import Foundation
import Testing
@testable import MCLCore

/// Band-by-band scoring (`scoring.perBandScore`, MCL-233): the formula is evaluated for every band from that band's
/// points and multipliers and the band results are summed, in the engine, in the published definitions and in the
/// values the Statistics and the Score window read.
@Suite struct PerBandScoreTests {

    /// Fixed multiplier counts per binding and band.
    private struct Counts: MultiplierCounts {
        let byBand: [String: [String: Int32]]
        func distinctForBinding(_ bindingId: String?) -> Int32 {
            byBand.values.reduce(0) { $0 + ($1[bindingId ?? ""] ?? 0) }
        }
        func weightedForBinding(_ bindingId: String?, _ bandWeights: YamlOrderedMap<Int>) -> Int32 {
            distinctForBinding(bindingId)
        }
        func totalDistinct() -> Int32 { byBand.values.reduce(0) { $0 + $1.values.reduce(0, +) } }
        func distinctForBinding(_ bindingId: String?, band: String) -> Int32 { byBand[band]?[bindingId ?? ""] ?? 0 }
    }

    private static func definition(perBand: Bool, total: String = "qsoPoints * multTotal") throws -> ContestDefinition {
        try ContestDefinitionLoader.load(Data("""
        schemaVersion: 1
        id: t
        metadata: { name: T }
        bands: [80m, 40m]
        modes: [CW]
        exchange:
          sent: [ { id: nr, type: SERIAL, source: AUTO_SERIAL } ]
          received: [ { id: nr, type: SERIAL, required: true } ]
        scoring:
          qsoPoints: { mode: FIRST_MATCH, default: 1 }
          total: "\(total)"
          perBandScore: \(perBand)
        multipliers:
          - { id: a, set: dxcc_entities, from: callsign, scope: PER_BAND }
        """.utf8))
    }

    private static let tallies: [ScoreEngine.BandTally] = [
        .init(band: "80m", tally: .init(qsoPoints: 3, qsoCount: 3)),
        .init(band: "40m", tally: .init(qsoPoints: 2, qsoCount: 2)),
    ]
    private static let counts = Counts(byBand: ["80m": ["a": 2], "40m": ["a": 2]])

    @Test func theScoreIsTheSumOfTheBandScores() throws {
        let state = try ScoreEngine.compute(try Self.definition(perBand: true), qsoPoints: 5, bonusPoints: 0,
                                            qtcPoints: 0, qsoCount: 5, bandTallies: Self.tallies, tracker: Self.counts)
        #expect(state.total == 3 * 2 + 2 * 2)
        #expect(state.parts.map(\.label) == ["80m", "40m"])
        #expect(state.parts.map(\.total) == [6, 4])
        #expect(state.parts.map(\.multTotal) == [2, 2])
        #expect(state.qsoPoints == 5 && state.multTotal == 4, "the overall counts stay what they were")
    }

    /// Without the key (and for a version that does not know it) the same log scores points x all multipliers.
    @Test func withoutTheKeyTheTotalsAreMultiplied() throws {
        let state = try ScoreEngine.compute(try Self.definition(perBand: false), qsoPoints: 5, bonusPoints: 0,
                                            qtcPoints: 0, qsoCount: 5, bandTallies: Self.tallies, tracker: Self.counts)
        #expect(state.total == 5 * 4)
        #expect(state.parts.isEmpty)
    }

    @Test func bonusPointsAreAddedOnce() throws {
        let definition = try Self.definition(perBand: true, total: "qsoPoints * multTotal + bonusPoints")
        let state = try ScoreEngine.compute(definition, qsoPoints: 5, bonusPoints: 100, qtcPoints: 0, qsoCount: 5,
                                            bandTallies: Self.tallies, tracker: Self.counts)
        #expect(state.total == 10 + 100, "not once per band")
    }

    @Test func aBandWithoutMultipliersScoresZeroWithAProduct() throws {
        let counts = Counts(byBand: ["80m": ["a": 2]])
        let state = try ScoreEngine.compute(try Self.definition(perBand: true), qsoPoints: 5, bonusPoints: 0,
                                            qtcPoints: 0, qsoCount: 5, bandTallies: Self.tallies, tracker: counts)
        #expect(state.parts.map(\.total) == [6, 0])
    }

    @Test func theTrackerCountsPerBand() {
        var tracker = MultiplierTracker()
        tracker.add("m", "80m", "A")
        tracker.add("m", "80m", "B")
        tracker.add("m", "40m", "A")
        tracker.add("m", "20m|CW", "A")
        tracker.add("m", "*", "A")
        tracker.add("m", "40m|S2", "C")
        #expect(tracker.distinctForBinding("m", band: "80m") == 2)
        #expect(tracker.distinctForBinding("m", band: "40m") == 2, "a session of its own counts in its band")
        #expect(tracker.distinctForBinding("m", band: "20m") == 1)
        #expect(tracker.distinctForBinding("m", band: "*") == 1)
        #expect(tracker.distinctForBinding("m", band: "10m") == 0)
        #expect(tracker.distinctForBinding("other", band: "80m") == 0)
    }

    // MARK: - Published definitions

    private static let bandByBand: [String] = ["balkan-hf", "agcw-qrp-qrp-party", "iparc-contest", "ok-vhf-activity"]

    @Test(arguments: bandByBand) func theDefinitionDeclaresIt(id: String) throws {
        let url = PublishedContestDataTests.root.appendingPathComponent("contests/\(id).yaml")
        let definition = try ContestDefinitionLoader.loadFile(url)
        #expect(definition.scoring?.scoresPerBand == true)
        #expect(definition.requires?.engine == 2)
        #expect(ContestDefinition.engineLevel2Keys.contains("perBandScore"))
        #expect(try PublishedContestDataTests.indexEntries("index-v2.txt").contains("contests/\(id).yaml"))
        #expect(!(try PublishedContestDataTests.indexEntries("index.txt")).contains("contests/\(id).yaml"))
    }

    /// Balkan HF: 80 m 3 QSO points x 2 prefixes, 40 m 2 x 2; the product of the sums would give 5 x 4 = 20.
    @Test func balkanHfScoresEachBand() throws {
        let s = try DxlogBatchTwoConstructTests.session("balkan-hf", own: "LZ1XOE")
        func log(_ call: String, _ band: String, _ minute: Int64) throws -> ContestSession.LogResult {
            try DxlogBatchTwoConstructTests.log(s, call, [("nr", "1")], band: band, minute: minute, sent: "599 1")
        }
        _ = try log("YO3ABC", "80m", 0)
        _ = try log("YO3XYZ", "80m", 1)
        _ = try log("YO4AAA", "80m", 2)
        _ = try log("YO3ABC", "40m", 3)
        _ = try log("LZ2AAA", "40m", 4)
        let dupe = try log("YO3ABC", "80m", 5)
        #expect(dupe.dupe && dupe.points == 0)
        let score = try s.score()
        #expect(score.qsoPoints == 5 && score.multTotal == 4)
        #expect(score.parts.map(\.label) == ["80m", "40m"])
        #expect(score.parts.map(\.qsoPoints) == [3, 2])
        #expect(score.parts.map(\.multTotal) == [2, 2])
        #expect(score.total == 3 * 2 + 2 * 2)
        // The Statistics footer and the replayed breakdown read the same score.
        #expect(score.parts.reduce(Int64(0)) { $0 + $1.total } == score.total)
    }

    /// VKV Provozní aktiv: the own square counts on every band worked, the band scores are summed.
    @Test func vkvProvozniAktivScoresEachBand() throws {
        let s = try OkDomesticContestsTests.session("ok-vhf-activity", myGrid: "JO70FD")
        try s.log(call: "OK1AAA", band: "2m", mode: "CW",
                  receivedRaw: SessionFixture.raw(("rst", "599"), ("nr", "1"), ("loc", "JN79AB")),
                  exchangeSent: "599 001 JO70FD")
        try s.log(call: "OK1BBB", band: "70cm", mode: "CW",
                  receivedRaw: SessionFixture.raw(("rst", "599"), ("nr", "1"), ("loc", "JO70AA")),
                  exchangeSent: "599 001 JO70FD")
        let score = try s.score()
        #expect(score.parts.map(\.label) == ["2m", "70cm"])
        #expect(score.parts.map(\.multTotal) == [2, 1], "2m: JN79 + the own JO70; 70cm: JO70")
        let expected = score.parts.reduce(Int64(0)) { $0 + $1.qsoPoints * Int64($1.multTotal) }
        #expect(score.total == expected)
        #expect(score.total != score.qsoPoints * Int64(score.multTotal))
    }

    /// The same station on two bands scores once on each band.
    @Test func aStationOnTwoBandsScoresOnEach() throws {
        let s = try DxlogBatchTwoConstructTests.session("balkan-hf", own: "LZ1XOE")
        try DxlogBatchTwoConstructTests.log(s, "YO3ABC", [("nr", "1")], band: "80m", sent: "599 1")
        try DxlogBatchTwoConstructTests.log(s, "YO3ABC", [("nr", "1")], band: "40m", minute: 1, sent: "599 1")
        let score = try s.score()
        #expect(score.total == 2)
        #expect(score.parts.map(\.total) == [1, 1])
    }
}
