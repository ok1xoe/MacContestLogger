import Foundation
import Testing
@testable import MCLCore

/// Definitions added for the contests of the calendar (MCL-216): each loads, names its exchange fields and scores a
/// sample QSO. The point rules come from the contests' own rules, so a change of them must show up here.
@Suite struct CalendarContestDefinitionsTests {

    /// The pinned country file of the score checker: its primary prefixes (K, VE, DL, I, EI...) are what the
    /// definitions' `dxccIn` names.
    static func dxcc() throws -> any DxccLookup {
        let cty = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/scorecheck-reference/cty/cty.dat")
        return CtyDxccResolver.fromData(try Data(contentsOf: cty))
    }

    /// 2027-01-06 17:05 UTC (a Wednesday).
    static let start: Int64 = 1_799_255_100

    static func session(_ id: String, myCall: String = "OK1XOE", myGrid: String? = nil) throws -> ContestSession {
        let dxcc = try Self.dxcc()
        let root = PublishedContestDataTests.root
        let registry = try MultiplierSetRegistry(dxcc: dxcc).loadDir(root.appendingPathComponent("multipliers"))
        let definition = try ContestDefinitionLoader.loadFile(root.appendingPathComponent("contests/\(id).yaml"))
        let session = ContestSession(definition: definition, dxcc: dxcc, registry: registry, myCall: myCall,
                                     myGrid: myGrid)
        session.setTour(Tour.fromDefinition(definition))
        return session
    }

    @discardableResult
    static func log(_ s: ContestSession, _ call: String, _ fields: [(String, String)], band: String = "40m",
                    mode: String = "CW", minute: Int64 = 0, sent: String = "599") throws -> ContestSession.LogResult {
        var raw = JavaLinkedMap<String>()
        raw.put("rst", mode == "CW" || mode == "RTTY" ? "599" : "59")
        for (id, value) in fields {
            raw.put(id, value)
        }
        return try s.log(call: call, band: band, mode: mode, receivedRaw: raw,
                         atEpochSecond: startFor(s) + minute * 60, exchangeSent: sent)
    }

    /// `start`, or five minutes into the first operating period of a definition whose `workable` lists
    /// `inPeriods` (a QSO made in a break does not count).
    static func startFor(_ s: ContestSession) -> Int64 {
        func first(_ c: ContestDefinition.Condition?) -> String? {
            guard let c else { return nil }
            if let window = c.inPeriods?.compactMap({ $0 }).first { return window }
            for case let inner? in c.allOf ?? [] { if let found = first(inner) { return found } }
            return nil
        }
        guard let window = first(s.definition.workable), let (from, _) = ConditionEvaluator.parseWeekWindow(window)
        else { return start }
        let monday: Int64 = 1_795_392_000  // 2026-11-23 00:00 UTC
        return monday + Int64(from) * 60 + 300
    }

    static let ids = [
        "a1club-awt", "agb-party", "agcw-vhf-uhf", "ari-40-80", "darc-training", "eucw-160", "icwc-mst", "inorc",
        "irts-hf-counties", "k1usn-sst", "marconi-club-qso-party-day", "nccc-sprint", "nrau-nac-10m", "ntc-qso-party",
        "original-qrp", "podxs-pskfest", "podxs-triple-play", "pro-cw", "rac-winter", "raem", "sartg-new-year-rtty",
        "trc-digi", "tuesdays-telegraphy", "wednesday-mini-test", "weekly-phone-test", "weekly-rtty-test", "ww-pmc",
        "wwsac", "yota",
    ]

    /// Every definition loads, passes the editor's check, has a Cabrillo name and received fields.
    @Test(arguments: ids) func definitionLoads(id: String) throws {
        let url = PublishedContestDataTests.root.appendingPathComponent("contests/\(id).yaml")
        let definition = try ContestDefinitionLoader.loadFile(url)
        #expect(definition.id == id)
        let cabrilloName: String = definition.cabrillo?.contestName ?? ""
        #expect(cabrilloName.count > 0)
        let received: Int = definition.exchange?.received?.count ?? 0
        #expect(received > 0)
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(!text.contains("TODO(dxlog)"), "\(id): resolved or described in plain words")
        #expect(!text.contains("Imported from"))
        // No definition can be started without a known set of its multipliers.
        _ = try Self.session(id)
    }

    /// Weekly RTTY Test: 1 point per QSO, every callsign once as a multiplier.
    @Test func weeklyRttyTestCountsCallsigns() throws {
        let s = try Self.session("weekly-rtty-test")
        let first = try Self.log(s, "W1AW", [("name", "BOB"), ("exch", "CT")], band: "40m", mode: "RTTY")
        #expect(first.points == 1)
        #expect(SessionFixture.newMultipliers(first) == 1)
        // Another band: a new QSO, but the callsign is no new multiplier.
        let again = try Self.log(s, "W1AW", [("name", "BOB"), ("exch", "CT")], band: "20m", mode: "RTTY", minute: 1)
        #expect(!again.dupe && again.points == 1)
        #expect(SessionFixture.newMultipliers(again) == 0)
        let dupe = try Self.log(s, "W1AW", [("name", "BOB"), ("exch", "CT")], band: "40m", mode: "RTTY", minute: 2)
        #expect(dupe.dupe && dupe.points == 0)
        let score = try s.score()
        #expect(score.qsoPoints == 2)
        #expect(score.multTotal == 1)
        #expect(score.total == 2)
    }

    /// K1USN Slow Speed Test: state/province for US and Canada, DXCC countries otherwise, per band.
    @Test func k1usnSstCountsStatesAndCountries() throws {
        let s = try Self.session("k1usn-sst")
        #expect(SessionFixture.newMultipliers(try Self.log(s, "W1AW", [("name", "BOB"), ("exch", "CT")])) == 1)
        #expect(SessionFixture.newMultipliers(try Self.log(s, "W2XYZ", [("name", "AL"), ("exch", "CT")], minute: 1)) == 0)
        #expect(SessionFixture.newMultipliers(try Self.log(s, "VE3ABC", [("name", "ED"), ("exch", "ON")], minute: 2)) == 1)
        #expect(SessionFixture.newMultipliers(try Self.log(s, "DL1ABC", [("name", "UTE"), ("exch", "DX")], minute: 3)) == 1)
        // Another band: the state counts again.
        #expect(SessionFixture.newMultipliers(
            try Self.log(s, "W3ABC", [("name", "JIM"), ("exch", "CT")], band: "20m", minute: 4)) == 1)
        let score = try s.score()
        #expect(score.qsoPoints == 5)
        #expect(score.multTotal == 4)
    }

    /// ARI 40/80: only Italian stations score, 3 points on CW, 2 on RTTY and 1 on SSB.
    @Test func ari4080ScoresOnlyItalianStations() throws {
        let s = try Self.session("ari-40-80")
        #expect(try Self.log(s, "IK2ABC", [("exch", "MI")], band: "80m").points == 3)
        #expect(try Self.log(s, "IK2ABC", [("exch", "MI")], band: "80m", mode: "SSB", minute: 1).points == 1)
        #expect(try Self.log(s, "IK2ABC", [("exch", "MI")], band: "80m", mode: "RTTY", minute: 2).points == 2)
        #expect(try Self.log(s, "DL1ABC", [("exch", "NM")], band: "80m", minute: 3).points == 0)
        let score = try s.score()
        #expect(score.qsoPoints == 6)
    }

    /// NRAU NAC 10 m: a point per kilometre and 500 for each large square.
    @Test func nrauNac10mAddsABonusPerLargeSquare() throws {
        let s = try Self.session("nrau-nac-10m", myGrid: "JN79ab")
        let first = try Self.log(s, "OK2ABC", [("grid", "JN89cd")], band: "10m", mode: "SSB")
        #expect(first.points > 0)
        #expect(SessionFixture.newMultipliers(first) == 1)
        // The same large square again: no second bonus.
        #expect(SessionFixture.newMultipliers(
            try Self.log(s, "OK3ABC", [("grid", "JN89ef")], band: "10m", mode: "SSB", minute: 1)) == 0)
        #expect(SessionFixture.newMultipliers(
            try Self.log(s, "DL1ABC", [("grid", "JO40aa")], band: "10m", mode: "SSB", minute: 2)) == 1)
        let score = try s.score()
        #expect(score.multTotal == 2)
        #expect(score.total == score.qsoPoints + 1000)
    }

    /// NTC QSO Party: 3 points for an NTC station, 2 for a member, 1 for the others.
    @Test func ntcQsoPartyPoints() throws {
        let s = try Self.session("ntc-qso-party")
        #expect(try Self.log(s, "PA0NTC", [("name", "TON"), ("exch", "NM")]).points == 3)
        #expect(try Self.log(s, "DL1ABC", [("name", "UTE"), ("exch", "123")], minute: 1).points == 2)
        #expect(try Self.log(s, "OK2ABC", [("name", "PAVEL"), ("exch", "NM")], minute: 2).points == 1)
        #expect(try s.score().qsoPoints == 6)
    }

    /// PRO CW Contest: points by member status and country, prefixes outside the own country are multipliers.
    @Test func proCwPointsAndPrefixes() throws {
        let s = try Self.session("pro-cw")
        let sent = "599 1 M"
        // Member to member: 8 points abroad, 7 in the own country.
        #expect(try Self.log(s, "DL1ABC", [("nr", "1"), ("exch", "M")], sent: sent).points == 8)
        #expect(try Self.log(s, "OK2ABC", [("nr", "2"), ("exch", "M")], minute: 1, sent: sent).points == 7)
        #expect(try Self.log(s, "W1AW", [("nr", "3"), ("exch", "")], minute: 2, sent: sent).points == 2)
        #expect(try Self.log(s, "OK3ABC", [("nr", "4"), ("exch", "")], minute: 3, sent: sent).points == 1)
        // Prefixes of the own country are no multipliers.
        #expect(try s.score().multTotal == 2)
    }

    /// IRTS HF Counties: DX stations work only Irish stations; Irish stations score 8 on CW and 4 on SSB.
    @Test func irtsCountiesScoring() throws {
        let s = try Self.session("irts-hf-counties", myCall: "OK1XOE")
        #expect(try Self.log(s, "EI1ABC", [("nr", "1"), ("exch", "CORK")], band: "80m", sent: "599 1 DX").points == 8)
        #expect(try Self.log(s, "EI2ABC", [("nr", "2"), ("exch", "CORK")], band: "80m", mode: "SSB", minute: 1,
                             sent: "59 2 DX").points == 4)
        #expect(try Self.log(s, "DL1ABC", [("nr", "3"), ("exch", "DX")], band: "80m", minute: 2,
                             sent: "599 3 DX").points == 0)
    }

    /// WWSAC: 1 point for an OM, 5 for a YL, 10 for a Y and 15 for a YYL; a prefix counts once.
    @Test func wwsacOperatorClasses() throws {
        let s = try Self.session("wwsac")
        #expect(try Self.log(s, "DL1ABC", [("exch", "OM")], mode: "SSB").points == 1)
        #expect(try Self.log(s, "DL2ABC", [("exch", "YL")], mode: "SSB", minute: 1).points == 5)
        #expect(try Self.log(s, "OK2ABC", [("exch", "Y")], mode: "SSB", minute: 2).points == 10)
        #expect(try Self.log(s, "W1AW", [("exch", "YYL")], mode: "SSB", minute: 3).points == 15)
        #expect(try s.score().qsoPoints == 31)
    }

    /// YOTA Contest: the points follow the age of the station worked.
    @Test func yotaPointsByAge() throws {
        let s = try Self.session("yota")
        #expect(try Self.log(s, "DL1ABC", [("exch", "08")], band: "20m", mode: "SSB").points == 13)
        #expect(try Self.log(s, "DL2ABC", [("exch", "14")], band: "20m", mode: "SSB", minute: 1).points == 12)
        #expect(try Self.log(s, "DL3ABC", [("exch", "19")], band: "20m", mode: "SSB", minute: 2).points == 11)
        #expect(try Self.log(s, "DL4ABC", [("exch", "24")], band: "20m", mode: "SSB", minute: 3).points == 10)
        #expect(try Self.log(s, "W1AW", [("exch", "40")], band: "20m", mode: "SSB", minute: 4).points == 2)
        #expect(try Self.log(s, "OK2ABC", [("exch", "40")], band: "20m", mode: "SSB", minute: 5).points == 1)
    }

    /// PODXS Triple Play: 3, 2 and 1 point on 160, 80 and 40 m; other bands are not part of it.
    @Test func podxsTriplePlayBandPoints() throws {
        let s = try Self.session("podxs-triple-play")
        #expect(try Self.log(s, "W1AW", [("exch", "CT")], band: "160m", mode: "PSK").points == 3)
        #expect(try Self.log(s, "W2XYZ", [("exch", "NY")], band: "80m", mode: "PSK", minute: 1).points == 2)
        #expect(try Self.log(s, "W3ABC", [("exch", "PA")], band: "40m", mode: "PSK", minute: 2).points == 1)
    }

    /// Marconi Club QSO Party Day: a member (MC and a number) is 5 points, anybody else 1.
    @Test func marconiClubMembersScoreFive() throws {
        let s = try Self.session("marconi-club-qso-party-day")
        #expect(try Self.log(s, "I1ABC", [("exch", "MC900")], band: "80m").points == 5)
        #expect(try Self.log(s, "DL1ABC", [("exch", "012")], band: "80m", minute: 1).points == 1)
        let score = try s.score()
        #expect(score.qsoPoints == 6)
        #expect(score.multTotal == 1)
    }

    /// Original QRP Contest: 1 point per QSO, countries once over all bands.
    @Test func originalQrpCountriesCountOnce() throws {
        let s = try Self.session("original-qrp")
        #expect(SessionFixture.newMultipliers(try Self.log(s, "DL1ABC", [("nr", "1"), ("exch", "QRP")], band: "80m")) == 1)
        #expect(SessionFixture.newMultipliers(
            try Self.log(s, "DL2ABC", [("nr", "2"), ("exch", "QRP")], band: "40m", minute: 1)) == 0)
        let score = try s.score()
        #expect(score.qsoPoints == 2)
        #expect(score.multTotal == 1)
    }

    /// RAC Canada Winter: 10 points for a Canadian station, 2 for the others; provinces are the multipliers.
    @Test func racWinterProvinces() throws {
        let s = try Self.session("rac-winter")
        #expect(try Self.log(s, "VE3ABC", [("exch", "ON")]).points == 10)
        #expect(try Self.log(s, "W1AW", [("nr", "1")], minute: 1).points == 2)
        let score = try s.score()
        #expect(score.qsoPoints == 12)
        #expect(score.multTotal == 1)
    }
}
