import Foundation
import Testing
@testable import MCLCore

/// Hungarian youth contest, HF part (MRASZ announcement, six 10-minute periods in one hour on 80 m): QSO points by the
/// age of the worked operator, the different ages as multipliers in each mode, one QSO per station, period and mode.
@Suite struct HaHfIfiTests {

    /// 2026-10-23 07:00 UTC.
    static let start: Int64 = 1_792_738_800

    static func session() throws -> ContestSession {
        let s = try ArrlVhfContestsTests.session("ha-hf-ifi", myGrid: "JN97AA")
        // As the contest setup does: the periods are the sessions of the definition.
        s.setTour(Tour.fromDefinition(s.definition))
        return s
    }

    @discardableResult
    private func log(_ s: ContestSession, _ call: String, age: String, mode: String = "CW",
                     minute: Int64 = 0) throws -> ContestSession.LogResult {
        try s.log(call: call, band: "80m", mode: mode,
                  receivedRaw: SessionFixture.raw(("rst", "59"), ("age", age)),
                  atEpochSecond: Self.start + minute * 60, exchangeSent: "599 40")
    }

    /// The table of the announcement, at both ends of every row.
    @Test(arguments: [
        ("00", 5), ("09", 5), ("10", 4), ("13", 4), ("14", 3), ("18", 3), ("19", 2), ("25", 2),
        ("26", 1), ("69", 1), ("70", 2), ("75", 2), ("76", 3), ("80", 3), ("81", 4), ("84", 4),
        ("85", 5), ("99", 5),
    ] as [(String, Int)])
    func pointsFollowTheAgeTable(age: String, points: Int) throws {
        let s = try Self.session()
        let qso = try log(s, "HA3AB", age: age)
        #expect(Int(qso.points) == points, Comment(rawValue: "age \(age)"))
    }

    /// The same age counts once in each mode, a second station of that age adds no multiplier.
    @Test func agesAreMultipliersPerMode() throws {
        let s = try Self.session()
        let a = try log(s, "HA3AB", age: "17")
        let b = try log(s, "HA3AC", age: "17", minute: 1)
        let c = try log(s, "HA3AD", age: "17", mode: "SSB", minute: 2)
        let d = try log(s, "HA3AE", age: "42", minute: 3)
        #expect([a, b, c, d].map(SessionFixture.newMultipliers) == [1, 0, 1, 1])
        let score = try s.score()
        #expect(score.multTotal == 3)
        #expect(score.qsoPoints == 3 + 3 + 3 + 1)
        #expect(score.total == score.qsoPoints * 3)
    }

    /// A station is worked once per 10-minute period and mode: again in the next period, or in the other mode of the
    /// same period, it is a new QSO.
    @Test func dupesArePerPeriodAndMode() throws {
        let s = try Self.session()
        let first = try log(s, "HA3AB", age: "30", minute: 2)
        let again = try log(s, "HA3AB", age: "30", minute: 9)
        let nextPeriod = try log(s, "HA3AB", age: "30", minute: 10)
        let otherMode = try log(s, "HA3AB", age: "30", mode: "SSB", minute: 11)
        let sameAgain = try log(s, "HA3AB", age: "30", mode: "SSB", minute: 19)
        #expect(!first.dupe && again.dupe && again.points == 0)
        #expect(!nextPeriod.dupe && nextPeriod.points == 1)
        #expect(!otherMode.dupe && otherMode.points == 1)
        #expect(sameAgain.dupe)
    }

    /// The periods follow the clock minutes, so they hold whatever hour the contest is announced for.
    @Test func periodsFollowTheClockInAnyHour() throws {
        let s = try Self.session()
        let first = try log(s, "HA3AB", age: "30", minute: 5)
        let twoHoursLater = try log(s, "HA3AB", age: "30", minute: 125)
        let sameWindow = try log(s, "HA3AB", age: "30", minute: 126)
        #expect(!first.dupe && !twoHoursLater.dupe && sameWindow.dupe)
    }
}
