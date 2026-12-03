import Foundation
import Testing
@testable import MCLCore

/// The definitions translated by hand from DXLog.net contest files whose conversion left unsupported constructs
/// (batch 2, MCL-221): every definition loads through the production loader and passes the editor's check, and a
/// sample log of up to six QSOs scores as pinned in `Fixtures/dxlog-batch2-samples.json` (a regression guard: the
/// own call, the received fields and the sent exchange are listed in the fixture). A change of a definition, of a
/// multiplier set or of the scoring engine that moves a score shows up here by contest id.
@Suite struct DxlogBatchTwoDefinitionsTests {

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
        .appendingPathComponent("Fixtures/dxlog-batch2-samples.json")

    static let samples: [Sample] = {
        let data = (try? Data(contentsOf: fixtureURL)) ?? Data()
        return (try? JSONDecoder().decode([Sample].self, from: data)) ?? []
    }()

    @Test func fixtureListsEveryDefinitionOfTheBatch() {
        #expect(Self.samples.count == 89, "the fixture holds one sample per definition of the batch")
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
        let s = try DxlogBatchOneDefinitionsTests.session(id, own: sample.own)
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
        #expect(sample.points.contains { $0 != 0 }, "\(id): the sample exercises the point rules")
    }
}

/// The constructs translated by hand: what each does and one scoring example.
@Suite struct DxlogBatchTwoConstructTests {

    static func session(_ id: String, own: String = "OK1XOE", itu: String? = nil) throws -> ContestSession {
        let definition = try ContestDefinitionLoader.loadFile(
            PublishedContestDataTests.root.appendingPathComponent("contests/\(id).yaml"))
        let s = ContestSession(definition: definition, dxcc: DxlogBatchOneDefinitionsTests.dxcc,
                               registry: DxlogBatchOneDefinitionsTests.registry, myCall: own, myGrid: "JO70", myItuZone: itu)
        s.setTour(Tour.fromDefinition(definition))
        return s
    }

    @discardableResult
    static func log(_ s: ContestSession, _ call: String, _ fields: [(String, String)], band: String = "80m",
                    mode: String = "CW", minute: Int64 = 0, sent: String) throws -> ContestSession.LogResult {
        try CalendarContestDefinitionsTests.log(s, call, fields, band: band, mode: mode, minute: minute, sent: sent)
    }

    /// `value: { expr: "exch" }`: the QSO scores the received number (licence years, age, years on the air).
    @Test func pointsAreTheReceivedNumber() throws {
        // SP-OTC: the number, +100 for SP0OTC, +25 for an OT station.
        let otc = try Self.session("sp-otc")
        #expect(try Self.log(otc, "SP1ABC", [("exch", "20")], sent: "599 25").points == 20)
        #expect(try Self.log(otc, "SP0OTC", [("exch", "30")], minute: 1, sent: "599 25").points == 130)
        #expect(try Self.log(otc, "SP2ABC", [("exch", "10"), ("exch2", "OT")], minute: 2, sent: "599 25").points == 35)
        // Rybnickie: the number, +5 when the station sends R.
        let ryb = try Self.session("rybnickie")
        #expect(try Self.log(ryb, "SP1ABC", [("exch", "12")], sent: "599 30").points == 12)
        #expect(try Self.log(ryb, "SP2ABC", [("exch", "12"), ("exch2", "R")], minute: 1, sent: "599 30").points == 17)
        // Old New Year and POPOV: the number as sent.
        let ony = try Self.session("old-new-year")
        #expect(try Self.log(ony, "UA3ABC", [("exch", "77")], sent: "599 60").points == 77)
        let popov = try Self.session("popov-memorial")
        #expect(try Self.log(popov, "UA3ABC", [("exch", "15")], sent: "599 15").points == 15)
        // CQ-WE: exchange field 2; a non-Bell station (ZZ) scores nothing with another non-Bell station.
        let we = try Self.session("cq-we")
        #expect(try Self.log(we, "W1AAA", [("name", "AB"), ("exch", "AC"), ("exch2", "12")], sent: "QX ZZ").points == 12)
        let zz = try Self.log(we, "W1BBB", [("name", "AB"), ("exch", "ZZ"), ("exch2", "12")], minute: 1, sent: "QX ZZ")
        #expect(zz.points == 0, "a non-Bell station works no other non-Bell station")
        let bell = try Self.session("cq-we")
        #expect(try Self.log(bell, "W1BBB", [("name", "AB"), ("exch", "ZZ"), ("exch2", "7")], sent: "QX AC").points == 7)
        // Concurso CW/Brasil: only Brazilian stations score; the age, or 50, 80 and 90 for the received 5, 8 and 9.
        let cwb = try Self.session("concurso-cw-brasil", own: "PY2XOE")
        #expect(try Self.log(cwb, "PY1ABC", [("exch", "35")], band: "40m", sent: "599 30").points == 35)
        #expect(try Self.log(cwb, "PY3ABC", [("exch", "5")], band: "40m", minute: 1, sent: "599 30").points == 50)
        #expect(try Self.log(cwb, "PY4ABC", [("exch", "9")], band: "40m", minute: 2, sent: "599 30").points == 90)
        let abroad = try Self.session("concurso-cw-brasil")
        #expect(try Self.log(abroad, "PY1ABC", [("exch", "35")], band: "40m", sent: "599 30").points == 0)
    }

    private static func total(_ s: ContestSession) throws -> Int { Int(try s.score().total) }

    /// A score formula with a cap or a bonus: `min(mult.countries, 5)`, a bonus station counted once.
    @Test func capsAndBonusesOfTheQsoParties() throws {
        // ILQP: only the first 5 countries count (in-state station: the exchange is a county, not two letters).
        let il = try Self.session("illinois-qso-party")
        for (index, call) in ["DL1ABC", "G3ABC", "I2ABC", "F5ABC", "OK1ABC", "SP5ABC", "OE1ABC"].enumerated() {
            try Self.log(il, call, [("exch", "DX")], band: "40m", minute: Int64(index), sent: "599 ADAM")
        }
        let score = try il.score()
        #expect(score.qsoPoints == 14 && score.multByGroup["countries"] == 7, "seven countries, two points each")
        #expect(score.total == 14 * (Int64(score.multByGroup["mult1"] ?? 0) + 5), "points times the first five countries and the county multiplier")
        // NHQP: the first 10 countries.
        let nh = try Self.session("new-hampshire-qso-party")
        let eleven = ["DL1ABC", "G3ABC", "I2ABC", "F5ABC", "OK1ABC", "SP5ABC", "OE1ABC", "ON4ABC", "PA3ABC", "LA1ABC", "OZ1ABC"]
        for (index, call) in eleven.enumerated() {
            try Self.log(nh, call, [("exch", "DX")], band: "40m", minute: Int64(index), sent: "599 BEL")
        }
        let nhScore = try nh.score()
        #expect(nhScore.multTotal == 11 && nhScore.total == nhScore.qsoPoints * 10, "ten of eleven countries")
        // KSQP: 100 points once for the bonus station KS0KS (out-of-state station, 3 points for CW).
        let ks = try Self.session("kansas-qso-party")
        try Self.log(ks, "KS0KS", [("exch", "JOH")], sent: "599 QX")
        let bonus = try Self.total(ks)
        let ksScore = try ks.score()
        #expect(bonus == Int(ksScore.qsoPoints) * Int(ksScore.multTotal - 1) + 100, "county multiplier times points, plus 100")
        // NCQP: 50 for each bonus station, 200 more for all six.
        let nc = try Self.session("north-carolina-qso-party")
        let six = ["N4H", "N4I", "N4K", "N4E", "N4N", "N4C"]
        for (index, call) in six.prefix(5).enumerated() {
            try Self.log(nc, call, [("exch", "WAK")], minute: Int64(index), sent: "QX")
        }
        let five = try nc.score()
        try Self.log(nc, six[5], [("exch", "WAK")], minute: 9, sent: "QX")
        let all = try nc.score()
        #expect(all.total - five.total >= 50 + 200, "the sixth station adds its 50 and the all-six bonus of 200")
        // HamCation: 100 points for all nine special event stations, nothing for eight.
        let ham = try Self.session("hamcation-qso-party")
        let nine = ["K4H", "W4A", "K4M", "W4C", "N4A", "K4T", "W4I", "K4O", "W4N"]
        for (index, call) in nine.prefix(8).enumerated() {
            try Self.log(ham, call, [("exch", "AB"), ("name", "AB"), ("exch2", "12")], minute: Int64(index), sent: "599 AB QX 1")
        }
        let eight = try ham.score()
        #expect(eight.total == eight.qsoPoints, "eight stations: no bonus")
        try Self.log(ham, nine[8], [("exch", "AB"), ("name", "AB"), ("exch2", "12")], minute: 9, sent: "599 AB QX 1")
        let nineScore = try ham.score()
        #expect(nineScore.total == nineScore.qsoPoints + 100, "nine stations: 100 points")
        // NEQP: the bonus station KA0BOJ is worth twice the other bonus stations.
        let ne = try Self.session("nebraska-qso-party")
        try Self.log(ne, "K0SMM", [("exch", "ADMS")], minute: 0, sent: "599 QX")
        let one = try ne.score()
        try Self.log(ne, "KA0BOJ", [("exch", "ADMS")], minute: 1, sent: "599 QX")
        let two = try ne.score()
        #expect(two.total - one.total >= 100, "KA0BOJ adds 100 (the other bonus stations 50)")
    }

    /// `normalize: "alias(value, 'NF=NL;LB=NL')"`: another spelling of a province counts as the same multiplier.
    @Test func aliasedSpellingsCountOnce() throws {
        let nh = try Self.session("new-hampshire-qso-party")
        let first = try Self.log(nh, "VE1ABC", [("exch", "NL")], band: "40m", sent: "599 BEL")
        let second = try Self.log(nh, "VO1ABC", [("exch", "NF")], band: "40m", minute: 1, sent: "599 BEL")
        #expect(SessionFixture.newMultipliers(first) >= 1)
        #expect(SessionFixture.newMultipliers(second) == 0, "NF is NL")
        let nv = try Self.session("nevada-qso-party")
        let ter = try Self.log(nv, "VE8ABC", [("exch", "TER")], band: "40m", sent: "599 NVCAR")
        let yt = try Self.log(nv, "VY1ABC", [("exch", "YT")], band: "40m", minute: 1, sent: "599 NVCAR")
        #expect(SessionFixture.newMultipliers(ter) >= 1, "\(ter.multipliers)")
        #expect(SessionFixture.newMultipliers(yt) == 0, "YT is TER")
    }

    /// `key: "prefixArea"`: the call area (`K.1`, `K.6`) of a worked station is a multiplier.
    @Test func prefixAreasAreMultipliers() throws {
        let dl = try Self.session("dl-dx-rtty")
        let w1 = try Self.log(dl, "W1AW", [("nr", "1")], mode: "RTTY", sent: "599 1")
        let w6 = try Self.log(dl, "W6ABC", [("nr", "2")], mode: "RTTY", minute: 1, sent: "599 1")
        let ok = try Self.log(dl, "OK1ABC", [("nr", "3")], mode: "RTTY", minute: 2, sent: "599 1")
        #expect(SessionFixture.newMultipliers(w1) == 2, "the country K and the area K.1: \(w1.multipliers)")
        #expect(SessionFixture.newMultipliers(w6) == 1, "only the area K.6: \(w6.multipliers)")
        #expect(SessionFixture.newMultipliers(ok) == 1, "a country outside K, VE, JA and VK has no area multiplier")
        let oe = try Self.session("oe-not-und-katfunk-uebung", own: "OE1XOE")
        let oe3 = try Self.log(oe, "OE3ABC", [("exch", "AM")], sent: "599 AM")
        #expect(SessionFixture.newMultipliers(oe3) == 2, "the district code and the Bundesland (OE.3): \(oe3.multipliers)")
        let balkan = try Self.session("balkan-hf", own: "LZ1XOE")
        let a = try Self.log(balkan, "YO3ABC", [("nr", "1")], sent: "599 1")
        let b = try Self.log(balkan, "YO3XYZ", [("nr", "2")], minute: 1, sent: "599 1")
        #expect(SessionFixture.newMultipliers(a) == 1 && SessionFixture.newMultipliers(b) == 0, "the first three characters of the call")
    }

    /// Points by prefix and continent: Greek islands double (Aegean RTTY), CIS stations worth 3 to others (CIS DX PSK).
    @Test func pointsForSpecialStations() throws {
        let ae = try Self.session("aegean-rtty")
        #expect(try Self.log(ae, "OK1ABC", [("nr", "1")], band: "20m", mode: "RTTY", sent: "599 1").points == 1)
        #expect(try Self.log(ae, "SV9ABC", [("nr", "1")], band: "20m", mode: "RTTY", minute: 1, sent: "599 1").points == 3, "SV9 on a high band, same continent")
        #expect(try Self.log(ae, "SV8ABC", [("nr", "1")], band: "80m", mode: "RTTY", minute: 2, sent: "599 1").points == 9, "SV8 on a low band, same continent")
        #expect(try Self.log(ae, "SV5ABC", [("nr", "1")], band: "40m", mode: "RTTY", minute: 3, sent: "599 1").points == 9, "SV5 too")
        let cis = try Self.session("cis-dx-psk")
        #expect(try Self.log(cis, "UA3ABC", [("exch", "7")], band: "20m", mode: "PSK", sent: "599 5").points == 3)
        #expect(try Self.log(cis, "DL1ABC", [("exch", "8")], band: "20m", mode: "PSK", minute: 1, sent: "599 5").points == 1)
        let inside = try Self.session("cis-dx-psk", own: "UA3XOE")
        #expect(try Self.log(inside, "UA3ABC", [("exch", "7")], band: "20m", mode: "PSK", sent: "599 5").points == 1, "CIS to CIS")
        let triathlon = try Self.session("triathlon-dx")
        #expect(try Self.log(triathlon, "W1AW", [("nr", "1")], sent: "599 1").points == 3, "another continent")
        let ta = try Self.session("ta-ww-dx-cw", own: "TA1XOE")
        #expect(try Self.log(ta, "TA2ABC", [("zone", "20")], band: "40m", sent: "599 20").points == 1, "same country")
        let ssb = try Self.session("rsgb-ssb-field-day", own: "OK1XOE/P")
        #expect(try Self.log(ssb, "G3ABC/P", [("nr", "1")], band: "40m", mode: "SSB", sent: "59 1").points == 4)
        #expect(try Self.log(ssb, "W1AW", [("nr", "1")], band: "40m", mode: "SSB", minute: 1, sent: "59 1").points == 3)
        let nrrl = try Self.session("nrrl-mgm-weekend")
        #expect(try Self.log(nrrl, "OK1ABC", [("grid", "JO62")], band: "6m", mode: "FT8", sent: "599 JO70").points == 0, "only Norwegian stations score")
        #expect(try Self.log(nrrl, "LA1ABC", [("grid", "JP53")], band: "6m", mode: "FT8", minute: 1, sent: "599 JO70").points > 0)
        let antique = try Self.session("antique-cw-activity-day")
        #expect(try Self.log(antique, "W1AW", [("name", "AB"), ("grid", "FN31")], sent: "599 AB JO70").points == 1)
        antique.setCategory(["CATEGORY-POWER": "QRP"])
        #expect(try Self.log(antique, "W2AW", [("name", "AB"), ("grid", "FN30")], minute: 1, sent: "599 AB JO70").points == 2, "a QRP station scores 2")
    }

    /// `expr: "zone == ownItuZone"`: the same ITU zone as my own has its own points
    /// (Nauryz DX 1 point, RRTC 2 points).
    @Test func sameItuZone() throws {
        let rrtc = try Self.session("russian-radio-team-championship", itu: "28")
        #expect(try Self.log(rrtc, "OK2ABC", [("zone", "28")], band: "20m", mode: "CW", sent: "599 28").points == 2)
        let nauryz = try Self.session("nauryz-dx", itu: "28")
        #expect(try Self.log(nauryz, "OK2ABC", [("zone", "28")], band: "20m", mode: "CW", sent: "599 QX 28").points == 1)
    }

    /// A multiplier worth more than 1 is a second binding and a weight in the score formula.
    @Test func weightedMultipliers() throws {
        let vd = try Self.session("vidovdan")
        let plain = try Self.log(vd, "YU1AAA", [("exch", "AC")], sent: "599 1 QX")
        let special = try Self.log(vd, "YU1BBB", [("exch", "VD")], minute: 1, sent: "599 1 QX")
        #expect(SessionFixture.newMultipliers(plain) == 1 && SessionFixture.newMultipliers(special) == 1)
        let score = try vd.score()
        #expect(score.total == score.qsoPoints * (1 + 3), "AC counts 1 and VD counts 3")
        let ro = try Self.session("concurso-marechal-rondon", own: "PY2XOE")
        try Self.log(ro, "PY1ABC", [("exch", "SP")], sent: "599 SP")
        try Self.log(ro, "PY3ABC", [("exch", "RO")], minute: 1, sent: "599 SP")
        let roScore = try ro.score()
        #expect(roScore.total == roScore.qsoPoints * (1 + 3), "the state RO counts 3")
        let foc = try Self.session("foc-marathon")
        try Self.log(foc, "DL1ABC", [("exch", "123")], sent: "599 7 QX")
        let focScore = try foc.score()
        #expect(focScore.total == focScore.qsoPoints + 2 + 5, "a new country is 2 points and a new continent 5")
        let iac = try Self.session("iac-vhf")
        try Self.log(iac, "I2ABC", [("grid", "JN35AA"), ("name", "AB")], band: "2m", sent: "599 1 AB")
        let first = try iac.score()
        try Self.log(iac, "I3ABC", [("grid", "JN35BB"), ("name", "AB")], band: "2m", minute: 1, sent: "599 1 AB")
        let second = try iac.score()
        #expect(second.total - second.qsoPoints == 250 && first.total - first.qsoPoints == 250, "JN35 is a 250 point square, once")
        try Self.log(iac, "I4ABC", [("grid", "JN90AA"), ("name", "AB")], band: "2m", minute: 2, sent: "599 1 AB")
        let third = try iac.score()
        #expect(third.total - third.qsoPoints == 250 + 1000, "JN90 is a 1000 point square")
    }

    /// `receivedEqualsSent`: my own reference or value is no multiplier; `countsAs` with a fixed value: SU counts once.
    @Test func ownValueAndFixedValueMultipliers() throws {
        let pota = try Self.session("pota-activation")
        let own = try Self.log(pota, "W1AAA", [("exch", "K1234"), ("name", "AB")], band: "40m", sent: "599 1 K1234")
        let other = try Self.log(pota, "W1BBB", [("exch", "K5678"), ("name", "AB")], band: "40m", minute: 1, sent: "599 1 K1234")
        #expect(!own.multipliers.contains { $0.bindingId == "mult1" }, "the own park is no multiplier")
        #expect(other.multipliers.contains { $0.bindingId == "mult1" && $0.isNew }, "another park is")
        let cn = try Self.session("cncw", own: "EA3XOE")
        let first = try Self.log(cn, "OK1ABC", [("exch", "SU")], sent: "599 B")
        let second = try Self.log(cn, "OK2ABC", [("exch", "SU")], minute: 1, sent: "599 B")
        #expect(SessionFixture.newMultipliers(first) >= 1 && SessionFixture.newMultipliers(second) == 0, "SU counts once")
    }

    /// CNCW (MCL-232): the own province and the own call district are no multipliers, other ones count once per band.
    @Test func cncwOwnDistrictIsNoMultiplier() throws {
        let cn = try Self.session("cncw", own: "EA3XOE")
        let own = try Self.log(cn, "EA3ABC", [("exch", "B")], sent: "599 B")
        #expect(!own.multipliers.contains { $0.bindingId == "areas" }, "my own call district EA.3 does not count")
        #expect(!own.multipliers.contains { $0.bindingId == "mult1" }, "my own province does not count")
        let other = try Self.log(cn, "EA1ABC", [("exch", "O")], minute: 1, sent: "599 B")
        #expect(other.multipliers.contains { $0.bindingId == "areas" && $0.isNew && $0.key == "EA.1" })
        #expect(other.multipliers.contains { $0.bindingId == "mult1" && $0.isNew })
        let again = try Self.log(cn, "EA1DEF", [("exch", "O")], minute: 2, sent: "599 B")
        #expect(SessionFixture.newMultipliers(again) == 0, "a district and a province count once per band")
        let score = try cn.score()
        #expect(score.total == score.qsoPoints * 2, "three QSOs and the two multipliers of EA1 / O")
        #expect(score.qsoPoints == 3)
    }

    /// `dupe: { byField: exch }`: the same station with another reference is no dupe.
    @Test func dupeByReference() throws {
        let wwff = try Self.session("wwff-activation")
        try Self.log(wwff, "W1AAA", [("exch", "KFF1234"), ("name", "AB")], band: "40m", sent: "599 KFF0001 AB")
        let other = try Self.log(wwff, "W1AAA", [("exch", "KFF5678"), ("name", "AB")], band: "40m", minute: 1, sent: "599 KFF0001 AB")
        let again = try Self.log(wwff, "W1AAA", [("exch", "KFF5678"), ("name", "AB")], band: "40m", minute: 2, sent: "599 KFF0001 AB")
        #expect(!other.dupe && again.dupe)
    }

    /// `scoring.total: "qsoCount"` (Casual VHF Operation with the grid): the score is the number of QSOs.
    @Test func scoreIsTheNumberOfQsos() throws {
        let s = try Self.session("casual-vhf-grid")
        try Self.log(s, "DL1ABC", [("grid", "JO62")], band: "2m", mode: "FM", sent: "59 1 AB JO70")
        try Self.log(s, "OK2ABC", [("grid", "JN89")], band: "2m", mode: "FM", minute: 1, sent: "59 1 AB JO70")
        #expect(try s.score().total == 2)
    }

    /// The sessions of the Serbian contests: the multipliers count anew in every period.
    @Test func serbianPeriodsResetTheMultipliers() throws {
        let s = try Self.session("kt-kup-srbije")
        let definition = try ContestDefinitionLoader.loadFile(
            PublishedContestDataTests.root.appendingPathComponent("contests/kt-kup-srbije.yaml"))
        #expect(definition.period?.sessions?.resetMultipliers == true)
        _ = s
    }
}
