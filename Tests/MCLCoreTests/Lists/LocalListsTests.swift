import Foundation
import Testing
@testable import MCLCore

/// Local lists built from third-party data that is never committed (MCL-192, MCL-204). All data below is made up.
@Suite struct LocalListsTests {

    // MARK: - EU PSK areas

    /// The shape of the CSV export of `euareas.xls`, sheet "Europe": a title row, the header, then the areas.
    static let epcCsv: String = """
        EPC EU Areas,,,,
        Prefix,EPC Name,Native Name,Coordinates,EPC Code
        OM,"Praha, Hlavni mesto",Praha,50.0N 14.4E,EU.OM.PM
        OM,Brno,Brno,49.2N 16.6E,eu.om.br
        LA,Seljord,Seljord,59.5N 8.6E,EU.LA.SE
        LA,Seljord again,,,EU.LA.SE
        LA,No code,,,
        LA,Too long,,,EU.LA.TOOLONG
        """

    @Test func epcCsvBecomesACodesListWithoutDots() throws {
        let (list, skipped) = try EpcAreas.convert(Self.epcCsv)
        #expect(list.type == .CODES)
        #expect(list.columns == ["code", "name", "prefix"])
        #expect(list.entries == [["EUOMPM", "Praha, Hlavni mesto", "OM"], ["EUOMBR", "Brno", "OM"],
                                 ["EULASE", "Seljord", "LA"]])
        #expect(skipped.count == 2)  // the repeated code and the too long one (the empty code never becomes a row)
        let values = list.multiplierValues()
        #expect(values.first?.key == "EUOMPM" && values.first?.label == "Praha, Hlavni mesto")
        #expect(values.first?.attributes["prefix"] == "OM")
    }

    @Test func epcCsvWithSemicolonsAndNoHeaderIsRefused() throws {
        let semicolon = Self.epcCsv.replacingOccurrences(of: "\"Praha, Hlavni mesto\"", with: "Praha")
            .replacingOccurrences(of: ",", with: ";")
        #expect(try EpcAreas.convert(semicolon, delimiter: ";").list.entries.count == 3)
        #expect(throws: ContestList.Failure.self) { try EpcAreas.convert("a,b\n1,2\n") }
    }

    /// A made-up copy of the sheet's size: ~7500 areas load as a set through the local folder.
    @Test func sevenThousandAreasLoadAsALocalSet() throws {
        var csv = "Prefix,EPC Name,Native Name,Coordinates,EPC Code\n"
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        var count = 0
        outer: for a in letters {
            for b in letters {
                for c in letters.prefix(12) {
                    csv += "XX,Area \(a)\(b)\(c),,,EU.\(a)\(b).\(c)\n"
                    count += 1
                    if count == 7_518 { break outer }
                }
            }
        }
        let (list, skipped) = try EpcAreas.convert(csv)
        #expect(list.entries.count == 7_518 && skipped.isEmpty)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mcl-epc-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try list.yaml().write(to: dir.appendingPathComponent(EpcAreas.listFileName), atomically: true, encoding: .utf8)
        try EpcAreas.setYaml().write(to: dir.appendingPathComponent(EpcAreas.setFileName), atomically: true,
                                     encoding: .utf8)
        let registry = MultiplierSetRegistry(dxcc: nil)
        try registry.loadDir(dir)
        let set = try registry.get("eu_psk_areas")
        #expect(set.values.count == 7_518)
        #expect(set.enumerable)
        #expect(set.isExpected("EUABC"))
    }

    @Test func aLocalSetReplacesThePublishedOneInTheEnvironment() throws {
        let scratch = try ContestEnvironmentTests.Scratch()
        defer { scratch.cleanup() }
        let root = try scratch.dir("contest-data")
        let published = try scratch.dir("contest-data/multipliers")
        try """
            schemaVersion: 1
            id: eu_psk_areas
            kind: FIXED
            keyType: TEXT
            validation: { keyPattern: "^[A-Z0-9]{2,8}$" }
            """.write(to: published.appendingPathComponent("eu_psk_areas.yaml"), atomically: true, encoding: .utf8)
        let dxcc = try ContestEnvironmentTests.dxccDir(scratch)
        let local = EpcAreas.localDirectory(dataDir: scratch.url)
        let before = ContestEnvironment.load(dataRoot: root.path, dxccDir: dxcc.path, fallbackDataRoot: "/nonexistent",
                                             localMultipliers: local)
        #expect(try before.registry?.get("eu_psk_areas").values.isEmpty == true)

        let (list, _) = try EpcAreas.convert(Self.epcCsv)
        try FileManager.default.createDirectory(at: local, withIntermediateDirectories: true)
        try list.yaml().write(to: local.appendingPathComponent(EpcAreas.listFileName), atomically: true, encoding: .utf8)
        try EpcAreas.setYaml().write(to: local.appendingPathComponent(EpcAreas.setFileName), atomically: true,
                                     encoding: .utf8)
        let after = ContestEnvironment.load(dataRoot: root.path, dxccDir: dxcc.path, fallbackDataRoot: "/nonexistent",
                                            localMultipliers: local)
        #expect(after.problems.isEmpty)
        #expect(try after.registry?.get("eu_psk_areas").values.count == 3)
        // Without the folder argument the published set stays.
        let plain = ContestEnvironment.load(dataRoot: root.path, dxccDir: dxcc.path, fallbackDataRoot: "/nonexistent")
        #expect(try plain.registry?.get("eu_psk_areas").values.isEmpty == true)

        // A broken local file is reported and the published sets stay.
        try "id: [".write(to: local.appendingPathComponent("broken.yaml"), atomically: true, encoding: .utf8)
        let broken = ContestEnvironment.load(dataRoot: root.path, dxccDir: dxcc.path, fallbackDataRoot: "/nonexistent",
                                             localMultipliers: local)
        #expect(broken.problems.count == 1)
        #expect(broken.registry?.contains("eu_psk_areas") == true)
    }

    @Test func commandWritesTheListAndTheSetToTheFolder() {
        var written: [String: String] = [:]
        let out = ContestListCommand.run(["epc-areas", "euareas.csv", "--out-dir", "/x/local"],
                                         read: { _ in Self.epcCsv }, write: { written[$0] = $1 })
        #expect(out.code == 0)
        #expect(Set(written.keys) == ["/x/local/eu_psk_areas.yml", "/x/local/eu_psk_areas.yaml"])
        #expect(written["/x/local/eu_psk_areas.yaml"]?.contains("enumerable: true") == true)
        #expect(out.errors.contains("3 EU Areas") && out.errors.contains("2 rows skipped"))
        #expect(ContestListCommand.run(["epc-areas"], read: { _ in "" }, write: { _, _ in }).code == 2)
        #expect(ContestListCommand.run(["epc-areas", "a.csv"], read: { _ in "x\n" }, write: { _, _ in }).code == 1)
    }

    // MARK: - SKCC and Feld Hell rosters

    static let skccList: String = """
        skccnr|call|name|city|state|ccnr|mbrdate
        1234T|k1abc|Ann|Town|MA|1234|20100101
        77C|dl1xyz|Bert|City||77|20110101
        900S|W2DEF/SK|Cy|Place|NY|900|20120101
        """

    @Test func skccRosterKeepsCallAndNumberOnly() throws {
        let list = try ContestListConverter.convert(Self.skccList, format: .csv, type: .MEMBERS, id: "skcc_members",
                                                    delimiter: "|",
                                                    select: ContestListConverter.Selection.parse("call,skccnr=nr"))
        #expect(list.columns == ["call", "nr"])
        #expect(list.entries == [["K1ABC", "1234T"], ["DL1XYZ", "77C"], ["W2DEF/SK", "900S"]])
        #expect(!list.yaml().contains("Bert"))
    }

    static let feldHell: String = """
        FHC roster,,
        FHC#,CALLSIGN,NAME
        1,OK1AAA,Ann
        2,"OS2AD (ON2AD, OO2AD …)",Bert
        3,RESERVED,
        4,,
        5,  dl1xyz ,Cy
        6,K1ABC / W2DEF,Di
        7,OK1AAA,Ann again
        """

    @Test func feldHellRosterIsCleanedWithClean() throws {
        let select = ContestListConverter.Selection.parse("CALLSIGN=call,FHC#=nr")
        let dirty = try ContestListConverter.convert(Self.feldHell, format: .csv, type: .MEMBERS, id: "fh", select: select)
        #expect(dirty.problems().count >= 3)

        let list = try ContestListConverter.convert(Self.feldHell, format: .csv, type: .MEMBERS, id: "fh",
                                                    select: select, clean: true)
        #expect(list.entries == [["OK1AAA", "1"], ["OS2AD", "2"], ["ON2AD", "2"], ["OO2AD", "2"], ["DL1XYZ", "5"],
                                 ["K1ABC", "6"], ["W2DEF", "6"], ["OK1AAA", "7"]])
        // The repeated call under another number is the only thing `check` still reports.
        #expect(list.problems().count == 1)
    }

    @Test func cleanOptionIsAFlagOfTheCommand() {
        var written = ""
        let args = ["convert", "--type", "MEMBERS", "--from", "csv", "fh.csv", "--id", "fh", "--clean",
                    "--select", "CALLSIGN=call,FHC#=nr", "-o", "fh.yml"]
        let out = ContestListCommand.run(args, read: { _ in Self.feldHell }, write: { written = $1 })
        #expect(out.code == 0)
        #expect(written.contains("ON2AD") && !written.contains("RESERVED"))
    }

    @Test func cleanCallsExtractsOnlyCalls() {
        #expect(ContestListConverter.cleanCalls("OS2AD (ON2AD, OO2AD …)") == ["OS2AD", "ON2AD", "OO2AD"])
        #expect(ContestListConverter.cleanCalls("RESERVED").isEmpty)
        #expect(ContestListConverter.cleanCalls(" n/a ").isEmpty)
        #expect(ContestListConverter.cleanCalls("ok1abc/p, OK1ABC/P") == ["OK1ABC/P"])
    }
}
