import Foundation
import Testing
@testable import MCLCore

/// The definitions translated by hand from the DXLog.net drafts that the earlier batches left out (MCL-226), checked
/// against the organizers' rules: every definition loads, passes the editor's check and carries no leftovers of the
/// conversion, and the rules that were the reason for the hand translation are exercised.
@Suite struct DxlogReviewRound3UntranslatedTests {

    static let ids: [String] = [
        "agcw-htp", "cn-sufijos", "cvadx", "ha-yl-om", "hessen-kw", "hessen-ukw", "labreqrs", "rcwc-mini", "sa10mc", "sacw", "tisza",
        "vgesprint",
    ]

    typealias Batch = DxlogBatchTwoConstructTests

    static func session(_ id: String, own: String = "OK1XOE") throws -> ContestSession {
        try Batch.session(id, own: own)
    }

    @discardableResult
    static func log(_ s: ContestSession, _ call: String, _ fields: [(String, String)], band: String = "40m",
                    mode: String = "CW", minute: Int64 = 0, sent: String) throws -> ContestSession.LogResult {
        try CalendarContestDefinitionsTests.log(s, call, fields, band: band, mode: mode, minute: minute, sent: sent)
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
        let received: Int = definition.exchange?.received?.count ?? 0
        #expect(received > 0)
        #expect(!text.contains("TODO") && !text.contains("Imported from") && !text.localizedCaseInsensitiveContains("dxlog"),
                "\(id): no leftovers of the draft")
        let known: [String] = DefinitionEditing.knownSets(PublishedContestDataTests.root.appendingPathComponent("multipliers"))
        let check = DefinitionEditing.check(text, fileId: id, knownSets: known)
        #expect(!check.hasErrors, "\(id): \(check.issues.filter { $0.severity == .error }.map(\.message))")
    }

    /// CVA DX: 2/3/4 points by country and continent, DXCC entities and Brazilian states once per band.
    @Test func cvaDxCountsCountriesAndStates() throws {
        let s = try Self.session("cvadx")
        let own = try Self.log(s, "OK2ABC", [("exch", "EU")], band: "20m", minute: 0, sent: "599 EU")
        #expect(own.points == 2)
        let eu = try Self.log(s, "DL1ABC", [("exch", "EU")], band: "20m", minute: 1, sent: "599 EU")
        #expect(eu.points == 3 && SessionFixture.newMultipliers(eu) == 1)
        let br = try Self.log(s, "PY2ABC", [("exch", "SP")], band: "20m", minute: 2, sent: "599 EU")
        #expect(br.points == 4 && SessionFixture.newMultipliers(br) == 2, "the country and the state")
        let br2 = try Self.log(s, "PY2DEF", [("exch", "SP")], band: "20m", minute: 3, sent: "599 EU")
        #expect(SessionFixture.newMultipliers(br2) == 0)
        let otherBand = try Self.log(s, "PY2XYZ", [("exch", "SP")], band: "40m", minute: 4, sent: "599 EU")
        #expect(SessionFixture.newMultipliers(otherBand) == 2, "countries and states count per band")
    }

    /// LABRE QRS-10: points by category, states and countries once over the contest.
    @Test func qrsTenPointsAndMultipliers() throws {
        let s = try Self.session("labreqrs")
        let official = try Self.log(s, "PY2AA", [("exch", "SP")], minute: 0, sent: "599 DF")
        #expect(official.points == 20 && SessionFixture.newMultipliers(official) == 2)
        let state = try Self.log(s, "PU4ALZ", [("exch", "MG")], minute: 1, sent: "599 DF")
        #expect(state.points == 2 && SessionFixture.newMultipliers(state) == 1)
        let dx = try Self.log(s, "LU1ABC", [("exch", "DX")], minute: 2, sent: "599 DF")
        #expect(dx.points == 3 && SessionFixture.newMultipliers(dx) == 1)
        let qrp = try Self.log(s, "PY2VTC", [("exch", "QRP")], minute: 3, sent: "599 DF")
        #expect(qrp.points == 5, "points \(qrp.points)")
        #expect(SessionFixture.newMultipliers(qrp) == 0, "mults \(SessionFixture.newMultipliers(qrp))")
        #expect(Int(try s.score().total) == (20 + 2 + 3 + 5) * 4)
    }

    /// Sprint VGE: a vertex once per band regardless of mode, its province once over the contest.
    @Test func vgeSprintVertexAndProvince() throws {
        let s = try Self.session("vgesprint")
        let first = try Self.log(s, "EA4ABC", [("exch", "VGC022")], minute: 0, sent: "599 001")
        #expect(first.points == 3 && SessionFixture.newMultipliers(first) == 2)
        let sameProvince = try Self.log(s, "EA4DEF", [("exch", "VGC023")], minute: 1, sent: "599 001")
        #expect(SessionFixture.newMultipliers(sameProvince) == 1, "only the vertex is new")
        let twoLetters = try Self.log(s, "EA1AAA", [("exch", "VGAB010")], minute: 2, sent: "599 001")
        #expect(SessionFixture.newMultipliers(twoLetters) == 2)
        let ssb = try Self.log(s, "EA4ABC", [("exch", "VGC022")], mode: "SSB", minute: 3, sent: "59 001")
        #expect(!ssb.dupe && ssb.points == 1 && SessionFixture.newMultipliers(ssb) == 0, "the vertex counts per band, not per mode")
        let otherBand = try Self.log(s, "EA4ABC", [("exch", "VGC022")], band: "20m", minute: 4, sent: "599 001")
        #expect(SessionFixture.newMultipliers(otherBand) == 1, "the vertex counts again on another band, the province not")
        let general = try Self.log(s, "DL1ABC", [("exch", "12")], minute: 5, sent: "599 001")
        #expect(general.points == 3 && SessionFixture.newMultipliers(general) == 0)
    }

    /// RCWC Mini-test: a club member counts once over both rounds, a station may be worked again in each round.
    @Test func rcwcMiniMembersCountOnce() throws {
        let s = try Self.session("rcwc-mini")
        let first = try Self.log(s, "RA3ABC", [("exch", "CM134")], minute: 0, sent: "599 001")
        #expect(first.points == 1 && SessionFixture.newMultipliers(first) == 1)
        let guest = try Self.log(s, "RA3DEF", [("exch", "5")], minute: 1, sent: "599 001")
        #expect(guest.points == 1 && SessionFixture.newMultipliers(guest) == 0)
        let sameBandAgain = try Self.log(s, "RA3ABC", [("exch", "CM134")], minute: 2, sent: "599 003")
        #expect(sameBandAgain.dupe)
        let otherBandAgain = try Self.log(s, "RA3ABC", [("exch", "CM134")], band: "80m", minute: 3, sent: "599 004")
        #expect(otherBandAgain.dupe, "one QSO per round regardless of the band")
        #expect(Int(try s.score().total) == 2 * 1)
    }

    /// Concurso Nacional de Sufijos: the call area digit with the last letter of the suffix, once per band.
    @Test func sufijosMultiplierIsDigitAndLastLetter() throws {
        let s = try Self.session("cn-sufijos", own: "EA4XOE")
        let first = try Self.log(s, "EA7ABC", [("rst", "59"), ("exch", "SE")], mode: "SSB", minute: 0, sent: "59 GR")
        #expect(first.points == 1, "points \(first.points)")
        #expect(SessionFixture.newMultipliers(first) == 1, "mults \(SessionFixture.newMultipliers(first))")
        let sameSuffix = try Self.log(s, "EA7XBC", [("exch", "MA")], mode: "SSB", minute: 1, sent: "59 GR")
        #expect(SessionFixture.newMultipliers(sameSuffix) == 0, "7C again")
        let area3 = try Self.log(s, "EA3ABC", [("exch", "B")], mode: "SSB", minute: 2, sent: "59 GR")
        #expect(SessionFixture.newMultipliers(area3) == 1)
        let portable = try Self.log(s, "EA7XYZ/1", [("exch", "M")], mode: "SSB", minute: 3, sent: "59 GR")
        #expect(SessionFixture.newMultipliers(portable) == 1, "1Z: the call area of the portable designator")
        let abroad = try Self.log(s, "DL1ABC", [("exch", "B")], mode: "SSB", minute: 4, sent: "59 GR")
        #expect(abroad.points == 0)
        let otherBand = try Self.log(s, "EA7ABC", [("exch", "SE")], band: "20m", mode: "SSB", minute: 5, sent: "59 GR")
        #expect(SessionFixture.newMultipliers(otherBand) == 1)
    }

    /// Hessen Contest KW: F DOKs, the Hessian Z DOKs and special DOKs count once per band regardless of mode.
    @Test func hessenKwMultipliers() throws {
        let s = try Self.session("hessen-kw")
        let f = try Self.log(s, "DL1ABC", [("exch", "F34")], band: "80m", minute: 0, sent: "599 F01")
        #expect(f.points == 1 && SessionFixture.newMultipliers(f) == 1)
        let again = try Self.log(s, "DL2ABC", [("exch", "F34")], band: "80m", minute: 1, sent: "599 F01")
        #expect(SessionFixture.newMultipliers(again) == 0)
        let otherMode = try Self.log(s, "DL3ABC", [("exch", "F34")], band: "80m", mode: "SSB", minute: 2, sent: "59 F01")
        #expect(SessionFixture.newMultipliers(otherMode) == 0, "a DOK counts once per band, not per mode")
        let nm = try Self.log(s, "DL4ABC", [("exch", "NM")], band: "80m", minute: 3, sent: "599 F01")
        #expect(nm.points == 1 && SessionFixture.newMultipliers(nm) == 0)
        let special = try Self.log(s, "DL5ABC", [("exch", "DVF")], band: "80m", minute: 4, sent: "599 F01")
        #expect(SessionFixture.newMultipliers(special) == 1)
        let hessianZ = try Self.log(s, "DL6ABC", [("exch", "Z21")], band: "80m", minute: 5, sent: "599 F01")
        #expect(SessionFixture.newMultipliers(hessianZ) == 1)
        let otherZ = try Self.log(s, "DL7ABC", [("exch", "Z10")], band: "80m", minute: 6, sent: "599 F01")
        #expect(SessionFixture.newMultipliers(otherZ) == 0, "only the Hessian Z DOKs count")
        let otherBand = try Self.log(s, "DL1ABC", [("exch", "F34")], band: "40m", minute: 7, sent: "599 F01")
        #expect(SessionFixture.newMultipliers(otherBand) == 1)
    }

    /// Hessen Contest UKW: kilometres as points inside the time windows of the bands (144 MHz 14:00-17:00 UTC,
    /// 430 MHz and above 12:00-14:00 UTC). The test start is 17:05 UTC.
    @Test func hessenUkwTimeWindows() throws {
        let s = try Self.session("hessen-ukw")
        let twoMetres = try Self.log(s, "DL1ABC", [("exch", "F34"), ("grid", "JO40OW")], band: "2m", minute: -120, sent: "599 F01 JO70")
        #expect(twoMetres.points > 0 && SessionFixture.newMultipliers(twoMetres) == 1)
        let late = try Self.log(s, "DL2ABC", [("exch", "F35"), ("grid", "JO40OW")], band: "2m", minute: 0, sent: "599 F01 JO70")
        #expect(late.points == 0, "144 MHz after 17:00 UTC")
        let uhf = try Self.log(s, "DL3ABC", [("exch", "F36"), ("grid", "JO40OW")], band: "70cm", minute: -280, sent: "599 F01 JO70")
        #expect(uhf.points > 0, "430 MHz at 12:25 UTC")
        let uhfLate = try Self.log(s, "DL4ABC", [("exch", "F37"), ("grid", "JO40OW")], band: "70cm", minute: -120, sent: "599 F01 JO70")
        #expect(uhfLate.points == 0, "430 MHz after 14:00 UTC")
    }

    /// Tisza Cup: points by country group, own zone and continent; zones and Tisza prefixes once per band.
    @Test func tiszaCupPointsAndMultipliers() throws {
        let s = try Self.session("tisza")
        let tisza = try Self.log(s, "HA1ABC", [("zone", "15")], band: "20m", minute: 0, sent: "599 15")
        #expect(tisza.points == 10, "a Tisza station worked by another station")
        #expect(SessionFixture.newMultipliers(tisza) == 2, "its zone and its prefix")
        let ownZone = try Self.log(s, "OK2ABC", [("zone", "15")], band: "20m", minute: 1, sent: "599 15")
        #expect(ownZone.points == 2)
        let continent = try Self.log(s, "DL1ABC", [("zone", "14")], band: "20m", minute: 2, sent: "599 15")
        #expect(continent.points == 3 && SessionFixture.newMultipliers(continent) == 1)
        let dx = try Self.log(s, "W1AW", [("zone", "5")], band: "20m", minute: 3, sent: "599 15")
        #expect(dx.points == 5)
        let inside = try Self.session("tisza", own: "HA2XYZ")
        let between = try Self.log(inside, "OM1ABC", [("zone", "15")], band: "20m", minute: 0, sent: "599 15")
        #expect(between.points == 1, "Tisza station worked by a Tisza station")
        let tiszaDx = try Self.log(inside, "W1AW", [("zone", "5")], band: "20m", minute: 1, sent: "599 15")
        #expect(tiszaDx.points == 5)
        let mobile = try Self.log(s, "OH2ABC/AM", [("zone", "15")], band: "20m", minute: 4, sent: "599 15")
        #expect(mobile.points == 3)
    }

    /// SA 10 m: 4 and 2 points by continent of both stations, 0 for the own country, 2 for mobiles.
    @Test func southAmerica10mPoints() throws {
        let outside = try Self.session("sa10mc")
        #expect(try Self.log(outside, "LU1ABC", [("zone", "13")], band: "10m", sent: "599 15").points == 4)
        #expect(try Self.log(outside, "DL1ABC", [("zone", "14")], band: "10m", minute: 1, sent: "599 15").points == 2)
        #expect(try Self.log(outside, "OK2ABC", [("zone", "15")], band: "10m", minute: 2, sent: "599 15").points == 0)
        #expect(try Self.log(outside, "OH2ABC/MM", [("zone", "15")], band: "10m", minute: 3, sent: "599 15").points == 2)
        let southAmerica = try Self.session("sa10mc", own: "LU2XYZ")
        #expect(try Self.log(southAmerica, "PY2ABC", [("zone", "11")], band: "10m", sent: "599 13").points == 2)
        #expect(try Self.log(southAmerica, "W1AW", [("zone", "5")], band: "10m", minute: 1, sent: "599 13").points == 4)
        #expect(try Self.log(southAmerica, "LU1ABC", [("zone", "13")], band: "10m", minute: 2, sent: "599 13").points == 0)
    }

    /// SACW: only South American stations count; 1/2 points by ITU zone, 3 for QRP and YL, 5 for members.
    @Test func sacwPointsAndMultipliers() throws {
        let s = try Self.session("sacw", own: "PY2XOE")
        let same = try Self.log(s, "PY1ABC", [("exch", "15")], band: "40m", minute: 0, sent: "599 15")
        #expect(same.points == 1 && SessionFixture.newMultipliers(same) == 2, "the prefix and the entity")
        let other = try Self.log(s, "LU1ABC", [("exch", "14")], band: "40m", minute: 1, sent: "599 15")
        #expect(other.points == 2)
        #expect(try Self.log(s, "CX1ABC", [("exch", "QRP")], band: "40m", minute: 2, sent: "599 15").points == 3)
        #expect(try Self.log(s, "CE1ABC", [("exch", "YL")], band: "40m", minute: 3, sent: "599 15").points == 3)
        #expect(try Self.log(s, "PY3ABC", [("exch", "M")], band: "40m", minute: 4, sent: "599 15").points == 5)
        let europe = try Self.log(s, "DL1ABC", [("exch", "28")], band: "40m", minute: 5, sent: "599 15")
        #expect(europe.points == 0 && SessionFixture.newMultipliers(europe) == 0)
    }

    /// YL-OM contest: 5 points when a YL station is involved, 1 for OM-OM, only inside the time window of the band.
    @Test func ylOmPointsFollowTheGenders() throws {
        // The test start is 17:05 UTC: 80 m is open 14:30-16:00, 2 m 13:30-14:30.
        let om = try Self.session("ha-yl-om")
        let ykYl = try Self.log(om, "HA1ABC", [("exch", "10"), ("name", "KATA"), ("exch2", "N")], band: "80m", mode: "SSB", minute: -150, sent: "59 20 TAMAS F")
        #expect(ykYl.points == 5, "OM works a YL")
        let omOm = try Self.log(om, "HA2ABC", [("exch", "10"), ("name", "JANOS"), ("exch2", "F")], band: "80m", mode: "SSB", minute: -149, sent: "59 20 TAMAS F")
        #expect(omOm.points == 1)
        let late = try Self.log(om, "HA3ABC", [("exch", "10"), ("name", "ANNA"), ("exch2", "N")], band: "80m", mode: "SSB", minute: 0, sent: "59 20 TAMAS F")
        #expect(late.points == 0, "after the end of the 80 m part")
        let yl = try Self.session("ha-yl-om")
        let ylOm = try Self.log(yl, "HA4ABC", [("exch", "10"), ("name", "JANOS"), ("exch2", "F")], band: "80m", mode: "SSB", minute: -150, sent: "59 20 KATA N")
        #expect(ylOm.points == 5, "a YL station scores 5 with everybody")
        let twoMetres = try Self.log(yl, "HA5ABC", [("exch", "10"), ("name", "ANNA"), ("exch2", "N")], band: "2m", mode: "SSB", minute: -150, sent: "59 20 KATA N")
        #expect(twoMetres.points == 0, "2 m closes at 14:30 UTC")
    }

    /// AGCW Handtastenparty: the points follow the classes of both stations, inside the time window of the band.
    @Test func handtastenpartyPointsByClasses() throws {
        // The test start is 17:05 UTC: the 80 m part runs 16:00-19:00 UTC.
        let s = try Self.session("agcw-htp")
        func qso(_ call: String, _ cls: String, _ minute: Int64, band: String = "80m") throws -> ContestSession.LogResult {
            try Self.log(s, call, [("nr", "12"), ("exch", cls), ("name", "HANS"), ("exch2", "55")], band: band, minute: minute,
                         sent: "599 001 A TOM 40")
        }
        #expect(try qso("DL1AAA", "A", 0).points == 9)
        #expect(try qso("DL1BBB", "B", 1).points == 7)
        #expect(try qso("DL1CCC", "C", 2).points == 5)
        let b = try Self.session("agcw-htp")
        func qsoB(_ call: String, _ cls: String, _ minute: Int64) throws -> ContestSession.LogResult {
            try Self.log(b, call, [("nr", "12"), ("exch", cls), ("name", "HANS"), ("exch2", "55")], band: "80m", minute: minute,
                         sent: "599 001 B TOM 40")
        }
        #expect(try qsoB("DL2AAA", "A", 0).points == 7)
        #expect(try qsoB("DL2BBB", "B", 1).points == 4)
        #expect(try qsoB("DL2CCC", "C", 2).points == 3)
        let c = try Self.session("agcw-htp")
        let cc = try Self.log(c, "DL3CCC", [("nr", "12"), ("exch", "C"), ("name", "HANS"), ("exch2", "55")], band: "80m", minute: 0,
                              sent: "599 001 C TOM 40")
        #expect(cc.points == 2)
        let late = try Self.log(c, "DL3AAA", [("nr", "12"), ("exch", "A"), ("name", "HANS"), ("exch2", "55")], band: "80m", minute: 120,
                                sent: "599 001 C TOM 40")
        #expect(late.points == 0, "after 19:00 UTC")
    }
}
