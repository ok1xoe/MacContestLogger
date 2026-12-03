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

    /// The definitions checked against rules found on archived or alternative pages name an organizer.
    @Test(arguments: ["ww-argentina-dx", "urc-dx-rtty", "illinois-qso-party", "missouri-qso-party", "nrrl-mgm-weekend"])
    func metadataNamesTheOrganizer(id: String) throws {
        let metadata = try #require(try Round.definition(id).metadata)
        #expect(!(metadata.organizer ?? "").isEmpty, "\(id): organizer")
        #expect(!(metadata.description ?? "").contains("Score: QSO points times multipliers"), "\(id)")
    }
}
