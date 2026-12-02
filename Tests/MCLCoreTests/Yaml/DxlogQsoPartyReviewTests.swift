import Foundation
import Testing
@testable import MCLCore

/// The review of the QSO party definitions against the sponsors' rules (MCL-223): each test exercises a rule that
/// the converted definition had wrong or missing, with a station of the matching side (in or out of the region).
@Suite struct DxlogQsoPartyReviewTests {

    typealias Qso = (call: String, fields: [(String, String)], band: String, mode: String)

    /// Logs the QSOs one minute apart: the points and the new multipliers of each QSO and `[qsoPoints, multTotal, total]`.
    private func run(_ id: String, power: String? = nil, sent: String, _ qsos: [Qso]) throws
        -> (points: [Int], mults: [Int], score: [Int]) {
        let s = try DxlogBatchOneDefinitionsTests.session(id, own: "OK1XOE")
        if let power {
            s.setPowerCategory(power)
            s.setCategory(["POWER": power])
        }
        var points: [Int] = []
        var mults: [Int] = []
        for (index, q) in qsos.enumerated() {
            let r = try CalendarContestDefinitionsTests.log(s, q.call, q.fields, band: q.band, mode: q.mode,
                                                            minute: Int64(index), sent: sent)
            points.append(Int(r.points))
            mults.append(SessionFixture.newMultipliers(r))
        }
        let score = try s.score()
        return (points, mults, [Int(score.qsoPoints), Int(score.multTotal), Int(score.total)])
    }

    private func definition(_ id: String) throws -> ContestDefinition {
        try ContestDefinitionLoader.loadFile(PublishedContestDataTests.root.appendingPathComponent("contests/\(id).yaml"))
    }

    private func q(_ call: String, _ exch: String, _ band: String = "40m", _ mode: String = "CW") -> Qso {
        (call, [("exch", exch)], band, mode)
    }

    /// Alabama stations count states, provinces and countries, not the Alabama counties; stations outside Alabama
    /// count the counties once per mode.
    @Test func alabamaCountiesCountOnlyForStationsOutsideAlabama() throws {
        let inState = try run("alabama-qso-party", sent: "599 MOBI",
                              [q("W4ABC", "BALD"), q("W4DEF", "AUTA", "20m"), q("W1AW", "CT"), q("DL1ABC", "DL")])
        #expect(inState.points == [2, 2, 2, 2])
        #expect(inState.mults == [1, 0, 1, 1], "Alabama counts once as a state, CT and Germany once each")
        #expect(inState.score == [8, 3, 24])
        let outside = try run("alabama-qso-party", sent: "599 QX",
                              [q("W4ABC", "BALD"), q("W4DEF", "AUTA", "20m"), q("W4GHI", "BALD", "20m", "SSB")])
        #expect(outside.mults == [1, 1, 1], "two counties on CW, the first county again on the other mode")
        #expect(outside.score == [6, 3, 18])
    }

    /// Arizona: 100 points once for a QSO with K7A, on any band or mode.
    @Test func arizonaBonusForK7AOnce() throws {
        let r = try run("arizona-qso-party", sent: "599 QX", [q("K7A", "APH", "20m"), q("K7A", "APH", "40m", "SSB")])
        #expect(r.points == [2, 1])
        #expect(r.score == [3, 2, 3 * 2 + 100])
    }

    /// Atlantic Canada: each bonus station is worth 5 points once per band and mode, added after the multiplication.
    @Test func atlanticCanadaBonusStationsAddFivePointsPerBandAndMode() throws {
        let r = try run("atlantic-canada-qso-party", sent: "599 QX",
                        [q("VE1RAC", "NLASJ", "80m"), q("VE1RAC", "NLASJ", "80m", "SSB"), q("VE1RAC", "NLASJ", "80m"),
                         q("VA1ACQ", "NLASJ", "40m")])
        #expect(r.points == [1, 1, 0, 1], "the repeated QSO is a dupe")
        #expect(r.score == [3, 2, 3 * 2 + 3 * 5], "county per band; three band/mode combinations of bonus stations")
    }

    /// Idaho: 5 points for every QSO of a QRP station; the multipliers count once per mode (not once overall).
    @Test func idahoQrpPointsAndMultipliersPerMode() throws {
        let qsos = [q("W7ABC", "ADA"), q("W7DEF", "ADA", "20m"), q("W7GHI", "ADA", "20m", "SSB")]
        let high = try run("idaho-qso-party", sent: "QX", qsos)
        #expect(high.points == [2, 2, 1])
        #expect(high.mults == [1, 0, 1], "ADA counts again on the other mode")
        let qrp = try run("idaho-qso-party", power: "QRP", sent: "QX", qsos)
        #expect(qrp.points == [5, 5, 5])
        #expect(qrp.score == [15, 2, 30])
    }

    /// Kentucky: FM is a phone mode (1 point); the power multiplier (high 1, low 2, QRP 3) multiplies the QSO points,
    /// the 100 points of the bonus station K4KCG are not multiplied.
    @Test func kentuckyPowerMultiplierAndBonusStation() throws {
        let qsos = [q("W4ABC", "ADA"), q("W4ABC", "ADA", "40m", "FM"), q("K4KCG", "ADA", "40m", "SSB")]
        let high = try run("kentucky-qso-party", sent: "599 QX", qsos)
        #expect(high.points == [2, 1, 1])
        let low = try run("kentucky-qso-party", power: "LOW", sent: "599 QX", qsos)
        #expect(low.points == [4, 2, 2])
        let qrp = try run("kentucky-qso-party", power: "QRP", sent: "599 QX", qsos)
        #expect(qrp.points == [6, 3, 3])
        #expect(qrp.score == [12, 2, 12 + 100], "county once and the bonus station; the bonus is not multiplied")
    }

    /// Louisiana: 100 points once for N5LCC.
    @Test func louisianaBonusForN5LCCOnce() throws {
        let r = try run("louisiana-qso-party", sent: "599 QX", [q("N5LCC", "ACAD"), q("N5LCC", "ACAD", "20m", "SSB")])
        #expect(r.points == [4, 2])
        #expect(r.score == [6, 2, 6 * 2 + 100])
    }

    /// Minnesota (rules of 2027): CW 3 and phone 2 points; Minnesota stations no longer count the counties; a mobile
    /// that changes county can be worked again on the same band and mode.
    @Test func minnesotaPointsCountiesAndDupes() throws {
        func m(_ call: String, _ name: String, _ section: String, _ mode: String = "CW") -> Qso {
            (call, [("exch", name), ("exch2", section)], "40m", mode)
        }
        let inState = try run("minnesota-qso-party", sent: "BILL DAK",
                              [m("W1AW", "TOM", "CT"), m("W6ABC", "BOB", "CA", "SSB"), m("W0ABC", "AL", "ANO")])
        #expect(inState.points == [3, 2, 3])
        #expect(inState.mults == [1, 1, 1], "CT, CA and Minnesota as a state; no county multiplier")
        #expect(inState.score == [8, 3, 24])
        let outside = try run("minnesota-qso-party", sent: "TOM NY",
                              [m("W0ABC", "AL", "DAK"), m("W0DEF", "BO", "DAK", "SSB"), m("W0ABC", "AL", "ANO")])
        #expect(outside.points == [3, 2, 3], "the same station in another county is no dupe")
        #expect(outside.mults == [1, 1, 1])
        #expect(outside.score == [8, 3, 24])
    }

    /// Mississippi stations: the grid squares worked on FT4/FT8 count a quarter each (rounded up), the countries one each.
    @Test func mississippiStationsCountGridsAsQuarterMultipliers() throws {
        let grids = ["EN41", "EN42", "EN43", "EN44", "EN45"]
        let calls = ["W1AW", "W2AA", "W3AA", "W4AA", "W5AA"]
        let r = try run("mississippi-qso-party-mississippi-stations", sent: "599 ADA",
                        zip(calls, grids).map { q($0, $1, "20m", "FT8") })
        #expect(r.points == [2, 2, 2, 2, 2])
        #expect(r.score == [10, 5, 10 * 2], "five grids count ceil(5/4) = 2, not once each")
        let dx = try run("mississippi-qso-party-mississippi-stations", sent: "599 ADA",
                         [q("DL1ABC", "DX", "20m", "SSB"), q("JA1ABC", "DX", "20m", "SSB"), q("W1AW", "EN41", "20m", "FT8")])
        #expect(dx.score == [4, 3, 4 * (2 + 1)], "two countries and one grid (rounded up to 1)")
    }

    /// Montana (last published rules): the power multiplier is high x1, low x2, QRP x3.
    @Test func montanaPowerMultiplier() throws {
        let qsos = [q("W7ABC", "BEA")]
        #expect(try run("montana-qso-party", power: "HIGH", sent: "599 QX", qsos).score == [2, 1, 2])
        #expect(try run("montana-qso-party", power: "LOW", sent: "599 QX", qsos).score == [2, 1, 4])
        #expect(try run("montana-qso-party", power: "QRP", sent: "599 QX", qsos).score == [2, 1, 6])
    }

    /// New Mexico: RS(T) is part of the exchange, the power multiplier is QRP x5, low x2, high x1, 70 cm is no band.
    @Test func newMexicoExchangeBandsAndPowerMultiplier() throws {
        let d = try definition("new-mexico-qso-party")
        #expect((d.exchange?.sent ?? []).compactMap { $0?.id } == ["rst", "exch"])
        #expect((d.exchange?.received ?? []).compactMap { $0?.id } == ["rst", "exch"])
        #expect(!(d.bands ?? []).contains("70cm") && (d.bands ?? []).contains("2m"))
        let qsos = [q("W5ABC", "BER", "40m", "SSB"), q("W5DEF", "BER", "40m", "CW")]
        #expect(try run("new-mexico-qso-party", sent: "599 ABCD", qsos).points == [1, 2])
        #expect(try run("new-mexico-qso-party", power: "LOW", sent: "599 ABCD", qsos).points == [2, 4])
        #expect(try run("new-mexico-qso-party", power: "QRP", sent: "599 ABCD", qsos).points == [5, 10])
    }

    /// North Dakota: every multiplier counts once over the whole contest, and 160 m, 6 m and 2 m are contest bands.
    @Test func northDakotaMultipliersCountOnce() throws {
        let r = try run("north-dakota-qso-party", sent: "599 QX",
                        [q("W0ABC", "ADM"), q("W0DEF", "ADM", "20m", "SSB"), q("W0GHI", "ADM", "6m")])
        #expect(r.mults == [1, 0, 0])
        #expect(r.score == [3, 1, 3])
        let bands = try definition("north-dakota-qso-party").bands ?? []
        #expect(["160m", "6m", "2m"].allSatisfy { bands.contains($0) })
    }

    /// Quebec: 80 m to 2 m only, no 160 m. Oklahoma has 2 m.
    @Test func bandsOfQuebecAndOklahoma() throws {
        #expect(!(try definition("quebec-qso-party").bands ?? []).contains("160m"))
        #expect((try definition("oklahoma-qso-party").bands ?? []).contains("2m"))
    }

    /// South Carolina: multipliers once per band and mode; the bonus stations are worth 350 (W4CAE), 250 (WW4SF) and
    /// 250 (K4YTZ) once per band and mode, added after the multiplication.
    @Test func southCarolinaMultipliersAndBonusStations() throws {
        let r = try run("south-carolina-qso-party", sent: "599 QX",
                        [q("W4CAE", "ABBE"), q("W4CAE", "ABBE", "40m", "SSB"), q("WW4SF", "ABBE"),
                         q("K4YTZ", "ABBE", "20m"), q("W4CAE", "ABBE")])
        #expect(r.points == [2, 2, 2, 2, 0])
        #expect(r.mults == [1, 1, 0, 1, 0])
        #expect(r.score == [8, 3, 8 * 3 + 350 + 350 + 250 + 250])
    }

    /// South Dakota: CW 2 points, phone and digital 1 point; 100 points once for W0OJY, added after the multiplication.
    @Test func southDakotaPointsAndBonusStation() throws {
        let r = try run("south-dakota-qso-party", sent: "599 QX",
                        [q("W0OJY", "AURO"), q("W0OJY", "AURO", "20m", "SSB"), q("W0ABC", "AURO", "20m", "RTTY")])
        #expect(r.points == [2, 1, 1])
        #expect(r.score == [4, 1, 4 + 100])
    }

    /// Wisconsin: power multiplier (high 1, low 1.5, QRP 2), W9FK 100 points per band and mode below 50 MHz, not multiplied.
    @Test func wisconsinPowerMultiplierAndBonusStation() throws {
        let qsos = [q("W9FK", "ADA"), q("W9FK", "ADA", "6m")]
        #expect(try run("wisconsin-qso-party", power: "HIGH", sent: "QX", qsos).score == [8, 1, 4 + 100])
        #expect(try run("wisconsin-qso-party", power: "LOW", sent: "QX", qsos).score == [12, 1, 6 + 100])
        #expect(try run("wisconsin-qso-party", power: "QRP", sent: "QX", qsos).score == [16, 1, 8 + 100])
    }

    /// SARL 80 m QSO party: the exchange is RS and the operator's name, 10 points for South Africa, 15 elsewhere.
    @Test func sarl80mExchangeIsReportAndName() throws {
        let d = try definition("sarl-80m-qso-party")
        #expect((d.exchange?.sent ?? []).compactMap { $0?.id } == ["rst", "name"])
        #expect((d.exchange?.received ?? []).compactMap { $0?.id } == ["rst", "name"])
        let r = try run("sarl-80m-qso-party", sent: "59 BOB",
                        [("ZS1ABC", [("name", "JOHN")], "80m", "SSB"), ("DL1ABC", [("name", "HANS")], "80m", "SSB")])
        #expect(r.points == [10, 15])
    }

    /// The ZS QSO parties: the club station lists of the sponsors, 5 points for every CW contact of the ZS4 party and
    /// one contact per station in the ZS1 party.
    @Test func zsQsoPartiesClubStationsAndCwPoints() throws {
        #expect(try run("zs1-qso-party", sent: "599 WC", [q("ZS1WK", "FS")]).points == [5])
        #expect(try run("zs3-qso-party", sent: "599 WC", [q("ZR3VDK", "FS")]).points == [5])
        #expect(try run("zs5-qso-party", sent: "599 WC", [q("ZS5HAC", "FS")]).points == [5])
        let zs4 = try run("zs4-qso-party", sent: "599 FS", [q("ZS6ABC", "GP"), q("ZS6ABC", "GP", "40m", "SSB")])
        #expect(zs4.points == [5, 1])
        let zs1 = try run("zs1-qso-party", sent: "599 WC", [q("ZS1ABC", "WC"), q("ZS1ABC", "WC", "40m", "SSB")])
        #expect(zs1.points == [2, 0], "one contact per station")
    }

    /// Stations inside the region count each county once: Idaho stations count Idaho as a state and no counties; for
    /// Louisiana, New Jersey and North Dakota stations a county is not counted a second time as a state; South
    /// Carolina stations count the counties as well as the home state.
    @Test func inStateStationsCountCountiesOnce() throws {
        let idaho = try run("idaho-qso-party", sent: "ADA",
                            [q("W7ABC", "ADA"), q("W7DEF", "BAN"), q("W1AW", "CT"), q("VE3ABC", "ON")])
        #expect(idaho.mults == [1, 0, 1, 1], "Idaho once as a state, then CT and ON")
        let louisiana = try run("louisiana-qso-party", sent: "599 ACAD", [q("W5ABC", "ALLE"), q("W5DEF", "ASCE"), q("W1AW", "CT")])
        #expect(louisiana.mults == [1, 1, 1])
        let newJersey = try run("new-jersey-qso-party", sent: "599 ATLA", [q("W2ABC", "BERG"), q("W2DEF", "BURL"), q("W1AW", "CT")])
        #expect(newJersey.mults == [1, 1, 1])
        let northDakota = try run("north-dakota-qso-party", sent: "599 ADM", [q("W0ABC", "BLL"), q("W0DEF", "BOT"), q("W1AW", "CT")])
        #expect(northDakota.mults == [1, 1, 1])
        let southCarolina = try run("south-carolina-qso-party", sent: "599 ABBE", [q("W4ABC", "AIKE"), q("W4DEF", "ALLE")])
        #expect(southCarolina.mults == [2, 1], "county and state, then the next county")
    }
}
