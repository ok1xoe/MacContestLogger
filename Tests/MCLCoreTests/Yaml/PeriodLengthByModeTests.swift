import Foundation
import Testing
@testable import MCLCore

/// `period.sessions.minutesByMode` (MCL-260): the sessions of some modes have a length of their own, and the
/// definitions that use it or the periods by the clock (Kalakukko, Viitosten syysottelu, NRRL Telefonitest, NRRL
/// Vintertest, Russian Cup), checked against the organizers' published rules.
@Suite struct PeriodLengthByModeTests {

    static let ids: [String] = ["kalakukko", "viitosten-syysottelu", "nrrl-telefonitest", "nrrl-vintertest",
                                "russian-cup-cw", "russian-cup-ssb"]

    typealias Batch = DxlogBatchTwoConstructTests

    /// 2026-11-28 00:00 UTC, a Saturday; `day` 1 is the Sunday, 2 the Monday.
    static let saturday: Int64 = 1_795_824_000

    static func at(_ day: Int64 = 0, _ hhmm: Int64) -> Int64 {
        saturday + day * 86_400 + (hhmm / 100) * 3_600 + (hhmm % 100) * 60
    }

    @discardableResult
    static func log(_ s: ContestSession, _ call: String, _ fields: [(String, String)], band: String = "80m",
                    mode: String, at second: Int64, sent: String) throws -> ContestSession.LogResult {
        var raw = JavaLinkedMap<String>()
        raw.put("rst", mode == "CW" || mode == "RTTY" ? "599" : "59")
        for (id, value) in fields { raw.put(id, value) }
        return try s.log(call: call, band: band, mode: mode, receivedRaw: raw, atEpochSecond: second,
                         exchangeSent: sent)
    }

    // MARK: - the engine key

    /// Sessions of one hour, 15 minutes for RTTY; the multipliers count anew in every session.
    static func yaml(minutesByMode: String = ", minutesByMode: { RTTY: 15 }") -> String {
        """
        schemaVersion: 1
        requires: { engine: 2 }
        id: by-mode-test
        metadata: { name: "By mode test" }
        period: { durationHours: 4, sessions: { start: "1200", minutes: 60, resetMultipliers: true\(minutesByMode) } }
        bands: [80m, 40m]
        modes: [CW, SSB, RTTY]
        exchange:
          sent:
            - { id: rst, type: RST, source: AUTO_RST }
          received:
            - { id: rst, type: RST, required: true }
        scoring:
          qsoPoints: { mode: FIRST_MATCH, default: 1 }
          total: "qsoPoints * multTotal"
        multipliers:
          - { id: c, set: dxcc_entities, from: callsign, scope: PER_BAND_MODE }
        dupe: { scope: PER_BAND_MODE }
        """
    }

    /// 2026-11-28 12:00 UTC.
    static let noon: Int64 = 1_795_867_200

    static func run(_ s: ContestSession, _ call: String, _ minute: Int64, mode: String) throws -> ContestSession.LogResult {
        try s.log(call: call, band: "80m", mode: mode, receivedRaw: SessionFixture.raw(("rst", "599")),
                  atEpochSecond: noon + minute * 60)
    }

    @Test func aModeHasASessionLengthOfItsOwn() throws {
        let text = Self.yaml()
        let definition = try SessionFixture.definition(text)
        #expect(definition.period?.sessions?.minutesByMode?["RTTY"] == 15)
        let s = try SessionFixture.session(text)
        s.setTour(Tour.fromDefinition(definition))
        // CW keeps the hour: 12:00 and 12:20 are one period, 13:00 the next
        #expect(try !Self.run(s, "DL1ABC", 0, mode: "CW").dupe)
        #expect(try Self.run(s, "DL1ABC", 20, mode: "CW").dupe)
        #expect(try !Self.run(s, "DL1ABC", 60, mode: "CW").dupe)
        // RTTY has 15 minutes: 12:20 is already the next period
        #expect(try !Self.run(s, "DL1ABC", 0, mode: "RTTY").dupe)
        #expect(try Self.run(s, "DL1ABC", 10, mode: "RTTY").dupe)
        #expect(try !Self.run(s, "DL1ABC", 20, mode: "RTTY").dupe, "the second period of 15 minutes")
        #expect(try !Self.run(s, "DL1ABC", 44, mode: "RTTY").dupe, "the third")
        #expect(try Self.run(s, "DL1ABC", 40, mode: "RTTY").dupe, "the third, again")
        #expect(try !Self.run(s, "DL1ABC", 50, mode: "RTTY").dupe, "the fourth")
    }

    /// Falsifiable: without the key (as an older app reads the definition) the RTTY periods are an hour long.
    @Test func withoutTheKeyTheModeKeepsTheHour() throws {
        let text = Self.yaml(minutesByMode: "")
        let definition = try SessionFixture.definition(text)
        #expect(definition.period?.sessions?.minutesByMode == nil)
        let s = try SessionFixture.session(text)
        s.setTour(Tour.fromDefinition(definition))
        #expect(try !Self.run(s, "DL1ABC", 0, mode: "RTTY").dupe)
        #expect(try Self.run(s, "DL1ABC", 20, mode: "RTTY").dupe, "one period of an hour")
    }

    @Test func multipliersFollowTheSessionOfTheMode() throws {
        let text = Self.yaml()
        let s = try SessionFixture.session(text)
        s.setTour(Tour.fromDefinition(try SessionFixture.definition(text)))
        #expect(SessionFixture.newMultipliers(try Self.run(s, "DL1ABC", 0, mode: "RTTY")) == 1)
        #expect(SessionFixture.newMultipliers(try Self.run(s, "DL2ABC", 10, mode: "RTTY")) == 0)
        #expect(SessionFixture.newMultipliers(try Self.run(s, "DL3ABC", 20, mode: "RTTY")) == 1, "a new 15-minute session")
        #expect(SessionFixture.newMultipliers(try Self.run(s, "DL1ABC", 0, mode: "CW")) == 1)
        #expect(SessionFixture.newMultipliers(try Self.run(s, "DL2ABC", 20, mode: "CW")) == 0, "CW still in its hour")
    }

    @Test func aModeGroupAndATourCommand() throws {
        let group = Self.yaml(minutesByMode: ", minutesByMode: { DIGI: 15 }")
        let s = try SessionFixture.session(group)
        s.setTour(Tour.fromDefinition(try SessionFixture.definition(group)))
        _ = try Self.run(s, "DL1ABC", 0, mode: "RTTY")
        #expect(try !Self.run(s, "DL1ABC", 20, mode: "RTTY").dupe, "RTTY is in the group DIGI")
        // the operator's TOUR command sets one length for every mode
        s.setTour(Tour.parse("1200/60"))
        #expect(try Self.run(s, "DL1ABC", 20, mode: "RTTY").dupe)
        // a mode of its own wins over its group
        let both = Self.yaml(minutesByMode: ", minutesByMode: { DIGI: 15, RTTY: 30 }")
        let t = try SessionFixture.session(both)
        t.setTour(Tour.fromDefinition(try SessionFixture.definition(both)))
        _ = try Self.run(t, "DL1ABC", 0, mode: "RTTY")
        #expect(try Self.run(t, "DL1ABC", 20, mode: "RTTY").dupe)
        #expect(try !Self.run(t, "DL1ABC", 31, mode: "RTTY").dupe)
    }

    @Test func theSessionLengthIsChecked() throws {
        func check(_ minutes: String) throws -> [String] {
            let text = Self.yaml(minutesByMode: ", minutesByMode: { RTTY: \(minutes) }")
            let result = DefinitionEditing.check(text, fileId: "by-mode-test", knownSets: ["dxcc_entities"])
            return result.issues.filter { $0.severity == .error }.map(\.message)
        }
        #expect(try check("15").isEmpty)
        #expect(try check("2").contains { $0.contains("minutesByMode.RTTY") })
        #expect(try check("1000").contains { $0.contains("minutesByMode.RTTY") })
    }

    /// An app that does not know the key must refuse the definition: the key is a level-2 key.
    @Test func theKeyIsALevelTwoKey() {
        #expect(ContestDefinition.engineLevel2Keys.contains("minutesByMode"))
    }

    // MARK: - published definitions

    @Test(arguments: ids) func definitionLoads(id: String) throws {
        let url = PublishedContestDataTests.root.appendingPathComponent("contests/\(id).yaml")
        let text = try String(contentsOf: url, encoding: .utf8)
        let definition = try ContestDefinitionLoader.loadFile(url)
        #expect(definition.id == id)
        #expect(definition.requires?.engine == 2, "\(id): needs level 2")
        let organizer: String = definition.metadata?.organizer ?? ""
        #expect(!organizer.isEmpty, "\(id): organizer")
        let officialUrl: String = definition.metadata?.officialUrl ?? ""
        #expect(officialUrl.hasPrefix("http"), "\(id): official URL")
        let description: String = definition.metadata?.description ?? ""
        #expect(!description.isEmpty, "\(id): description")
        let cabrilloName: String = definition.cabrillo?.contestName ?? ""
        #expect(!cabrilloName.isEmpty, "\(id): Cabrillo name")
        #expect(!text.contains("TODO") && !text.contains("Imported from") && !text.localizedCaseInsensitiveContains("dxlog"),
                "\(id): no leftovers of a draft")
        let known: [String] = DefinitionEditing.knownSets(PublishedContestDataTests.root.appendingPathComponent("multipliers"))
        let check = DefinitionEditing.check(text, fileId: id, knownSets: known)
        #expect(!check.hasErrors, "\(id): \(check.issues.filter { $0.severity == .error }.map(\.message))")
    }

    /// Kalakukko 2026: one-hour periods for SSB and CW, 15 minutes for RTTY, each mode in its own window; 10 points per
    /// QSO and 40 per province worked (own excluded) on each band and mode.
    @Test func kalakukko() throws {
        let s = try Self.Batch.session("kalakukko")
        let sent = "59 001 PS"
        func ssb(_ call: String, _ prov: String, _ hhmm: Int64, band: String = "80m") throws -> ContestSession.LogResult {
            try Self.log(s, call, [("nr", "012"), ("prov", prov)], band: band, mode: "SSB", at: Self.at(2, hhmm), sent: sent)
        }
        func cw(_ call: String, _ prov: String, _ hhmm: Int64) throws -> ContestSession.LogResult {
            try Self.log(s, call, [("nr", "012"), ("prov", prov)], mode: "CW", at: Self.at(2, hhmm), sent: "599 001 PS")
        }
        func rtty(_ call: String, _ prov: String, _ hhmm: Int64) throws -> ContestSession.LogResult {
            try Self.log(s, call, [("nr", "012"), ("prov", prov)], mode: "RTTY", at: Self.at(2, hhmm), sent: "599 001 PS")
        }
        let first = try ssb("OH2ABC", "UU", 705)
        #expect(first.points == 10 && SessionFixture.newMultipliers(first) == 1, "points \(first.points)")
        #expect(try ssb("OH2ABC", "UU", 730).dupe, "the same period")
        let second = try ssb("OH2ABC", "UU", 805)
        #expect(!second.dupe && SessionFixture.newMultipliers(second) == 0, "the second hour: no new bonus")
        #expect(try ssb("OH3XYZ", "PS", 810).points == 10, "own province: points, no bonus")
        #expect(SessionFixture.newMultipliers(try ssb("OH2DEF", "UU", 815, band: "40m")) == 1, "the bonus per band")
        // outside the window of SSB
        let out = try ssb("OH5AAA", "VA", 1030)
        #expect(out.points == 0 && !out.workable, "SSB at the time of CW")
        // CW: the hour 10:00-10:59 and 11:00-11:59
        #expect(try cw("OH2ABC", "UU", 1005).points == 10)
        #expect(try cw("OH2ABC", "UU", 1055).dupe)
        #expect(try !cw("OH2ABC", "UU", 1100).dupe)
        // RTTY: periods of 15 minutes
        #expect(try rtty("OH2ABC", "UU", 1300).points == 10)
        #expect(try rtty("OH2ABC", "UU", 1310).dupe)
        #expect(try !rtty("OH2ABC", "UU", 1315).dupe, "the second 15-minute period")
        #expect(try !rtty("OH2ABC", "UU", 1330).dupe, "the third")
        #expect(try rtty("OH2ABC", "UU", 1344).dupe, "the third, again")
        #expect(try !rtty("OH2ABC", "UU", 1345).dupe, "the fourth")
        #expect(try rtty("OH2ABC", "UU", 1400).points == 0, "after the end of RTTY")
        // 8 QSOs with points (4 SSB incl. the dupe-free ones...) are counted by the score itself
        let score = try s.score()
        #expect(score.multTotal == 4, "UU SSB 80, UU SSB 40, UU CW 80, UU RTTY 80: \(score.multTotal)")
    }

    /// Falsifiable twin of the RTTY periods of Kalakukko: without the key an RTTY period is an hour long.
    @Test func kalakukkoNeedsTheKey() throws {
        let url = PublishedContestDataTests.root.appendingPathComponent("contests/kalakukko.yaml")
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(text.contains(", minutesByMode: { RTTY: 15 }"))
        let without = text.replacingOccurrences(of: ", minutesByMode: { RTTY: 15 }", with: "")
        let definition = try SessionFixture.definition(without)
        let s = ContestSession(definition: definition, dxcc: DxlogBatchOneDefinitionsTests.dxcc,
                               registry: DxlogBatchOneDefinitionsTests.registry, myCall: "OK1XOE", myGrid: "JO70")
        s.setTour(Tour.fromDefinition(definition))
        let fields = [("nr", "012"), ("prov", "UU")]
        #expect(try !Self.log(s, "OH2ABC", fields, mode: "RTTY", at: Self.at(2, 1300), sent: "599 001 PS").dupe)
        #expect(try Self.log(s, "OH2ABC", fields, mode: "RTTY", at: Self.at(2, 1316), sent: "599 001 PS").dupe)
    }

    /// Viitosten syysottelu 2026: two periods per mode (an hour for SSB and CW, 30 minutes for RTTY), 2 points, the
    /// provinces per band as multipliers, every mode scored on its own.
    @Test func viitostenSyysottelu() throws {
        let s = try Self.Batch.session("viitosten-syysottelu")
        func log(_ call: String, _ prov: String, _ mode: String, _ hhmm: Int64, band: String = "80m") throws -> ContestSession.LogResult {
            try Self.log(s, call, [("nr", "012"), ("prov", prov)], band: band, mode: mode, at: Self.at(0, hhmm),
                         sent: "599 001 PS")
        }
        #expect(try log("OH2ABC", "UU", "SSB", 705).points == 2)
        #expect(try log("OH2ABC", "UU", "SSB", 755).dupe)
        #expect(try !log("OH2ABC", "UU", "SSB", 800).dupe)
        #expect(try log("OH2DEF", "VA", "SSB", 810).points == 2)
        #expect(try log("OH2ABC", "UU", "CW", 1005).points == 2)
        #expect(try log("OH2ABC", "UU", "RTTY", 1300).points == 2)
        #expect(try log("OH2ABC", "UU", "RTTY", 1320).dupe, "RTTY has 30 minutes")
        #expect(try !log("OH2ABC", "UU", "RTTY", 1330).dupe)
        #expect(try log("OH2ABC", "UU", "CW", 1305).points == 0, "CW after its window")
        // SSB: 3 QSOs with points = 2+2+2, provinces UU and VA = 2 -> 12; CW: 2 x 1; RTTY: 2+2 x 1
        let score = try s.score()
        let parts = score.parts.map { "\($0.id ?? "")=\($0.total)" }
        #expect(parts == ["ssb=12", "cw=2", "rtty=4"], "\(parts)")
        #expect(score.total == 18, "\(score.total)")
    }

    /// NRRL Telefonitest: three periods with a break between them, a station once per band and period, the districts
    /// per band and period.
    @Test func nrrlTelefonitest() throws {
        let s = try Self.Batch.session("nrrl-telefonitest")
        func log(_ call: String, _ district: String, _ day: Int64, _ hhmm: Int64, band: String = "80m") throws -> ContestSession.LogResult {
            try Self.log(s, call, [("nr", "012"), ("dist", district)], band: band, mode: "SSB", at: Self.at(day, hhmm),
                         sent: "59 001 DS")
        }
        let first = try log("LA1ABC", "SX", 0, 1305)
        #expect(first.points == 2 && SessionFixture.newMultipliers(first) == 1)
        #expect(try log("LA1ABC", "SX", 0, 1430).dupe, "the same period")
        let own = try log("LA2ABC", "DS", 0, 1310)
        #expect(own.points == 2 && SessionFixture.newMultipliers(own) == 0, "own district: no multiplier")
        #expect(SessionFixture.newMultipliers(try log("LA3ABC", "SX", 0, 1320)) == 0, "the same district, band and period")
        #expect(SessionFixture.newMultipliers(try log("LA4ABC", "SX", 0, 1325, band: "40m")) == 1, "another band")
        let between = try log("LA5ABC", "RL", 0, 1600)
        #expect(between.points == 0 && !between.workable, "between the periods")
        let early = try log("LA5ABC", "RL", 0, 1255)
        #expect(early.points == 0 && !early.workable, "before the first period")
        // the second period (Sunday morning): everything counts anew
        let again = try log("LA1ABC", "SX", 1, 705)
        #expect(!again.dupe && again.points == 2 && SessionFixture.newMultipliers(again) == 1)
        #expect(try log("LA1ABC", "SX", 1, 859).dupe)
        // the third (Sunday afternoon)
        let third = try log("LA1ABC", "SX", 1, 1305)
        #expect(!third.dupe && SessionFixture.newMultipliers(third) == 1)
        let late = try log("LA6ABC", "RL", 1, 1500)
        #expect(!late.workable, "after the last period")
        // 6 QSOs with 2 points each; multipliers: SX 80 m and 40 m in the first period, SX 80 m in the second and third
        let score = try s.score()
        #expect(score.qsoPoints == 12 && score.multTotal == 4 && score.total == 48, "\(score)")
    }

    /// NRRL Vintertest: each mode has its own periods; CW and SSB are scored on their own.
    @Test func nrrlVintertest() throws {
        let s = try Self.Batch.session("nrrl-vintertest")
        func log(_ call: String, _ loc: String, _ mode: String, _ day: Int64, _ hhmm: Int64) throws -> ContestSession.LogResult {
            try Self.log(s, call, [("nr", "012"), ("loc", loc)], mode: mode, at: Self.at(day, hhmm),
                         sent: mode == "CW" ? "599 001 JO59" : "59 001 JO59")
        }
        let cw = try log("LA1ABC", "JP50", "CW", 0, 1310)
        #expect(cw.points == 2 && SessionFixture.newMultipliers(cw) == 1)
        let ssbSame = try log("LA1ABC", "JP50", "SSB", 0, 1510)
        #expect(!ssbSame.dupe && ssbSame.points == 2 && SessionFixture.newMultipliers(ssbSame) == 1, "SSB: its own period")
        let cwAtSsbTime = try log("LA2ABC", "JP50", "CW", 0, 1510)
        #expect(cwAtSsbTime.points == 0 && !cwAtSsbTime.workable, "CW outside its periods")
        let ssbAtCwTime = try log("LA2ABC", "JP50", "SSB", 0, 1310)
        #expect(!ssbAtCwTime.workable)
        #expect(try log("LA1ABC", "JP50", "CW", 0, 1425).dupe, "the same period and mode")
        #expect(try log("LA1ABC", "JP50", "CW", 0, 1430).points == 0, "after 14:29")
        // Sunday morning: SSB 07:00-08:29 then CW 09:00-10:29
        let ssb2 = try log("LA1ABC", "JP50", "SSB", 1, 710)
        #expect(!ssb2.dupe && SessionFixture.newMultipliers(ssb2) == 1, "multipliers count anew in the period")
        let own = try log("LA3ABC", "JO59", "SSB", 1, 720)
        #expect(own.points == 2 && SessionFixture.newMultipliers(own) == 0, "own square")
        #expect(try log("LA1ABC", "JP50", "CW", 1, 910).points == 2)
        #expect(try log("LA1ABC", "JP50", "CW", 1, 1100).points == 0)
        let foreign = try log("DL1ABC", "JO62", "CW", 1, 920)
        #expect(foreign.points == 0, "a station outside Norway")
        let parts = try s.score().parts.map { "\($0.id ?? "")=\($0.total)" }
        // CW: Saturday 13:10 and Sunday 09:10 with JP50 = 2 QSOs of 2 points, 2 multipliers (the station abroad scores
        // nothing and is no multiplier); SSB: Saturday 15:10, Sunday 07:10, and 07:20 (own square) = 3 x 2, 2 multipliers
        #expect(parts == ["cw=8", "ssb=12"], "\(parts)")
    }

    /// Russian Cup: two rounds (Saturday 13:00-16:59 and Sunday 04:00-07:59), a station once per band and round; points
    /// by distance, 100 per large square and band.
    @Test(arguments: [("russian-cup-cw", "CW"), ("russian-cup-ssb", "SSB")]) func russianCup(id: String, mode: String) throws {
        let s = try Self.Batch.session(id)
        func log(_ call: String, _ loc: String, _ day: Int64, _ hhmm: Int64, band: String = "80m") throws -> ContestSession.LogResult {
            try Self.log(s, call, [("nr", "012"), ("loc", loc)], band: band, mode: mode, at: Self.at(day, hhmm), sent: "001JO70")
        }
        let near = try log("RA3ABC", "KO85", 0, 1305)
        #expect(near.points == 35 && SessionFixture.newMultipliers(near) == 1, "Berlin-Moscow: \(near.points)")
        #expect(try log("RA3ABC", "KO85", 0, 1659).dupe, "the same round")
        #expect(try log("RA3ABC", "KO85", 0, 1700).points == 0, "after the first round")
        #expect(try log("RA3ABC", "KO85", 0, 1200).points == 0, "before the first round")
        let second = try log("RA3ABC", "KO85", 1, 405)
        #expect(!second.dupe && second.points == 35, "the second round: the station again")
        #expect(SessionFixture.newMultipliers(second) == 0, "a large square counts once for the whole contest")
        #expect(SessionFixture.newMultipliers(try log("RA3DEF", "KO85", 1, 410, band: "40m")) == 1, "per band")
        #expect(try log("RA9ABC", "MO06", 1, 420).points == 42, "Berlin-Yekaterinburg")
        #expect(try log("RA0ABC", "PN13", 1, 430).points == 62, "Berlin-Vladivostok")
        #expect(try log("RA9ABC", "MO06", 1, 800).points == 0, "after the second round")
        let score = try s.score()
        // points 35 + 35 + 35 + 42 + 62 = 209, large squares: KO 80 m, KO 40 m, MO 80 m, PN 80 m = 4
        #expect(score.total == 209 + 400, "\(score.total)")
    }
}
