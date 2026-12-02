import Foundation
import Testing
@testable import MCLCore

/// Round 3 of the review of the definitions converted from DXLog.net contest files against the organizers' current
/// rules (MCL-226), first part: the leftovers of batch 1 and the first part of batch 2. The corrected rules are
/// exercised here, the pinned sample scores stay in the fixtures.
@Suite struct DxlogReviewRound3MTests {

    typealias Batch = DxlogBatchOneDefinitionsTests

    static func definition(_ id: String) throws -> ContestDefinition {
        try ContestDefinitionLoader.loadFile(PublishedContestDataTests.root.appendingPathComponent("contests/\(id).yaml"))
    }

    typealias Log = ContestSession.LogResult

    static func log(_ s: ContestSession, _ call: String, _ fields: [(String, String)], band: String = "40m",
                    mode: String = "CW", _ minute: Int64, sent: String) throws -> Log {
        try CalendarContestDefinitionsTests.log(s, call, fields, band: band, mode: mode, minute: minute, sent: sent)
    }

    /// Definitions whose metadata was written from the organizer's page: they name an organizer and no longer carry
    /// the generated description.
    static let verifiedIds = [
        "9a-activity-contest", "agcw-ntc-friendship-qso-party", "agcw-qrp-qrp-party", "agcw-yl-cw-party",
        "all-austrian-160m", "balkan-hf", "chile-wpx-dx", "cncw", "concurso-marechal-rondon", "concurso-nacional-fonia",
        "cq-vojvodina", "croatian-activity-contest", "darc-yl-contest", "es-open-championship", "es-ull-kv",
        "farroupilha-vhf", "foc-marathon", "tara-rtty-melee",
    ]

    @Test(arguments: verifiedIds) func metadataNamesTheOrganizer(id: String) throws {
        let metadata = try #require(try Self.definition(id).metadata)
        #expect(!(metadata.organizer ?? "").isEmpty, "\(id): organizer")
        #expect(!(metadata.officialUrl ?? "").isEmpty, "\(id): official URL")
        #expect(!(metadata.description ?? "").contains("Score: QSO points times multipliers"), "\(id): no generated description")
    }

    /// AGCW/NTC Friendship QSO Party: 80 and 40 m only; the club station DL0SLW counts 10 points like the other club
    /// stations.
    @Test func ntcPartyIsOn80And40AndKnowsTheSlwClubStation() throws {
        let definition = try Self.definition("agcw-ntc-friendship-qso-party")
        #expect(definition.bands == ["80m", "40m"])
        let s = try Batch.session("agcw-ntc-friendship-qso-party", own: "OK1XOE")
        let club = try Self.log(s, "DL0SLW", [("name", "SLW"), ("exch", "AGCW1")], 0, sent: "599 TOM NM")
        #expect(Int(club.points) == 10)
        let member = try Self.log(s, "DL1ABC", [("name", "OTTO"), ("exch", "AGCW12")], 1, sent: "599 TOM NM")
        #expect(Int(member.points) == 4)
        let other = try Self.log(s, "DL2ABC", [("name", "OTTO"), ("exch", "NM")], 2, sent: "599 TOM NM")
        #expect(Int(other.points) == 2)
    }

    /// CQ Vojvodina: Kula has its own registration mark KU; the own mark is not a multiplier.
    @Test func vojvodinaHasTheKulaMarkAndIgnoresTheOwnMark() throws {
        let s = try Batch.session("cq-vojvodina", own: "YT1ABC")
        let kula = try Self.log(s, "YU7AA", [("nr", "1"), ("exch", "KU")], band: "80m", mode: "CW", 0, sent: "599 1 NS")
        #expect(Int(kula.points) == 2 && SessionFixture.newMultipliers(kula) == 1)
        let sombor = try Self.log(s, "YU7BB", [("nr", "2"), ("exch", "SO")], band: "80m", mode: "CW", 1, sent: "599 2 NS")
        #expect(SessionFixture.newMultipliers(sombor) == 1)
        let own = try Self.log(s, "YU7CC", [("nr", "3"), ("exch", "NS")], band: "80m", mode: "CW", 2, sent: "599 3 NS")
        #expect(SessionFixture.newMultipliers(own) == 0, "the own registration mark does not count")
    }

    /// Croatian Activity Contest: RST and the 6-character locator, no serial number.
    @Test func croatianActivityContestSendsNoSerialNumber() throws {
        let definition = try Self.definition("croatian-activity-contest")
        #expect((definition.exchange?.sent ?? []).compactMap { $0?.id } == ["rst"])
        #expect(definition.numbering == nil)
    }

    /// Estonian VHF cup: no serial number; a QSO inside one locator square is worth 3 points (6 on 70 cm, 9 on 23 cm).
    @Test func estonianVhfCupSameSquarePoints() throws {
        let definition = try Self.definition("es-ull-kv")
        #expect((definition.exchange?.sent ?? []).compactMap { $0?.id } == ["rst"])
        let s = try Batch.session("es-ull-kv", own: "ES1ABC")
        let two = try Self.log(s, "ES2AA", [("grid", "JO70")], band: "2m", mode: "SSB", 0, sent: "59")
        let seventy = try Self.log(s, "ES2BB", [("grid", "JO70")], band: "70cm", mode: "SSB", 1, sent: "59")
        let microwave = try Self.log(s, "ES2CC", [("grid", "JO70")], band: "23cm", mode: "SSB", 2, sent: "59")
        #expect(Int(two.points) == 3 && Int(seventy.points) == 6 && Int(microwave.points) == 9)
        let far = try Self.log(s, "ES2DD", [("grid", "KO29")], band: "2m", mode: "SSB", 3, sent: "59")
        #expect(Int(far.points) > 9, "a QSO to another square scores the distance in kilometres")
    }

    /// Farroupilha VHF: 2 m FM, no exchange; a point per QSO with a station of Rio Grande do Sul, a multiplier per
    /// different prefix group, a station once.
    @Test func farroupilhaFollowsTheCurrentRules() throws {
        let definition = try Self.definition("farroupilha-vhf")
        #expect(definition.modes == ["FM"] && definition.bands == ["2m"])
        let s = try Batch.session("farroupilha-vhf", own: "PY3AAA")
        let first = try Self.log(s, "PY3BBB", [], band: "2m", mode: "FM", 0, sent: "59")
        #expect(Int(first.points) == 1 && SessionFixture.newMultipliers(first) == 1)
        let samePrefix = try Self.log(s, "PY3CCC", [], band: "2m", mode: "FM", 1, sent: "59")
        #expect(SessionFixture.newMultipliers(samePrefix) == 0)
        let other = try Self.log(s, "PU3DDD", [], band: "2m", mode: "FM", 2, sent: "59")
        #expect(SessionFixture.newMultipliers(other) == 1)
        let outside = try Self.log(s, "PY2EEE", [], band: "2m", mode: "FM", 3, sent: "59")
        #expect(Int(outside.points) == 0 && SessionFixture.newMultipliers(outside) == 0)
        let again = try Self.log(s, "PY3BBB", [], band: "2m", mode: "FM", 4, sent: "59")
        #expect(again.dupe)
        #expect(Int(try s.score().total) == 3 * 2)
    }

    /// Marechal Rondon: the indigenous peoples states weigh 2, the telegraph line states 3, the others 1.
    @Test func rondonWeighsTheSpecialStates() throws {
        let s = try Batch.session("concurso-marechal-rondon", own: "PY2ABC")
        func qso(_ call: String, _ state: String, _ minute: Int64) throws -> Log {
            try Self.log(s, call, [("exch", state)], mode: "CW", minute, sent: "599 SP")
        }
        _ = try qso("PY1AA", "SP", 0)
        _ = try qso("PY1BB", "AC", 1)
        _ = try qso("PY1CC", "MT", 2)
        #expect(Int(try s.score().total) == 3 * (1 + 2 + 3))
    }

    /// Concurso Nacional Fonia: the own province counts as a multiplier, the call districts only for Spanish stations.
    @Test func nacionalFoniaCountsTheOwnProvince() throws {
        let s = try Batch.session("concurso-nacional-fonia", own: "EA4ABC")
        let own = try Self.log(s, "EA4DEF", [("exch", "M")], mode: "SSB", 0, sent: "59 M")
        #expect(SessionFixture.newMultipliers(own) == 2, "the province M and the district 4")
        let foreign = try Self.log(s, "W1AW", [("exch", "")], mode: "SSB", 1, sent: "59 M")
        #expect(Int(foreign.points) == 0 && SessionFixture.newMultipliers(foreign) == 0)
    }

    /// DARC YL contest: a station is worked once per band, whatever the mode.
    @Test func darcYlContestDupeIsPerBand() throws {
        let s = try Batch.session("darc-yl-contest", own: "OK1XOE")
        let first = try Self.log(s, "DL1YL", [("name", "ANNA"), ("exch", "YL")], band: "80m", mode: "CW", 0, sent: "599 TOM OM")
        #expect(!first.dupe && Int(first.points) == 1)
        let otherMode = try Self.log(s, "DL1YL", [("name", "ANNA"), ("exch", "YL")], band: "80m", mode: "SSB", 1, sent: "59 TOM OM")
        #expect(otherMode.dupe)
        let otherBand = try Self.log(s, "DL1YL", [("name", "ANNA"), ("exch", "YL")], band: "40m", mode: "SSB", 2, sent: "59 TOM OM")
        #expect(!otherBand.dupe)
        let definition = try Self.definition("darc-yl-contest")
        #expect(definition.period?.durationHours == 3)
    }
}
