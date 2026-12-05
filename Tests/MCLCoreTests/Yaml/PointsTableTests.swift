import Foundation
import Testing
@testable import MCLCore

/// `value: { pointsTable: … }` (MCL-265): the points of a QSO read from a table of my own value against the worked
/// one, and the definitions that use it (Russian Championship SSB and CW, Asiatic Russia Championship), checked
/// against the organizers' published rules.
@Suite struct PointsTableTests {

    typealias Batch = DxlogBatchTwoConstructTests
    typealias Periods = PeriodLengthByModeTests

    // MARK: - the engine key

    static let key = "pointsTable"

    /// Three zones; my zone is the row, the worked zone the column.
    static func yaml(key: String = PointsTableTests.key) -> String {
        """
        schemaVersion: 1
        requires: { engine: 2 }
        id: table-test
        metadata: { name: "Table test" }
        period: { durationHours: 4 }
        bands: [80m]
        modes: [CW]
        exchange:
          sent:
            - { id: zone, type: TEXT, source: FROM_STATION }
          received:
            - { id: zone, type: TEXT, required: true }
        scoring:
          qsoPoints:
            mode: FIRST_MATCH
            default: 0
            rules:
              - when: {}
                value:
                  \(key):
                    own: zone
                    field: zone
                    columns: "1 2 3"
                    rows:
                      "1": "11 12 13"
                      "2": "12 21 22"
                      "3": "13 22 31"
          total: "qsoPoints"
        dupe: { scope: PER_BAND }
        """
    }

    static let noon: Int64 = 1_795_867_200

    static func run(_ s: ContestSession, _ call: String, _ worked: String, own: String,
                    _ minute: Int64) throws -> ContestSession.LogResult {
        try s.log(call: call, band: "80m", mode: "CW", receivedRaw: SessionFixture.raw(("zone", worked)),
                  atEpochSecond: noon + minute * 60, exchangeSent: own)
    }

    @Test func theRowIsMyValueAndTheColumnTheWorkedOne() throws {
        let s = try SessionFixture.session(Self.yaml())
        #expect(try Self.run(s, "DL1AAA", "1", own: "1", 0).points == 11)
        #expect(try Self.run(s, "DL1BBB", "3", own: "1", 1).points == 13)
        #expect(try Self.run(s, "DL1CCC", "2", own: "3", 2).points == 22, "my zone 3, the worked 2")
        #expect(try Self.run(s, "DL1DDD", "2", own: "2", 3).points == 21)
        #expect(try Self.run(s, "DL1EEE", "3", own: "2", 4).points == 22, "my zone 2, the worked 3")
        #expect(try Self.run(s, "DL1FFF", "3", own: "3", 5).points == 31)
    }

    @Test func aValueOutsideTheTableGivesNothing() throws {
        let s = try SessionFixture.session(Self.yaml())
        #expect(try Self.run(s, "DL1AAA", "9", own: "1", 0).points == 0, "the worked zone is not a column")
        #expect(try Self.run(s, "DL1BBB", "1", own: "9", 1).points == 0, "my zone is not a row")
    }

    /// Falsifiable: an app that does not know the key ignores it and gives the QSO no points at all, which is why the
    /// key is a level-2 key and the definitions that use it are in `index-v2.txt` only.
    @Test func withoutTheKeyTheQsoScoresNothing() throws {
        let s = try SessionFixture.session(Self.yaml(key: "pointsTabel"))
        #expect(try Self.run(s, "DL1AAA", "1", own: "1", 0).points == 0)
        #expect(try Self.run(s, "DL1BBB", "3", own: "1", 1).points == 0)
    }

    @Test func theKeyIsALevelTwoKey() {
        #expect(ContestDefinition.engineLevel2Keys.contains(Self.key))
    }

    @Test func theTableIsChecked() {
        func errors(_ text: String) -> [String] {
            DefinitionEditing.check(text, fileId: "table-test", knownSets: []).issues
                .filter { $0.severity == .error }.map(\.message)
        }
        #expect(errors(Self.yaml()).isEmpty)
        let base = Self.yaml()
        #expect(errors(base.replacingOccurrences(of: "own: zone", with: "own: nope")).contains { $0.contains("own='nope'") })
        #expect(errors(base.replacingOccurrences(of: "field: zone", with: "field: nope")).contains { $0.contains("field='nope'") })
        #expect(errors(base.replacingOccurrences(of: "\"11 12 13\"", with: "\"11 12\"")).contains { $0.contains("rows.1") })
        #expect(errors(base.replacingOccurrences(of: "\"11 12 13\"", with: "\"11 x 13\"")).contains { $0.contains("rows.1") })
        #expect(errors(base.replacingOccurrences(of: "\"1 2 3\"", with: "\"1 2 2\"")).contains { $0.contains("dvakrát") })
        #expect(errors(base.replacingOccurrences(of: "columns: \"1 2 3\"", with: "columns: \"\"")).contains { $0.contains("columns") })
    }

    // MARK: - Russian Championship (RUCH)

    /// The table of the regulation (qrz.ru, the regulation of the CW championship): my zone down, the worked zone across.
    static let ruchTable: [[Int]] = [
        [11, 12, 13, 14, 16, 20, 25],
        [12, 11, 12, 13, 15, 19, 23],
        [13, 12, 11, 12, 14, 18, 21],
        [14, 13, 12, 11, 12, 15, 18],
        [16, 15, 14, 12, 11, 12, 14],
        [20, 19, 18, 15, 12, 11, 12],
        [25, 23, 21, 18, 14, 12, 11],
    ]

    static func ruchText(_ id: String) throws -> String {
        try String(contentsOf: PublishedContestDataTests.root.appendingPathComponent("contests/\(id).yaml"),
                   encoding: .utf8)
    }

    /// Every cell of the published table is the cell of the regulation.
    @Test(arguments: ["ruch", "ruch-cw"]) func ruchTableIsTheRegulationsTable(id: String) throws {
        let definition = try ContestDefinitionLoader.loadFile(
            PublishedContestDataTests.root.appendingPathComponent("contests/\(id).yaml"))
        let table = try #require(definition.scoring?.qsoPoints?.rules?.first??.value?.pointsTable)
        for own in 1...7 {
            for worked in 1...7 {
                #expect(table.points(ownValue: String(own), worked: String(worked)) == Self.ruchTable[own - 1][worked - 1],
                        "\(id): \(own) -> \(worked)")
            }
        }
        #expect(table.points(ownValue: "8", worked: "1") == 0)
    }

    @Test(arguments: [("ruch", "SSB"), ("ruch-cw", "CW")]) func ruch(id: String, mode: String) throws {
        let s = try Batch.session(id)
        func log(_ call: String, _ zone: String, _ day: Int64, _ hhmm: Int64, region: String? = nil,
                 band: String = "80m") throws -> ContestSession.LogResult {
            var fields = [("zone", zone), ("nr", "012")]
            if let region { fields.append(("region", region)) }
            return try Periods.log(s, call, fields, band: band, mode: mode, at: Periods.at(day, hhmm), sent: "3 001")
        }
        // my zone 3: the third row of the table
        let first = try log("RA3ABC", "1", 0, 1705)
        #expect(first.points == 13 && SessionFixture.newMultipliers(first) == 1, "points \(first.points)")
        #expect(try log("RA3ABC", "1", 0, 2030).dupe, "the same tour")
        // the second tour: the station again; a new region counts, the zone does not (the same band)
        let second = try log("RA3ABC", "1", 1, 510, region: "MO")
        #expect(!second.dupe && second.points == 13 && SessionFixture.newMultipliers(second) == 1, "the region")
        let far = try log("RA9XYZ", "7", 1, 520, region: "MO")
        #expect(far.points == 21 && SessionFixture.newMultipliers(far) == 1, "the zone 7, the region MO is counted already")
        let band = try log("RA3ABC", "1", 1, 530, band: "40m")
        #expect(band.points == 13 && SessionFixture.newMultipliers(band) == 1, "a zone counts on every band")
        // not counted: between the tours and a mobile station
        let between = try log("RA3DEF", "2", 0, 2130)
        #expect(between.points == 0 && !between.workable, "between the tours")
        let mobile = try log("RA3XYZ/M", "2", 1, 540)
        #expect(mobile.points == 0 && !mobile.workable, "a mobile station")
        // points 13 + 13 + 21 + 13 = 60; multipliers: zone 1 on 80 m, zone 7 on 80 m, zone 1 on 40 m, region MO = 4
        let score = try s.score()
        #expect(score.qsoPoints == 60 && score.multTotal == 4 && score.total == 260, "\(score)")
    }

    /// Falsifiable twin of `ruch`: without the key (as an older app reads the definition) the QSOs give no points.
    @Test func ruchNeedsTheKey() throws {
        let text = try Self.ruchText("ruch")
        #expect(text.contains("pointsTable:"))
        let without = text.replacingOccurrences(of: "pointsTable:", with: "pointsTabel:")
        let definition = try SessionFixture.definition(without)
        let s = ContestSession(definition: definition, dxcc: DxlogBatchOneDefinitionsTests.dxcc,
                               registry: DxlogBatchOneDefinitionsTests.registry, myCall: "OK1XOE", myGrid: "JO70")
        s.setTour(Tour.fromDefinition(definition))
        let r = try Periods.log(s, "RA3ABC", [("zone", "1"), ("nr", "012")], mode: "SSB", at: Periods.at(0, 1705), sent: "3 001")
        #expect(r.points == 0)
    }

    // MARK: - Asiatic Russia Championship

    @Test func asiaticRussiaChampionship() throws {
        let s = try Batch.session("aschamp")
        func log(_ call: String, _ loc: String, _ hhmm: Int64, mode: String = "CW",
                 band: String = "80m") throws -> ContestSession.LogResult {
            try Periods.log(s, call, [("loc", loc), ("nr", "012")], band: band, mode: mode, at: Periods.at(0, hhmm),
                            sent: "413 001")
        }
        // my code 413 (latitude 4, longitude 13): 5 + the latitude difference + the longitude difference
        #expect(try log("RA9AAA", "69", 1305).points == 11, "latitude 6 and 4 give 2, longitude 9 and 13 give 4")
        #expect(try log("RA9BBB", "413", 1306).points == 5, "the same code")
        #expect(try log("RA9CCC", "48", 1307).points == 10)
        #expect(try log("RA9DDD", "817", 1308).points == 13, "latitude 8 and 4 give 4, longitude 17 and 13 give 4: 5 + 8")
        #expect(try log("RA9EEE", "44", 1309).points == 14, "longitude 4 and 13 give 9")
        // a station is worked again in the other mode, on the other band and in the other tour, not otherwise
        #expect(try log("RA9AAA", "69", 1400).dupe)
        #expect(try !log("RA9AAA", "69", 1401, mode: "SSB").dupe)
        #expect(try !log("RA9AAA", "69", 1402, band: "40m").dupe)
        #expect(try !log("RA9AAA", "69", 1505).dupe, "the second tour")
        #expect(try log("RA9AAA", "69", 1530).dupe)
        // 11 + 5 + 10 + 13 + 14 (the first tour) + 11 (SSB) + 11 (40 m) + 11 (the second tour); no multipliers
        let score = try s.score()
        #expect(score.qsoPoints == 86 && score.multTotal == 0 && score.total == 86, "\(score)")
    }

    /// The whole table of the Asiatic Russia Championship is 5 + the two differences, symmetrical.
    @Test func asiaticRussiaTableHasEveryPair() throws {
        let definition = try ContestDefinitionLoader.loadFile(
            PublishedContestDataTests.root.appendingPathComponent("contests/aschamp.yaml"))
        let table = try #require(definition.scoring?.qsoPoints?.rules?.first??.value?.pointsTable)
        let codes = table.columnKeys
        #expect(codes.count == 70, "latitude 4 to 8, longitude 4 to 17")
        for own in codes {
            for worked in codes {
                let a = (Int(own.prefix(1))!, Int(own.dropFirst())!)
                let b = (Int(worked.prefix(1))!, Int(worked.dropFirst())!)
                let expected = 5 + abs(a.0 - b.0) + abs(a.1 - b.1)
                #expect(table.points(ownValue: own, worked: worked) == expected, "\(own) -> \(worked)")
            }
        }
    }

    @Test(arguments: ["aschamp", "ruch", "ruch-cw", "volta"]) func theDefinitionsAreInTheLevelTwoIndexOnly(id: String) throws {
        let root = PublishedContestDataTests.root
        let v2 = try String(contentsOf: root.appendingPathComponent("index-v2.txt"), encoding: .utf8)
        let v1 = try String(contentsOf: root.appendingPathComponent("index.txt"), encoding: .utf8)
        #expect(v2.contains("contests/\(id).yaml\n"))
        #expect(!v1.contains("contests/\(id).yaml"))
        #expect(PublishedContestDataTests.rc1Incompatible.contains("contests/\(id).yaml"))
    }
}
