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

    /// Review of group C (MCL-223): the prefix-area multipliers of the BARTG PSK63 Sprint and the SARTG New Year RTTY
    /// contest count now (the key of a prefix area carries a dot, which the set `prefix_areas` allows).
    @Test func prefixAreaMultipliersCount() throws {
        let bartg = try Self.session("bartg-psk63-sprint", own: "OK1XOE")
        func bartgLog(_ call: String, _ minute: Int64) throws -> Int {
            SessionFixture.newMultipliers(try CalendarContestDefinitionsTests.log(
                bartg, call, [("nr", "12")], band: "80m", mode: "PSK", minute: minute, sent: "1"))
        }
        #expect(try bartgLog("W1AW", 0) == 2, "area K.1 and the continent North America")
        #expect(try bartgLog("W1XYZ", 1) == 0, "K.1 counts once")
        #expect(try bartgLog("W2ABC", 2) == 1, "area K.2")
        #expect(try bartgLog("7K1ABC", 3) == 2, "area JA.1 and the continent Asia")

        let sartg = try Self.session("sartg-new-year-rtty", own: "OK1XOE")
        func sartgLog(_ call: String, _ minute: Int64) throws -> Int {
            SessionFixture.newMultipliers(try CalendarContestDefinitionsTests.log(
                sartg, call, [("rst", "599"), ("nr", "12"), ("name", "AB")], band: "80m", mode: "RTTY", minute: minute, sent: "599 1 TOM"))
        }
        #expect(try sartgLog("SM5ABC", 0) == 1, "area SM.5")
        #expect(try sartgLog("SM5XYZ", 1) == 0, "SM.5 counts once per band")
        #expect(try sartgLog("SM6ABC", 2) == 1, "area SM.6")
    }

    /// Review of group C (MCL-223): BARTG PSK63 Sprint counts DXCC countries once over all bands.
    @Test func bartgCountsCountriesOnce() throws {
        let s = try Self.session("bartg-psk63-sprint", own: "OK1XOE")
        let a = try CalendarContestDefinitionsTests.log(s, "I2ABC", [("nr", "1")], band: "80m", mode: "PSK", minute: 0, sent: "1")
        let b = try CalendarContestDefinitionsTests.log(s, "I3ABC", [("nr", "2")], band: "40m", mode: "PSK", minute: 1, sent: "2")
        #expect(SessionFixture.newMultipliers(a) == 2, "Italy and the continent Europe")
        #expect(SessionFixture.newMultipliers(b) == 0, "nothing new on another band")
    }

    /// Review of group C (MCL-223): Africa All Mode counts an African entity once per band and mode.
    @Test func africaAllModeMultipliersPerBandAndMode() throws {
        let s = try Self.session("africa-all-mode-dx", own: "OK1XOE")
        func mults(_ call: String, _ band: String, _ mode: String, _ minute: Int64) throws -> Int {
            SessionFixture.newMultipliers(try CalendarContestDefinitionsTests.log(
                s, call, [("rst", mode == "SSB" ? "59" : "599"), ("nr", "12")], band: band, mode: mode, minute: minute, sent: "599 1"))
        }
        #expect(try mults("ZS1ABC", "20m", "CW", 0) == 1)
        #expect(try mults("ZS1XYZ", "20m", "CW", 1) == 0)
        #expect(try mults("ZS1DEF", "15m", "CW", 2) == 1, "another band")
        #expect(try mults("ZS1GHI", "20m", "SSB", 3) == 1, "another mode")
        #expect(try mults("W1AW", "20m", "CW", 4) == 0, "a non-African entity is no multiplier")
    }

    /// Review of group C (MCL-223): Maratona QRS-10 points by the exchange of the worked station and multipliers
    /// per band (countries and Brazilian states).
    @Test func maratonaPointsAndMultipliers() throws {
        let s = try Self.session("maratona-qrs10", own: "OK1XOE")
        func log(_ call: String, _ exch: String, _ band: String, _ minute: Int64) throws -> (Int, Int) {
            let r = try CalendarContestDefinitionsTests.log(s, call, [("rst", "599"), ("exch", exch)], band: band, mode: "CW",
                                                            minute: minute, sent: "599 EU")
            return (Int(r.points), SessionFixture.newMultipliers(r))
        }
        #expect(try log("PY2ABC", "SP", "40m", 0) == (5, 2), "DX 5 points; state SP and country PY")
        #expect(try log("PY2XYZ", "QRP", "40m", 1) == (10, 1), "QRP station 10 points; the QRP exchange counts as a multiplier like a state")
        #expect(try log("PY3ABC", "YL", "40m", 2) == (10, 1), "YL station 10 points")
        #expect(try log("PY4ABC", "BP", "40m", 3) == (7, 1), "scout station 7 points")
        #expect(try log("PY2DEF", "SP", "15m", 4) == (5, 2), "state and country count again on another band")
    }

    /// Review of group C (MCL-223): the Lithuanian championship scores kilometres times a band factor (a QSO in
    /// the own square scores three times the factor), and also runs on 5.7 and 10 GHz.
    @Test func lithuanianPointsPerBand() throws {
        let s = try Self.session("lithuanian-ultrashort-wave-championship", own: "OK1XOE")
        func points(_ band: String, _ grid: String, _ minute: Int64) throws -> Int {
            Int(try CalendarContestDefinitionsTests.log(s, "LY1AB\(minute)", [("nr", "1"), ("grid", grid)], band: band, mode: "CW",
                                                         minute: minute, sent: "599 1 JO70").points)
        }
        #expect(try points("2m", "JO62", 0) == 262)
        #expect(try points("70cm", "JO62", 1) == 524)
        #expect(try points("3cm", "JO62", 2) == 2620)
        #expect(try points("2m", "JO70", 3) == 3, "same square, 144 MHz")
        #expect(try points("70cm", "JO70", 4) == 6, "same square, 432 MHz")
        #expect(try points("3cm", "JO70", 5) == 30, "same square, 10 GHz")
    }

    /// Review of group C (MCL-223): Dzien Dziecka scores a junior with assistance (DS) with 6 points on SSB, and
    /// Farroupilha scores the key stations (control group FRP) with 15 points.
    @Test func childrensDayAndFarroupilhaPoints() throws {
        let dd = try Self.session("dzien-dziecka", own: "OK1XOE")
        let ds = try CalendarContestDefinitionsTests.log(dd, "SP5ABC", [("exch", "RDS")], band: "80m", mode: "SSB", minute: 0, sent: "59 XSS")
        #expect(Int(ds.points) == 6)
        let far = try Self.session("farroupilha", own: "PY2XYZ")
        let frp = try CalendarContestDefinitionsTests.log(far, "ZV3FRP", [("exch", "FRP")], band: "80m", mode: "CW", minute: 0, sent: "599 SP")
        let other = try CalendarContestDefinitionsTests.log(far, "PY4ABC", [("exch", "MG")], band: "80m", mode: "CW", minute: 1, sent: "599 SP")
        #expect(Int(frp.points) == 15 && Int(other.points) == 2)
    }

    /// The review of group D against the official rules (MCL-223): the NRRL HF Field Day and the PRO Digi Contest
    /// exchange a serial number (no member code), PACCdigi dupes are per band over the digital modes, PGA-DIGI scores
    /// Polish stations only, the VU DX contest counts DXCC for VU stations and states for the others, the YBDXPI
    /// contest scores the own country 0 and the Yuri Gagarin Cup counts an ITU zone once per band.
    @Test func groupDFollowsTheOfficialRules() throws {
        func ids(_ id: String, received: Bool = false) throws -> [String] {
            let definition = try ContestDefinitionLoader.loadFile(
                PublishedContestDataTests.root.appendingPathComponent("contests/\(id).yaml"))
            let list = received ? definition.exchange?.received : definition.exchange?.sent
            return (list ?? []).compactMap { $0?.id }
        }
        #expect(try ids("nrrl-field-day-hf") == ["rst", "nr"])
        #expect(try ids("nrrl-field-day-hf", received: true) == ["rst", "nr"])
        #expect(try ids("pro-digi-contest") == ["rst", "nr"])

        // PRO Digi: 1 point for the own DXCC entity, 2 for any other; the own country is no multiplier.
        let pdc = try Self.session("pro-digi-contest", own: "OK1XOE")
        let own = try CalendarContestDefinitionsTests.log(pdc, "OK1ABC", [("nr", "1")], band: "80m", mode: "RTTY", minute: 0, sent: "599 1")
        let other = try CalendarContestDefinitionsTests.log(pdc, "DL1ABC", [("nr", "2")], band: "80m", mode: "RTTY", minute: 1, sent: "599 2")
        #expect(Int(own.points) == 1 && Int(other.points) == 2)
        #expect(SessionFixture.newMultipliers(own) == 0 && SessionFixture.newMultipliers(other) > 0)

        // PGA-DIGI: only a Polish station scores.
        let pga = try Self.session("pga-digi", own: "OK1XOE")
        let foreign = try CalendarContestDefinitionsTests.log(pga, "DL1ABC", [("nr", "1")], band: "80m", mode: "RTTY", minute: 0, sent: "599 1 QX")
        let polish = try CalendarContestDefinitionsTests.log(pga, "SP1ABC", [("exch", "001EL09")], band: "80m", mode: "RTTY", minute: 1, sent: "599 2 QX")
        #expect(Int(foreign.points) == 0 && Int(polish.points) == 1)

        // PACCdigi: the same station on the same band is a dupe in the other digital mode too.
        let pacc = try Self.session("pacc-digi", own: "OK1XOE")
        _ = try CalendarContestDefinitionsTests.log(pacc, "DL1ABC", [("nr", "1")], band: "40m", mode: "RTTY", minute: 0, sent: "599 1")
        let ft8 = try CalendarContestDefinitionsTests.log(pacc, "DL1ABC", [("nr", "2")], band: "40m", mode: "FT8", minute: 1, sent: "599 2")
        #expect(ft8.dupe && ft8.points == 0)

        // NTC Anniversary Party: the four club calls are worth 15 points.
        let ntc = try Self.session("ntc-anniversary-party", own: "OK1XOE")
        let club = try CalendarContestDefinitionsTests.log(ntc, "PA05NTC", [("name", "NTC"), ("exch", "NM")], band: "80m", mode: "CW", minute: 0, sent: "599 TOM 1")
        #expect(Int(club.points) == 15)

        // VU DX: VU to VU 1 point, VU to DX and DX to VU 3 points. A VU station counts DXCC entities, others count
        // the Indian states, each per band and mode.
        let vuOwn = try Self.session("vu-dx", own: "VU2XYZ")
        let vuVu = try CalendarContestDefinitionsTests.log(vuOwn, "VU3ABC", [("exch", "AP")], band: "40m", mode: "CW", minute: 0, sent: "599 KA")
        let vuDx = try CalendarContestDefinitionsTests.log(vuOwn, "DL1ABC", [("nr", "7")], band: "40m", mode: "CW", minute: 1, sent: "599 KA")
        #expect(Int(vuVu.points) == 1 && Int(vuDx.points) == 3)
        #expect(SessionFixture.newMultipliers(vuDx) > 0, "a VU station counts the DXCC entity")
        let dx = try Self.session("vu-dx", own: "OK1XOE")
        let toVu = try CalendarContestDefinitionsTests.log(dx, "VU2ABC", [("exch", "AP")], band: "40m", mode: "CW", minute: 0, sent: "599 1")
        let toVu2 = try CalendarContestDefinitionsTests.log(dx, "VU3ABC", [("exch", "AP")], band: "40m", mode: "SSB", minute: 1, sent: "59 2")
        let toDx = try CalendarContestDefinitionsTests.log(dx, "DL1ABC", [("nr", "7")], band: "40m", mode: "CW", minute: 2, sent: "599 3")
        #expect(Int(toVu.points) == 3 && SessionFixture.newMultipliers(toVu) == 1)
        #expect(SessionFixture.newMultipliers(toVu2) == 1, "the same state counts again in another mode")
        #expect(Int(toDx.points) == 0, "a non-VU station scores VU stations only")

        // YBDXPI: a DX station scores 0 points for its own country, 2 for the same continent.
        let yb = try Self.session("ybdxpi-ssb", own: "OK1XOE")
        let ownCountry = try CalendarContestDefinitionsTests.log(yb, "OK1ABC", [("nr", "1")], band: "40m", mode: "SSB", minute: 0, sent: "59 1")
        let sameContinent = try CalendarContestDefinitionsTests.log(yb, "DL1ABC", [("nr", "2")], band: "40m", mode: "SSB", minute: 1, sent: "59 2")
        #expect(Int(ownCountry.points) == 0 && Int(sameContinent.points) == 2)

        // Yuri Gagarin Cup: an ITU zone counts once per band, not again in the other mode.
        let gc = try Self.session("yuri-gagarin-dx", own: "OK1XOE")
        let cw = try CalendarContestDefinitionsTests.log(gc, "W1AW", [("zone", "8")], band: "20m", mode: "CW", minute: 0, sent: "599 28")
        let ssb = try CalendarContestDefinitionsTests.log(gc, "W6ABC", [("zone", "8")], band: "20m", mode: "SSB", minute: 1, sent: "59 28")
        #expect(SessionFixture.newMultipliers(cw) > 0 && SessionFixture.newMultipliers(ssb) == 0)
    }
}
