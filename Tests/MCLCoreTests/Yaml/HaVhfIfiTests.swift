import Foundation
import Testing
@testable import MCLCore

/// October 23 Youth Contest, VHF (HA VHF IFI), checked against the organizer's rules: the points of the age band
/// plus the distance, a multiplier for every different age per mode, one QSO per station, mode and 10 minute period,
/// and no points outside 09:00-09:59 UTC.
@Suite struct HaVhfIfiTests {

    typealias Batch = CalendarContestDefinitionsTests

    /// 09:00 UTC on a day of the contest (12:00 UTC minus three hours).
    static let nine: Int64 = 1_795_867_200 - 3 * 3600

    static func session() throws -> ContestSession {
        try Batch.session("ha-vhf-ifi", myCall: "OK1XOE", myGrid: "JN47AA")
    }

    @discardableResult
    static func log(_ s: ContestSession, _ call: String, age: String, grid: String = "JN87AA", mode: String = "SSB",
                    minute: Int64) throws -> ContestSession.LogResult {
        var raw = JavaLinkedMap<String>()
        raw.put("rst", "59")
        raw.put("exch", age)
        raw.put("grid", grid)
        return try s.log(call: call, band: "2m", mode: mode, receivedRaw: raw, atEpochSecond: nine + minute * 60,
                         exchangeSent: "59 17 JN47AA")
    }

    /// Points of one QSO with a station of the age, the same distance each time.
    static func points(_ age: String) throws -> Int {
        let s = try session()
        return try Int(log(s, "HA1AAA", age: age, minute: 0).points)
    }

    @Test func theAgeBandsGiveTheirBasePoints() throws {
        let reference = try Self.points("30")   // 100 + km
        let bands: [(String, Int)] = [
            ("05", 400), ("09", 400), ("10", 300), ("13", 300), ("14", 200), ("18", 200), ("19", 100), ("25", 100),
            ("26", 0), ("69", 0), ("70", 100), ("75", 100), ("76", 200), ("80", 200), ("81", 300), ("84", 300),
            ("85", 400), ("99", 400), ("101", 400),
        ]
        for (age, delta) in bands {
            #expect(try Self.points(age) - reference == delta, "age \(age)")
        }
        #expect(reference > 100, "the distance is added")
    }

    @Test func anAgeWithoutALeadingZeroIsPadded() throws {
        let definition = try Self.session().definition
        let age = try #require(definition.exchange?.received?.compactMap { $0 }.first { $0.id == "exch" })
        #expect(age.normalize == "pad(value, 2)")
        let engine = ExchangeEngine()
        #expect(try engine.parse(age, "7").valid)
        #expect(try engine.parse(age, "17").valid)
        #expect(try !engine.parse(age, "x7").valid)
    }

    /// Every different age once per mode: the same age in the other mode counts again, the same age twice does not.
    @Test func theMultiplierIsEveryDifferentAgePerMode() throws {
        let s = try Self.session()
        #expect(SessionFixture.newMultipliers(try Self.log(s, "HA1AAA", age: "17", minute: 0)) == 1)
        #expect(SessionFixture.newMultipliers(try Self.log(s, "HA1BBB", age: "17", minute: 1)) == 0)
        #expect(SessionFixture.newMultipliers(try Self.log(s, "HA1CCC", age: "42", minute: 2)) == 1)
        #expect(SessionFixture.newMultipliers(try Self.log(s, "HA1AAA", age: "17", mode: "CW", minute: 3)) == 1,
                "the same age in CW")
        #expect(try s.score().multTotal == 3)
    }

    @Test func aStationMayBeWorkedOncePerPeriodAndMode() throws {
        let s = try Self.session()
        #expect(try !Self.log(s, "HA1AAA", age: "17", minute: 0).dupe)
        #expect(try Self.log(s, "HA1AAA", age: "17", minute: 5).dupe, "the same period")
        #expect(try !Self.log(s, "HA1AAA", age: "17", mode: "CW", minute: 6).dupe, "another mode")
        #expect(try !Self.log(s, "HA1AAA", age: "17", minute: 10).dupe, "the next period")
    }

    @Test func aQsoOutsideTheHourScoresNothing() throws {
        let s = try Self.session()
        #expect(try Self.log(s, "HA1AAA", age: "17", minute: -5).points == 0)
        #expect(try Self.log(s, "HA1BBB", age: "17", minute: 60).points == 0)
        #expect(try Self.log(s, "HA1CCC", age: "17", minute: 59).points > 0)
    }

    @Test func theDefinitionIsInTheLevelTwoIndexOnly() throws {
        let root = PublishedContestDataTests.root
        let v2 = try String(contentsOf: root.appendingPathComponent("index-v2.txt"), encoding: .utf8)
        let v1 = try String(contentsOf: root.appendingPathComponent("index.txt"), encoding: .utf8)
        #expect(v2.contains("contests/ha-vhf-ifi.yaml\n"))
        #expect(!v1.contains("contests/ha-vhf-ifi.yaml"))
        #expect(PublishedContestDataTests.rc1Incompatible.contains("contests/ha-vhf-ifi.yaml"))
    }
}
