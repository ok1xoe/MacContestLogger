import Foundation
import Testing
@testable import MCLCore

/// MCL-229: the mode group (`CW`, `PHONE`, `DIGI`) as a dupe / multiplier scope and as the condition `modeGroup`,
/// and the CQ-WE definition that scores the three categories separately.
@Suite struct ModeGroupScopeTests {

    @Test func groupsOfTheModes() {
        #expect(ModeGroup.name("CW") == "CW")
        for mode in ["SSB", "AM", "FM", "USB"] { #expect(ModeGroup.name(mode) == "PHONE", "\(mode)") }
        for mode in ["RTTY", "PSK", "FT8", "FT4", "DIGITAL"] { #expect(ModeGroup.name(mode) == "DIGI", "\(mode)") }
        #expect(ModeGroup.name(nil) == nil)
        #expect(ModeGroup.name("nonsense") == nil)
    }

    @Test func dupeKeyIsTheGroupWhenAsked() {
        let rtty = QsoContext(call: "W1AW", band: "20m", mode: "RTTY", received: JavaLinkedMap(), workedEntity: nil, ownEntity: nil, workedClass: nil)
        let psk = QsoContext(call: "W1AW", band: "20m", mode: "PSK", received: JavaLinkedMap(), workedEntity: nil, ownEntity: nil, workedClass: nil)
        #expect(ScopeKey.make(.PER_BAND_MODE, rtty, modeGroups: true) == "20m|DIGI")
        #expect(ScopeKey.make(.PER_MODE, rtty, modeGroups: true) == "DIGI")
        #expect(ScopeKey.make(.PER_BAND_MODE, rtty, modeGroups: true) == ScopeKey.make(.PER_BAND_MODE, psk, modeGroups: true))
        #expect(ScopeKey.make(.PER_BAND_MODE, rtty) != ScopeKey.make(.PER_BAND_MODE, psk))
        #expect(ScopeKey.make(.PER_BAND, rtty, modeGroups: true) == "20m")
    }

    @Test func scopeAndConditionLoadFromYaml() throws {
        #expect(ContestDefinition.engineLevel2Keys.contains("modeGroup"))
        #expect(ContestDefinition.engineLevel2Keys.contains("byModeGroup"))
        let url = PublishedContestDataTests.root.appendingPathComponent("contests/cq-we.yaml")
        let definition = try ContestDefinitionLoader.loadFile(url)
        #expect(definition.dupe?.byModeGroup == true && definition.dupe?.scope == .PER_BAND_MODE)
        #expect(definition.scoring?.parts?.count == 3)
    }

    private static func qso(_ s: ContestSession, _ call: String, _ mult: String, _ years: String, band: String = "20m",
                            mode: String, minute: Int64) throws -> ContestSession.LogResult {
        try DxlogBatchTwoConstructTests.log(s, call, [("name", "AB"), ("exch", mult), ("exch2", years)], band: band,
                                              mode: mode, minute: minute, sent: "QX AC")
    }

    /// The location code counts once per category, not per band; a station is a dupe per band and category (RTTY and
    /// PSK are one category); the total is the sum of the category scores.
    @Test func cqWeScoresTheCategoriesSeparately() throws {
        let s = try DxlogBatchTwoConstructTests.session("cq-we")
        let first = try Self.qso(s, "W1AAA", "AC", "10", mode: "CW", minute: 0)
        #expect(first.points == 10 && !first.dupe)
        _ = try Self.qso(s, "W1BBB", "AD", "5", mode: "CW", minute: 1)
        // The same location on another band in CW is not a new multiplier.
        let again = try Self.qso(s, "W1CCC", "AC", "3", band: "40m", mode: "CW", minute: 2)
        #expect(SessionFixture.newMultipliers(again) == 0)
        // Phone: AC is a multiplier again, in the phone category; the same station is not a dupe there.
        let ssb = try Self.qso(s, "W1AAA", "AC", "10", mode: "SSB", minute: 3)
        #expect(!ssb.dupe)
        #expect(SessionFixture.newMultipliers(ssb) == 1)
        // Digital: RTTY (after another station, see the consecutive rule), then PSK with the same station on the same
        // band is a dupe.
        _ = try Self.qso(s, "W1BBB", "AD", "5", mode: "SSB", minute: 4)
        let rtty = try Self.qso(s, "W1AAA", "AC", "10", mode: "RTTY", minute: 5)
        #expect(!rtty.dupe && SessionFixture.newMultipliers(rtty) == 1)
        let psk = try Self.qso(s, "W1AAA", "AC", "10", mode: "PSK", minute: 6)
        #expect(psk.dupe)
        let score = try s.score()
        // CW: (10 + 5 + 3) x 2 = 36, phone: (10 + 5) x 2 = 30, digital: 10 x 1; fewer than five QSOs: no incentive.
        #expect(score.total == 36 + 30 + 10, "total \(String(describing: score.total))")
    }

    /// The same station straight after the previous QSO on the same band in another category is a dupe (also while
    /// typing, `preview`); after another station in between, on another band, or in the same category it is not.
    @Test func cqWeForbidsTheSameStationConsecutivelyInOtherCategories() throws {
        let s = try DxlogBatchTwoConstructTests.session("cq-we")
        _ = try Self.qso(s, "W1AAA", "AC", "10", mode: "CW", minute: 0)
        let preview = try s.preview(call: "W1AAA", band: "20m", mode: "SSB", receivedRaw: JavaLinkedMap([("name", "AB"), ("exch", "AC"), ("exch2", "10")]))
        #expect(preview.dupe)
        let ssb = try Self.qso(s, "W1AAA", "AC", "10", mode: "SSB", minute: 1)
        #expect(ssb.dupe && ssb.points == 0)
        // The refused QSO is still the previous one: RTTY straight after it is consecutive again.
        #expect(try Self.qso(s, "W1AAA", "AC", "10", mode: "RTTY", minute: 2).dupe)
        // Another band, or another station in between, makes it allowed.
        #expect(try !Self.qso(s, "W1AAA", "AC", "10", band: "40m", mode: "SSB", minute: 3).dupe)
        _ = try Self.qso(s, "W1BBB", "AD", "5", band: "40m", mode: "SSB", minute: 4)
        #expect(try !Self.qso(s, "W1AAA", "AC", "10", band: "40m", mode: "RTTY", minute: 5).dupe)
    }

    /// The 100-point incentive is added to the CW and phone scores with at least five QSOs in the category, never to
    /// digital.
    @Test func cqWeAddsTheElectronicLogIncentiveFromFiveQsos() throws {
        let s = try DxlogBatchTwoConstructTests.session("cq-we")
        for index in 0..<4 {
            _ = try Self.qso(s, "W1A\(index)", "AC", "1", mode: "CW", minute: Int64(index))
        }
        // Four CW QSOs: 4 x 1 point, one multiplier, no incentive.
        #expect(try s.score().total == 4)
        _ = try Self.qso(s, "W1A4", "AC", "1", mode: "CW", minute: 4)
        #expect(try s.score().total == 5 + 100)
        for index in 0..<5 {
            _ = try Self.qso(s, "W2A\(index)", "AC", "1", mode: "SSB", minute: Int64(10 + index))
        }
        #expect(try s.score().total == 105 + 5 + 100)
        for index in 0..<6 {
            _ = try Self.qso(s, "W3A\(index)", "AC", "1", mode: "RTTY", minute: Int64(20 + index))
        }
        #expect(try s.score().total == 105 + 105 + 6, "digital gets no incentive")
    }
}
