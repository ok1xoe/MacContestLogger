import Foundation
import Testing
@testable import MCLCore

/// The AGCW member list as the call history of the AGCW contests (MCL-194). The club publishes its members as a
/// semicolon-separated CSV with a BOM and a header, `AGCW#;RUFZ;VORNAME`; `mcl-lists` turns it into a `MEMBERS` list
/// with only the call and the number. The rows below are made up.
@Suite struct AgcwMemberListTests {

    static let clubCsv: String = "\u{FEFF}AGCW#;RUFZ;VORNAME\r\n1;DL1AAA;Anna\r\n42;dk2bb;Bert\r\n3000;OK1XYZ;\r\n"

    static func members() throws -> ContestList {
        try ContestListConverter.convert(Self.clubCsv, format: .csv, type: .MEMBERS, id: "agcw_members",
                                         metadata: .init(name: "AGCW members", contests: ["agcw-qrp", "agcw-happy-new-year"]),
                                         columns: ["nr", "call", "-"], delimiter: ";", skip: 1)
    }

    @Test func convertsTheClubCsvToCallAndNumberOnly() throws {
        let list = try Self.members()
        #expect(list.columns == ["call", "nr"])
        #expect(list.entries == [["DL1AAA", "1"], ["DK2BB", "42"], ["OK1XYZ", "3000"]])
        #expect(list.problems().isEmpty)
        #expect(!list.yaml().contains("Anna"))
    }

    @Test func delimiterSkipAndDroppedColumnsAreGeneric() throws {
        // Without --skip the header becomes a row (and is reported as a malformed call).
        let withHeader = try ContestListConverter.convert(Self.clubCsv, format: .csv, type: .MEMBERS, id: "a",
                                                          columns: ["nr", "call", "-"], delimiter: ";")
        #expect(withHeader.entries.first == ["RUFZ", "AGCW#"])
        // A tab-separated file can use another delimiter too; a CODES key column is moved first as well.
        let codes = try ContestListConverter.convert("Praha 1|APA\n", format: .tsv, type: .CODES, id: "c",
                                                     columns: ["name", "code"], delimiter: "|")
        #expect(codes.columns == ["code", "name"])
        #expect(codes.entries == [["APA", "Praha 1"]])
        #expect(throws: ContestList.Failure.self) {
            try ContestListConverter.convert("A,B\n", format: .csv, type: .CODES, id: "x", columns: ["-", "-"])
        }
    }

    @Test func contestsRoundTripAndBecomeContestLines() throws {
        let list = try Self.members()
        #expect(list.yaml().contains("  contests: [agcw-qrp, agcw-happy-new-year]"))
        #expect(try ContestList.parse(list.yaml()) == list)
        #expect(list.n1mmLines() == ["# AGCW members", "#agcw-qrp", "#agcw-happy-new-year", "!!Order!!,Call,Exch1",
                                     "DL1AAA,1", "DK2BB,42", "OK1XYZ,3000"])
        let history = CallHistory.parse(list.n1mmLines())
        let qrp: Set<String> = [CallHistory.contestKey("agcw-qrp"), CallHistory.contestKey("AGCW QRP Contest")]
        let other: Set<String> = [CallHistory.contestKey("cq-ww-cw")]
        let known: Set<String> = qrp.union(other).union([CallHistory.contestKey("agcw-happy-new-year")])
        #expect(CallHistory.lookupDecision(tags: history.contestTags, contest: qrp, known: known) == true)
        #expect(CallHistory.lookupDecision(tags: history.contestTags, contest: other, known: known) == false)
    }

    @Test func commandTakesDelimiterSkipAndContests() {
        var files: [String: String] = ["Mitglieder.csv": Self.clubCsv]
        let read: (String) throws -> String = { path in
            guard let text = files[path] else { throw ContestList.Failure("missing \(path)") }
            return text
        }
        let write: (String, String) throws -> Void = { path, text in files[path] = text }
        let out = ContestListCommand.run(["convert", "--type", "MEMBERS", "--from", "csv", "Mitglieder.csv",
                                          "--id", "agcw_members", "--delimiter", ";", "--skip", "1",
                                          "--columns", "nr,call,-", "--contests", "agcw-qrp,agcw-happy-new-year",
                                          "-o", "agcw_members.yml"], read: read, write: write)
        #expect(out.code == 0)
        #expect(out.errors == "3 entries")
        #expect(files["agcw_members.yml"] == (try? Self.members())?.yaml().replacingOccurrences(
            of: "  name: \"AGCW members\"\n", with: ""))
        #expect(ContestListCommand.run(["convert", "--type", "MEMBERS", "--from", "csv", "Mitglieder.csv", "--id", "a",
                                        "--delimiter", ";;"], read: read, write: write).code == 2)
        #expect(ContestListCommand.run(["convert", "--type", "MEMBERS", "--from", "csv", "Mitglieder.csv", "--id", "a",
                                        "--skip", "x"], read: read, write: write).code == 2)
        #expect(ContestListCommand.delimiterCharacter("tab") == "\t")
    }

    static func received(_ contest: String) throws -> [ContestDefinition.ExchangeField] {
        let file = PublishedContestDataTests.root.appendingPathComponent("contests/\(contest).yaml")
        return try ContestDefinitionLoader.loadFile(file).exchange?.received?.compactMap { $0 } ?? []
    }

    /// The list read as a call history fills the member number of both AGCW contests, and in the QRP Contest not the
    /// class field (a TEXT field that would also take Exch1, but whose pattern rejects a number).
    @Test func prefillsTheMemberNumberInBothContests() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("agcw_members.yml").path
        try Self.members().yaml().write(toFile: path, atomically: true, encoding: .utf8)
        let history = CallHistory.load(path)
        #expect(history.size == 3)

        let qrp = history.prefill("dk2bb", try Self.received("agcw-qrp"))
        #expect(qrp["mbr"] == "42")
        #expect(qrp["cls"] == nil)
        let hny = history.prefill("DL1AAA", try Self.received("agcw-happy-new-year"))
        #expect(hny["mbr"] == "1")
        #expect(history.prefill("OK1ZZZ", try Self.received("agcw-qrp")).isEmpty)
    }
}
