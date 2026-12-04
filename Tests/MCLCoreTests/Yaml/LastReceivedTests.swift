import Foundation
import Testing
@testable import MCLCore

/// A sent field `source: DERIVED` with `lastReceived: <received field>` (MCL-270): the value that the previous QSO had
/// in that received field is sent, and the NRRL Fylkestest that needs it (the county code received in the previous
/// contact), checked against the organizer's published rules.
@Suite struct LastReceivedTests {

    typealias Periods = PeriodLengthByModeTests

    static let key = "lastReceived"

    static func yaml(key: String = LastReceivedTests.key) -> String {
        """
        schemaVersion: 1
        requires: { engine: 2 }
        id: relay-test
        metadata: { name: "Relay test" }
        period: { durationHours: 4 }
        bands: [80m]
        modes: [CW]
        exchange:
          sent:
            - { id: rst, type: RST, source: AUTO_RST }
            - { id: prev, type: TEXT, source: DERIVED, \(key): prev }
            - { id: own, type: TEXT, source: FROM_STATION }
          received:
            - { id: rst, type: RST, required: true }
            - { id: prev, type: TEXT, required: true }
            - { id: own, type: TEXT, required: true }
        scoring:
          qsoPoints: { mode: FIRST_MATCH, default: 1 }
          total: "qsoPoints"
        dupe: { scope: PER_BAND }
        """
    }

    static func definition(_ text: String) throws -> ContestDefinition {
        try ContestDefinitionLoader.load(Data(text.utf8))
    }

    static func setup(_ values: [String: String]) -> ContestSetup {
        EntryFixtures.setup(values)
    }

    static func flat(_ d: ContestDefinition, _ setup: ContestSetup, last: String?) -> String? {
        SentExchange.flat(definition: d, setup: setup, mode: .cw, serial: 1, rstSent: "", ownQth: nil,
                          lastExchange: last)
    }

    // MARK: - the engine key

    @Test func theFirstQsoSendsTheSetupsValueAndTheNextOneTheCodeReceivedBefore() throws {
        let d = try Self.definition(Self.yaml())
        let setup = Self.setup(["prev": "OSL", "own": "H"])
        #expect(Self.flat(d, setup, last: nil) == "599 OSL H")
        #expect(Self.flat(d, setup, last: "599 INN E") == "599 INN H", "the code the previous station sent")
        #expect(Self.flat(d, setup, last: "599 bus k") == "599 BUS H", "upper case")
        let text = SentExchange.text(definition: d, setup: setup, mode: .cw, serial: 1, roverQth: "", countyLine: [],
                                     lastExchange: "599 INN E")
        #expect(text == "599 INN H")
    }

    @Test func aPreviousQsoThatCannotBeReadSendsTheSetupsValue() throws {
        let d = try Self.definition(Self.yaml())
        let setup = Self.setup(["prev": "OSL", "own": "H"])
        #expect(Self.flat(d, setup, last: "599 INN") == "599 OSL H", "a value missing: the positions are unknown")
        #expect(Self.flat(d, setup, last: "") == "599 OSL H")
        #expect(Self.flat(d, setup, last: "  ") == "599 OSL H")
    }

    /// Falsifiable: an app that does not know the key sends nothing for the field (the previous contact's code is
    /// lost), which is why the key is a level-2 key and the definition is in `index-v2.txt` only.
    @Test func withoutTheKeyTheFieldIsEmpty() throws {
        let d = try Self.definition(Self.yaml(key: "lastRecieved"))
        let setup = Self.setup(["prev": "OSL", "own": "H"])
        #expect(Self.flat(d, setup, last: "599 INN E") == "599 - H")
        #expect(Self.flat(d, setup, last: nil) == "599 - H")
    }

    @Test func theKeyIsALevelTwoKey() {
        #expect(ContestDefinition.engineLevel2Keys.contains(Self.key))
    }

    @Test func theSetupAsksForTheFirstQsoValue() throws {
        let d = try Self.definition(Self.yaml())
        #expect(CategoryCatalog.sentFields(d).compactMap(\.id) == ["prev", "own"])
        let rc1 = try Self.definition(Self.yaml(key: "lastRecieved"))
        #expect(CategoryCatalog.sentFields(rc1).compactMap(\.id) == ["own"])
    }

    @Test func theEditorChecksTheField() {
        func errors(_ text: String) -> [String] {
            DefinitionEditing.check(text, fileId: "relay-test", knownSets: []).issues
                .filter { $0.severity == .error }.map(\.message)
        }
        #expect(errors(Self.yaml()).isEmpty)
        let base = Self.yaml()
        #expect(errors(base.replacingOccurrences(of: "lastReceived: prev", with: "lastReceived: nope"))
            .contains { $0.contains("lastReceived 'nope'") })
        #expect(errors(base.replacingOccurrences(of: "source: DERIVED, lastReceived", with: "source: FROM_STATION, lastReceived"))
            .contains { $0.contains("není source: DERIVED") })
    }

    // MARK: - NRRL Fylkestest

    static func fylkestest() throws -> ContestDefinition {
        try ContestDefinitionLoader.loadFile(
            PublishedContestDataTests.root.appendingPathComponent("contests/nrrl-fylkestest.yaml"))
    }

    /// Station OK1XOE-like: Akershus (H), the first QSO sends its three-letter code AKE.
    static let akershus = LastReceivedTests.setup(["prev": "AKE", "cnty": "H"])

    @Test func fylkestestSendsTheCodeReceivedInThePreviousContact() throws {
        let d = try Self.fylkestest()
        #expect(CategoryCatalog.sentFields(d).compactMap(\.id) == ["prev", "cnty"], "the setup asks for both")
        #expect(Self.flat(d, Self.akershus, last: nil) == "599 AKE H", "the first contact: my own county")
        // LA1ABC (Innlandet, E) sent 599 OSL E in the first contact: the next message carries OSL
        #expect(Self.flat(d, Self.akershus, last: "599 OSL E") == "599 OSL H")
        #expect(Self.flat(d, Self.akershus, last: "599 TRO U") == "599 TRO H")
    }

    /// The Cabrillo sent exchange of a chain of contacts: every QSO carries the code received in the one before it.
    @Test func fylkestestCabrilloSentExchangeFollowsTheChain() throws {
        let d = try Self.fylkestest()
        let received: [ContestDefinition.ExchangeField] = (d.exchange?.received ?? []).compactMap { $0 }
        let rows: [(call: String, time: String, rcvd: String)] = [
            ("LA1AAA", "2026-11-28T07:01:00Z", "599 OSL E"),
            ("LA2BBB", "2026-11-28T07:03:00Z", "599 INN A"),
            ("LA3CCC", "2026-11-28T07:05:00Z", "599 AKE W"),
        ]
        var qsos: [Qso] = []
        var last: String?
        for row in rows {
            var q = Qso()
            q.timestampUtc = CabrilloExporterTests.instant(row.time)
            q.call = row.call
            q.freqHz = 3_520_000
            q.mode = .cw
            q.rstSent = "599"
            q.exchangeRcvd = row.rcvd
            q.exchangeSent = Self.flat(d, Self.akershus, last: last) ?? ""
            qsos.append(q)
            last = row.rcvd
        }
        #expect(qsos.map(\.exchangeSent) == ["599 AKE H", "599 OSL H", "599 INN H"])
        var input = CabrilloExporter.Input(definition: d, station: CabrilloExporterTests.station(), qsos: qsos,
                                           receivedFields: { _ in received })
        input.sentExchange = JavaLinkedMap([("prev", "AKE"), ("cnty", "H")])
        let lines = CabrilloExporterTests.qsoLines(try CabrilloExporter.export(input).text)
        #expect(lines == [
            "QSO: 3520 CW 2026-11-28 0701 OK1XOE 599 AKE H LA1AAA 599 OSL E",
            "QSO: 3520 CW 2026-11-28 0703 OK1XOE 599 OSL H LA2BBB 599 INN A",
            "QSO: 3520 CW 2026-11-28 0705 OK1XOE 599 INN H LA3CCC 599 AKE W",
        ], "\(lines)")
    }

    /// The four periods, the dupe once per band and period, the counties as multipliers (own county none, Svalbard
    /// and Jan Mayen their own), Norwegian stations only.
    @Test func fylkestestScoring() throws {
        let s = try Periods.Batch.session("nrrl-fylkestest")
        @discardableResult
        func log(_ call: String, _ cnty: String, _ day: Int64, _ hhmm: Int64, band: String = "80m",
                 prev: String = "OSL") throws -> ContestSession.LogResult {
            try Periods.log(s, call, [("prev", prev), ("cnty", cnty)], band: band, mode: "CW",
                            at: Periods.at(day, hhmm), sent: "599 AKE H")
        }
        let first = try log("LA1ABC", "E", 0, 705)
        #expect(first.points == 2 && SessionFixture.newMultipliers(first) == 1)
        #expect(try log("LA1ABC", "E", 0, 859).dupe, "the same period and band")
        let own = try log("LA2ABC", "H", 0, 710)
        #expect(own.points == 2 && SessionFixture.newMultipliers(own) == 0, "my own county is no multiplier")
        #expect(SessionFixture.newMultipliers(try log("LA3ABC", "E", 0, 715)) == 0, "the county once per band")
        #expect(SessionFixture.newMultipliers(try log("LA3ABC", "E", 0, 720, band: "40m")) == 1, "per band")
        #expect(SessionFixture.newMultipliers(try log("JW1ABC", "S", 0, 730)) == 1, "Svalbard")
        #expect(SessionFixture.newMultipliers(try log("JX1ABC", "J", 0, 735)) == 1, "Jan Mayen")
        let between = try log("LA4ABC", "E", 0, 930)
        #expect(between.points == 0 && !between.workable, "between the first and the second period")
        // the second period: everything counts anew
        let again = try log("LA1ABC", "E", 0, 1305)
        #expect(!again.dupe && again.points == 2 && SessionFixture.newMultipliers(again) == 1)
        #expect(try log("DL1ABC", "E", 0, 1310).points == 0, "a station outside Norway")
        // the third (Sunday morning) and the fourth (Sunday afternoon)
        let third = try log("LA1ABC", "E", 1, 705, band: "160m")
        #expect(!third.dupe && SessionFixture.newMultipliers(third) == 1)
        let fourth = try log("LA1ABC", "E", 1, 1459)
        #expect(!fourth.dupe && SessionFixture.newMultipliers(fourth) == 1)
        let late = try log("LA5ABC", "E", 1, 1500)
        #expect(!late.workable, "after the last period")
        let early = try log("LA5ABC", "E", 0, 659)
        #expect(!early.workable, "before the first period")
        // 9 QSOs of 2 points: E 80 m, own, E 80 m again, E 40 m, S, J (period 1), E (2), E 160 m (3), E (4)
        // multipliers: E 80 m, E 40 m, S, J, E (2), E 160 m (3), E (4) = 7
        let score = try s.score()
        #expect(score.qsoPoints == 18 && score.multTotal == 7 && score.total == 126, "\(score)")
    }

    @Test func fylkestestRulesArePinned() throws {
        let d = try Self.fylkestest()
        #expect(d.requires?.engine == 2)
        #expect(d.bands?.count == 3)
        #expect(d.workable?.inPeriods?.compactMap { $0 } ==
                ["SAT 0700-SAT 0859", "SAT 1300-SAT 1459", "SUN 0700-SUN 0859", "SUN 1300-SUN 1459"])
        #expect(d.cabrillo?.sentOrder == ["rst", "prev", "cnty"])
        let prev = d.exchange?.sent?.compactMap { $0 }.first { $0.id == "prev" }
        #expect(prev?.source == .DERIVED && prev?.lastReceived == "prev")
    }
}
