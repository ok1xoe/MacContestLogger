import Foundation
import Testing
@testable import MCLCore

/// `exchange.stages` (MCL-210): a different sent exchange from a later stage (session of `period.sessions`) on. The
/// entry window, the CW exchange and the stored sent exchange of a QSO follow the stage; SNP Anniversary Contest
/// sends postcode + initials in stage 1 and district + year of birth in stage 2.
@Suite struct ExchangeStagesTests {

    /// 2026-08-16 04:00 UTC, the third Sunday of August.
    static let start = Date(timeIntervalSince1970: 1_786_852_800)

    static func at(_ minute: Int) -> Date { start.addingTimeInterval(Double(minute) * 60) }

    static func snp() throws -> ContestDefinition {
        try ContestDefinitionLoader.loadFile(PublishedContestDataTests.root.appendingPathComponent("contests/om-snp.yaml"))
    }

    static func setup() -> ContestSetup {
        var setup = ContestSetup()
        setup.sentExchange = ["qth": "03861", "info": "JM", "district": "MAR", "yob": "43"]
        return setup
    }

    // MARK: stage of a moment

    @Test func stageFollowsTheSessions() throws {
        let def = try Self.snp()
        #expect(def.stageNumber(at: Self.at(0)) == 1)
        #expect(def.stageNumber(at: Self.at(59)) == 1)
        #expect(def.stageNumber(at: Self.at(60)) == 2)
        #expect(def.stageNumber(at: Self.at(119)) == 2)
    }

    /// Before the start the first stage is shown (preparing the log), after the end the last one.
    @Test func outsideTheContest() throws {
        let def = try Self.snp()
        #expect(def.stageNumber(at: Self.at(-60)) == 1)
        #expect(def.stageNumber(at: Self.at(-1)) == 1)
        #expect(def.stageNumber(at: Self.at(120)) == 2)
        #expect(def.stageNumber(at: Self.at(150)) == 2)
        // The next day at the same time is the same stage.
        #expect(def.stageNumber(at: Self.at(24 * 60 + 70)) == 2)
    }

    @Test func noSessionsNoStage() throws {
        var def = try Self.snp()
        def.period?.sessions = nil
        #expect(def.stageNumber(at: Self.start) == nil)
        #expect(def.resolved(at: Self.at(70)) == def)
    }

    // MARK: sent fields

    @Test func sentFieldsOfAStage() throws {
        let def = try Self.snp()
        #expect(def.sentFields(stage: 1)?.compactMap { $0?.id } == ["rst", "nr", "qth", "info"])
        #expect(def.sentFields(stage: 2)?.compactMap { $0?.id } == ["rst", "nr", "district", "yob"])
        // An entry holds until the next one.
        #expect(def.sentFields(stage: 5)?.compactMap { $0?.id } == ["rst", "nr", "district", "yob"])
    }

    @Test func aDefinitionWithoutStagesIsUnchanged() throws {
        let def = try ContestDefinitionLoader.loadFile(
            PublishedContestDataTests.root.appendingPathComponent("contests/ssb-liga.yaml"))
        #expect(def.exchange?.stages == nil)
        #expect(def.resolved(at: Self.at(70)) == def)
        #expect(def.allSentFields.compactMap { $0?.id } == ["rst", "out"])
    }

    @Test func theSetupAsksForTheFieldsOfEveryStage() throws {
        let def = try Self.snp()
        #expect(CategoryCatalog.sentFields(def).compactMap(\.id) == ["qth", "info", "district", "yob"])
    }

    @Test func theSentExchangeSwitchesAtTheStage() throws {
        let def = try Self.snp()
        let setup = Self.setup()
        func text(_ minute: Int?) -> String {
            SentExchange.text(definition: def, setup: setup, mode: .cw, serial: 7, roverQth: "", countyLine: [],
                              at: minute.map(Self.at))
        }
        func flat(_ minute: Int?) -> String? {
            SentExchange.flat(definition: def, setup: setup, mode: .cw, serial: 7, rstSent: "599", ownQth: nil,
                              at: minute.map(Self.at))
        }
        #expect(text(10) == "599 7 03861 JM")
        #expect(text(70) == "599 7 MAR 43")
        #expect(flat(10) == "599 7 03861 JM")
        #expect(flat(70) == "599 7 MAR 43")
        // Without a moment the base (stage 1) exchange is used, as for every other definition.
        #expect(flat(nil) == "599 7 03861 JM")
    }

    // MARK: validation

    static func yaml(stages: String, sessions: Bool = true) -> String {
        let period = sessions ? "period: { durationHours: 2, sessions: { start: \"0400\", minutes: 60 } }"
                              : "period: { durationHours: 2 }"
        return """
        schemaVersion: 1
        requires: { engine: 2 }
        id: stages-test
        metadata: { name: "Stages test" }
        \(period)
        bands: [80m]
        modes: [CW]
        exchange:
          sent:
            - { id: rst, type: RST, source: AUTO_RST }
            - { id: a,   type: TEXT, source: FROM_STATION }
          received:
            - { id: rst, type: RST, required: true }
            - { id: x,   type: TEXT, required: true }
          stages:
        \(stages)
        scoring: { qsoPoints: { mode: FIRST_MATCH, default: 1 }, total: "qsoPoints" }
        """
    }

    static let good: String = """
            - stage: 2
              sent:
                - { id: rst, type: RST, source: AUTO_RST }
                - { id: b,   type: TEXT, source: FROM_STATION }
    """

    static func errors(_ text: String) throws -> [String] {
        let def = try ContestDefinitionLoader.load(Data(text.utf8))
        return ContestValidator.validate(def).issues.filter { $0.severity == .error }.map(\.message)
    }

    @Test func aValidDefinitionPasses() throws {
        #expect(try Self.errors(Self.yaml(stages: Self.good)) == [])
    }

    @Test func stagesNeedSessions() throws {
        let errors = try Self.errors(Self.yaml(stages: Self.good, sessions: false))
        #expect(errors.contains("exchange.stages vyžaduje period.sessions"))
    }

    @Test func theStageNumberStartsAtTwoAndIsUnique() throws {
        let one = Self.good.replacingOccurrences(of: "stage: 2", with: "stage: 1")
        #expect(try Self.errors(Self.yaml(stages: one)).contains("exchange.stages: stage musí být celé číslo od 2"))
        let twice = Self.good + "\n" + Self.good
        #expect(try Self.errors(Self.yaml(stages: twice)).contains("exchange.stages: duplicitní stage 2"))
    }

    @Test func aStageSendsAsManyFieldsAsTheBase() throws {
        let short = """
            - stage: 2
              sent:
                - { id: rst, type: RST, source: AUTO_RST }
        """
        let errors = try Self.errors(Self.yaml(stages: short))
        #expect(errors.contains("exchange.stages stage 2: sent musí mít stejný počet polí jako exchange.sent"))
    }

    @Test func theEditorSummaryListsTheStages() throws {
        let def = try Self.snp()
        let summary = DefinitionEditing.summary(def)
        #expect(summary.contains { $0.contains("rst:RST nr:SERIAL district:TEXT yob:TEXT") })
    }

    // MARK: rc1

    /// rc1 ignores `stages`, so it would send the stage-1 exchange all contest long: the key is a level-2 key and
    /// SNP is published only in `index-v2.txt`, with `requires: { engine: 2 }`; no other published definition uses it.
    @Test func rc1Guard() throws {
        #expect(ContestDefinition.engineLevel2Keys.contains("stages"))
        #expect(PublishedContestDataTests.rc1Incompatible.contains("contests/om-snp.yaml"))
        #expect(!(try PublishedContestDataTests.indexEntries("index.txt")).contains("contests/om-snp.yaml"))
        #expect((try PublishedContestDataTests.indexEntries("index-v2.txt")).contains("contests/om-snp.yaml"))
        #expect(try Self.snp().requires?.engine == 2)
        for path in try PublishedContestDataTests.presentFiles() where path.hasPrefix("contests/") {
            let text = try String(contentsOf: PublishedContestDataTests.root.appendingPathComponent(path),
                                  encoding: .utf8)
            if text.contains("stages:") {
                #expect(path == "contests/om-snp.yaml", "\(path) uses exchange.stages")
            }
        }
    }
}
