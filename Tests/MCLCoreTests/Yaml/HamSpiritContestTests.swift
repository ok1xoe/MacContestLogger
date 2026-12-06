import Foundation
import Testing
@testable import MCLCore

/// HAM Spirit Contest, from the organizer's rules of 2025: RS(T) and the ITU zone with the locator field, points by
/// zone and continent, one multiplier per zone-and-field combination for each band and mode.
@Suite struct HamSpiritContestTests {

    typealias Batch = CalendarContestDefinitionsTests

    static let noon: Int64 = 1_795_867_200

    static func session(zone: String = "28") throws -> ContestSession {
        let dxcc = try Batch.dxcc()
        let root = PublishedContestDataTests.root
        let registry = try MultiplierSetRegistry(dxcc: dxcc).loadDir(root.appendingPathComponent("multipliers"))
        let definition = try ContestDefinitionLoader.loadFile(root.appendingPathComponent("contests/ham-spirit.yaml"))
        let session = ContestSession(definition: definition, dxcc: dxcc, registry: registry, myCall: "OK1XOE",
                                     myGrid: "JN79AA", myItuZone: zone)
        session.setTour(Tour.fromDefinition(definition))
        return session
    }

    @discardableResult
    static func log(_ s: ContestSession, _ call: String, _ exch: String, band: String = "20m", mode: String = "CW",
                    _ minute: Int64 = 0) throws -> ContestSession.LogResult {
        var raw = JavaLinkedMap<String>()
        raw.put("rst", mode == "CW" ? "599" : "59")
        raw.put("exch", exch)
        return try s.log(call: call, band: band, mode: mode, receivedRaw: raw, atEpochSecond: noon + minute * 60,
                         exchangeSent: "599 28JN")
    }

    @Test func bandsAndModesFollowTheRules() throws {
        let definition = try Self.session().definition
        #expect(definition.bands?.compactMap { $0 } == ["160m", "80m", "40m", "20m", "15m", "10m"])
        #expect(definition.modes?.compactMap { $0 } == ["CW", "SSB"])
        #expect(definition.cabrillo?.contestName == "HAM-SPIRIT")
    }

    /// 1 for my own ITU zone, 2 for another zone of my continent, 3 for another continent, 4 for a /MM station.
    @Test func pointsFollowTheZoneAndTheContinent() throws {
        let s = try Self.session()
        #expect(try Self.log(s, "OK2ABC", "28JN", 0).points == 1, "my own zone")
        #expect(try Self.log(s, "G3ABC", "27IO", 1).points == 2, "another zone of my continent")
        #expect(try Self.log(s, "W1AW", "08FN", 2).points == 3, "another continent")
        #expect(try Self.log(s, "K1ABC/MM", "08FN", 3).points == 4, "a /MM station, wherever it is")
        #expect(try Self.log(s, "G4ABC/MM", "28JN", 4).points == 4, "a /MM station in my own zone too")
    }

    /// The same station gives other points when my own zone changes: the comparison is live, not a constant.
    @Test func theOwnZoneComesFromTheStation() throws {
        let s = try Self.session(zone: "27")
        #expect(try Self.log(s, "G3ABC", "27IO", 0).points == 1, "G is in my zone now")
        #expect(try Self.log(s, "OK2ABC", "28JN", 1).points == 2, "OK is another zone of my continent")
        let single = try Self.session(zone: " 5 ")
        #expect(try Self.log(single, "W1AW", "05FN", 0).points == 1, "a zone below 10 matches its two digits")
    }

    /// Every zone and field combination counts once on each band and once more in each mode.
    @Test func multipliersCountPerBandAndMode() throws {
        let s = try Self.session()
        #expect(SessionFixture.newMultipliers(try Self.log(s, "G3ABC", "27IO", 0)) == 1)
        #expect(SessionFixture.newMultipliers(try Self.log(s, "G4DEF", "27IO", 1)) == 0, "the same combination again")
        #expect(SessionFixture.newMultipliers(try Self.log(s, "G4DEF", "27IP", 2)) == 1, "another field")
        #expect(SessionFixture.newMultipliers(try Self.log(s, "F5ABC", "14IN", 3)) == 1, "another zone")
        #expect(SessionFixture.newMultipliers(try Self.log(s, "G5ABC", "27IO", band: "40m", 4)) == 1, "another band")
        #expect(SessionFixture.newMultipliers(try Self.log(s, "G6ABC", "27IO", mode: "SSB", 5)) == 1, "the other mode")
        #expect(try s.score().multTotal == 5)
    }

    /// The same station may be worked again on another band or in the other mode, not twice in one band and mode.
    @Test func dupeIsPerBandAndMode() throws {
        let s = try Self.session()
        #expect(try !Self.log(s, "G3ABC", "27IO", 0).dupe)
        #expect(try Self.log(s, "G3ABC", "27IO", 1).dupe)
        #expect(try !Self.log(s, "G3ABC", "27IO", mode: "SSB", 2).dupe, "the other mode")
        #expect(try !Self.log(s, "G3ABC", "27IO", band: "40m", 3).dupe, "another band")
    }

    @Test func theExchangeIsTheZoneAndTheLocatorFieldTogether() throws {
        let definition = try Self.session().definition
        let engine = ExchangeEngine()
        let exch = try #require(definition.exchange?.received?.compactMap { $0 }.first { $0.id == "exch" })
        for good in ["27JN", "01AA", "90RR", "08FN"] {
            #expect(try engine.parse(exch, good).valid, "\(good)")
        }
        for bad in ["7JN", "27", "JN27", "27 JN", "91JN", "00JN", "27SN", "27J"] {
            #expect(try !engine.parse(exch, bad).valid, "\(bad)")
        }
    }

    @Test func theDefinitionIsInTheLevelTwoIndexOnly() throws {
        let root = PublishedContestDataTests.root
        let v2 = try String(contentsOf: root.appendingPathComponent("index-v2.txt"), encoding: .utf8)
        let v1 = try String(contentsOf: root.appendingPathComponent("index.txt"), encoding: .utf8)
        #expect(v2.contains("contests/ham-spirit.yaml\n"))
        #expect(!v1.contains("contests/ham-spirit.yaml"))
        #expect(PublishedContestDataTests.rc1Incompatible.contains("contests/ham-spirit.yaml"))
    }
}
