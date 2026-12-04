import Foundation
import Testing
@testable import MCLCore

/// `inPeriods` (MCL-231): a contest with a break between two operating periods. A QSO made in the break is logged
/// but does not count (`workable`).
@Suite struct InPeriodsTests {

    /// `2026-11-28T00:00:00Z`, a Saturday.
    static let saturday: Int64 = 1_795_824_000

    private static func at(_ dayOffset: Int, _ hhmm: Int) -> Int64 {
        saturday + Int64(dayOffset) * 86_400 + Int64(hhmm / 100) * 3_600 + Int64(hhmm % 100) * 60
    }

    private static func date(_ dayOffset: Int, _ hhmm: Int) -> Date {
        Date(timeIntervalSince1970: TimeInterval(at(dayOffset, hhmm)))
    }

    @Test func weekdayWindows() {
        let periods: [String?] = ["SAT 1600-SUN 0359", "SUN 1300-SUN 2159"]
        #expect(ConditionEvaluator.inPeriods(periods, Self.date(0, 1600)))
        #expect(ConditionEvaluator.inPeriods(periods, Self.date(0, 2359)))
        #expect(ConditionEvaluator.inPeriods(periods, Self.date(1, 359)))
        #expect(!ConditionEvaluator.inPeriods(periods, Self.date(1, 400)))
        #expect(!ConditionEvaluator.inPeriods(periods, Self.date(1, 1259)))
        #expect(ConditionEvaluator.inPeriods(periods, Self.date(1, 1300)))
        #expect(ConditionEvaluator.inPeriods(periods, Self.date(1, 2159)))
        #expect(!ConditionEvaluator.inPeriods(periods, Self.date(1, 2200)))
        // The same hours on another weekday are outside.
        #expect(!ConditionEvaluator.inPeriods(periods, Self.date(2, 1600)))
        #expect(!ConditionEvaluator.inPeriods(periods, Self.date(0, 1559)))
    }

    @Test func windowsMayWrapTheEndOfTheWeek() {
        #expect(ConditionEvaluator.inPeriods(["SUN 2200-MON 0100"], Self.date(1, 2330)))
        #expect(ConditionEvaluator.inPeriods(["SUN 2200-MON 0100"], Self.date(2, 100)))
        #expect(!ConditionEvaluator.inPeriods(["SUN 2200-MON 0100"], Self.date(2, 101)))
        #expect(ConditionEvaluator.inPeriods(["SUN 2200-SAT 0100"], Self.date(0, 100)))
    }

    @Test func unreadableWindowsNeverMatch() {
        for bad in ["1600-0359", "SAT 1600", "SAT 1600-SUN", "FOO 1600-SUN 0359", "SAT 2500-SUN 0100", "SAT16:00-SUN 0359"] {
            #expect(ConditionEvaluator.parseWeekWindow(bad) == nil, "\(bad)")
            #expect(!ConditionEvaluator.inPeriods([bad], Self.date(0, 1700)))
        }
        #expect(!ConditionEvaluator.inPeriods([], Self.date(0, 1700)))
        #expect(!ConditionEvaluator.inPeriods([nil], Self.date(0, 1700)))
        // Lower case and extra spaces are fine.
        #expect(ConditionEvaluator.inPeriods([" sat 1600 - sun 0359 "], Self.date(0, 1700)))
    }

    @Test func qsoInTheBreakDoesNotCount() throws {
        let yaml = """
            schemaVersion: 1
            requires: { engine: 2 }
            id: two-periods-test
            metadata: { name: "Two periods" }
            bands: [20m]
            modes: [CW]
            workable: { inPeriods: ["SAT 1600-SAT 1959", "SUN 1300-SUN 1659"] }
            exchange:
              sent:
                - { id: rst, type: RST, source: AUTO_RST }
              received:
                - { id: rst, type: RST, required: true }
            scoring:
              qsoPoints: { mode: FIRST_MATCH, default: 1 }
              total: "qsoPoints * multTotal"
            multipliers: [ { id: c, set: dxcc_entities, from: callsign, scope: PER_BAND } ]
            dupe: { scope: PER_BAND }
            """
        let s = try SessionFixture.session(yaml)
        func log(_ call: String, _ at: Int64) throws -> ContestSession.LogResult {
            try s.log(call: call, band: "20m", mode: "CW", receivedRaw: SessionFixture.raw(("rst", "599")),
                      atEpochSecond: at)
        }
        #expect(try log("DL1ABC", Self.at(0, 1730)).workable)
        let inBreak = try log("OK1ABC", Self.at(0, 2100))
        #expect(!inBreak.workable)
        #expect(inBreak.points == 0)
        #expect(inBreak.multipliers.isEmpty)
        #expect(try log("G3ABC", Self.at(1, 1300)).workable)
        #expect(try !log("F6ABC", Self.at(1, 1700)).workable)
        #expect(try s.score().qsoPoints == 2)
    }

    @Test func missouriQsoPartyHasBothPeriods() throws {
        let url = PublishedContestDataTests.root.appendingPathComponent("contests/missouri-qso-party.yaml")
        let definition = try ContestDefinitionLoader.load(try Data(contentsOf: url))
        #expect(definition.requires?.engine == 2)
        #expect(definition.workable?.inPeriods == ["SAT 1400-SUN 0359", "SUN 1400-SUN 1959"])
        let periods = try #require(definition.workable?.inPeriods)
        // Saturday 14:00 to Sunday 04:00 UTC and Sunday 14:00 to 20:00 UTC (day offset 0 is a Saturday)
        #expect(ConditionEvaluator.inPeriods(periods, Self.date(0, 1400)))
        #expect(ConditionEvaluator.inPeriods(periods, Self.date(1, 359)))
        #expect(!ConditionEvaluator.inPeriods(periods, Self.date(1, 400)))
        #expect(!ConditionEvaluator.inPeriods(periods, Self.date(1, 1359)))
        #expect(ConditionEvaluator.inPeriods(periods, Self.date(1, 1959)))
        #expect(!ConditionEvaluator.inPeriods(periods, Self.date(1, 2000)))
    }

    @Test func theKeyIsEngineLevel2() {
        #expect(ContestDefinition.engineLevel2Keys.contains("inPeriods"))
    }

    /// Every published definition with `inPeriods` has only readable windows, and the published calendar's
    /// intervals of its contests lie inside them (the calendar already has the periods; the definition decides which
    /// QSOs count).
    @Test func publishedPeriodsAreReadableAndAgreeWithTheCalendar() throws {
        let root = PublishedContestDataTests.root
        var checked = 0
        var windowsOf: [String: [(Int, Int)]] = [:]
        for path in try PublishedContestDataTests.files("contests") {
            let text = try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
            guard text.contains("inPeriods:") else { continue }
            let definition = try ContestDefinitionLoader.load(Data(text.utf8))
            #expect(definition.requires?.engine == 2, "\(path)")
            let lists = Self.periodLists(definition.workable)
            #expect(!lists.isEmpty, "\(path): inPeriods is not at the top of workable")
            var windows: [(Int, Int)] = []
            for list in lists {
                #expect(list.count >= 2, "\(path): a break needs at least two periods")
                for case let window? in list {
                    let parsed = ConditionEvaluator.parseWeekWindow(window)
                    #expect(parsed != nil, "\(path): \(window)")
                    if let parsed { windows.append(parsed) }
                }
            }
            windowsOf[definition.id ?? path] = windows
            checked += 1
        }
        #expect(checked >= 10)

        let data = try Data(contentsOf: root.deletingLastPathComponent().appendingPathComponent("contest-data/calendar/calendar.json"))
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let events = object["events"] as? [[String: Any]] ?? []
        let formatter = ISO8601DateFormatter()
        func inside(_ date: Date, _ windows: [(Int, Int)]) -> Bool {
            let seconds = Int64(date.timeIntervalSince1970)
            let epochDay = (seconds - (((seconds % 86_400) + 86_400) % 86_400)) / 86_400
            let now = Int(((epochDay + 3) % 7 + 7) % 7) * 1_440 + Int(((seconds % 86_400) + 86_400) % 86_400 / 60)
            return windows.contains { $0.0 <= $0.1 ? ($0.0...$0.1).contains(now) : (now >= $0.0 || now <= $0.1) }
        }
        for event in events {
            guard let id = event["definitionId"] as? String, let windows = windowsOf[id] else { continue }
            for interval in event["intervals"] as? [[String: String]] ?? [] {
                guard let start = interval["start"].flatMap(formatter.date), let end = interval["end"].flatMap(formatter.date)
                else { continue }
                #expect(inside(start, windows), "\(event["id"] ?? id): start \(interval["start"] ?? "")")
                #expect(inside(end.addingTimeInterval(-60), windows), "\(event["id"] ?? id): end \(interval["end"] ?? "")")
            }
        }
    }

    /// The `inPeriods` lists of the top level of a `workable` condition (directly or in its `allOf`, or per alternative of
    /// its `anyOf` as in NRRL Vintertest, where each mode has periods of its own).
    private static func periodLists(_ condition: ContestDefinition.Condition?) -> [[String?]] {
        guard let condition else { return [] }
        var lists: [[String?]] = condition.inPeriods.map { [$0] } ?? []
        for case let inner? in condition.allOf ?? [] { lists += periodLists(inner) }
        for case let inner? in condition.anyOf ?? [] { lists += periodLists(inner) }
        return lists
    }
}
