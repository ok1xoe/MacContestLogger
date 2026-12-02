import Foundation
import Testing
@testable import MCLCore

/// Round 3 of the review of the hand-translated definitions (batch 2, part 3) against the official rules (MCL-226):
/// the corrected rules are exercised here, the pinned sample scores stay in `dxlog-batch2-samples.json`.
@Suite struct DxlogReviewRound3B2bTests {

    typealias Construct = DxlogBatchTwoConstructTests

    static func definition(_ id: String) throws -> ContestDefinition {
        try ContestDefinitionLoader.loadFile(PublishedContestDataTests.root.appendingPathComponent("contests/\(id).yaml"))
    }

    /// The definitions checked against the sponsors' rules carry a real organizer, an address of the rules and a
    /// description that is not the generated summary.
    static let verified: [String] = [
        "rsgb-ssb-field-day", "rsgb-ukac-vushf", "rsgb-vhf-christmas-cumulatives", "rsgb-vhf-national-field-day",
        "russian-radio-team-championship", "russian-ww-multimode", "russian-ww-psk", "rybnickie", "sartg-ww-rtty",
        "sp-otc", "ssa-jultest", "ta-ww-dx-cw", "ta-ww-dx-rtty", "triathlon-dx", "veteran-cw-yu", "vidovdan",
        "washington-state-qso-party", "ylrl-dx-na-yl-anniversary", "ylrl-yl-om", "zagreb-fm",
    ]

    @Test(arguments: verified) func verifiedDefinitionsNameTheirOrganizerAndRules(id: String) throws {
        let metadata = try Self.definition(id).metadata
        let organizer: String = metadata?.organizer ?? ""
        #expect(!organizer.isEmpty, "\(id): organizer")
        let url: String = metadata?.officialUrl ?? ""
        #expect(url.hasPrefix("http"), "\(id): address of the rules")
        let description: String = metadata?.description ?? ""
        #expect(description.count > 150, "\(id): a real description")
        #expect(!description.contains("QSO points times multipliers."), "\(id): not the generated summary")
    }

    /// The fixed periods of the contests: weekday, start and length from the rules.
    @Test func periodsFollowTheRules() throws {
        func period(_ id: String) throws -> (Int?, String?, String?) {
            let p = try Self.definition(id).period
            return (p?.durationHours, p?.startWeekday, p?.startTime)
        }
        #expect(try period("rsgb-ssb-field-day") == (24, "SAT", "1300"))
        #expect(try period("rsgb-vhf-national-field-day") == (24, "SAT", "1400"))
        #expect(try period("russian-radio-team-championship") == (8, "SAT", "0700"))
        #expect(try period("russian-ww-multimode") == (24, "SAT", "1200"))
        #expect(try period("russian-ww-psk") == (24, "SAT", "1200"))
        #expect(try period("sartg-ww-rtty") == (40, "SAT", "0000"))
        #expect(try period("sp-otc") == (1, "SUN", "0600"))
        #expect(try period("ssa-jultest") == (2, nil, "0800"))
        #expect(try period("ta-ww-dx-cw") == (48, "SAT", "0000"))
        #expect(try period("ta-ww-dx-rtty") == (48, "SAT", "0000"))
        #expect(try period("triathlon-dx") == (24, "SAT", "0000"))
        #expect(try period("washington-state-qso-party") == (32, "SAT", "1600"))
        #expect(try period("ylrl-yl-om") == (48, nil, "0000"))
        #expect(try period("ylrl-dx-na-yl-anniversary") == (36, nil, "1400"))
        #expect(try Self.definition("ssa-jultest").period?.durationMinutes == 90)
    }

    /// Zagreb FM: one continuous period from 14:00 UTC Saturday to 14:00 UTC Sunday, not six hour sessions.
    @Test func zagrebFmIsOneContinuousPeriod() throws {
        let period = try Self.definition("zagreb-fm").period
        #expect(period?.sessions == nil)
        #expect(period?.durationHours == 24 && period?.startWeekday == "SAT" && period?.startTime == "1400")
    }

    /// TA-WW-DX: the CW contest is CW only (SSB and RTTY are separate contests).
    @Test func taWwDxCwIsCwOnly() throws {
        #expect(try Self.definition("ta-ww-dx-cw").modes == ["CW"])
        #expect(try Self.definition("ta-ww-dx-rtty").modes == ["RTTY"])
    }

    /// RRTC (current rules): 1 point for a team, 2 for the own ITU zone, 3 for any other zone (no continent bonus);
    /// a station is worked once per band whatever the mode.
    @Test func rrtcPointsAndDupes() throws {
        let s = try Construct.session("russian-radio-team-championship", itu: "28")
        let sameZone = try Construct.log(s, "DL1ABC", [("zone", "28")], band: "20m", sent: "599 28")
        #expect(Int(sameZone.points) == 2)
        let otherZone = try Construct.log(s, "W1AW", [("zone", "8")], band: "20m", minute: 1, sent: "599 28")
        #expect(Int(otherZone.points) == 3, "no extra points for another continent")
        let ja = try Construct.log(s, "JA1ABC", [("zone", "45")], band: "20m", minute: 2, sent: "599 28")
        #expect(Int(ja.points) == 3)
        let team = try Construct.log(s, "RW3XYZ", [("zone", "ABC")], band: "20m", minute: 3, sent: "599 28")
        #expect(Int(team.points) == 1 && SessionFixture.newMultipliers(team) == 1)
        let other = try Construct.log(s, "DL1ABC", [("zone", "28")], band: "20m", mode: "SSB", minute: 4, sent: "599 28")
        #expect(other.dupe, "the same station on the same band is a dupe on the other mode, too")
        let otherBand = try Construct.log(s, "DL1ABC", [("zone", "28")], band: "15m", minute: 5, sent: "599 28")
        #expect(!otherBand.dupe)
    }

    /// SP-OTC: the club station SP0OTC gives 100 bonus points, 25 more when it sends OT.
    @Test func spOtcBonusStationSendingOt() throws {
        let s = try Construct.session("sp-otc")
        #expect(try Construct.log(s, "SP0OTC", [("exch", "30")], sent: "599 25").points == 130)
        let ot = try Construct.log(s, "SP0OTC", [("exch", "30"), ("exch2", "OT")], mode: "SSB", minute: 1, sent: "599 25")
        #expect(ot.points == 155, "years + 100 for SP0OTC + 25 for an OT member")
    }

    /// SSA Jultest: a Swedish station may be worked once per band and mode.
    @Test func jultestDupesAreScopedByBandAndMode() throws {
        let s = try Construct.session("ssa-jultest", own: "SM5XYZ")
        let first = try Construct.log(s, "SM3ABC", [("nr", "1"), ("exch", "LUCIA")], sent: "599 001")
        #expect(!first.dupe && Int(first.points) == 2)
        let ssb = try Construct.log(s, "SM3ABC", [("nr", "2"), ("exch", "KAFFE")], mode: "SSB", minute: 1, sent: "599 002")
        #expect(!ssb.dupe, "the other mode of the same band is a new QSO")
        let again = try Construct.log(s, "SM3ABC", [("nr", "3"), ("exch", "KAFFE")], mode: "SSB", minute: 2, sent: "599 003")
        #expect(again.dupe)
        let band = try Construct.log(s, "SM3ABC", [("nr", "4"), ("exch", "KAFFE")], band: "40m", minute: 3, sent: "599 004")
        #expect(!band.dupe)
    }

    /// YL-OM Contest: a station counts once per band and mode, multipliers once per mode over all bands.
    @Test func ylOmCountsMultipliersPerMode() throws {
        let s = try Construct.session("ylrl-yl-om", own: "OK1XOE")
        let first = try Construct.log(s, "W1AW", [("nr", "1"), ("exch", "CT")], band: "20m", sent: "59 001 OK")
        #expect(SessionFixture.newMultipliers(first) == 1)
        let otherBand = try Construct.log(s, "K1ABC", [("nr", "2"), ("exch", "CT")], band: "40m", minute: 1, sent: "59 002 OK")
        #expect(SessionFixture.newMultipliers(otherBand) == 0, "a section counts once per mode, not per band")
        let otherMode = try Construct.log(s, "K1DEF", [("nr", "3"), ("exch", "CT")], band: "40m", mode: "SSB", minute: 2, sent: "59 003 OK")
        #expect(SessionFixture.newMultipliers(otherMode) == 1, "the other mode counts the section anew")
        let sameStation = try Construct.log(s, "W1AW", [("nr", "4"), ("exch", "CT")], band: "20m", mode: "SSB", minute: 3, sent: "59 004 OK")
        #expect(!sameStation.dupe, "a station may be worked on each band and mode")
    }

    /// DX/NA-YL Anniversary: 1 point between stations of the ARRL sections and provinces (or of one continent),
    /// 2 points for a DX station; QRP x3 and low power x1.5 on the score (the points are scaled by 10).
    @Test func dxNaYlPointsByLocationAndPower() throws {
        let na = try Construct.session("ylrl-dx-na-yl-anniversary", own: "W1ABC")
        #expect(try Construct.log(na, "K2ABC", [("nr", "1"), ("exch", "NLI")], band: "20m", sent: "59 001 CT").points == 10)
        #expect(try Construct.log(na, "VE3ABC", [("nr", "2"), ("exch", "ON")], band: "20m", minute: 1, sent: "59 002 CT").points == 10)
        #expect(try Construct.log(na, "DL1ABC", [("nr", "3"), ("exch", "DL")], band: "20m", minute: 2, sent: "59 003 CT").points == 20,
                "a DX station is worth two points")
        let dx = try Construct.session("ylrl-dx-na-yl-anniversary", own: "OK1XOE")
        #expect(try Construct.log(dx, "OK2ABC", [("nr", "1"), ("exch", "OK")], band: "20m", sent: "59 001 OK").points == 10,
                "two stations of one continent")
        #expect(try Construct.log(dx, "W1AW", [("nr", "2"), ("exch", "CT")], band: "20m", minute: 1, sent: "59 002 OK").points == 20)
        let qrp = try Construct.session("ylrl-dx-na-yl-anniversary", own: "OK1XOE")
        qrp.setCategory(["POWER": "QRP"])
        #expect(try Construct.log(qrp, "W1AW", [("nr", "1"), ("exch", "CT")], band: "20m", sent: "59 001 OK").points == 60)
        let low = try Construct.session("ylrl-dx-na-yl-anniversary", own: "W1ABC")
        low.setCategory(["POWER": "LOW"])
        #expect(try Construct.log(low, "K2ABC", [("nr", "1"), ("exch", "NLI")], band: "20m", sent: "59 001 CT").points == 15)
    }
}
