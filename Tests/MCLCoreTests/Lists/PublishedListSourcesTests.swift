import Foundation
import Testing
@testable import MCLCore

/// `contest-data/lists/` holds the source of every CSV values file of a published multiplier set, in the common list
/// format (MCL-196). The sets keep reading the CSV, the only values format v0.9.0-rc1 understands; the lists are not
/// in an index, so the updater does not download them. Each CSV must be an exact copy of its list.
@Suite struct PublishedListSourcesTests {

    static var contestData: URL { PublishedContestDataTests.root }

    static func listFiles() throws -> [URL] {
        let dir = contestData.appendingPathComponent("lists")
        return try FileManager.default.contentsOfDirectory(atPath: dir.path)
            .filter { $0.hasSuffix(".yml") }.sorted().map { dir.appendingPathComponent($0) }
    }

    /// The CSV values file of a published set, `nil` = the set has none (or no such set).
    static func csvValuesFile(_ setId: String) throws -> URL? {
        let dir = contestData.appendingPathComponent("multipliers")
        let set = dir.appendingPathComponent(setId + ".yaml")
        guard FileManager.default.fileExists(atPath: set.path) else { return nil }
        guard let file = try MultiplierSetLoader.loadFile(set).valuesFile, file.lowercased().hasSuffix(".csv") else {
            return nil
        }
        return dir.appendingPathComponent(file)
    }

    @Test func everyListIsTheSourceOfItsSetsCsv() throws {
        let files = try Self.listFiles()
        #expect(!files.isEmpty)
        for file in files {
            let list = try ContestList.load(file)
            let id = file.deletingPathExtension().lastPathComponent
            #expect(list.id == id, "\(file.lastPathComponent): id \(list.id)")
            #expect(list.type == .CODES, "\(id): a values file is a CODES list")
            #expect(list.problems() == [], "\(id)")
            #expect(list.metadata.source?.hasPrefix("http") == true, "\(id): the list names where its values come from")
            guard let csv = try Self.csvValuesFile(id) else {
                Issue.record("\(id): no published set reads a CSV values file of this id")
                continue
            }
            let text = String(decoding: try Data(contentsOf: csv), as: UTF8.self)
            let differences = list.valueDifferences(csv: text)
            #expect(differences == [], "\(id): \(differences.prefix(5).joined(separator: "; "))")
        }
    }

    /// The documented way to change a set's values works: `mcl-lists export --to csv` of each list writes a CSV with
    /// its values (the `calls` column included).
    @Test func exportingAListWritesItsValues() throws {
        for file in try Self.listFiles() {
            let list = try ContestList.load(file)
            let csv = list.csvLines().joined(separator: "\n") + "\n"
            #expect(list.valueDifferences(csv: csv) == [], "\(list.id)")
        }
    }

    /// Every CSV values file has its list, so a new CSV set cannot skip the common format.
    @Test func everyCsvValuesFileHasAList() throws {
        let dir = Self.contestData.appendingPathComponent("multipliers")
        let lists = Set(try Self.listFiles().map { $0.deletingPathExtension().lastPathComponent })
        let sets = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasSuffix(".yaml") }
            .map { String($0.dropLast(5)) }.sorted()
        let missing = try sets.filter { try Self.csvValuesFile($0) != nil && !lists.contains($0) }
        #expect(missing == [])
    }

    /// The guard can turn red: a changed label, a missing row and a changed `calls` column are each reported.
    @Test func comparisonFindsEveryDifference() throws {
        let list = try ContestList.parse("""
            schemaVersion: 1
            id: test_hq
            type: CODES
            columns: [code, name, calls]
            entries:
              - [AA, Alpha, "AA1A;AA2A"]
              - [BB, Bravo]
            """)
        #expect(list.valueDifferences(csv: "# copy\nAA,Alpha,AA1A;AA2A\nBB,Bravo\n") == [])
        #expect(list.valueDifferences(csv: "AA,Alpha,AA1A;AA2A\nBB,Brava\n").count == 1)
        #expect(list.valueDifferences(csv: "AA,Alpha,AA1A;AA2A\n") == ["row 2: list BB | Bravo, CSV -"])
        #expect(list.valueDifferences(csv: "AA,Alpha,AA1A\nBB,Bravo\n").count == 1)
        // A CSV row without a label is named by its code, like a list row without a name.
        #expect(list.valueDifferences(csv: "AA,Alpha,AA1A;AA2A\nBB,\n").count == 1)
        let unnamed = try ContestList.parse("schemaVersion: 1\nid: t\ntype: CODES\ncolumns: [code, name]\nentries:\n  - [CC]\n")
        #expect(unnamed.valueDifferences(csv: "CC,\n") == [])
    }
}
