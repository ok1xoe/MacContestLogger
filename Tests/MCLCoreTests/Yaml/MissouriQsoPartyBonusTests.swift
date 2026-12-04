import Foundation
import Testing
@testable import MCLCore

/// Missouri QSO Party 2026: one bonus point for each valid QSO on 80 and 40 m from 14:00 to 20:00 UTC on both days,
/// at most 250, added after the multiplication (MCL-258).
@Suite struct MissouriQsoPartyBonusTests {

    /// `2026-11-28T00:00:00Z`, a Saturday (the definition has weekday windows, no dates of its own).
    private static let saturday: Int64 = 1_795_824_000

    private static func at(_ day: Int, _ hhmm: Int) -> Int64 {
        saturday + Int64(day) * 86_400 + Int64(hhmm / 100) * 3_600 + Int64(hhmm % 100) * 60
    }

    private static func session() throws -> ContestSession {
        let dxcc = try SessionFixture.dxcc()
        let root: URL = PublishedContestDataTests.root
        let registry = try MultiplierSetRegistry(dxcc: dxcc).loadDir(root.appendingPathComponent("multipliers"))
        let definition = try ContestDefinitionLoader.loadFile(root.appendingPathComponent("contests/missouri-qso-party.yaml"))
        return ContestSession(definition: definition, dxcc: dxcc, registry: registry, myCall: "W1AW", mySection: "CT")
    }

    @discardableResult
    private static func log(_ s: ContestSession, _ call: String, _ county: String, _ band: String, _ mode: String,
                            _ day: Int, _ hhmm: Int) throws -> ContestSession.LogResult {
        var raw = JavaLinkedMap<String>()
        raw.put("rst", "59")
        raw.put("exch", county)
        return try s.log(call: call, band: band, mode: mode, receivedRaw: raw, atEpochSecond: at(day, hhmm))
    }

    @Test func lowBandQsosInTheBonusHoursAddOnePointEach() throws {
        let s = try Self.session()
        try Self.log(s, "K0AAA", "ADR", "40m", "CW", 0, 1400)    // bonus
        try Self.log(s, "K0BBB", "BAR", "80m", "SSB", 1, 1959)   // bonus
        try Self.log(s, "K0CCC", "BOO", "40m", "CW", 0, 1359)    // before the first period: not workable
        try Self.log(s, "K0DDD", "BTN", "40m", "CW", 0, 2000)    // in the period, after the bonus hours
        try Self.log(s, "K0EEE", "BAT", "40m", "CW", 1, 100)     // Saturday night, in the period, no bonus
        try Self.log(s, "K0FFF", "BEN", "20m", "CW", 0, 1500)    // not a low band
        try Self.log(s, "K0GGG", "BOL", "40m", "CW", 1, 1400)    // second day, bonus
        let score = try s.score()
        // 2 + 1 + 2 + 2 + 2 + 2 QSO points, six counties
        #expect(score.qsoPoints == 11)
        #expect(score.multByGroup["lowband"] == 3)
        #expect(Int(score.total) == 100 + 11 * 6 + 3)
    }

    @Test func theSameStationCountsAgainOnAnotherBandOrMode() throws {
        let s = try Self.session()
        try Self.log(s, "K0AAA", "ADR", "40m", "CW", 0, 1500)
        let dupe = try Self.log(s, "K0AAA", "ADR", "40m", "CW", 0, 1510)
        #expect(dupe.dupe)
        try Self.log(s, "K0AAA", "ADR", "80m", "CW", 0, 1520)
        try Self.log(s, "K0AAA", "ADR", "40m", "SSB", 0, 1530)
        #expect(try s.score().multByGroup["lowband"] == 3)
    }

    @Test func theBonusIsLimitedTo250() throws {
        let s = try Self.session()
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        for i in 0..<300 {
            let call = "K0" + String(letters[i / 26]) + String(letters[i % 26]) + "Z"
            try Self.log(s, call, "ADR", "40m", "SSB", 0, 1500)
        }
        let score = try s.score()
        #expect(score.multByGroup["lowband"] == 300)
        #expect(Int(score.total) == 100 + 300 * 1 + 250)
    }
}
