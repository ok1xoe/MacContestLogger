import Foundation
import Testing
@testable import MCLCore

/// SARL HF Contest: 1 point per QSO and 2 points for each call area on each band, written with the existing rule
/// language (nine bindings of the open `open_codes` set with `when` on the call), checked against the organizer's
/// published rules (MCL-268).
@Suite struct SarlHfContestTests {

    private static let noon: Int64 = 1_795_867_200

    private static func session() throws -> ContestSession {
        let dxcc = try SessionFixture.dxcc()
        let root: URL = PublishedContestDataTests.root
        let registry = try MultiplierSetRegistry(dxcc: dxcc).loadDir(root.appendingPathComponent("multipliers"))
        let definition = try ContestDefinitionLoader.loadFile(root.appendingPathComponent("contests/sarl-hf.yaml"))
        return ContestSession(definition: definition, dxcc: dxcc, registry: registry, myCall: "ZS6AA")
    }

    @discardableResult
    private static func log(_ s: ContestSession, _ call: String, _ band: String = "40m", _ mode: String = "SSB",
                            _ minute: Int64 = 0) throws -> ContestSession.LogResult {
        var raw = JavaLinkedMap<String>()
        raw.put("rst", "59")
        raw.put("nr", "001")
        return try s.log(call: call, band: band, mode: mode, receivedRaw: raw, atEpochSecond: noon + minute * 60)
    }

    private static func fresh(_ r: ContestSession.LogResult) -> Int {
        SessionFixture.newMultipliers(r)
    }

    @Test func theDefinitionIsInBothIndexesAndNeedsNoNewEngineLevel() throws {
        for index in ["index.txt", "index-v2.txt"] {
            #expect(try PublishedContestDataTests.indexEntries(index).contains("contests/sarl-hf.yaml"))
        }
        let definition = try ContestDefinitionLoader.loadFile(
            PublishedContestDataTests.root.appendingPathComponent("contests/sarl-hf.yaml"))
        #expect(definition.requires?.engine == nil)
        #expect(definition.dupe?.scope == .PER_BAND)
    }

    @Test func eachSouthAfricanAreaIsOneMultiplierPerBandWhateverThePrefixLetters() throws {
        let s = try Self.session()
        #expect(Self.fresh(try Self.log(s, "ZS1ABC", "40m", "SSB", 0)) == 1)
        #expect(Self.fresh(try Self.log(s, "ZR1XYZ", "40m", "SSB", 1)) == 0, "ZR1 is area 1 as well")
        #expect(Self.fresh(try Self.log(s, "ZU1QQ", "40m", "SSB", 2)) == 0, "ZU1 is area 1 as well")
        #expect(Self.fresh(try Self.log(s, "ZS1ABC", "80m", "SSB", 3)) == 1, "area 1 again on another band")
        for (i, call) in ["ZS2AA", "ZS3AA", "ZS4AA", "ZS5AA", "ZS6AA"].enumerated() {
            #expect(Self.fresh(try Self.log(s, call, "40m", "SSB", Int64(10 + i))) == 1, "\(call)")
        }
        // nine different stations, none a dupe; area 1 on 40 and 80 m plus areas 2-6 on 40 m
        let score = try s.score()
        #expect(score.multTotal == 7)
        #expect(score.qsoPoints == 9)
        #expect(score.total == Int64(score.qsoPoints) + 2 * Int64(score.multTotal))
    }

    @Test func namibiaAndTheOtherSouthernAfricanEntitiesAreAreasSevenAndEight() throws {
        let s = try Self.session()
        #expect(Self.fresh(try Self.log(s, "V51AB")) == 1, "area 7")
        #expect(Self.fresh(try Self.log(s, "V55CD", "40m", "SSB", 1)) == 0, "Namibia once per band")
        // the whole list is one area, not one multiplier per entity
        for (i, call) in ["3DA0XX", "7P8AA", "7Q7AA", "9J2AA", "C91AA", "A25AA", "D2AA", "Z21AA", "ZD7AA", "ZD9AA",
                          "ZS8AA", "FR5AA", "3B8AA", "5R8AA", "FH8AA", "D60AA"].enumerated() {
            let r = try Self.log(s, call, "40m", "SSB", Int64(10 + i))
            #expect(Self.fresh(r) == (i == 0 ? 1 : 0), "\(call) is area 8")
        }
        #expect(try s.score().multTotal == 2)
    }

    @Test(arguments: ["3DA0XX", "7P8AA", "7Q7AA", "9J2AA", "C91AA", "A25AA", "D2AA", "Z21AA", "ZD7AA", "ZD9AA",
                      "ZS7AA", "ZS8AA", "FR5AA", "3B8AA", "5R8AA", "FH8AA", "D60AA"])
    func everyAreaEightPrefixIsItsOwnAreaAndNeverTheRestOfTheWorld(call: String) throws {
        let s = try Self.session()
        #expect(Self.fresh(try Self.log(s, call, "40m", "SSB", 0)) == 1)
        // area 9 is still open: this call did not take it
        #expect(Self.fresh(try Self.log(s, "DL1ABC", "40m", "SSB", 1)) == 1)
        // and a second area-8 call adds nothing
        #expect(Self.fresh(try Self.log(s, "3DA0YY", "40m", "SSB", 2)) == 0)
        #expect(try s.score().multTotal == 2)
    }

    @Test func zs7IsAreaEightAndNotASouthAfricanArea() throws {
        let s = try Self.session()
        #expect(Self.fresh(try Self.log(s, "ZS7AA", "20m", "CW", 0)) == 1)
        #expect(Self.fresh(try Self.log(s, "ZS8MI", "20m", "CW", 1)) == 0, "area 8 again")
        #expect(Self.fresh(try Self.log(s, "ZS6BB", "20m", "CW", 2)) == 1, "area 6 is separate")
        #expect(Self.fresh(try Self.log(s, "DL1ABC", "20m", "CW", 3)) == 1, "area 9")
        #expect(try s.score().multTotal == 3)
    }

    @Test func everyOtherStationIsAreaNineOncePerBand() throws {
        let s = try Self.session()
        #expect(Self.fresh(try Self.log(s, "DL1ABC", "20m", "CW", 0)) == 1)
        #expect(Self.fresh(try Self.log(s, "W1AW", "20m", "CW", 1)) == 0)
        #expect(Self.fresh(try Self.log(s, "JA1AA", "20m", "CW", 2)) == 0)
        #expect(Self.fresh(try Self.log(s, "OK1XOE", "40m", "CW", 3)) == 1, "another band")
        // a call that merely contains an area-8 prefix later in the call is still the rest of the world
        #expect(Self.fresh(try Self.log(s, "DL5FRA", "80m", "CW", 4)) == 1)
        #expect(Self.fresh(try Self.log(s, "OK2FRA", "80m", "CW", 5)) == 0)
        #expect(try s.score().multTotal == 3)
    }

    @Test func aStationOnlyCountsOncePerBandAndTheDupeScoresNothing() throws {
        let s = try Self.session()
        let a = try Self.log(s, "ZS1ABC", "40m", "SSB", 0)
        #expect(a.points == 1)
        let again = try Self.log(s, "ZS1ABC", "40m", "SSB", 1)
        #expect(again.dupe)
        let other = try Self.log(s, "ZS1ABC", "20m", "SSB", 2)
        #expect(!other.dupe)
        let score = try s.score()
        #expect(score.qsoPoints == 2)
        #expect(score.multTotal == 2, "area 1 on 40 and on 20 m")
        #expect(score.total == 2 + 2 * 2)
    }
}
