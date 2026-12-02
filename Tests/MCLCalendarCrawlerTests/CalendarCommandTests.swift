import Foundation
import Testing
@testable import MCLCalendarCrawler
import MCLContestCalendar

/// The command line of `mcl-calendar` over in-memory files and the fake transport.
@Suite struct CalendarCommandTests {
    final class Box: @unchecked Sendable {
        var dataDirs: [String: MemoryFiles] = [:]
        var inputs: [String: Data] = [:]
        var outputs: [String: Data] = [:]
    }

    static func environment(_ box: Box, transport: FetchTransport = CrawlPipelineTests.transport()) -> CalendarCommand.Environment {
        CalendarCommand.Environment(
            files: { dir in
                if let files = box.dataDirs[dir] { return files }
                let files = MemoryFiles()
                box.dataDirs[dir] = files
                return files
            },
            readFile: { path in
                guard let data = box.inputs[path] else { throw CrawlError.missingFile(path) }
                return data
            },
            writeFile: { path, data in box.outputs[path] = data },
            transport: transport, clock: FakeClock())
    }

    static func box(withConfig: Bool = true) -> Box {
        let box = Box()
        let files = MemoryFiles()
        if withConfig { try? files.write("sources.json", CrawlerFixtures.data("crawl-sources.json")) }
        box.dataDirs[CalendarCommand.defaultDataDir] = files
        return box
    }

    func run(_ argv: [String], _ box: Box, transport: FetchTransport = CrawlPipelineTests.transport()) async
        -> CalendarCommand.Output {
        await CalendarCommand.run(argv, environment: Self.environment(box, transport: transport))
    }

    @Test func argumentErrors() async {
        let box = Self.box()
        #expect(await run([], box).code == 2)
        #expect(await run(["fly"], box).errors.hasPrefix("Unknown command fly"))
        #expect(await run(["crawl", "--bogus"], box).errors.hasPrefix("Unknown option --bogus"))
        #expect(await run(["crawl", "--data"], box).errors.hasPrefix("Missing value for --data"))
        #expect(await run(["crawl", "extra"], box).code == 2)
        #expect(await run(["seed"], box).code == 2)
        #expect(await run(["check", "a", "b"], box).code == 2)
        #expect(await run(["crawl", "--now", "yesterday"], box).errors.hasPrefix("--now takes"))
        let help = await run(["help"], box)
        #expect(help.code == 0 && help.text.contains("mcl-calendar crawl"))
    }

    @Test func crawlWritesTheCalendarListsStateAndSummary() async throws {
        let box = Self.box()
        let output = await run(["crawl", "--now", "2026-11-20T06:00:00Z", "--summary", "summary.md"], box)
        #expect(output.code == 0, "\(output.errors)")
        let files = try #require(box.dataDirs[CalendarCommand.defaultDataDir])
        #expect(files.paths == ["calendar.json", "fetch-state.json", "sources.json", "staged-lists/example_zones.yml"])
        #expect(files["calendar.json"].map { String(decoding: $0, as: UTF8.self) }
                == CrawlerFixtures.text("crawl-expected.json"))
        let state = FetchState.decode(files["fetch-state.json"])
        #expect(state.entries[CrawlPipelineTests.pageURL]?.etag == "\"p1\"")
        let summary = try #require(box.outputs["summary.md"].map { String(decoding: $0, as: UTF8.self) })
        #expect(summary.hasPrefix("## Contest calendar crawl"))
        #expect(summary.contains("requests</summary>"))
        #expect(output.text == summary)

        // `check` of what was written.
        let check = await run(["check"], box)
        #expect(check.code == 0)
        #expect(check.text == "5 events, 3 sources, OK\n")
    }

    @Test func dryRunWritesNothing() async {
        let box = Self.box()
        let output = await run(["crawl", "--dry-run", "--now", "2026-11-20"], box)
        #expect(output.code == 0)
        #expect(box.dataDirs[CalendarCommand.defaultDataDir]?.paths == ["sources.json"])
    }

    @Test func aMissingConfigIsAnError() async {
        let box = Self.box(withConfig: false)
        let output = await run(["crawl"], box)
        #expect(output.code == 1)
        #expect(output.errors == "contest-data/calendar/sources.json not found")
        #expect(await run(["crawl", "--data", "elsewhere"], box).errors == "elsewhere/sources.json not found")
    }

    @Test func seedFromAFileFetchesNothing() async throws {
        let box = Self.box()
        box.inputs["export.ics"] = CrawlerFixtures.data("seed-export.ics")
        let transport = CrawlPipelineTests.transport()
        let output = await run(["seed", "export.ics", "--now", "2026-11-20"], box, transport: transport)
        #expect(output.code == 0, "\(output.errors)")
        #expect(transport.requests.isEmpty)
        #expect(output.text.hasPrefix("## Contest calendar seed from WA7BNM Contest Calendar"))
        let files = try #require(box.dataDirs[CalendarCommand.defaultDataDir])
        let calendar = try ContestCalendar.decode(try #require(files["calendar.json"]))
        #expect(calendar.events.count == 4)
        #expect(calendar.events.allSatisfy { $0.sources.map(\.source) == ["wa7bnm"] })

        #expect(await run(["seed", "missing.ics"], box).errors == "missing.ics not found")
        #expect(await run(["seed", "export.ics", "--source", "nobody"], box).errors
                == "source 'nobody' is not in sources.json")
    }

    @Test func checkReportsErrors() async {
        let box = Self.box()
        box.inputs["bad.json"] = Data(#"{"schemaVersion": 1, "sources": [], "events": [{"id": "Bad Id", "name": "", "intervals": [], "sources": []}]}"#.utf8)
        let output = await run(["check", "bad.json"], box)
        #expect(output.code == 1)
        #expect(output.text.contains("[badEventId]"))
        box.inputs["newer.json"] = Data(#"{"schemaVersion": 99}"#.utf8)
        #expect(await run(["check", "newer.json"], box).errors.contains("schemaVersion 99 is not supported"))
        #expect(await run(["check"], box).errors == "contest-data/calendar/calendar.json not found")
    }
}
