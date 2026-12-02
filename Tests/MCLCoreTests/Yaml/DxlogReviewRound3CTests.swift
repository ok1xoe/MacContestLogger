import Foundation
import Testing
@testable import MCLCore

/// The third review round of the converted definitions, group C (MCL-226): the corrected rules are exercised here,
/// the pinned sample scores stay in `dxlog-batch1-samples.json`.
@Suite struct DxlogReviewRound3CTests {

    typealias Batch = DxlogBatchOneDefinitionsTests

    static func definition(_ id: String) throws -> ContestDefinition {
        try ContestDefinitionLoader.loadFile(PublishedContestDataTests.root.appendingPathComponent("contests/\(id).yaml"))
    }

    static func log(_ s: ContestSession, _ call: String, _ fields: [(String, String)], band: String, mode: String = "CW",
                    _ minute: Int64, sent: String = "599 1") throws -> ContestSession.LogResult {
        try CalendarContestDefinitionsTests.log(s, call, fields, band: band, mode: mode, minute: minute, sent: sent)
    }

    /// Points of a distance contest: `ceil(km x factor)` with the own grid of the test session.
    static func kmPoints(_ grid: String, factor: Double) -> Int {
        Int((Maidenhead.distanceKm("JO70", grid) * factor).rounded(.up))
    }

    /// The contest period (UTC start and length) the rules fix.
    @Test(arguments: [
        ("aram-50mhz", 11, "1200"), ("argentina-40m", 2, "2130"), ("baltic-open-vushf", 6, "1500"),
        ("e7-6m-cup", 24, "1400"), ("e7-activity", 5, "0700"), ("firac-hf", 10, "0700"),
        ("iaru-r1-50mhz-f8sh-memorial", 24, "1400"), ("marconi-memorial-vhf", 24, "1400"),
        ("lz-day-of-radio", 24, "1400"), ("lz-dx-vhf-uhf", 24, "1400"), ("lz-vhf-field-day", 24, "1400"),
    ])
    func periodsFollowTheRules(id: String, hours: Int, start: String) throws {
        let period = try #require(try Self.definition(id).period)
        #expect(period.durationHours == hours && period.startTime == start, "\(id): period")
    }

    /// Every reviewed definition names its organizer and an official page.
    @Test(arguments: [
        "9kcc-15m", "aram-50mhz", "argentina-40m", "baltic-open-vushf", "darc-vus", "e7-6m-cup", "e7-activity", "firac-hf",
        "iaru-r1-50mhz-f8sh-memorial", "irts-vhf-uhf-counties", "latvian-80m-contest", "latvian-proclamation-contest",
        "lynx-dxg-vertical", "lz-day-of-radio", "lz-dx-vhf-uhf", "lz-vhf-field-day", "marconi-memorial-vhf",
    ])
    func reviewedDefinitionsCarryOrganizerAndUrl(id: String) throws {
        let metadata = try #require(try Self.definition(id).metadata)
        #expect(!(metadata.organizer ?? "").isEmpty, "\(id): organizer")
        #expect((metadata.officialUrl ?? "").hasPrefix("http"), "\(id): official URL")
        #expect(!(metadata.description ?? "").contains("Score: QSO points"), "\(id): a real description")
    }

    /// ARAM six metres: AM is a permitted mode; every 4-character grid counts once.
    @Test func aramAllowsAmAndCountsFourCharacterGrids() throws {
        #expect(try Self.definition("aram-50mhz").modes == ["CW", "AM", "SSB", "FM"])
        let s = try Batch.session("aram-50mhz", own: "OK1XOE")
        let first = try Self.log(s, "CT1ABC", [("nr", "1"), ("grid", "IN51AB")], band: "6m", mode: "AM", 0, sent: "59 1 JO70AA")
        #expect(SessionFixture.newMultipliers(first) == 1 && first.points == Int32(Self.kmPoints("IN51AB", factor: 1)))
        let sameGrid = try Self.log(s, "CT2ABC", [("nr", "2"), ("grid", "IN51XX")], band: "6m", mode: "SSB", 1, sent: "59 2 JO70AA")
        #expect(SessionFixture.newMultipliers(sameGrid) == 0, "the second level grid IN51 counts once")
    }

    /// Baltic Open: 1, 2 and 4 points per kilometre on 144, 432 and 1296 MHz; Russia and Belarus are not valid.
    @Test func balticPointsPerBandAndRussiaBelarus() throws {
        let s = try Batch.session("baltic-open-vushf", own: "OK1XOE")
        let fields = [("nr", "1"), ("grid", "KO26AB")]
        let two = try Self.log(s, "ES1ABC", fields, band: "2m", 0)
        let seventy = try Self.log(s, "ES2ABC", fields, band: "70cm", 1)
        let twentyThree = try Self.log(s, "ES3ABC", fields, band: "23cm", 2)
        #expect(Int(two.points) == Self.kmPoints("KO26AB", factor: 1))
        #expect(Int(seventy.points) == Self.kmPoints("KO26AB", factor: 2))
        #expect(Int(twentyThree.points) == Self.kmPoints("KO26AB", factor: 4))
        let russia = try Self.log(s, "RA3ABC", fields, band: "2m", 3)
        let belarus = try Self.log(s, "EU1ABC", fields, band: "2m", 4)
        #expect(russia.points == 0 && belarus.points == 0, "contacts with Russia and Belarus are not valid")
    }

    /// Baltic Open: a QSO inside the same 6-character locator scores 3, 6 and 12 points.
    @Test func balticSameLocatorMinimumPoints() throws {
        let s = try Batch.session("baltic-open-vushf", own: "OK1XOE")
        let fields = [("nr", "1"), ("grid", "JO70AA")]
        #expect(Int(try Self.log(s, "OK1AAA", fields, band: "2m", 0).points) >= 3)
        #expect(Int(try Self.log(s, "OK1BBB", fields, band: "70cm", 1).points) >= 6)
        #expect(Int(try Self.log(s, "OK1CCC", fields, band: "23cm", 2).points) >= 12)
    }

    /// E7 Activity includes the 50 MHz band.
    @Test func e7ActivityIncludesSixMetres() throws {
        #expect(try Self.definition("e7-activity").bands == ["6m", "2m", "70cm"])
        let s = try Batch.session("e7-activity", own: "OK1XOE")
        let r = try Self.log(s, "E73ABC", [("nr", "1"), ("grid", "JN94AA")], band: "6m", 0)
        #expect(Int(r.points) == Self.kmPoints("JN94AA", factor: 1))
    }

    /// IRTS 2 m Counties: score = points x the EI/GI counties worked (SSB and FM together), 2 m only; a station may
    /// be worked once on each mode.
    @Test func irtsScoreMultipliesByCounties() throws {
        #expect(try Self.definition("irts-vhf-uhf-counties").bands == ["2m"])
        let s = try Batch.session("irts-vhf-uhf-counties", own: "OK1XOE")
        func qso(_ call: String, _ county: String, mode: String, _ minute: Int64) throws -> ContestSession.LogResult {
            try Self.log(s, call, [("nr", "1"), ("exch", county)], band: "2m", mode: mode, minute, sent: "59 1 DX")
        }
        let first = try qso("EI2ABC", "DUB", mode: "FM", 0)
        #expect(first.points == 4 && SessionFixture.newMultipliers(first) == 1)
        let second = try qso("EI3ABC", "COR", mode: "FM", 1)
        #expect(SessionFixture.newMultipliers(second) == 1)
        let otherMode = try qso("EI2ABC", "DUB", mode: "SSB", 2)
        #expect(!otherMode.dupe, "a station may be worked on both modes")
        #expect(SessionFixture.newMultipliers(otherMode) == 0, "a county counts once for both modes")
        let score = try s.score()
        #expect(Int(score.qsoPoints) == 12 && Int(score.multTotal) == 2 && Int(score.total) == 24)
    }

    /// The Latvian 80 m contests: a district counts once per round regardless of the mode (the Proclamation contest
    /// counted it once per mode).
    @Test(arguments: ["latvian-80m-contest", "latvian-proclamation-contest"])
    func latvianDistrictsCountOncePerRoundForAllModes(id: String) throws {
        let s = try Batch.session(id, own: "YL2XYZ")
        let cw = try Self.log(s, "YL2ABC", [("nr", "1"), ("exch", "AI")], band: "80m", mode: "CW", 0, sent: "1 RR")
        #expect(cw.points == 1 && SessionFixture.newMultipliers(cw) == 1)
        let ssb = try Self.log(s, "YL3ABC", [("nr", "2"), ("exch", "AI")], band: "80m", mode: "SSB", 1, sent: "2 RR")
        #expect(SessionFixture.newMultipliers(ssb) == 0, "\(id): a district counts once for CW and SSB together")
    }

    /// Lynx Vertical: EA1DX 5, last year's trophy winners 3, EA8 and EA9 2, everybody else 1.
    @Test func lynxPoints() throws {
        let s = try Batch.session("lynx-dxg-vertical", own: "OK1XOE")
        func points(_ call: String, _ minute: Int64) throws -> Int {
            Int(try Self.log(s, call, [("exch", "AB")], band: "40m", minute, sent: "599").points)
        }
        #expect(try points("EA1DX", 0) == 5)
        #expect(try points("EA7BWA", 1) == 3)
        #expect(try points("EA1BJE", 2) == 3)
        #expect(try points("EA8ABC", 3) == 2)
        #expect(try points("EA9ABC", 4) == 2)
        #expect(try points("EA4EM", 5) == 1, "no longer a bonus station")
        #expect(try points("DL1ABC", 6) == 1)
    }

    /// The BFRA VHF contests: 1 point per kilometre on 50 and 144 MHz, 2 on 432 MHz, 4 on 1.3 GHz, 8 on 2.3 GHz,
    /// 10 on 3.4 GHz, 12 on 5.7 GHz and 20 on 10 GHz.
    @Test(arguments: ["lz-day-of-radio", "lz-dx-vhf-uhf", "lz-vhf-field-day"])
    func lzPointsPerKilometrePerBand(id: String) throws {
        let s = try Batch.session(id, own: "OK1XOE")
        let factors: [(String, Double)] = [("6m", 1), ("2m", 1), ("70cm", 2), ("23cm", 4), ("13cm", 8), ("9cm", 10),
                                           ("6cm", 12), ("3cm", 20)]
        for (index, entry) in factors.enumerated() {
            let r = try Self.log(s, "LZ\(index + 1)ABC", [("nr", "1"), ("grid", "KN22PR")], band: entry.0, Int64(index))
            #expect(Int(r.points) == Self.kmPoints("KN22PR", factor: entry.1), "\(id): \(entry.0)")
        }
    }
}
