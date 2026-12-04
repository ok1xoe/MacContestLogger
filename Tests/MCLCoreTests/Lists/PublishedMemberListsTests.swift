import Foundation
import Testing
@testable import MCLCore

/// The member lists and the EU PSK areas list that ship with the contest data (MCL-227): each is in the common list
/// format, holds only a call and a number, and is named by the definitions of its contests, so the in-app update
/// brings them with no local step.
@Suite struct PublishedMemberListsTests {

    static var multipliers: URL { PublishedContestDataTests.root.appendingPathComponent("multipliers") }

    /// list file → (contests naming it, least number of rows, the pattern every number must match)
    static let lists: [String: (contests: [String], minimum: Int, number: String)] = [
        "skcc_member_list.yml": (["skcc-wes", "skcc-sks", "skcc-skse", "skcc-qso-party"], 30_000, "^[0-9]+[CTS]?$"),
        "feldhell_member_list.yml": (["feld-hell-sprint"], 7_500, "^[0-9]{1,6}$"),
        "dig_member_list.yml": (["dig-qso-party-hf-cw", "dig-qso-party-hf-ssb", "dig-qso-party-vhf", "dig-short-cw",
                                 "dig-short-ssb"], 6_000, "^[0-9]{1,5}$"),
        "agcw_member_list.yml": (["agcw-qrp", "agcw-happy-new-year"], 2_000, "^[0-9]{1,5}$"),
        "okqrp_member_list.yml": (["ok-qrp"], 700, "^[0-9]{3}$"),
        "epc_member_list.yml": (["epc-psk63-qso-party"], 37_000, "^[0-9]{5}$"),
    ]

    static func load(_ name: String) throws -> ContestList {
        try ContestList.parse(String(contentsOf: multipliers.appendingPathComponent(name), encoding: .utf8))
    }

    @Test func memberListsAreCallAndNumberOnly() throws {
        for (name, expected) in Self.lists.sorted(by: { $0.key < $1.key }) {
            let list = try Self.load(name)
            #expect(list.type == .MEMBERS, "\(name)")
            #expect(list.columns == ["call", "nr"], "\(name): no names or places")
            #expect(list.problems() == [], "\(name)")
            #expect(list.metadata.source?.hasPrefix("http") == true, "\(name): the source is named")
            #expect(list.entries.count >= expected.minimum, "\(name): \(list.entries.count) rows")
            let number = try NSRegularExpression(pattern: expected.number)
            for row in list.entries where row.count == 2 {
                let range = NSRange(row[1].startIndex..., in: row[1])
                #expect(number.firstMatch(in: row[1], range: range) != nil, "\(name): \(row[0]) \(row[1])")
            }
            #expect(!list.entries.contains { $0[0].uppercased().hasPrefix("SWL") }, "\(name): no listeners")
        }
    }

    @Test func definitionsNameTheirLists() throws {
        var named: [String: String] = [:]
        for definition in try ContestCatalog.fromDir(PublishedContestDataTests.root.appendingPathComponent("contests")) {
            if let name = definition.callHistory, let id = definition.id { named[id] = name }
        }
        for (name, expected) in Self.lists {
            for contest in expected.contests {
                #expect(named[contest] == name, "\(contest)")
            }
        }
    }

    /// A member's number fills the exchange field of each contest from the published list.
    @Test func listsFillTheExchangeOfTheirContests() throws {
        let fields: [String: String] = ["skcc-wes": "nr", "skcc-sks": "nr", "skcc-skse": "nr", "skcc-qso-party": "nr",
                                        "feld-hell-sprint": "nr", "dig-short-cw": "mbr", "dig-qso-party-vhf": "mbr",
                                        "agcw-qrp": "mbr", "agcw-happy-new-year": "mbr", "ok-qrp": "nr",
                                        "epc-psk63-qso-party": "exch"]
        let contests = try ContestCatalog.fromDir(PublishedContestDataTests.root.appendingPathComponent("contests"))
        for (id, field) in fields.sorted(by: { $0.key < $1.key }) {
            let definition = try #require(contests.first { $0.id == id }, "\(id)")
            let url = try #require(ContestDataPaths.contestMemberList(definition.callHistory,
                                                                      root: PublishedContestDataTests.root), "\(id)")
            let list = try ContestList.parse(String(contentsOf: url, encoding: .utf8))
            let history = CallHistory.load(url.path)
            let row = try #require(list.entries.first)
            let filled = history.prefill(row[0], (definition.exchange?.received ?? []).compactMap { $0 })
            #expect(filled[field] == row[1].uppercased(), "\(id): \(field)")
        }
    }

    @Test func skcc() throws {
        let list = try Self.load("skcc_member_list.yml")
        let numbers = Dictionary(list.entries.map { ($0[0], $0[1]) }, uniquingKeysWith: { first, _ in first })
        #expect(numbers["KC9ECI"] == "1")
        #expect(numbers["KI4CIA"] == "2C")
        #expect(!list.entries.contains { $0[0].hasSuffix("/SK") || $0[0].hasSuffix("/EX") }, "no silent keys")
    }

    @Test func epcNumbersAreFiveDigitsAndAgreeWithTheMultiplierSet() throws {
        let list = try Self.load("epc_member_list.yml")
        let numbers = Dictionary(list.entries.map { ($0[0], $0[1]) }, uniquingKeysWith: { first, _ in first })
        #expect(numbers["MM0DFV"] == "00001", "the slashed zero is written as 0")
        #expect(numbers["GM0WRR"] == "00002")
        #expect(numbers["G3SEM"] == nil, "no silent keys")
        let registry = try MultiplierSetRegistry(dxcc: try SessionFixture.dxcc()).loadDir(Self.multipliers)
        let set = try registry.get("epc_numbers")
        #expect(set.values.count == 37_769)
        #expect(set.isExpected("00001") && set.isExpected("00004"), "a silent key's number is still a valid number")
        #expect(!set.isExpected("38999"))
        for row in list.entries.prefix(500) { #expect(set.isExpected(row[1]), "\(row[0])") }
    }

    @Test func feldHellNumbersAreWrittenAsTheyAreSent() throws {
        let list = try Self.load("feldhell_member_list.yml")
        let numbers = Dictionary(list.entries.map { ($0[0], $0[1]) }, uniquingKeysWith: { first, _ in first })
        #expect(numbers["WW1FHC"] == "1")
        #expect(numbers["N3LFC"] == "2")
    }

    // MARK: - EU PSK areas

    @Test func euPskAreasSetHoldsTheClubList() throws {
        let registry = try MultiplierSetRegistry(dxcc: try SessionFixture.dxcc()).loadDir(Self.multipliers)
        let set = try registry.get("eu_psk_areas")
        #expect(set.values.count == 7_516)
        #expect(set.enumerable)
        #expect(set.isExpected("EUOMPM"))
        #expect(set.isExpected("NOTMSE"))
        let known = try #require(set.values.first { $0.key == "EUOMPM" })
        #expect(known.label == "Headquarters of the Magistral Palace (Malta Palace)")
        // A code that is not in the list (a newer area) still counts; a wrong shape does not.
        #expect(!set.isExpected("EUZZZZ"))
        #expect(set.normalize("euzzzz") == .valid("EUZZZZ"))
        #expect(set.normalize("E") != .valid("E"), "one character is not a code")
        #expect(set.normalize("EU.OM.PM") != .valid("EU.OM.PM"), "a code is written without dots")
    }

    @Test func euPskAreasListIsInTheCommonFormat() throws {
        let list = try ContestList.load(PublishedContestDataTests.root.appendingPathComponent("lists/eu_psk_areas.yml"))
        #expect(list.type == .CODES)
        #expect(list.columns == ["code", "name"])
        #expect(list.problems() == [])
        #expect(list.entries.count == 7_516)
        #expect(list.metadata.source == "https://eupsk.club/documents/euareas.xls")
    }

    /// The local `mcl-lists epc-areas` result replaces the published set (the way to a newer edition).
    @Test func localSetStillReplacesThePublishedOne() throws {
        let set = EpcAreas.setYaml()
        #expect(set.contains("id: eu_psk_areas"))
        #expect(set.contains("enumerable: true"))
    }
}
