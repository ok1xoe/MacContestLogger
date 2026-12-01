import Foundation
import Testing
@testable import MCLCore

/// A multiplier's `includeOwn: <sent field>` (MCL-209): my own value from the QSO's sent exchange always counts — it
/// is put into the scope of the first QSO there, counts in `multTotal` and is shown, and a QSO with it is no new
/// multiplier. SSB liga (own district) and VKV Provozní aktiv (own large square, per band) use it.
@Suite struct IncludeOwnTests {

    static func yaml(scope: String, set: String = "grid_squares", includeOwn: String = "loc") -> String {
        """
        schemaVersion: 1
        requires: { engine: 2 }
        id: include-own-test
        metadata: { name: "Own value test" }
        bands: [2m, 70cm]
        modes: [CW]
        exchange:
          sent:
            - { id: rst, type: RST, source: AUTO_RST }
            - { id: loc, type: TEXT, source: FROM_STATION }
          received:
            - { id: rst, type: RST }
            - { id: loc, type: TEXT }
        scoring:
          qsoPoints: { mode: FIRST_MATCH, default: 1 }
          total: "qsoPoints * multTotal"
        multipliers:
          - { id: squares, set: \(set), from: loc, scope: \(scope), includeOwn: \(includeOwn) }
        dupe: { scope: PER_BAND }
        """
    }

    static func session(_ yaml: String) throws -> ContestSession {
        let dxcc = try DxccResolver.fromData(Data(OkDomesticContestsTests.dxccJson.utf8))
        let registry = try MultiplierSetRegistry(dxcc: dxcc)
            .loadDir(PublishedContestDataTests.root.appendingPathComponent("multipliers"))
        let definition = try ContestDefinitionLoader.load(Data(yaml.utf8))
        return ContestSession(definition: definition, dxcc: dxcc, registry: registry, myCall: "OK1XOE")
    }

    @discardableResult
    static func log(_ s: ContestSession, _ call: String, _ loc: String, band: String = "2m",
                    sent: String = "599 JO70FD") throws -> ContestSession.LogResult {
        try s.log(call: call, band: band, mode: "CW", receivedRaw: SessionFixture.raw(("rst", "599"), ("loc", loc)),
                  exchangeSent: sent)
    }

    @Test func myOwnValueCountsOnceAndIsShown() throws {
        let s = try Self.session(Self.yaml(scope: "ONCE"))
        let first = try Self.log(s, "OK1AAA", "JN79AB")
        #expect(first.multipliers.map(\.seededOwnKey) == ["JO70"])
        #expect(SessionFixture.newMultipliers(first) == 1)
        try Self.log(s, "OK1BBB", "JN89AB")
        let score = try s.score()
        #expect(score.multTotal == 3)                   // JN79, JN89 and my own JO70
        #expect(score.total == 6)
        #expect(s.tracker.keysForBinding("squares") == ["JN79", "JN89", "JO70"])
    }

    @Test func aQsoWithMyOwnValueIsNotNew() throws {
        let s = try Self.session(Self.yaml(scope: "ONCE"))
        // Even the very first QSO: the own value is put in before its own value is judged.
        let own = try Self.log(s, "OK1AAA", "JO70AB")
        #expect(own.multipliers.map(\.isNew) == [false])
        #expect(SessionFixture.newMultipliers(own) == 0)
        #expect(own.multipliers.map(\.seededOwnKey) == ["JO70"])
        let preview = try s.preview(call: "OK1BBB", band: "2m", mode: "CW",
                                    receivedRaw: SessionFixture.raw(("rst", "599"), ("loc", "JO70XX")),
                                    exchangeSent: "599 JO70FD")
        #expect(SessionFixture.newMultipliers(preview) == 0)
        #expect(preview.multipliers.map(\.seededOwnKey) == [nil])
        #expect(try s.score().multTotal == 1)
    }

    @Test func perBandScopePutsTheOwnValueOnEveryBandWorked() throws {
        let s = try Self.session(Self.yaml(scope: "PER_BAND"))
        try Self.log(s, "OK1AAA", "JN79AB")
        #expect(try s.score().multTotal == 2)           // 2m: JN79 + JO70
        let uhf = try Self.log(s, "OK1AAA", "JN79AB", band: "70cm")
        #expect(uhf.multipliers.map(\.seededOwnKey) == ["JO70"])
        #expect(try s.score().multTotal == 4)           // 70cm: JN79 + JO70
        // A band with no QSO gets nothing.
        #expect(s.tracker.distinctForBinding("squares") == 4)
    }

    @Test func anEmptyOrInvalidOwnValueSeedsNothing() throws {
        for sent in ["599", "599 -", "599 X1", ""] {
            let s = try Self.session(Self.yaml(scope: "ONCE"))
            let r = try Self.log(s, "OK1AAA", "JN79AB", sent: sent)
            #expect(r.multipliers.map(\.seededOwnKey) == [nil], "\(sent)")
            #expect(try s.score().multTotal == 1, "\(sent)")
        }
        // An enumerable set: a value outside it (a typo) seeds nothing either.
        let districts = Self.yaml(scope: "ONCE", set: "ok_om_districts")
        let s = try Self.session(districts)
        try Self.log(s, "OK1AAA", "BRA", sent: "599 QQQ")
        #expect(try s.score().multTotal == 1)
        let t = try Self.session(districts)
        try Self.log(t, "OK1AAA", "BRA", sent: "599 dpm")
        #expect(try t.score().multTotal == 2)
    }

    @Test func withoutTheKeyNothingChanges() throws {
        let yaml = Self.yaml(scope: "ONCE").replacingOccurrences(of: ", includeOwn: loc", with: "")
        let s = try Self.session(yaml)
        let r = try Self.log(s, "OK1AAA", "JN79AB")
        #expect(r.multipliers.map(\.seededOwnKey) == [nil])
        #expect(try s.score().multTotal == 1)
    }

    /// The score breakdown credits the own value to the QSO that put it in, so its total matches the score.
    @Test func breakdownMatchesTheScore() throws {
        let s = try Self.session(Self.yaml(scope: "PER_BAND"))
        func qso(_ minute: Int, _ call: String, _ freqHz: Int, _ loc: String) -> Qso {
            var q = Qso()
            q.timestampUtc = Date(timeIntervalSince1970: TimeInterval(1_795_867_200 + 60 * minute))
            q.call = call
            q.freqHz = freqHz
            q.mode = .cw
            q.exchangeRcvd = "599 " + loc
            q.exchangeSent = "599 JO70FD"
            return q
        }
        let b = try ScoreBreakdown.compute(s, [
            qso(0, "OK1AAA", 144_050_000, "JN79AB"), qso(1, "OK1BBB", 144_060_000, "JO70AA"),
            qso(2, "OK1AAA", 432_050_000, "JN79AB"),
        ])
        #expect(b.band("2m").mults("squares") == 2)
        #expect(b.band("70cm").mults("squares") == 2)
        #expect(b.total.multTotal == 4)
        #expect(b.score.multTotal == b.total.multTotal)
    }

    @Test func theEditorChecksTheSentField() throws {
        let bad = try ContestDefinitionLoader.load(Data(Self.yaml(scope: "ONCE", includeOwn: "district").utf8))
        let report = ContestValidator.validate(bad)
        #expect(report.issues.contains { $0.severity == .error && $0.message.contains("includeOwn='district'") })
        let good = try ContestDefinitionLoader.load(Data(Self.yaml(scope: "ONCE").utf8))
        let goodErrors = ContestValidator.validate(good).issues.filter { $0.severity == .error }.map(\.message)
        #expect(goodErrors.isEmpty, "\(goodErrors)")
    }

    /// rc1 ignores `includeOwn`: the key is a level-2 key, so SSB liga (which needs it for the right score) is left
    /// out of `index.txt`, while VKV Provozní aktiv, which rc1 scores as before the key, stays — and only because
    /// `includeOwn` is the one level-2 key it uses.
    @Test func rc1Guard() throws {
        #expect(ContestDefinition.engineLevel2Keys.contains("includeOwn"))
        #expect(PublishedContestDataTests.rc1Incompatible.contains("contests/ssb-liga.yaml"))
        #expect(!(try PublishedContestDataTests.indexEntries("index.txt")).contains("contests/ssb-liga.yaml"))
        for path in PublishedContestDataTests.rc1ScoresAsBefore {
            let text = try String(contentsOf: PublishedContestDataTests.root.appendingPathComponent(path),
                                  encoding: .utf8)
            let used = ContestDefinition.engineLevel2Keys.filter { text.contains($0 + ":") }
            #expect(used == ["includeOwn"], "\(path): \(used)")
        }
    }

    /// SSB liga as published: the same score as with the former `qsoPoints * (multTotal + 1)`, the multiplier count
    /// now one higher.
    @Test func ssbLigaScoreUnchanged() throws {
        let s = try OkDomesticContestsTests.session("ssb-liga")
        let log: [(String, String)] = [("OK1ABC", "BRA"), ("OM2RL", "SKA"), ("OK1DEF", "DPM"), ("OK5AW", "APA"),
                                       ("OK2XYZ", "BRA"), ("OM3AAA", "KEA")]
        for (minute, (call, district)) in log.enumerated() {
            _ = try OkDomesticContestsTests.ssbLiga(s, call, district, minute: Int64(minute))
        }
        let score = try s.score()
        // Before: districts BRA, SKA, APA, KEA (own DPM excluded) = 4; total 6 x (4 + 1) = 30.
        #expect(score.multTotal == 5)
        #expect(score.total == 30)
    }

    /// VKV Provozní aktiv as published: the own square counts on each band worked.
    @Test func vkvProvozniAktivCountsTheOwnSquarePerBand() throws {
        let s = try OkDomesticContestsTests.session("ok-vhf-activity", myGrid: "JO70FD")
        try s.log(call: "OK1AAA", band: "2m", mode: "CW",
                  receivedRaw: SessionFixture.raw(("rst", "599"), ("nr", "1"), ("loc", "JN79AB")),
                  exchangeSent: "599 001 JO70FD")
        try s.log(call: "OK1BBB", band: "70cm", mode: "CW",
                  receivedRaw: SessionFixture.raw(("rst", "599"), ("nr", "1"), ("loc", "JO70AA")),
                  exchangeSent: "599 001 JO70FD")
        #expect(try s.score().multTotal == 3)           // 2m: JN79 + JO70; 70cm: JO70 (own, worked)
    }
}
