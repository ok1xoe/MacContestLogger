import Foundation
import Testing
@testable import MCLCore

/// NAC microwave sessions (the Open class rules): 1 point per km times the band multiplier, 500 bonus points for each
/// large square on each band, each station once per band.
@Suite struct NacMicrowaveTests {

    static let at = Date(timeIntervalSince1970: 1_781_380_800)

    static func session() throws -> ContestSession {
        try ArrlVhfContestsTests.session("nac-microwave", myGrid: "JO70AA")
    }

    private func log(_ s: ContestSession, _ call: String, _ band: String, _ loc: String) throws -> ContestSession.LogResult {
        try s.log(call: call, band: band, mode: "SSB",
                  receivedRaw: SessionFixture.raw(("rst", "59"), ("loc", loc)), at: Self.at)
    }

    /// The same distance on every band: the points are the 2.3 GHz points scaled by the band multiplier.
    @Test func bandMultipliersFollowTheRules() throws {
        let s = try Self.session()
        let bands: [(String, Int)] = [("13cm", 2), ("9cm", 3), ("6cm", 4), ("3cm", 5), ("1.25cm", 6)]
        var base = 0
        for (band, factor) in bands {
            let qso = try log(s, "OZ1ABC", band, "JO60AA")
            if factor == 2 { base = Int(qso.points) / 2 }
            #expect(base > 100, "about one degree of latitude")
            #expect(Int(qso.points) == base * factor, Comment(rawValue: band))
        }
    }

    /// The 500 points come once for each large square on a band; a repeated square on the same band adds none.
    @Test func largeSquareBonusIsPerBand() throws {
        let s = try Self.session()
        let a = try log(s, "OZ1ABC", "13cm", "JO60AA")
        let b = try log(s, "OZ2ABC", "13cm", "JO60BB")
        _ = try log(s, "OZ1ABC", "3cm", "JO60AA")
        let score = try s.score()
        #expect(SessionFixture.newMultipliers(a) == 1 && SessionFixture.newMultipliers(b) == 0)
        #expect(score.multTotal == 2)
        #expect(score.total == score.qsoPoints + 1000)
    }

    /// A station counts once on a band, it may be worked again on another band.
    @Test func dupesArePerBand() throws {
        let s = try Self.session()
        let first = try log(s, "OZ1ABC", "13cm", "JO60AA")
        let again = try log(s, "OZ1ABC", "13cm", "JO60AA")
        let other = try log(s, "OZ1ABC", "9cm", "JO60AA")
        #expect(first.points > 0 && again.dupe && again.points == 0 && other.points > 0 && !other.dupe)
    }
}
