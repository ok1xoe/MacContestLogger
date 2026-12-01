import Foundation
import Testing
@testable import MCLCore

/// `period.durationMinutes` (MCL-211): a contest length that is not whole hours. It replaces `durationHours` where the
/// length is used (the New contest end, whether a saved start still runs, the goal editor's hours, the editor's
/// summary); a definition with hours only behaves as before.
@Suite struct DurationMinutesTests {

    static func definition(_ yaml: String) throws -> ContestDefinition {
        try ContestDefinitionLoader.load(Data(yaml.utf8))
    }

    static func published(_ id: String) throws -> ContestDefinition {
        try ContestDefinitionLoader.loadFile(PublishedContestDataTests.root.appendingPathComponent("contests/\(id).yaml"))
    }

    /// The shipped English.
    static func english() throws -> Translator {
        let bytes: [UInt8] = try #require(LanguageCatalog.bundledBytes("en"))
        return Translator(language: "en", translations: LanguageCatalog.Translations(
            try #require(LanguageJsonReader.read(bytes))))
    }

    static func minimal(_ period: String) -> String {
        """
        schemaVersion: 1
        id: t
        metadata: { name: T }
        period: \(period)
        bands: [80m]
        modes: [CW]
        exchange:
          received:
            - { id: rst, type: RST, required: true }
        scoring: { total: "qsoPoints" }
        """
    }

    // MARK: - parsing

    @Test func parsesTheMinutesNextToTheHours() throws {
        let period = try #require(try Self.definition(Self.minimal("{ durationHours: 2, durationMinutes: 90 }")).period)
        #expect(period.durationHours == 2)
        #expect(period.durationMinutes == 90)
        #expect(period.lengthSeconds == 5_400)
        #expect(period.wholeHours == 2)

        let alone = try #require(try Self.definition(Self.minimal("{ durationMinutes: 30 }")).period)
        #expect(alone.durationHours == nil)
        #expect(alone.lengthSeconds == 1_800)
        #expect(alone.wholeHours == 1)
    }

    @Test func hourOnlyDefinitionsAreUnchanged() throws {
        for text in ["{ durationHours: 24 }", "24", "\"48\""] {
            let period = try #require(try Self.definition(Self.minimal(text)).period, "\(text)")
            #expect(period.durationMinutes == nil)
            #expect(period.lengthSeconds == Int64(try #require(period.durationHours)) * 3_600)
            #expect(period.wholeHours == period.durationHours)
        }
        let none = try Self.definition(Self.minimal("{ startWeekday: SAT }")).period
        #expect(none?.lengthSeconds == nil)
        #expect(none?.wholeHours == nil)
    }

    // MARK: - New contest window

    /// 2026-02-22 06:00 UTC, the last Sunday of February (OK QRP).
    static let okQrpStart: Int64 = 1_771_740_000
    /// 2026-11-30 17:30 UTC, a Monday (CUC).
    static let cucStart: Int64 = 1_796_059_800

    @Test func newContestEndsAfterTheMinutes() throws {
        let okQrp = NewContestForm.prefill(definition: try Self.published("ok-qrp"), saved: nil, stationCall: "OK1XOE",
                                           now: Date(timeIntervalSince1970: TimeInterval(Self.okQrpStart - 3_600)))
        #expect(okQrp.startedAt == "2026-02-22 06:00")
        #expect(okQrp.endedAt == "2026-02-22 07:30")

        let cuc = NewContestForm.prefill(definition: try Self.published("cuc"), saved: nil, stationCall: "OK1XOE",
                                         now: Date(timeIntervalSince1970: TimeInterval(Self.cucStart - 3_600)))
        #expect(cuc.startedAt == "2026-11-30 17:30")
        #expect(cuc.endedAt == "2026-11-30 18:00")
    }

    /// A saved start still runs until the period ends: its stored end is kept during the contest (0729 / 1759) and
    /// proposed anew after it (0731 / 1801).
    @Test func savedStartRunsUntilTheMinutesEnd() throws {
        func endedAt(_ id: String, start: Int64, minute: Int64) throws -> String {
            var saved = ContestSetup()
            saved.startedAt = NewContestForm.format(epochSecond: start)
            saved.endedAt = "kept"
            let now = Date(timeIntervalSince1970: TimeInterval(start + minute * 60))
            return NewContestForm.prefill(definition: try Self.published(id), saved: saved, stationCall: "",
                                          now: now).endedAt
        }
        #expect(try endedAt("ok-qrp", start: Self.okQrpStart, minute: 89) == "kept")
        #expect(try endedAt("ok-qrp", start: Self.okQrpStart, minute: 91) == "2026-02-22 07:30")
        #expect(try endedAt("cuc", start: Self.cucStart, minute: 29) == "kept")
        #expect(try endedAt("cuc", start: Self.cucStart, minute: 31) == "2026-11-30 18:00")

        // Hours only: a 2-hour period still runs at 0731.
        var hours = try Self.published("ok-qrp")
        hours.period?.durationMinutes = nil
        var saved = ContestSetup()
        saved.startedAt = "2026-02-22 06:00"
        saved.endedAt = "kept"
        let form = NewContestForm.prefill(definition: hours, saved: saved, stationCall: "",
                                          now: Date(timeIntervalSince1970: TimeInterval(Self.okQrpStart + 91 * 60)))
        #expect(form.endedAt == "kept")
    }

    // MARK: - goals, summary, check

    @Test func goalEditorCountsTheStartedHours() throws {
        let start = JavaInstant.ofEpochSecond(Self.okQrpStart)
        let hours = try GoalEditing.hours(contestStart: start, definition: try Self.published("ok-qrp"))
        #expect(hours.map { $0 % 100 } == [6, 7])
        let cuc = try GoalEditing.hours(contestStart: JavaInstant.ofEpochSecond(Self.cucStart),
                                        definition: try Self.published("cuc"))
        #expect(cuc.map { $0 % 100 } == [17])
    }

    @Test func editorSummaryShowsTheMinutes() throws {
        let summary = DefinitionEditing.summary(try Self.published("ok-qrp"))
        #expect(summary.contains("Délka: 90 min"))
        #expect(DefinitionEditing.summary(try Self.definition(Self.minimal("{ durationHours: 24 }")))
            .contains("Délka: 24 h"))
        let english = DefinitionEditing.summary(try Self.published("ok-qrp"), translator: try Self.english())
        #expect(english.contains("Length: 90 min"))
    }

    @Test func validatorChecksTheMinutes() throws {
        func findings(_ period: String) throws -> [ValidationReport.Issue] {
            // The minimal definition has other findings (no cabrillo…); only the period's are checked here.
            ContestValidator.validate(try Self.definition(Self.minimal(period))).issues
                .filter { $0.message.contains("duration") }
        }
        #expect(try findings("{ durationHours: 2, durationMinutes: 90 }").isEmpty)
        #expect(try findings("{ durationMinutes: 90 }").isEmpty)
        #expect(try findings("{ durationHours: 1, durationMinutes: 60 }").isEmpty)
        #expect(try findings("{ durationHours: 1, durationMinutes: 90 }") == [
            .init(severity: .warning,
                  message: "period.durationHours má být 2 (durationMinutes zaokrouhlené nahoru na celé hodiny)"),
        ])
        #expect(try findings("{ durationHours: 1, durationMinutes: 0 }") == [
            .init(severity: .error, message: "period.durationMinutes musí být kladné"),
        ])
        #expect(try Self.english().translateMessage(
            "period.durationHours má být 3 (durationMinutes zaokrouhlené nahoru na celé hodiny)")
            == "period.durationHours should be 3 (durationMinutes rounded up to whole hours)")
    }

    // MARK: - importers

    @Test func udcImportKeepsTheMinutes() throws {
        let text = UdcImportTests.wpxLike + "\nStartOfContest = 1, 9\nEndOfContest = 1, 11.5\n"
        let result = UdcImport.convert(UdcImport.parse(text))
        let check = DefinitionEditing.check(result.yaml, fileId: result.id, knownSets: ["wpx_prefixes"])
        #expect(!check.hasErrors, "\(check.issues) \(result.yaml)")
        let period = try #require(check.definition?.period)
        #expect(period.durationHours == 3)
        #expect(period.durationMinutes == 150)
    }

    @Test func dxlogImportKeepsTheMinutes() throws {
        let result = DxlogImportTests.convert(DxlogImportTests.file("CONTEST_LENGTH=90"))
        let check = DxlogImportTests.check(result)
        #expect(!check.hasErrors, "\(check.issues) \(result.yaml)")
        let period = try #require(check.definition?.period)
        #expect(period.durationHours == 2)
        #expect(period.durationMinutes == 90)
        #expect(!result.notes.contains { $0.construct == "CONTEST_LENGTH" })

        let whole = DxlogImportTests.convert(DxlogImportTests.file("CONTEST_LENGTH=120"))
        #expect(DxlogImportTests.check(whole).definition?.period?.durationMinutes == nil)
        #expect(!whole.yaml.contains("durationMinutes"))
    }
}
