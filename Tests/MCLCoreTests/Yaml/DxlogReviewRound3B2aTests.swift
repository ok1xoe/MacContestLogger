import Foundation
import Testing
@testable import MCLCore

/// Round 3 of the review of the hand-translated definitions (batch 2, part 2) against the official rules (MCL-226):
/// the corrected rules are exercised here, the pinned sample scores stay in `dxlog-batch2-samples.json`.
@Suite struct DxlogReviewRound3B2aTests {

    typealias Batch = DxlogBatchOneDefinitionsTests

    static func definition(_ id: String) throws -> ContestDefinition {
        try ContestDefinitionLoader.loadFile(PublishedContestDataTests.root.appendingPathComponent("contests/\(id).yaml"))
    }

    static let verified = [
        "iac-vhf", "iowa-qso-party", "iparc-contest", "kansas-qso-party", "naranja-cw", "nebraska-qso-party",
        "nevada-qso-party", "new-hampshire-qso-party", "north-carolina-qso-party", "oe-not-und-katfunk-uebung",
        "old-new-year", "orari-dx-dx-stations", "orari-dx-yb-stations", "popov-memorial", "rcc-cup",
    ]

    /// The verified definitions name their organizer and carry a real description, not the conversion's template.
    @Test(arguments: verified) func verifiedDefinitionsNameTheirOrganizer(id: String) throws {
        let metadata = try Self.definition(id).metadata
        let organizer: String = metadata?.organizer ?? ""
        let url: String = metadata?.officialUrl ?? ""
        let description: String = metadata?.description ?? ""
        #expect(!organizer.isEmpty, "\(id): organizer")
        #expect(!url.isEmpty, "\(id): official URL")
        #expect(!description.contains("Score: QSO points times multipliers"), "\(id): real description")
        #expect(!description.contains("exchange value"), "\(id): real description")
    }

    private static func log(_ s: ContestSession, _ call: String, _ fields: [(String, String)], band: String = "80m",
                            mode: String = "CW", _ minute: Int64 = 0, sent: String = "599 QX") throws -> ContestSession.LogResult {
        try CalendarContestDefinitionsTests.log(s, call, fields, band: band, mode: mode, minute: minute, sent: sent)
    }

    /// Nevada: an HF SSB QSO is worth 2 points, CW and digital 3.
    @Test func nevadaSsbIsWorthTwoPoints() throws {
        let s = try Batch.session("nevada-qso-party", own: "OK1XOE")
        let ssb = try Self.log(s, "W1AW", [("exch", "NVCAR")], band: "40m", mode: "SSB", 0)
        #expect(Int(ssb.points) == 2)
        let cw = try Self.log(s, "W1ABC", [("exch", "NVCAR")], band: "40m", mode: "CW", 1)
        #expect(Int(cw.points) == 3)
    }

    /// New Hampshire: CW and phone only, on 80-10 m (no 6 m, 2 m).
    @Test func newHampshireBandsAndModes() throws {
        let definition = try Self.definition("new-hampshire-qso-party")
        #expect(definition.bands == ["80m", "40m", "20m", "15m", "10m"])
        #expect(definition.modes == ["CW", "SSB", "FM"])
        let s = try Batch.session("new-hampshire-qso-party", own: "OK1XOE")
        #expect(Int(try Self.log(s, "W1AW", [("exch", "BEL")], mode: "CW", 0).points) == 2)
        #expect(Int(try Self.log(s, "W1ABC", [("exch", "BEL")], mode: "SSB", 1).points) == 1)
    }

    /// North Carolina: 80-2 m (no 160 m); six bonus stations of 50 points and 200 more for the sweep, added after
    /// the multiplication.
    @Test func northCarolinaBandsAndBonusStations() throws {
        let definition = try Self.definition("north-carolina-qso-party")
        #expect(definition.bands == ["80m", "40m", "20m", "15m", "10m", "6m", "2m"])
        func total(_ calls: [String]) throws -> Int {
            let s = try Batch.session("north-carolina-qso-party", own: "OK1XOE")
            for (index, call) in calls.enumerated() {
                _ = try Self.log(s, call, [("exch", "ALA")], mode: "CW", Int64(index), sent: "QX")
            }
            return Int(try s.score().total)
        }
        let plain = ["W1AA", "W1AB", "W1AC", "W1AD", "W1AE", "W1AF"]
        let bonus = ["N4H", "N4I", "N4K", "N4E", "N4N", "N4C"]
        #expect(try total(Array(bonus.prefix(1))) - total(Array(plain.prefix(1))) == 50)
        #expect(try total(bonus) - total(plain) == 6 * 50 + 200, "a sweep of all six stations adds 200")
    }

    /// Nebraska: a phone QSO is worth 1 point (the summary sheet: phone 1, CW 3, digital 1).
    @Test func nebraskaPhoneIsWorthOnePoint() throws {
        let s = try Batch.session("nebraska-qso-party", own: "OK1XOE")
        let phone = try Self.log(s, "W1AW", [("exch", "ADMS")], band: "40m", mode: "SSB", 0)
        #expect(Int(phone.points) == 1)
        let cw = try Self.log(s, "W1ABC", [("exch", "ADMS")], band: "40m", mode: "CW", 1)
        #expect(Int(cw.points) == 3)
    }

    /// Kansas: phone 2, CW 3, and 100 bonus points once for KS0KS.
    @Test func kansasPointsAndBonusStation() throws {
        let s = try Batch.session("kansas-qso-party", own: "OK1XOE")
        #expect(Int(try Self.log(s, "W1AW", [("exch", "ALL")], mode: "SSB", 0).points) == 2)
        let bonus = try Self.log(s, "KS0KS", [("exch", "SHA")], mode: "CW", 1)
        #expect(Int(bonus.points) == 3)
        #expect(Int(try s.score().total) == (2 + 3) * 2 + 100)
    }

    /// Iowa: phone 1, CW 2; the multipliers count once, not per band.
    @Test func iowaPointsAndMultipliersCountOnce() throws {
        let s = try Batch.session("iowa-qso-party", own: "OK1XOE")
        let phone = try Self.log(s, "W1AW", [("exch", "ADM")], band: "80m", mode: "SSB", 0)
        #expect(Int(phone.points) == 1 && SessionFixture.newMultipliers(phone) == 1)
        let cw = try Self.log(s, "W1ABC", [("exch", "ADM")], band: "40m", mode: "CW", 1)
        #expect(Int(cw.points) == 2 && SessionFixture.newMultipliers(cw) == 0, "a county counts once over all bands")
    }

    /// IAC: the sent exchange is the report and the locator (no serial number), the received one report and
    /// locator (no name).
    @Test func iacExchangeIsReportAndLocator() throws {
        let definition = try Self.definition("iac-vhf")
        #expect((definition.exchange?.sent ?? []).map { $0?.id ?? "" } == ["rst", "grid"])
        #expect((definition.exchange?.received ?? []).map { $0?.id ?? "" } == ["rst", "grid"])
        let s = try Batch.session("iac-vhf", own: "OK1XOE")
        let qso = try Self.log(s, "OK1ABC", [("grid", "JO62AB")], band: "2m", mode: "SSB", 0, sent: "599 JO70AA")
        #expect(Int(qso.points) > 0)
    }

    /// IPARC: a station may be worked on each band and each mode (CW on Saturday, SSB on Sunday).
    @Test func iparcDupesAreScopedByBandAndMode() throws {
        let s = try Batch.session("iparc-contest", own: "OK1XOE")
        let fields = [("nr", "12"), ("exch", "IPA"), ("exch2", "CT")]
        let cw = try Self.log(s, "KH6ABC", fields, mode: "CW", 0, sent: "599 1 QX")
        #expect(!cw.dupe)
        let ssb = try Self.log(s, "KH6ABC", fields, mode: "SSB", 1, sent: "599 1 QX")
        #expect(!ssb.dupe, "the same station on the other mode is valid")
        let again = try Self.log(s, "KH6ABC", fields, mode: "CW", 2, sent: "599 1 QX")
        #expect(again.dupe)
    }

    /// IPARC: the serial number restarts for each mode (`numbering: { perMode: true }`, engine level 2).
    @Test func iparcNumbersEachModeSeparately() throws {
        let definition = try Self.definition("iparc-contest")
        #expect(definition.numbering?.perMode == true)
        #expect(definition.numbering?.perBand == nil)
        #expect(definition.requires?.engine == 2)
    }

    /// AOEE: each Austrian federal state counts 2 multiplier points per band, each district 1; the sessions of three
    /// hours let the second period start with fresh dupes.
    @Test func aoeeFederalStatesCountTwoPoints() throws {
        let definition = try Self.definition("oe-not-und-katfunk-uebung")
        #expect(definition.period?.sessions?.minutes == 180)
        #expect(definition.period?.sessions?.resetDupes == nil)
        let s = try Batch.session("oe-not-und-katfunk-uebung", own: "OE1XOE")
        _ = try Self.log(s, "OE3ABC", [("exch", "AM")], mode: "CW", 0)
        #expect(Int(try s.score().total) == 1 * (1 + 2 * 1))
        _ = try Self.log(s, "OE7ABC", [("exch", "AM")], mode: "CW", 1)
        #expect(Int(try s.score().total) == 2 * (1 + 2 * 2))
        let foreign = try Self.log(s, "KH6ABC", [("exch", "AM")], mode: "CW", 2)
        #expect(SessionFixture.newMultipliers(foreign) == 0, "only Austrian prefixes are federal state multipliers")
    }

    /// Naranja: 80 and 40 m; provinces count per band, there is no DXCC multiplier.
    @Test func naranjaProvincesCountPerBand() throws {
        let definition = try Self.definition("naranja-cw")
        #expect(definition.bands == ["80m", "40m"])
        #expect((definition.multipliers ?? []).contains(where: { $0?.id == "countries" }) == false)
        let s = try Batch.session("naranja-cw", own: "EA5XOE")
        let first = try Self.log(s, "EA1ABC", [("exch", "M")], band: "80m", 0)
        #expect(SessionFixture.newMultipliers(first) == 2, "province and call area")
        let otherBand = try Self.log(s, "EA1DEF", [("exch", "M")], band: "40m", 1)
        #expect(SessionFixture.newMultipliers(otherBand) == 1, "the province counts again on the other band")
    }

    /// RCC Cup: ITU zones count per band and mode.
    @Test func rccCupZonesCountPerBandAndMode() throws {
        let s = try Batch.session("rcc-cup", own: "OK1XOE")
        let cw = try Self.log(s, "KH6ABC", [("zone", "28")], mode: "CW", 0)
        #expect(SessionFixture.newMultipliers(cw) == 1)
        let ssb = try Self.log(s, "KH6DEF", [("zone", "28")], mode: "SSB", 1)
        #expect(SessionFixture.newMultipliers(ssb) == 1, "the zone counts again on the other mode")
    }

    /// ORARI DX contest: one 24 hour Saturday from 0000 UTC; Old New Year: four hours from 0500 UTC.
    @Test func fixedPeriods() throws {
        for id in ["orari-dx-dx-stations", "orari-dx-yb-stations"] {
            let period = try Self.definition(id).period
            #expect(period?.durationHours == 24 && period?.startWeekday == "SAT" && period?.startTime == "0000", "\(id)")
        }
        let onyPeriod = try Self.definition("old-new-year").period
        #expect(onyPeriod?.durationHours == 4 && onyPeriod?.startTime == "0500")
    }
}
