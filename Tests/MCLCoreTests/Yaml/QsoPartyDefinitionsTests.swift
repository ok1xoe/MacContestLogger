import Foundation
import Testing
@testable import MCLCore

/// The built-in QSO parties (CQP, FQP, NEQP, PAQP, TQP, OhQP, MiQP, NYQP): in-state / out-of-state by the ARRL section, who may be worked,
/// county aliases of the state multiplier, and the section list editing of the contest dialog.
@Suite struct QsoPartyDefinitionsTests {

    private static let at = Date(timeIntervalSince1970: 1_795_867_500)

    private static func session(_ id: String, myCall: String, section: String?) throws -> ContestSession {
        let dxcc = try SessionFixture.dxcc()
        let root: URL = PublishedContestDataTests.root
        let registry = try MultiplierSetRegistry(dxcc: dxcc).loadDir(root.appendingPathComponent("multipliers"))
        let definition = try ContestDefinitionLoader.loadFile(root.appendingPathComponent("contests/\(id).yaml"))
        return ContestSession(definition: definition, dxcc: dxcc, registry: registry, myCall: myCall,
                              mySection: section)
    }

    @discardableResult
    private static func log(_ session: ContestSession, _ call: String, _ fields: (String, String)...,
                            band: String = "20m", mode: String = "CW") throws -> ContestSession.LogResult {
        var raw = JavaLinkedMap<String>()
        for (key, value) in fields {
            raw.put(key, value)
        }
        // Inside the first operating period of the definition (a QSO made in the break does not count).
        let inside = Date(timeIntervalSince1970: TimeInterval(CalendarContestDefinitionsTests.startFor(session)))
        return try session.log(call: call, band: band, mode: mode, receivedRaw: raw, at: inside)
    }

    @Test func cqpOutOfStateCountsCountiesAndWorksCaliforniaOnly() throws {
        let session = try Self.session("california-qso-party", myCall: "W1AW", section: "CT")
        try Self.log(session, "K6ABC", ("nr", "1"), ("qth", "ALAM"))
        try Self.log(session, "K6XYZ", ("nr", "2"), ("qth", "SDIE"), band: "40m")
        let notWorkable = try Self.log(session, "W2XYZ", ("nr", "3"), ("qth", "NY"))
        #expect(!notWorkable.workable)
        let score = try session.score()
        #expect(score.multTotal == 2)
        #expect(score.qsoPoints == 6)
    }

    @Test func cqpInStateCountsStatesAndTheFirstCountyAsCalifornia() throws {
        let session = try Self.session("california-qso-party", myCall: "K6ABC", section: "SCV")
        try Self.log(session, "W1AW", ("nr", "1"), ("qth", "CT"))
        try Self.log(session, "K6XYZ", ("nr", "2"), ("qth", "ALAM"))
        try Self.log(session, "K6QQQ", ("nr", "3"), ("qth", "SDIE"))
        try Self.log(session, "W3DC", ("nr", "4"), ("qth", "DC"))
        try Self.log(session, "W3MD", ("nr", "5"), ("qth", "MD"))
        try Self.log(session, "DL1ABC", ("nr", "6"), ("qth", "DX"))
        // CT, CA (two counties), MD (DC counts as MD); DX is no multiplier but scores.
        let score = try session.score()
        #expect(score.multTotal == 3)
        #expect(score.qsoPoints == 18)
    }

    @Test func neqpCountsCountiesOutsideAndStatesInside() throws {
        let outside = try Self.session("new-england-qso-party", myCall: "W2XYZ", section: "ENY")
        try Self.log(outside, "W1ABC", ("rst", "599"), ("qth", "MAMID"))
        try Self.log(outside, "W1ABD", ("rst", "59"), ("qth", "CTCAP"), mode: "SSB")
        #expect(try outside.score().multTotal == 2)
        #expect(try outside.score().qsoPoints == 3)
        let inside = try Self.session("new-england-qso-party", myCall: "W1ABC", section: "EMA")
        try Self.log(inside, "W1XYZ", ("rst", "599"), ("qth", "MAESS"))
        try Self.log(inside, "W1XYY", ("rst", "599"), ("qth", "MA"))
        try Self.log(inside, "DL1ABC", ("rst", "599"), ("qth", "DX"))
        // MA (county and state are one multiplier) + Germany.
        #expect(try inside.score().multTotal == 2)
    }

    @Test func fqpPowerFactorAndMobileCounties() throws {
        let session = try Self.session("florida-qso-party", myCall: "W1AW", section: "CT")
        session.setPowerCategory("QRP")
        try Self.log(session, "K4ABC", ("rst", "599"), ("qth", "ALC"))
        // A mobile in another county is a new station.
        let moved = try Self.log(session, "K4ABC", ("rst", "599"), ("qth", "BAK"))
        #expect(!moved.dupe)
        let score = try session.score()
        #expect(score.multTotal == 2)
        #expect(score.total == 4 * 2 * 3)
    }

    @Test func paqpOutOfStateCountsCountiesAndTheBonusStation() throws {
        let session = try Self.session("pennsylvania-qso-party", myCall: "W1AW", section: "CT")
        session.setBonusStations(["K3ZMC"])
        try Self.log(session, "K3ABC", ("nr", "1"), ("qth", "BUX"))
        try Self.log(session, "K3XYZ", ("nr", "2"), ("qth", "MGY"), mode: "SSB")
        try Self.log(session, "K3ZMC", ("nr", "3"), ("qth", "MGY"), band: "40m")
        let notWorkable = try Self.log(session, "W2XYZ", ("nr", "4"), ("qth", "ENY"))
        #expect(!notWorkable.workable)
        let score = try session.score()
        #expect(score.multTotal == 2)
        #expect(score.qsoPoints == 5)
        #expect(score.total == 5 * 2 + 200)
    }

    @Test func paqpInStateCountsCountiesSectionsAndOneDx() throws {
        let session = try Self.session("pennsylvania-qso-party", myCall: "K3ABC", section: "EPA")
        try Self.log(session, "W1AW", ("nr", "1"), ("qth", "CT"))
        try Self.log(session, "W1AX", ("nr", "2"), ("qth", "CT"), band: "40m")
        try Self.log(session, "VE3ABC", ("nr", "3"), ("qth", "ONS"))
        for county in ExchangeSplit.parts("CAR/LEH") {
            try Self.log(session, "K3XYZ", ("nr", "4"), ("qth", county))
        }
        try Self.log(session, "DL1ABC", ("nr", "5"), ("qth", "DX"))
        try Self.log(session, "JA1ABC", ("nr", "6"), ("qth", "DX"))
        // CT, ONS, CAR, LEH (a county line is two QSOs) and one DX.
        let score = try session.score()
        #expect(score.multTotal == 5)
        #expect(score.qsoPoints == 14)
        session.setPowerCategory("QRP")
        #expect(try session.score().total == 14 * 5 * 2)
    }

    @Test func tqpCountsCountiesOutsideAndStatesAndCountriesInside() throws {
        let outside = try Self.session("texas-qso-party", myCall: "W1AW", section: "CT")
        try Self.log(outside, "K5ABC", ("rst", "59"), ("qth", "HARR"), mode: "SSB")
        try Self.log(outside, "K5ABD", ("rst", "599"), ("qth", "TRAV"))
        #expect(!(try Self.log(outside, "W2XYZ", ("rst", "599"), ("qth", "NY")).workable))
        #expect(try outside.score().multTotal == 2)
        #expect(try outside.score().qsoPoints == 5)
        let inside = try Self.session("texas-qso-party", myCall: "K5ABC", section: "STX")
        try Self.log(inside, "W1AW", ("rst", "599"), ("qth", "CT"))
        try Self.log(inside, "W3DC", ("rst", "599"), ("qth", "DC"))
        try Self.log(inside, "W3MD", ("rst", "599"), ("qth", "MD"))
        try Self.log(inside, "K5XYZ", ("rst", "599"), ("qth", "BEE"))
        try Self.log(inside, "DL1ABC", ("rst", "599"), ("qth", "DL"))
        // CT, MD (DC counts as MD), the county BEE and Germany.
        #expect(try inside.score().multTotal == 4)
        #expect(try inside.score().qsoPoints == 15)
    }

    @Test func ohqpCountsTheOfficialListsPerMode() throws {
        let outside = try Self.session("ohio-qso-party", myCall: "W1AW", section: "CT")
        try Self.log(outside, "K8ABC", ("rst", "599"), ("qth", "CUYA"))
        try Self.log(outside, "K8ABC", ("rst", "59"), ("qth", "CUYA"), mode: "SSB")
        #expect(!(try Self.log(outside, "W2XYZ", ("rst", "599"), ("qth", "NY")).workable))
        #expect(try outside.score().multTotal == 2)
        #expect(try outside.score().qsoPoints == 3)
        let inside = try Self.session("ohio-qso-party", myCall: "K8ABC", section: "OH")
        try Self.log(inside, "W1AW", ("rst", "599"), ("qth", "CT"))
        try Self.log(inside, "W1AW", ("rst", "59"), ("qth", "CT"), mode: "SSB")
        try Self.log(inside, "K8XYZ", ("rst", "599"), ("qth", "VANW"))
        try Self.log(inside, "VE4ABC", ("rst", "599"), ("qth", "MB"))
        try Self.log(inside, "DL1ABC", ("rst", "599"), ("qth", "DX"))
        // CT on CW and on SSB, VANW, MB and DX.
        #expect(try inside.score().multTotal == 5)
    }

    @Test func miqpCountsTheOfficialListsPerMode() throws {
        let outside = try Self.session("michigan-qso-party", myCall: "W1AW", section: "CT")
        try Self.log(outside, "K8ABC", ("rst", "599"), ("qth", "OAKL"))
        try Self.log(outside, "K8ABD", ("rst", "599"), ("qth", "BAY"), band: "40m")
        #expect(try outside.score().multTotal == 2)
        #expect(try outside.score().qsoPoints == 4)
        let inside = try Self.session("michigan-qso-party", myCall: "K8ABC", section: "MI")
        try Self.log(inside, "W8ABC", ("rst", "59"), ("qth", "OH"), mode: "SSB")
        try Self.log(inside, "K8XYZ", ("rst", "59"), ("qth", "GRTR"), mode: "SSB")
        try Self.log(inside, "VY1ABC", ("rst", "59"), ("qth", "YT"), mode: "SSB")
        #expect(try inside.score().multTotal == 3)
        #expect(try inside.score().qsoPoints == 3)
    }

    @Test func nyqpCountsTheFirstCountyAsNewYorkAndNoDx() throws {
        let outside = try Self.session("new-york-qso-party", myCall: "W1AW", section: "CT")
        for county in ExchangeSplit.parts("DUT/PUT") {
            try Self.log(outside, "K2ABC", ("rst", "599"), ("qth", county), mode: "DIGITAL")
        }
        #expect(try outside.score().multTotal == 2)
        #expect(try outside.score().qsoPoints == 6)
        let inside = try Self.session("new-york-qso-party", myCall: "K2ABC", section: "WNY")
        try Self.log(inside, "K2XYZ", ("rst", "599"), ("qth", "MON"))
        try Self.log(inside, "K2XYY", ("rst", "599"), ("qth", "SUF"))
        try Self.log(inside, "W1AW", ("rst", "599"), ("qth", "CT"))
        try Self.log(inside, "DL1ABC", ("rst", "599"), ("qth", "DX"))
        // MON, SUF, NY (the first county), CT; DX scores points only.
        #expect(try inside.score().multTotal == 4)
        #expect(try inside.score().qsoPoints == 8)
    }

    @Test func partyMessageFollowsTheSection() throws {
        let definition = try ContestDefinitionLoader.loadFile(
            PublishedContestDataTests.root.appendingPathComponent("contests/california-qso-party.yaml"))
        #expect(QsoPartyStatus.message(definition, section: "scv", ownEntity: 291)
                    == ContestMessage("QSO party: stanice ve státě (sekce %s)", .string("SCV")))
        #expect(QsoPartyStatus.message(definition, section: "CT", ownEntity: 291)
                    == ContestMessage("QSO party: stanice mimo stát (sekce %s)", .string("CT")))
        #expect(QsoPartyStatus.message(definition, section: "", ownEntity: 291)
                    == ContestMessage("QSO party: v datech stanice chybí ARRL sekce — počítám tě jako stanici mimo stát"))
        #expect(QsoPartyStatus.message(definition, section: "CT", ownEntity: 503) == ContestMessage(
            "QSO party: stanice mimo USA a Kanadu má v datech stanice ARRL sekci „DX“, ne „%s“ — oprav ji",
            .string("CT")))
        #expect(QsoPartyStatus.message(definition, section: "DX", ownEntity: 503)
                    == ContestMessage("QSO party: stanice mimo stát (sekce %s)", .string("DX")))
        var plain = definition
        plain.inState = nil
        #expect(QsoPartyStatus.message(plain, section: "SCV", ownEntity: 291) == nil)
    }

    @Test func sectionListIsEditedAndRestored() throws {
        let multipliers: URL = FileManager.default.temporaryDirectory
            .appendingPathComponent("sections-\(UUID().uuidString)").appendingPathComponent("multipliers")
        defer { try? FileManager.default.removeItem(at: multipliers.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: multipliers, withIntermediateDirectories: true)
        let source: URL = PublishedContestDataTests.root.appendingPathComponent("multipliers")
        for name in ["fqp_counties.yaml", "fqp_counties.csv", "fqp_qth.yaml", "dxcc_entities.yaml"] {
            try FileManager.default.copyItem(at: source.appendingPathComponent(name),
                                             to: multipliers.appendingPathComponent(name))
        }
        let definition = try ContestDefinitionLoader.loadFile(
            PublishedContestDataTests.root.appendingPathComponent("contests/florida-qso-party.yaml"))
        // Only CSV-backed sets are editable (fqp_qth is inline, dxcc_entities external).
        #expect(SectionListFile.editableSets(definition, multipliersDir: multipliers) == ["fqp_counties"])
        let text: String = try SectionListFile.read("fqp_counties", multipliersDir: multipliers)
        #expect(text.hasPrefix("ALC,Alachua\nBAK,Baker\n"))
        #expect(!SectionListFile.hasBackup("fqp_counties", multipliersDir: multipliers))
        #expect(throws: SectionListFile.Failure.self) {
            try SectionListFile.save("fqp_counties", text: "# nothing\n", multipliersDir: multipliers)
        }
        #expect(try SectionListFile.save("fqp_counties", text: text + "XYZ;New county\n", multipliersDir: multipliers) == 68)
        #expect(SectionListFile.hasBackup("fqp_counties", multipliersDir: multipliers))
        #expect(try SectionListFile.read("fqp_counties", multipliersDir: multipliers).hasSuffix("XYZ,New county\n"))
        #expect(try SectionListFile.restore("fqp_counties", multipliersDir: multipliers))
        #expect(try SectionListFile.read("fqp_counties", multipliersDir: multipliers) == text)
        #expect(!SectionListFile.hasBackup("fqp_counties", multipliersDir: multipliers))
        #expect(try !SectionListFile.restore("fqp_counties", multipliersDir: multipliers))
    }
}
