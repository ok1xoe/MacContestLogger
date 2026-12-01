import Foundation
import Testing
@testable import MCLCore

/// Czech and Slovak domestic contests (MCL-187), scored from the published definitions: Holický pohár, SSB liga,
/// Cimrmanův Utajený Contest (CUC), the SNP Anniversary Contest and the two VHF QRP contests of ČAV.
@Suite struct OkDomesticContestsTests {

    /// OK (503), OM (504) and DL (230) with their DXCC numbers: the definitions limit who may be worked by entity.
    static let dxccJson = """
        {"dxcc": [
        {"entityCode":503,"name":"Czech Republic","countryCode":"CZ","continent":["EU"],"cq":[15],"itu":[28],\
        "prefix":"OK,OL","prefixRegex":"^(OK|OL)[0-9].*","deleted":false},
        {"entityCode":504,"name":"Slovak Republic","countryCode":"SK","continent":["EU"],"cq":[15],"itu":[28],\
        "prefix":"OM","prefixRegex":"^OM[0-9].*","deleted":false},
        {"entityCode":230,"name":"Germany","countryCode":"DE","continent":["EU"],"cq":[14],"itu":[28],\
        "prefix":"DL,DA","prefixRegex":"^(D[A-R])[0-9].*","deleted":false}
        ]}
        """

    static func session(_ id: String, myCall: String = "OK1XOE", myGrid: String? = nil) throws -> ContestSession {
        let dxcc = try DxccResolver.fromData(Data(Self.dxccJson.utf8))
        let root = PublishedContestDataTests.root
        let registry = try MultiplierSetRegistry(dxcc: dxcc).loadDir(root.appendingPathComponent("multipliers"))
        let definition = try ContestDefinitionLoader.loadFile(root.appendingPathComponent("contests/\(id).yaml"))
        let session = ContestSession(definition: definition, dxcc: dxcc, registry: registry, myCall: myCall,
                                     myGrid: myGrid)
        session.setTour(Tour.fromDefinition(definition))
        return session
    }

    static func log(_ s: ContestSession, _ call: String, _ fields: [(String, String)], band: String = "80m",
                    mode: String = "CW", at: Int64, sent: String) throws -> ContestSession.LogResult {
        var raw = JavaLinkedMap<String>()
        raw.put("rst", mode == "CW" ? "599" : "59")
        for (id, value) in fields {
            raw.put(id, value)
        }
        return try s.log(call: call, band: band, mode: mode, receivedRaw: raw, atEpochSecond: at, exchangeSent: sent)
    }

    // MARK: - Holický pohár

    /// 2027-04-24 05:00 UTC, the last Saturday of April.
    static let holice: Int64 = 1_808_542_800

    static func holice(_ s: ContestSession, _ call: String, _ district: String, mode: String = "CW",
                       minute: Int64 = 0) throws -> ContestSession.LogResult {
        try log(s, call, [("district", district)], mode: mode, at: holice + minute * 60,
                sent: (mode == "CW" ? "599" : "59") + " FPA")
    }

    /// 1 point per QSO; a district is one multiplier whichever mode it is worked on.
    @Test func holiceDistrictsCountOnce() throws {
        let s = try Self.session("holicky-pohar")
        #expect(try Self.holice(s, "OK1ABC", "LVC").points == 1)
        #expect(SessionFixture.newMultipliers(try Self.holice(s, "OM3XYZ", "NIT", minute: 1)) == 1)
        #expect(SessionFixture.newMultipliers(try Self.holice(s, "OK2DEF", "LVC", minute: 2)) == 0)
        // The same station on SSB (MIXED / QRP): a new QSO, but LVC is no new multiplier.
        let ssb = try Self.holice(s, "OK1ABC", "LVC", mode: "SSB", minute: 3)
        #expect(!ssb.dupe && ssb.points == 1)
        #expect(SessionFixture.newMultipliers(ssb) == 0)
        // My own district counts as well.
        #expect(SessionFixture.newMultipliers(try Self.holice(s, "OK1QQQ", "FPA", minute: 4)) == 1)
        let score = try s.score()
        #expect(score.qsoPoints == 5)
        #expect(score.multTotal == 3)
        #expect(score.total == 15)
    }

    /// A made-up district (QQQ) is flagged unknown and is no multiplier (MCL-208); Czech and Slovak districts count.
    @Test func holiceUnknownDistrictIsNoMultiplier() throws {
        let s = try Self.session("holicky-pohar")
        let unknown = try Self.holice(s, "OK1ABC", "QQQ")
        #expect(unknown.points == 1)
        #expect(SessionFixture.newMultipliers(unknown) == 0)
        #expect(unknown.multipliers.map(\.state) == [.unknownAccepted])
        #expect(SessionFixture.newMultipliers(try Self.holice(s, "OK2ABC", "GBM", minute: 1)) == 1)
        #expect(SessionFixture.newMultipliers(try Self.holice(s, "OM3ABC", "KEA", minute: 2)) == 1)
        // The unknown code was not tracked: entered again it is still no multiplier.
        #expect(SessionFixture.newMultipliers(try Self.holice(s, "OK1DEF", "qqq", minute: 3)) == 0)
        let score = try s.score()
        #expect(score.qsoPoints == 4)
        #expect(score.multTotal == 2)
        #expect(score.total == 8)
    }

    /// Each station once per mode; only OK/OL/OM stations.
    @Test func holiceDupesAndWorkableStations() throws {
        let s = try Self.session("holicky-pohar")
        try Self.holice(s, "OK1ABC", "LVC")
        let dupe = try Self.holice(s, "OK1ABC", "LVC", minute: 5)
        #expect(dupe.dupe && dupe.points == 0)
        let dl = try Self.holice(s, "DL1ABC", "XYZ", minute: 6)
        #expect(!dl.workable && dl.points == 0)
        let score = try s.score()
        #expect(score.qsoPoints == 1)
        #expect(score.multTotal == 1)
    }

    // MARK: - SSB liga

    /// 2026-12-05 06:00 UTC, the first Saturday of December (07:00 local time).
    static let ssbLiga: Int64 = 1_796_450_400

    static func ssbLiga(_ s: ContestSession, _ call: String, _ district: String, minute: Int64 = 0)
        throws -> ContestSession.LogResult {
        try log(s, call, [("district", district)], mode: "SSB", at: ssbLiga + minute * 60, sent: "59 DPM")
    }

    /// 1 point per QSO; the worked districts plus my own district, which always counts and is never counted twice.
    @Test func ssbLigaCountsMyOwnDistrictOnce() throws {
        let s = try Self.session("ssb-liga")
        let first = try Self.ssbLiga(s, "OK1ABC", "BRA")
        #expect(first.points == 1)
        // The first QSO puts my own district in (`includeOwn`, MCL-209).
        #expect(first.multipliers.map(\.seededOwnKey) == ["DPM"])
        #expect(SessionFixture.newMultipliers(try Self.ssbLiga(s, "OM2RL", "SKA", minute: 1)) == 1)
        // My own district worked: a point, but no multiplier of its own (it is already counted).
        let own = try Self.ssbLiga(s, "OK1DEF", "DPM", minute: 2)
        #expect(own.points == 1)
        #expect(SessionFixture.newMultipliers(own) == 0)
        #expect(SessionFixture.newMultipliers(try Self.ssbLiga(s, "OK5AW", "BRA", minute: 3)) == 0)
        let score = try s.score()
        #expect(score.qsoPoints == 4)
        #expect(score.multTotal == 3)            // BRA, SKA and my own DPM, shown in the count (MCL-209)
        #expect(score.total == 12)               // 4 x 3, as before with `qsoPoints * (multTotal + 1)`
    }

    /// Each station once; stations outside OK/OM do not count.
    @Test func ssbLigaDupesAndForeignStations() throws {
        let s = try Self.session("ssb-liga")
        try Self.ssbLiga(s, "OK1ABC", "BRA")
        let dupe = try Self.ssbLiga(s, "OK1ABC", "BRA", minute: 10)
        #expect(dupe.dupe && dupe.points == 0)
        let dl = try Self.ssbLiga(s, "DL1ABC", "BRA", minute: 11)
        #expect(!dl.workable && dl.points == 0)
        let score = try s.score()
        #expect(score.qsoPoints == 1)
        #expect(score.total == 2)
    }

    // MARK: - CUC

    /// 2026-11-30 17:30 UTC, a Monday.
    static let cuc: Int64 = 1_796_059_800

    static func cuc(_ s: ContestSession, _ call: String, minute: Int64) throws -> ContestSession.LogResult {
        try log(s, call, [("nr", "1")], at: cuc + minute * 60, sent: "599 001")
    }

    /// 1 point, a VLP station (/Q) 2; each station once per 15-minute stage; nothing after 17:59.
    @Test func cucStagesAndVlpStations() throws {
        let s = try Self.session("cuc")
        #expect(try Self.cuc(s, "OK1IF", minute: 0).points == 1)
        #expect(try Self.cuc(s, "OK1DDQ/Q", minute: 1).points == 2)
        let dupe = try Self.cuc(s, "OK1IF", minute: 10)
        #expect(dupe.dupe && dupe.points == 0)
        // The second stage: the same stations again.
        let again = try Self.cuc(s, "OK1IF", minute: 15)
        #expect(!again.dupe && again.points == 1)
        #expect(try Self.cuc(s, "OK1DDQ/Q", minute: 20).points == 2)
        // The period is 30 minutes (`durationMinutes`, MCL-211); the `workable` window decides the score: 17:59
        // counts, 18:00 does not.
        #expect(try Self.cuc(s, "OK2AAA", minute: 29).points == 1)
        let late = try Self.cuc(s, "OK2XYZ", minute: 30)
        #expect(!late.workable && late.points == 0)
        let score = try s.score()
        #expect(score.qsoPoints == 7)
        #expect(score.multTotal == 0)
        #expect(score.total == 7)
    }

    // MARK: - SNP Anniversary Contest

    /// 2026-08-16 04:00 UTC, the third Sunday of August.
    static let snp: Int64 = 1_786_852_800

    static func snp(_ s: ContestSession, _ call: String, _ qth: String, _ info: String, mode: String = "CW",
                    minute: Int64) throws -> ContestSession.LogResult {
        let rst = mode == "CW" ? "599" : "59"
        let sent = minute < 60 ? "\(rst) 001 03861 JM" : "\(rst) 037 MAR 43"
        return try log(s, call, [("nr", "1"), ("qth", qth), ("info", info)], mode: mode, at: snp + minute * 60,
                       sent: sent)
    }

    /// 5 points per QSO; postcodes in stage 1 and districts in stage 2 are multipliers, once per stage whatever
    /// the mode; the same station once per mode and stage.
    @Test func snpPostcodesAndDistrictsPerStage() throws {
        let s = try Self.session("om-snp")
        #expect(try Self.snp(s, "OM3KFV", "03861", "JM", minute: 0).points == 5)
        #expect(SessionFixture.newMultipliers(try Self.snp(s, "OK1ABC", "53401", "PN", minute: 1)) == 1)
        // The same station on SSB (MIX): 5 more points, the postcode is no new multiplier.
        let ssb = try Self.snp(s, "OM3KFV", "03861", "JM", mode: "SSB", minute: 10)
        #expect(!ssb.dupe && ssb.points == 5)
        #expect(SessionFixture.newMultipliers(ssb) == 0)
        let dupe = try Self.snp(s, "OM3KFV", "03861", "JM", minute: 20)
        #expect(dupe.dupe && dupe.points == 0)
        // Stage 2: districts, and the stations count again.
        let stage2 = try Self.snp(s, "OM3KFV", "MAR", "43", minute: 60)
        #expect(!stage2.dupe && stage2.points == 5)
        #expect(SessionFixture.newMultipliers(stage2) == 1)
        #expect(SessionFixture.newMultipliers(try Self.snp(s, "OK1ABC", "FPA", "00", minute: 61)) == 1)
        #expect(SessionFixture.newMultipliers(try Self.snp(s, "OM5XYZ", "MAR", "51", minute: 62)) == 0)
        let score = try s.score()
        #expect(score.qsoPoints == 30)
        #expect(score.multTotal == 4)            // 03861, 53401; MAR, FPA
        #expect(score.total == 120)
    }

    /// The sent exchange follows the stage by itself (MCL-210): postcode + initials until 0500 UTC, then district +
    /// year of birth; the description no longer asks the operator to change the values by hand.
    @Test func snpSentExchangeFollowsTheStage() throws {
        let s = try Self.session("om-snp")
        let definition = s.definition
        #expect(definition.requires?.engine == 2)
        #expect(definition.metadata?.description?.contains("change them") == false)
        var setup = ContestSetup()
        setup.sentExchange = ["qth": "03861", "info": "JM", "district": "MAR", "yob": "43"]
        let start = Date(timeIntervalSince1970: TimeInterval(Self.snp))
        func flat(_ minute: Double) -> String? {
            SentExchange.flat(definition: definition, setup: setup, mode: .cw, serial: 37, rstSent: "599",
                              ownQth: nil, at: start.addingTimeInterval(minute * 60))
        }
        #expect(flat(5) == "599 37 03861 JM")
        #expect(flat(59) == "599 37 03861 JM")
        #expect(flat(60) == "599 37 MAR 43")
        #expect(flat(110) == "599 37 MAR 43")
    }

    /// Only OM and OK stations; the exchange is a postcode or a district plus initials or two digits.
    @Test func snpWorkableStationsAndExchange() throws {
        let s = try Self.session("om-snp")
        let dl = try Self.snp(s, "DL1ABC", "12345", "AB", minute: 0)
        #expect(!dl.workable && dl.points == 0)
        let definition = s.definition
        func regex(_ id: String) throws -> String {
            let field = try #require(definition.exchange?.received?.compactMap { $0 }.first { $0.id == id })
            return try #require(field.validation?.regex)
        }
        let qth = try regex("qth")
        for good in ["03861", "MAR", "mar"] {
            #expect(good.range(of: qth, options: .regularExpression) != nil, "\(good)")
        }
        for bad in ["0386", "038 61", "MA", "MART"] {
            #expect(bad.range(of: qth, options: .regularExpression) == nil, "\(bad)")
        }
        let info = try regex("info")
        for good in ["JM", "43", "00"] {
            #expect(good.range(of: info, options: .regularExpression) != nil, "\(good)")
        }
        for bad in ["1943", "J1"] {
            #expect(bad.range(of: info, options: .regularExpression) == nil, "\(bad)")
        }
    }

    // MARK: - ČAV VHF QRP contests

    /// 2026-02-08 09:00 UTC (winter) and 2026-08-02 07:00 UTC (summer).
    static let winter: Int64 = 1_770_541_200
    static let summer: Int64 = 1_785_654_000

    static func vhf(_ s: ContestSession, _ call: String, _ loc: String, band: String, at: Int64)
        throws -> ContestSession.LogResult {
        try log(s, call, [("nr", "1"), ("loc", loc)], band: band, mode: "SSB", at: at, sent: "59 001 JO70FD")
    }

    /// 1 point per km (rounded up), 1 point in the same locator; 432 MHz in the first two hours and 144 MHz in the
    /// last two; each station once per band.
    @Test func winterQrpDistanceAndBandWindows() throws {
        let s = try Self.session("cav-zimni-qrp", myGrid: "JO70FD")
        let km = Maidenhead.distanceKm("JO70FD", "JN79US")
        #expect(km > 50)
        let uhf = try Self.vhf(s, "OK2KZR", "JN79US", band: "70cm", at: Self.winter)
        #expect(uhf.points == Int32(km.rounded(.up)))
        #expect(try Self.vhf(s, "OK1KHL", "JO70FD", band: "70cm", at: Self.winter + 600).points == 1)
        let dupe = try Self.vhf(s, "OK1KHL", "JO70FD", band: "70cm", at: Self.winter + 1_200)
        #expect(dupe.dupe && dupe.points == 0)
        // 144 MHz before 11:00 scores nothing, after 11:00 the same station counts again.
        let early = try Self.vhf(s, "OK2KZR", "JN79US", band: "2m", at: Self.winter + 1_800)
        #expect(!early.workable && early.points == 0)
        let vhf = try Self.vhf(s, "OK1KHL", "JO70FD", band: "2m", at: Self.winter + 7_300)
        #expect(vhf.workable && vhf.points == 1)
        let lateUhf = try Self.vhf(s, "OK1ABC", "JO70FD", band: "70cm", at: Self.winter + 7_400)
        #expect(!lateUhf.workable && lateUhf.points == 0)
        let score = try s.score()
        #expect(score.qsoPoints == Int64(km.rounded(.up)) + 2)
        #expect(score.multTotal == 0)
    }

    /// 144 MHz only; a rover (/R) scores 0.
    @Test func summerQrpRoverScoresZero() throws {
        let s = try Self.session("cav-letni-qrp", myGrid: "JO70FD")
        let km = Maidenhead.distanceKm("JO70FD", "JN79US")
        #expect(try Self.vhf(s, "OK2KZR", "JN79US", band: "2m", at: Self.summer).points == Int32(km.rounded(.up)))
        #expect(try Self.vhf(s, "OK1ABC/R", "JN79US", band: "2m", at: Self.summer + 60).points == 0)
        #expect(try Self.vhf(s, "OK1KHL", "JO70FD", band: "2m", at: Self.summer + 120).points == 1)
        #expect(s.definition.bands == ["2m"])
        #expect(try s.score().qsoPoints == Int64(km.rounded(.up)) + 1)
    }
}
