import Foundation
import Testing
@testable import MCLCore

/// Definitions whose organizers' sites were unreachable in round 3 of the review (MCL-236) and whose rules were
/// found elsewhere.
@Suite struct DxlogReviewUnreachableTests {

    typealias Batch = DxlogBatchOneDefinitionsTests
    typealias Round = DxlogReviewRound3MTests

    /// World Wide Argentina DX: a grid locator is a multiplier once per band and mode.
    @Test func argentinaGridMultiplierIsPerBandAndMode() throws {
        let s = try Batch.session("ww-argentina-dx", own: "OK1XOE")
        let cw = try Round.log(s, "LU1AA", [("grid", "GF05")], band: "20m", mode: "CW", 0, sent: "599 JO62")
        let ssb = try Round.log(s, "LU2BB", [("grid", "GF05")], band: "20m", mode: "SSB", 1, sent: "59 JO62")
        let again = try Round.log(s, "LU3CC", [("grid", "GF05")], band: "20m", mode: "SSB", 2, sent: "59 JO62")
        #expect(SessionFixture.newMultipliers(cw) == 1 && SessionFixture.newMultipliers(ssb) == 1)
        #expect(SessionFixture.newMultipliers(again) == 0)
    }

    /// Illinois QSO Party: FM is a phone mode (1 point), the club stations W9AWE and W9OAB give 100 points each.
    @Test func illinoisPhonePointsAndBonusStations() throws {
        let s = try Batch.session("illinois-qso-party", own: "OK1XOE")
        let fm = try Round.log(s, "W1AW", [("exch", "ADAM")], band: "2m", mode: "FM", 0, sent: "59 QX")
        #expect(Int(fm.points) == 1)
        let cw = try Round.log(s, "W9AWE", [("exch", "ADAM")], band: "40m", mode: "CW", 1, sent: "599 QX")
        #expect(Int(cw.points) == 2)
        let score = try s.score()
        #expect(Int(score.total) >= 100, "the club station bonus is added")
    }

    /// NRRL MGM Weekend: open to stations worldwide, a QSO inside one square is worth 50 points.
    @Test func mgmWeekendScoresEveryoneAndSameSquareIsFifty() throws {
        let s = try Batch.session("nrrl-mgm-weekend", own: "OK1XOE")
        let dx = try Round.log(s, "OK1ABC", [("grid", "JO62")], band: "6m", mode: "FT8", 0, sent: "599 JO70")
        #expect(Int(dx.points) > 0)
        let same = try Round.log(s, "OK2ABC", [("grid", "JO70")], band: "6m", mode: "FT8", 1, sent: "599 JO70")
        #expect(Int(same.points) == 50)
    }

    /// URH-OB: every QSO is worth 100 points plus the distance, and a station is a multiplier once per mode of a round.
    @Test(arguments: ["urh-ob-cw", "urh-ob-ssb", "urh-ob-mixed"])
    func urhObPointsAreOneHundredPlusDistance(id: String) throws {
        let s = try Batch.session(id, own: "OK1XOE")
        let mode = id == "urh-ob-ssb" ? "SSB" : "CW"
        let sent = mode == "SSB" ? "JO70 59 1" : "JO70 599 1"
        let same = try Round.log(s, "OK2ABC", [("grid", "JO70"), ("nr", "12")], band: "2m", mode: mode, 0, sent: sent)
        #expect(Int(same.points) == 100, "a QSO inside one square scores the 100 points")
        let far = try Round.log(s, "DL1ABC", [("grid", "JO62"), ("nr", "13")], band: "2m", mode: mode, 1, sent: sent)
        #expect(Int(far.points) > 100 && Int(far.points) < 600)
    }

    /// KT Prvenstvo Srbije (YU KT Maraton): the CW and the SSB periods are scored apart, a last letter counts once in
    /// each, and the own last letter is no multiplier.
    @Test func yuKtMaratonScoresCwAndSsbApartAndSkipsTheOwnLetter() throws {
        let s = try Batch.session("yu-kt-maraton", own: "YU1XOE")
        let a = try Round.log(s, "YU1ABC", [("exch", "AL"), ("nr", "1")], band: "80m", mode: "CW", 0, sent: "599 1 BG")
        let b = try Round.log(s, "YU2DEC", [("exch", "NI"), ("nr", "2")], band: "80m", mode: "CW", 1, sent: "599 2 BG")
        let own = try Round.log(s, "YU3AAE", [("exch", "PA"), ("nr", "3")], band: "80m", mode: "CW", 2, sent: "599 3 BG")
        #expect(SessionFixture.newMultipliers(a) == 1)
        #expect(SessionFixture.newMultipliers(b) == 0, "the letter C was worked already")
        #expect(SessionFixture.newMultipliers(own) == 0, "the own last letter is no multiplier")
        let ssb = try Round.log(s, "YU4FGC", [("exch", "KG"), ("nr", "4")], band: "80m", mode: "SSB", 20, sent: "59 4 BG")
        #expect(SessionFixture.newMultipliers(ssb) == 1, "the letter counts again in the SSB periods")
        #expect(Int(a.points) == 3 && Int(ssb.points) == 2)
        let score = try s.score()
        #expect(Int(score.total) == (3 + 3 + 3) * 1 + 2 * 1)
    }

    /// KT Kup SRS: 2 points for CW and 1 for SSB, the registration codes count anew in every 30 minute period.
    @Test func ktKupCountsTheCodesAnewInEveryPeriod() throws {
        let s = try Batch.session("kt-kup-srbije", own: "YU1XOE")
        let a = try Round.log(s, "YU1ABC", [("exch", "AL"), ("nr", "1")], band: "80m", mode: "CW", 0, sent: "599 1 BG")
        let again = try Round.log(s, "YU2ABC", [("exch", "AL"), ("nr", "2")], band: "80m", mode: "CW", 1, sent: "599 2 BG")
        let next = try Round.log(s, "YU3ABC", [("exch", "AL"), ("nr", "3")], band: "80m", mode: "SSB", 31, sent: "59 3 BG")
        let ownCode = try Round.log(s, "YU4ABC", [("exch", "BG"), ("nr", "4")], band: "80m", mode: "SSB", 32, sent: "59 4 BG")
        #expect(Int(a.points) == 2 && Int(next.points) == 1)
        #expect(SessionFixture.newMultipliers(a) == 1 && SessionFixture.newMultipliers(again) == 0)
        #expect(SessionFixture.newMultipliers(next) == 1, "a new period counts the code again")
        #expect(SessionFixture.newMultipliers(ownCode) == 0, "the own code is no multiplier")
    }

    /// SL-Testen: five points for an SL station, a grid square is a multiplier once per band, CW and SSB are two
    /// classes with a series of their own.
    @Test func slTestenFivePointsForSlStationsAndSquaresPerBand() throws {
        let s = try Batch.session("sl-testen", own: "OK1XOE")
        let sl = try Round.log(s, "SL2ZC", [("grid", "JP70PT"), ("nr", "1")], band: "80m", mode: "CW", 0, sent: "599 1 JO70AA")
        let other = try Round.log(s, "SM5ABC", [("grid", "JP70QQ"), ("nr", "2")], band: "80m", mode: "CW", 1, sent: "599 2 JO70AA")
        let otherBand = try Round.log(s, "SM5DEF", [("grid", "JP70QQ"), ("nr", "3")], band: "40m", mode: "CW", 2, sent: "599 3 JO70AA")
        #expect(Int(sl.points) == 5 && Int(other.points) == 1)
        #expect(SessionFixture.newMultipliers(sl) == 1 && SessionFixture.newMultipliers(other) == 0)
        #expect(SessionFixture.newMultipliers(otherBand) == 1)
        #expect(try Self.definitionModes("sl-testen") == ["CW", "SSB"])
    }

    static func definitionModes(_ id: String) throws -> [String] {
        try Round.definition(id).modes?.compactMap { $0 } ?? []
    }

    /// Arktika Cup: a club number is a multiplier once whatever the band; a member is worth three points.
    @Test func arktikaCupMembersCountOncePerContest() throws {
        let s = try Batch.session("arktika-cup", own: "OK1XOE")
        let a = try Round.log(s, "RA3AAA", [("exch", "AC20")], band: "40m", mode: "SSB", 0, sent: "59 001")
        let b = try Round.log(s, "RA3AAA", [("exch", "AC20")], band: "20m", mode: "SSB", 1, sent: "59 002")
        #expect(Int(a.points) == 3)
        #expect(SessionFixture.newMultipliers(a) == 1 && SessionFixture.newMultipliers(b) == 0)
    }

    /// Polar Radioman: the two rounds are on the Friday evening and the Saturday morning, the time between does not
    /// score (checked on the published workable condition).
    @Test func polarRadiomanListsBothRounds() throws {
        let d = try Round.definition("polar-radioman")
        let windows = d.workable?.inPeriods?.compactMap { $0 } ?? []
        #expect(windows == ["FRI 1700-FRI 1959", "SAT 0600-SAT 0859"])
        #expect(d.bands?.compactMap { $0 }.contains("160m") == true)
    }

    /// Spring Polar Sprint: only the club numbers AC are multipliers.
    @Test func springPolarSprintMultiplierIsTheClubNumberPerBand() throws {
        let s = try Batch.session("spring-polar-sprint", own: "OK1XOE")
        let a = try Round.log(s, "RA3AAA", [("exch", "AC20")], band: "40m", mode: "CW", 0, sent: "599 001")
        let again = try Round.log(s, "RA3BBB", [("exch", "AC20")], band: "40m", mode: "SSB", 1, sent: "59 002")
        let band = try Round.log(s, "RA3CCC", [("exch", "AC20")], band: "20m", mode: "CW", 2, sent: "599 003")
        #expect(Int(a.points) == 3)
        #expect(SessionFixture.newMultipliers(a) == 1 && SessionFixture.newMultipliers(again) == 0)
        #expect(SessionFixture.newMultipliers(band) == 1)
    }

    /// EPC QSO Party: points by band and location, one multiplier per EPC number and band, five for a call ending in EPC.
    @Test func epcQsoPartyPointsAndMultipliers() throws {
        let s = try Batch.session("epc-psk63-qso-party", own: "OK1XOE")
        let home = try Round.log(s, "OK2ABC", [("exch", "123")], band: "20m", mode: "PSK", 0, sent: "599 100")
        let eu160 = try Round.log(s, "DL1ABC", [("exch", "124")], band: "160m", mode: "PSK", 1, sent: "599 100")
        let dx10 = try Round.log(s, "W1AW", [("exch", "125")], band: "10m", mode: "PSK", 2, sent: "599 100")
        #expect(Int(home.points) == 1 && Int(eu160.points) == 4 && Int(dx10.points) == 5)
        #expect(SessionFixture.newMultipliers(home) == 1)
        let same = try Round.log(s, "OK3ABC", [("exch", "123")], band: "20m", mode: "PSK", 3, sent: "599 100")
        let otherBand = try Round.log(s, "OK4ABC", [("exch", "123")], band: "40m", mode: "PSK", 4, sent: "599 100")
        #expect(SessionFixture.newMultipliers(same) == 0 && SessionFixture.newMultipliers(otherBand) == 1)
        let club = try Round.log(s, "DL0EPC", [("exch", "1")], band: "20m", mode: "PSK", 5, sent: "599 100")
        #expect(Int(club.points) == 2)
        let clubOnly = try Batch.session("epc-psk63-qso-party", own: "OK1XOE")
        _ = try Round.log(clubOnly, "DL0EPC", [("exch", "1")], band: "20m", mode: "PSK", 0, sent: "599 100")
        let t = try clubOnly.score(); #expect(Int(t.total) == 2 * 5, "five multipliers: \(t)")
    }

    /// EPC QSO Party: a number that is not on the EPC members list scores the QSO but counts no multiplier; a short
    /// number is padded to the five digits of the list; the call history fills the number of a member.
    @Test func epcQsoPartyChecksTheNumberAgainstTheMembersList() throws {
        let s = try Batch.session("epc-psk63-qso-party", own: "OK1XOE")
        let member = try Round.log(s, "DL1ABC", [("exch", "1")], band: "20m", mode: "PSK", 0, sent: "599 100")
        let again = try Round.log(s, "DL2ABC", [("exch", "00001")], band: "20m", mode: "PSK", 1, sent: "599 100")
        let unknown = try Round.log(s, "DL3ABC", [("exch", "99999")], band: "20m", mode: "PSK", 2, sent: "599 100")
        #expect(SessionFixture.newMultipliers(member) == 1, "1 is padded to 00001")
        #expect(SessionFixture.newMultipliers(again) == 0, "00001 is the same number")
        #expect(SessionFixture.newMultipliers(unknown) == 0 && Int(unknown.points) == 2, "not on the list: scored, no multiplier")
        #expect(Int(try s.score().total) == (2 + 2 + 2) * 1)
    }

    /// UK DX BPSK63: the DXDA number 0000 of the mobile stations is no multiplier, the QSO itself still scores
    /// (3 points with a UK station, 1 point otherwise); a real DXDA number counts once, whatever the band.
    @Test func ukDxBpsk63ZeroDxdaIsNoMultiplier() throws {
        let s = try Batch.session("uk-dx-bpsk63", own: "OK1XOE")
        let mobile = try Round.log(s, "G4ABC", [("exch", "0000")], band: "20m", mode: "PSK", 0, sent: "599 1234")
        #expect(Int(mobile.points) == 3 && SessionFixture.newMultipliers(mobile) == 0)
        let mobileOther = try Round.log(s, "DL1ABC", [("exch", "000")], band: "40m", mode: "PSK", 1, sent: "599 1234")
        #expect(Int(mobileOther.points) == 1 && SessionFixture.newMultipliers(mobileOther) == 0)
        let real = try Round.log(s, "DL2ABC", [("exch", "0102")], band: "20m", mode: "PSK", 2, sent: "599 1234")
        let otherBand = try Round.log(s, "DL3ABC", [("exch", "0102")], band: "15m", mode: "PSK", 3, sent: "599 1234")
        #expect(SessionFixture.newMultipliers(real) == 1 && SessionFixture.newMultipliers(otherBand) == 0)
        let score = try s.score()
        #expect(Int(score.total) == (3 + 1 + 1 + 1) * 1, "QSO points times one multiplier: \(score)")
    }

    /// The definitions checked against rules found on archived or alternative pages name an organizer.
    @Test(arguments: ["ww-argentina-dx", "urc-dx-rtty", "illinois-qso-party", "missouri-qso-party", "nrrl-mgm-weekend",
                                "urh-ob-cw", "urh-ob-ssb", "urh-ob-mixed", "kt-kup-srbije", "yu-kt-maraton", "puskas-kupa-vhf",
                                "rh-ob-cw", "rh-ob-ssb", "rh-ob-mixed", "sumadija-kup", "sl-testen", "yo-international-psk31",
                                "arktika-cup", "polar-radioman", "spring-polar-sprint", "moscow-cup-cw", "epc-psk63-qso-party",
                                "hamcation-qso-party", "aegean-rtty", "uk-dx-bpsk63", "bdm-rtty-ww", "polska-ww-bpsk63", "pota-activation", "wwff-activation", "uk-bota-activation", "jota-joti", "swiss-activity-contest", "nac-microwave", "ur-open-r", "ha-hf-ifi"])
    func metadataNamesTheOrganizer(id: String) throws {
        let metadata = try #require(try Round.definition(id).metadata)
        #expect(!(metadata.organizer ?? "").isEmpty, "\(id): organizer")
        #expect(!(metadata.description ?? "").contains("Score: QSO points times multipliers"), "\(id)")
    }
}
