import Foundation
import Testing
@testable import MCLCore

/// Russian WW Digital Contest, checked against the organizer's rules of 2026: the bands and modes, the points (one
/// country for all of Russia, a /QRP station, the doubled low bands), the multipliers per band and mode and the dupe.
@Suite struct RusWwDigiTests {

    typealias Batch = CalendarContestDefinitionsTests

    static let noon: Int64 = 1_795_867_200

    static func session(_ myCall: String) throws -> ContestSession {
        try Batch.session("rus-ww-digi", myCall: myCall)
    }

    /// A QSO with the oblast (a Russian station) or the serial number (everybody else).
    @discardableResult
    static func log(_ s: ContestSession, _ call: String, _ exchange: String, band: String = "20m",
                    mode: String = "RTTY", _ minute: Int64 = 0) throws -> ContestSession.LogResult {
        var raw = JavaLinkedMap<String>()
        raw.put("rst", "599")
        if exchange.allSatisfy(\.isNumber) { raw.put("nr", exchange) } else { raw.put("oblast", exchange) }
        return try s.log(call: call, band: band, mode: mode, receivedRaw: raw, atEpochSecond: noon + minute * 60,
                         exchangeSent: "599 1")
    }

    static func definition() throws -> ContestDefinition {
        try ContestDefinitionLoader.loadFile(
            PublishedContestDataTests.root.appendingPathComponent("contests/rus-ww-digi.yaml"))
    }

    @Test func bandsModesAndPeriodFollowTheRules() throws {
        let definition = try Self.definition()
        let bands: [String] = definition.bands?.compactMap { $0 } ?? []
        let modes: [String] = definition.modes?.compactMap { $0 } ?? []
        #expect(bands == ["160m", "80m", "40m", "20m", "15m", "10m"])
        #expect(modes == ["RTTY", "PSK"])
        #expect(definition.period?.durationHours == 24)
        #expect(definition.period?.startWeekday == "SAT")
        #expect(definition.period?.startTime == "1200")
        #expect(definition.cabrillo?.contestName == "RUS-WW-DIGI")
    }

    /// 1 inside the country, 3 with another country, 5 with another continent, 5 with a /QRP station; doubled on the
    /// low bands.
    @Test func pointsFollowTheRules() throws {
        let other = try Self.session("OK1XOE")
        #expect(try Self.log(other, "DL1ABC", "12", 0).points == 3)
        #expect(try Self.log(other, "OK2ABC", "13", 1).points == 1)
        #expect(try Self.log(other, "W1AW", "14", 2).points == 5)
        #expect(try Self.log(other, "UA3ABC", "MA", 3).points == 3, "Europe to European Russia")
        #expect(try Self.log(other, "UA9ABC", "NS", 4).points == 5, "Europe to Asiatic Russia")
        #expect(try Self.log(other, "DL2ABC", "15", band: "40m", 5).points == 6, "doubled on 40 m")
        #expect(try Self.log(other, "DL3ABC", "16", band: "160m", 6).points == 6, "doubled on 160 m")
        #expect(try Self.log(other, "DL4ABC", "17", band: "10m", 7).points == 3, "not doubled on 10 m")
        #expect(try Self.log(other, "DL5ABC/QRP", "18", 8).points == 5, "a QRP station")
        #expect(try Self.log(other, "DL6ABC/QRP", "19", band: "80m", 9).points == 10, "a QRP station, doubled")
    }

    /// European Russia, Asiatic Russia, Kaliningrad, Franz Josef Land and the Antarctic stations are one country.
    @Test func allOfRussiaIsOneCountry() throws {
        let russia = try Self.session("UA3ABC")
        #expect(try Self.log(russia, "UA9ABC", "NS", 0).points == 1, "Asiatic Russia")
        #expect(try Self.log(russia, "UA2ABC", "KA", 1).points == 1, "Kaliningrad")
        #expect(try Self.log(russia, "R1FJ", "FJ", 2).points == 1, "Franz Josef Land")
        #expect(try Self.log(russia, "RI1ANA", "AN", 3).points == 1, "Antarctic")
        #expect(try Self.log(russia, "UA4ABC", "SA", 4).points == 1)
        #expect(try Self.log(russia, "DL1ABC", "5", 5).points == 3)
        #expect(try Self.log(russia, "W1AW", "6", 6).points == 5)
        let asia = try Self.session("UA9ABC")
        #expect(try Self.log(asia, "UA3ABC", "MA", 0).points == 1, "European Russia from Asiatic Russia")
        #expect(try Self.log(asia, "JA1ABC", "7", 1).points == 3)
        #expect(try Self.log(asia, "DL1ABC", "8", 2).points == 5)
    }

    /// Every country and every oblast once per band and mode, the Antarctic call counts as an oblast.
    @Test func multipliersCountOncePerBandAndMode() throws {
        let s = try Self.session("OK1XOE")
        let first = try Self.log(s, "UA3ABC", "MA", 0)
        #expect(SessionFixture.newMultipliers(first) == 2, "the country and the oblast")
        #expect(SessionFixture.newMultipliers(try Self.log(s, "UA3DEF", "MA", 1)) == 0, "same country and oblast")
        #expect(SessionFixture.newMultipliers(try Self.log(s, "UA3GHI", "MO", 2)) == 1, "a new oblast")
        #expect(SessionFixture.newMultipliers(try Self.log(s, "UA3ABC", "MA", band: "20m", mode: "PSK", 3)) == 2,
                "the same station on the other mode")
        #expect(SessionFixture.newMultipliers(try Self.log(s, "UA3ABC", "MA", band: "40m", 4)) == 2, "another band")
        #expect(SessionFixture.newMultipliers(try Self.log(s, "DL1ABC", "5", 5)) == 1, "a country without oblast")
        #expect(SessionFixture.newMultipliers(try Self.log(s, "RI1ANA", "AN", 6)) >= 1, "the Antarctic oblast")
    }

    /// A station outside Russia sends a serial number, a Russian one the oblast.
    @Test func theExchangeIsTheOblastOrTheSerialNumber() throws {
        let definition = try Self.definition()
        let fields = definition.exchange?.received?.compactMap { $0 } ?? []
        let oblast = try #require(fields.first { $0.id == "oblast" })
        let nr = try #require(fields.first { $0.id == "nr" })
        let engine = ExchangeEngine()
        #expect(try engine.parse(oblast, "MA").valid)
        #expect(try !engine.parse(oblast, "M").valid)
        #expect(try engine.parse(nr, "001").valid)
        #expect(definition.numbering?.perBand == true)
        #expect(try !engine.parse(nr, "").valid, "a German station sends a number, not an oblast")
    }

    /// Once per band and mode.
    @Test func dupeIsPerBandAndMode() throws {
        let s = try Self.session("OK1XOE")
        #expect(try !Self.log(s, "DL1ABC", "1", 0).dupe)
        #expect(try Self.log(s, "DL1ABC", "2", 10).dupe)
        #expect(try !Self.log(s, "DL1ABC", "3", mode: "PSK", 20).dupe, "another mode")
        #expect(try !Self.log(s, "DL1ABC", "4", band: "40m", 30).dupe, "another band")
    }

    @Test func theDefinitionIsInTheLevelTwoIndexOnly() throws {
        let root = PublishedContestDataTests.root
        let v2 = try String(contentsOf: root.appendingPathComponent("index-v2.txt"), encoding: .utf8)
        let v1 = try String(contentsOf: root.appendingPathComponent("index.txt"), encoding: .utf8)
        #expect(v2.contains("contests/rus-ww-digi.yaml\n"))
        #expect(!v1.contains("contests/rus-ww-digi.yaml"))
        #expect(PublishedContestDataTests.rc1Incompatible.contains("contests/rus-ww-digi.yaml"))
    }
}
