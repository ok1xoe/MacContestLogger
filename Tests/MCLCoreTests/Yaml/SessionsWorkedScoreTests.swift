import Foundation
import Testing
@testable import MCLCore

/// `sessionsWorked` and `sent.<id>` in `scoring.total` (MCL-269): the number of sessions (`period.sessions`) with a
/// QSO and the station's own sent exchange, and the Estonian Key Contest (ES Kasivoti) that scores with them,
/// checked against the organizers' published rules (the seniority of the worked station, a bonus for a short
/// seniority, and the own seniority once for every period worked).
@Suite struct SessionsWorkedScoreTests {

    typealias Batch = DxlogBatchTwoConstructTests

    /// 2026-11-28 00:00 UTC, a Saturday.
    static let saturday: Int64 = 1_795_824_000

    /// `hhmm` UTC of the contest day.
    static func at(_ hhmm: Int64) -> Int64 {
        saturday + (hhmm / 100) * 3_600 + (hhmm % 100) * 60
    }

    @discardableResult
    static func log(_ s: ContestSession, _ call: String, staz: String, _ hhmm: Int64,
                    own: String = "12 44 01") throws -> ContestSession.LogResult {
        var raw = JavaLinkedMap<String>()
        raw.put("staz", staz)
        raw.put("age", "50")
        raw.put("nr", "07")
        return try s.log(call: call, band: "80m", mode: "CW", receivedRaw: raw, atEpochSecond: at(hhmm),
                         exchangeSent: own)
    }

    // MARK: - the engine variables

    /// A tiny contest: 1 point per QSO, and 100 for every session with a QSO times the own `n` field.
    static func yaml(variable: String = "sessionsWorked") -> String {
        """
        schemaVersion: 1
        requires: { engine: 2 }
        id: sessions-test
        metadata: { name: "Sessions test" }
        period: { durationHours: 1, sessions: { start: "0800", minutes: 15 } }
        bands: [80m]
        modes: [CW]
        exchange:
          sent:
            - { id: n, type: INTEGER, source: FROM_STATION }
          received:
            - { id: n, type: INTEGER, required: true }
        scoring:
          qsoPoints: { mode: FIRST_MATCH, default: 1 }
          total: "qsoPoints + \(variable) * sent.n"
        dupe: { scope: PER_BAND_MODE }
        """
    }

    static func run(_ s: ContestSession, _ call: String, _ hhmm: Int64, own: String = "7") throws {
        var raw = JavaLinkedMap<String>()
        raw.put("n", "1")
        try s.log(call: call, band: "80m", mode: "CW", receivedRaw: raw, atEpochSecond: at(hhmm), exchangeSent: own)
    }

    @Test func aSessionWithAQsoCountsOnceWhateverItsQsoCount() throws {
        let s = try SessionFixture.session(Self.yaml())
        s.setTour(Tour.fromDefinition(try SessionFixture.definition(Self.yaml())))
        try Self.run(s, "DL1AAA", 800)
        try Self.run(s, "DL1BBB", 801)
        try Self.run(s, "DL1CCC", 802)
        #expect(try s.score().total == 3 + 1 * 7, "three QSOs in one session")
        try Self.run(s, "DL1AAA", 816)
        #expect(try s.score().total == 4 + 2 * 7, "a QSO in the next session; the session 08:30 stays empty")
        try Self.run(s, "DL1DDD", 845)
        #expect(try s.score().total == 5 + 3 * 7, "a session after an empty one")
    }

    /// Falsifiable: a misspelled variable is 0, so the sessions add nothing and the score differs.
    @Test func withoutTheVariableTheSessionsAddNothing() throws {
        let s = try SessionFixture.session(Self.yaml(variable: "sessionsWorkd"))
        s.setTour(Tour.fromDefinition(try SessionFixture.definition(Self.yaml())))
        try Self.run(s, "DL1AAA", 800)
        try Self.run(s, "DL1AAA", 816)
        #expect(try s.score().total == 2)
    }

    // MARK: - ES Kasivoti

    @Test func esKasivotiScores() throws {
        // my seniority 12 years: 12 + 10 for every period worked
        let s = try Batch.session("es-kasivoti", own: "ES1XOE")
        #expect(try Self.log(s, "ES2AAA", staz: "5", 731).points == 25, "up to 10 years: +20")
        #expect(try Self.log(s, "ES2BBB", staz: "15", 735).points == 25, "11-20 years: +10")
        #expect(try Self.log(s, "ES2AAA", staz: "5", 740).dupe, "the same period")
        #expect(try Self.log(s, "ES2AAA", staz: "5", 746).points == 25, "the next period: a repeat QSO scores again")
        #expect(try Self.log(s, "ES3CCC", staz: "30", 747).points == 30, "over 20 years: no bonus")
        #expect(try Self.log(s, "DL1ABC", staz: "5", 748).points == 0, "a station outside Estonia")
        // QSO points 25 + 25 + 25 + 30; two periods with a QSO: 2 * (12 + 10)
        #expect(try s.score().total == 105 + 44)
        #expect(try Self.log(s, "ES4DDD", staz: "20", 801).points == 30, "20 years: +10")
        #expect(try s.score().total == 135 + 3 * 22, "the third period adds the own seniority again")
    }

    @Test func esKasivotiBonusBoundaries() throws {
        let s = try Batch.session("es-kasivoti", own: "ES1XOE")
        #expect(try Self.log(s, "ES1AAA", staz: "10", 731, own: "8 44 01").points == 30)
        #expect(try Self.log(s, "ES1BBB", staz: "11", 731, own: "8 44 02").points == 21)
        #expect(try Self.log(s, "ES1CCC", staz: "20", 731, own: "8 44 03").points == 30)
        #expect(try Self.log(s, "ES1DDD", staz: "21", 731, own: "8 44 04").points == 21)
        // own seniority 8 gets the bonus of 20: one period with 8 + 20
        #expect(try s.score().total == 30 + 21 + 30 + 21 + 28)
    }

    /// Falsifiable twin: without the variable (as an app that does not know it reads the definition) the own seniority
    /// is lost, which is why the definition is in `index-v2.txt` only.
    @Test func esKasivotiNeedsTheVariables() throws {
        let text = try String(contentsOf: PublishedContestDataTests.root.appendingPathComponent("contests/es-kasivoti.yaml"),
                              encoding: .utf8)
        #expect(text.contains("sessionsWorked"))
        let without = text.replacingOccurrences(of: "sessionsWorked", with: "sessionsWorkd")
        let definition = try SessionFixture.definition(without)
        let s = ContestSession(definition: definition, dxcc: DxlogBatchOneDefinitionsTests.dxcc,
                               registry: DxlogBatchOneDefinitionsTests.registry, myCall: "ES1XOE", myGrid: "JO70")
        s.setTour(Tour.fromDefinition(definition))
        #expect(try Self.log(s, "ES2AAA", staz: "5", 731).points == 25)
        #expect(try s.score().total == 25, "the own seniority points are missing")
    }

    @Test func esKasivotiIsInTheLevelTwoIndexOnly() throws {
        let root = PublishedContestDataTests.root
        let v2 = try String(contentsOf: root.appendingPathComponent("index-v2.txt"), encoding: .utf8)
        let v1 = try String(contentsOf: root.appendingPathComponent("index.txt"), encoding: .utf8)
        #expect(v2.contains("contests/es-kasivoti.yaml\n"))
        #expect(!v1.contains("contests/es-kasivoti.yaml"))
        #expect(PublishedContestDataTests.rc1Incompatible.contains("contests/es-kasivoti.yaml"))
    }
}
