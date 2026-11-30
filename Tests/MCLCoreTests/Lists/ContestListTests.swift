import Foundation
import Testing
@testable import MCLCore

/// The common control-list format and its converter (MCL-179).
@Suite struct ContestListTests {

    static let codes: String = """
        schemaVersion: 1
        id: ok_om_districts
        type: CODES
        metadata:
          name: "OK-OM DX districts"
          source: "http://okomdx.crk.cz/"
        columns: [code, name, region]
        entries:
          - [APA, "Praha 1", Praha]
          - [BPZ, Praha-západ]   # region left out
          - { code: NIT, name: Nitra, region: Nitra }
          - [ "007", "Code, with comma" ]
        """

    @Test func parsesCodes() throws {
        let list = try ContestList.parse(Self.codes)
        #expect(list.id == "ok_om_districts")
        #expect(list.type == .CODES)
        #expect(list.metadata.name == "OK-OM DX districts")
        #expect(list.columns == ["code", "name", "region"])
        #expect(list.entries == [["APA", "Praha 1", "Praha"], ["BPZ", "Praha-západ"], ["NIT", "Nitra", "Nitra"],
                                 ["007", "Code, with comma"]])
        #expect(list.problems().isEmpty)
    }

    @Test func yamlRoundTrips() throws {
        let list = try ContestList.parse(Self.codes)
        let again = try ContestList.parse(list.yaml())
        #expect(again == list)
        #expect(list.yaml().contains("  - [APA, Praha 1, Praha]"))
        #expect(list.yaml().contains("  - [\"007\", \"Code, with comma\"]"))  // leading zeros and commas quoted
    }

    @Test func rejectsBadFiles() {
        #expect(throws: ContestList.Failure.self) { try ContestList.parse("id: x\ntype: WHATEVER") }
        #expect(throws: ContestList.Failure.self) { try ContestList.parse("type: CODES") }
        #expect(throws: ContestList.Failure.self) { try ContestList.parse("schemaVersion: 2\nid: x\ntype: CODES") }
        #expect(throws: ContestList.Failure.self) {
            try ContestList.parse("id: x\ntype: CODES\ncolumns: [code]\nentries:\n  - [A, B]")
        }
    }

    @Test func findsProblems() throws {
        let list = ContestList(id: "m", type: .MEMBERS, entries: [["OK1ABC", "1"], ["ok1abc", "2"], ["", "3"], ["12", "4"]])
        #expect(list.problems() == ["řádek 2: ok1abc už je na řádku 1", "řádek 3: prázdný klíč",
                                    "řádek 4: 12 nevypadá jako volací značka"])
    }

    @Test func codesBecomeMultiplierValues() throws {
        let values = try ContestList.parse(Self.codes).multiplierValues()
        #expect(values.first == MultiplierValue(key: "APA", label: "Praha 1", attributes: ["region": "Praha"]))
        #expect(values[1] == MultiplierValue(key: "BPZ", label: "Praha-západ", attributes: [:]))
    }

    @Test func membersBecomeCallHistory() throws {
        let list = ContestList(id: "vrk", type: .MEMBERS, metadata: .init(name: "VRK members"),
                               columns: ["call", "nr", "name"], entries: [["OK1XOE", "123", "Tomas"], ["OK2ABC", "7"]])
        #expect(list.n1mmLines() == ["# VRK members", "!!Order!!,Call,Exch1,Name", "OK1XOE,123,Tomas", "OK2ABC,7,"])
        let history = CallHistory.parse(list.n1mmLines())
        #expect(history.lookup("OK1XOE")?["exch1"] == "123")
        // Without an exchange column the second column becomes Exch1.
        let db = ContestList(id: "okom", type: .MEMBERS, columns: ["call", "district"], entries: [["OK1AA", "CPI"]])
        #expect(db.n1mmLines().contains("!!Order!!,Call,Exch1"))
    }

    @Test func convertsCsv() throws {
        let list = try ContestListConverter.convert("# header\nAPA,Praha 1\n\"BPZ\",\"Praha, západ\"\n",
                                                    format: .csv, type: .CODES, id: "x")
        #expect(list.entries == [["APA", "Praha 1"], ["BPZ", "Praha, západ"]])
        #expect(list.csvLines().dropFirst() == ["APA,Praha 1", "BPZ,\"Praha, západ\""])
    }

    @Test func convertsEqualsDatabase() throws {
        let list = try ContestListConverter.convert("#\n# OK-OM DATABASE\nOK1AA=CPI \nok1aaa=APF\nOK1AAB=APD=\n",
                                                    format: .eq, type: .MEMBERS, id: "db", columns: ["call", "district"])
        #expect(list.entries == [["OK1AA", "CPI"], ["OK1AAA", "APF"], ["OK1AAB", "APD"]])
        #expect(list.columns == ["call", "district"])
    }

    @Test func convertsN1mmCallHistory() throws {
        let text = "# AGCW\n!!Order!!,Call,Name,Exch1,UserText\nDL1ABC,Hans,1234,\nDK2XY,,99,note\n"
        let list = try ContestListConverter.convert(text, format: .n1mm, type: .MEMBERS, id: "agcw")
        #expect(list.columns == ["call", "name", "nr", "usertext"])
        #expect(list.entries == [["DL1ABC", "Hans", "1234"], ["DK2XY", "", "99", "note"]])
        let semicolon = "!!Order!!;Call;Exch1\nOK1XOE;5\n"
        #expect(try ContestListConverter.convert(semicolon, format: .n1mm, type: .MEMBERS, id: "s").entries
                    == [["OK1XOE", "5"]])
    }

    @Test func convertsTsv() throws {
        let list = try ContestListConverter.convert("OK1XOE\t123\tTomas\n", format: .tsv, type: .MEMBERS, id: "t",
                                                    columns: ["call", "nr", "name"])
        #expect(list.entries == [["OK1XOE", "123", "Tomas"]])
    }

    /// MCL-195: a spreadsheet roster (title rows, a header with a cell spanning lines, more columns than wanted)
    /// gives only the selected columns; a row repeated word for word is kept once.
    @Test func selectsColumnsByHeader() throws {
        let roster = """
            ,CLUB MEMBER ROSTER,,,
            ,,Last Update,20261130,
            ,"Paid
            Thru",Callsign,Number,"First or
            Nick Name"
            ,LIFE,ok1xoe,123,Tomas
            ,2027,W1AW,"4,5",Hiram
            ,2027,W1AW,"4,5",Hiram
            """
        let list = try ContestListConverter.convert(roster, format: .csv, type: .MEMBERS, id: "club",
                                                    select: ContestListConverter.Selection.parse("Callsign=call, number=nr"))
        #expect(list.columns == ["call", "nr"])
        #expect(list.entries == [["OK1XOE", "123"], ["W1AW", "4,5"]])
        #expect(list.problems() == [])
        // no row holds every selected header
        #expect(throws: ContestList.Failure.self) {
            try ContestListConverter.convert(roster, format: .csv, type: .MEMBERS, id: "club",
                                             select: ContestListConverter.Selection.parse("Callsign=call,Name=name"))
        }
    }

    /// MCL-195: `--delimiter` reads a `|`-separated export (the SKCC list), `--select` picks its columns by header.
    @Test func commandReadsOtherDelimiters() {
        var files: [String: String] = [
            "skcc.txt": "skccnr|call|name|city|state\n1|KC9ECI|Tom|Galesville|WI\n2C|ki4cia|Melinda|Fayette|AL\n",
            "semi.csv": "OK1XOE;123\nOK2ABC;456\n",
        ]
        let read: (String) throws -> String = { path in
            guard let text = files[path] else { throw ContestList.Failure("missing \(path)") }
            return text
        }
        let write: (String, String) throws -> Void = { path, text in files[path] = text }
        let skcc = ContestListCommand.run(["convert", "--type", "MEMBERS", "--from", "csv", "--delimiter", "|",
                                           "skcc.txt", "--select", "call,skccnr=nr", "--id", "skcc"],
                                          read: read, write: write)
        #expect(skcc.code == 0)
        #expect(skcc.text.contains("columns: [call, nr]\nentries:\n  - [KC9ECI, \"1\"]\n  - [KI4CIA, 2C]\n"))
        let semi = ContestListCommand.run(["convert", "--type", "MEMBERS", "--from", "csv", "--delimiter", ";",
                                           "semi.csv", "--id", "s"], read: read, write: write)
        #expect(semi.text.contains("  - [OK2ABC, \"456\"]"))
        #expect(ContestListCommand.run(["convert", "--type", "MEMBERS", "--from", "csv", "--delimiter", "||",
                                        "semi.csv", "--id", "s"], read: read, write: write).code == 2)
    }

    static func field(_ id: String) -> ContestDefinition.ExchangeField {
        ContestDefinition.ExchangeField(id: id, type: .TEXT, required: true, source: nil, appliesWhen: nil,
                                        validation: nil, estimate: nil)
    }

    /// MCL-195: with a field named after Exch1 (CWT's `exch`), a member number goes only there; the `TEXT` name
    /// field is not filled from Exch1. Without such a field, Java's rules stand (the only free field takes Exch1).
    @Test func memberNumberGoesToTheExchangeField() throws {
        let history = CallHistory.parse(ContestList(id: "m", type: .MEMBERS, entries: [["W1AW", "123"]]).n1mmLines())
        let cwt: [ContestDefinition.ExchangeField] = [
            Self.field("name"),
            Self.field("exch"),
        ]
        let filled = history.prefill("W1AW", cwt)
        #expect(filled["exch"] == "123")
        #expect(filled["name"] == nil)
        #expect(history.reverse(JavaLinkedMap([("exch", "123")]), cwt, limit: 5) == ["W1AW"])
        #expect(history.reverse(JavaLinkedMap([("name", "123")]), cwt, limit: 5) == [])
        // with a Name column (an operator's own file) each field takes its own column
        let named = CallHistory.parse(["!!Order!!,Call,Name,Exch1", "W1AW,Hiram,123"]).prefill("W1AW", cwt)
        #expect(named["name"] == "HIRAM")
        #expect(named["exch"] == "123")
        // Java: two free TEXT fields without an Exch1 field both take Exch1
        let other: [ContestDefinition.ExchangeField] = [
            Self.field("name"),
            Self.field("qth"),
        ]
        #expect(history.prefill("W1AW", other)["qth"] == "123")
    }

    /// MCL-206: "Update call history from log" in CWT (`name` and `exch`, both TEXT) writes the member number to Exch1,
    /// where prefill reads it from, and the name to Name; the updated history prefills both fields back.
    @Test func updateFromTheLogWritesTheCwtExchangeToExch1() throws {
        let dxcc = try SessionFixture.dxcc()
        let registry = try MultiplierSetRegistry(dxcc: dxcc)
            .loadDir(PublishedContestDataTests.root.appendingPathComponent("multipliers"))
        let defs = try ContestCatalog.fromDir(PublishedContestDataTests.root.appendingPathComponent("contests"))
        let cwt = try #require(defs.first { $0.id == "cwops-cwt" })
        let session = ContestSession(definition: cwt, dxcc: dxcc, registry: registry, myCall: "OK1XOE", myGrid: nil)
        var qso = Qso()
        qso.timestampUtc = Date(timeIntervalSince1970: 1_795_867_200)
        qso.call = "W1AW"
        qso.freqHz = 14_025_000
        qso.mode = .cw
        qso.exchangeRcvd = "HIRAM 123"

        let updates = try CallHistoryUpdater.updates(session, [qso], .empty)
        let record = try #require(updates["W1AW"])
        #expect(record["name"] == "HIRAM")
        #expect(record["exch1"] == "123")
        let updated = CallHistory.empty.withUpdates(updates)
        let received: [ContestDefinition.ExchangeField] = (cwt.exchange?.received ?? []).compactMap { $0 }
        let filled = updated.prefill("W1AW", received)
        #expect(filled["name"] == "HIRAM")
        #expect(filled["exch"] == "123")
        // A file with its own Exch column keeps it (the column named like the field wins).
        let own = try CallHistoryUpdater.updates(session, [qso], CallHistory.parse(["!!Order!!,Call,Name,Exch"]))
        #expect(own["W1AW"]?["exch"] == "123")
    }

    /// A multiplier set reads a `CODES` list as its `valuesFile`; a call history file can be a `MEMBERS` list.
    @Test func setsAndCallHistoryReadListFiles() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Self.codes.write(to: dir.appendingPathComponent("districts.yaml.list.yml"), atomically: true, encoding: .utf8)
        try """
            schemaVersion: 1
            id: districts
            kind: FIXED
            keyType: TEXT
            enumerable: true
            valuesFile: districts.yaml.list.yml
            """.write(to: dir.appendingPathComponent("districts.yaml"), atomically: true, encoding: .utf8)
        let set = try MultiplierSetRegistry(dxcc: nil).loadDir(dir).get("districts")
        #expect(set.values.compactMap(\.key) == ["APA", "BPZ", "NIT", "007"])
        #expect(set.isExpected("NIT"))

        let members = ContestList(id: "vrk", type: .MEMBERS, entries: [["OK1XOE", "123"]])
        let path = dir.appendingPathComponent("vrk.yaml").path
        try members.yaml().write(toFile: path, atomically: true, encoding: .utf8)
        #expect(CallHistory.load(path).lookup("OK1XOE")?["exch1"] == "123")
    }

    @Test func commandConvertsExportsAndChecks() {
        var files: [String: String] = ["in.csv": "APA,Praha 1\nAPB,Praha 2\n"]
        let read: (String) throws -> String = { path in
            guard let text = files[path] else { throw ContestList.Failure("missing \(path)") }
            return text
        }
        let write: (String, String) throws -> Void = { path, text in files[path] = text }
        let converted = ContestListCommand.run(["convert", "--type", "CODES", "--from", "csv", "in.csv", "--id", "d",
                                                "-o", "d.yaml"], read: read, write: write)
        #expect(converted.code == 0)
        #expect(files["d.yaml"]?.contains("  - [APB, Praha 2]") == true)
        #expect(ContestListCommand.run(["check", "d.yaml"], read: read, write: write).code == 0)
        let exported = ContestListCommand.run(["export", "--to", "csv", "d.yaml"], read: read, write: write)
        #expect(exported.text.contains("APA,Praha 1\nAPB,Praha 2"))
        // MCL-196: a description, and a calls column exported as the third CSV column
        files["hq.csv"] = "AA,Alpha,AA1A;AA2A\nBB,Bravo\n"
        #expect(ContestListCommand.run(["convert", "--type", "CODES", "--from", "csv", "hq.csv", "--id", "hq",
                                        "--columns", "code,name,calls", "--description", "HQ stations", "-o", "hq.yaml"],
                                       read: read, write: write).code == 0)
        #expect(files["hq.yaml"]?.contains("  description: \"HQ stations\"") == true)
        #expect(ContestListCommand.run(["export", "--to", "csv", "hq.yaml"], read: read, write: write).text
                .hasSuffix("AA,Alpha,AA1A;AA2A\nBB,Bravo\n"))
        #expect(ContestListCommand.run(["bogus"], read: read, write: write).code == 2)
        #expect(ContestListCommand.run(["check", "nope.yaml"], read: read, write: write).code == 1)
    }

    @Test func aliasesCountAsTheirCode() throws {
        let list = try ContestList.parse("""
            schemaVersion: 1
            id: towns
            type: CODES
            columns: [code, name, aliases]
            entries:
              - [NK, Norwich, "NR NOR"]
              - [OX, Oxford]
            """)
        #expect(list.aliases(list.entries[0]) == ["NR", "NOR"])
        let values = list.multiplierValues()
        #expect(values.map(\.key) == ["NK", "NR", "NOR", "OX"])
        #expect(values[1].attributes == ["countsAs": "NK"])
        #expect(values[1].label == "Norwich")
        let set = try FixedMultiplierSet(id: "towns", keyType: .TEXT, values: values, keyPattern: nil)
        #expect(set.normalize("nor") == .valid("NK"))
        #expect(set.values.map(\.key) == ["NK", "OX"])
        #expect(list.problems().isEmpty)
    }

    @Test func anAliasThatIsAlsoACodeIsAProblem() throws {
        let list = try ContestList.parse("""
            schemaVersion: 1
            id: towns
            type: CODES
            columns: [code, name, aliases]
            entries:
              - [NK, Norwich, NR]
              - [NR, Newry]
            """)
        #expect(list.problems() == ["řádek 2: NR už je na řádku 1"])
    }
}
