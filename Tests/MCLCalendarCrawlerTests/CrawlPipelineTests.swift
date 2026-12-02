import Foundation
import Testing
@testable import MCLCalendarCrawler
import MCLContestCalendar
import MCLCore

@Suite struct OrganiserPagesTests {
    @Test func theRulesHashIgnoresMarkupScriptsAndWhiteSpace() {
        let v1 = OrganiserPages.rulesDigest(CrawlerFixtures.data("rules-v1.html"))
        #expect(v1.count == 64)
        #expect(OrganiserPages.rulesDigest(CrawlerFixtures.data("rules-v1-reformatted.html")) == v1)
        #expect(OrganiserPages.rulesDigest(CrawlerFixtures.data("rules-v2.html")) != v1)
    }

    @Test func aPdfIsHashedByteForByte() {
        let pdf = Data("%PDF-1.7\n<html> not a page".utf8)
        #expect(OrganiserPages.rulesDigest(pdf) == OrganiserPages.sha256(pdf))
        #expect(OrganiserPages.statedVersion(pdf) == nil)
        #expect(OrganiserPages.sha256(Data()) == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    }

    @Test func theStatedVersion() {
        #expect(OrganiserPages.statedVersion(CrawlerFixtures.data("rules-v1.html")) == "2.1")
        #expect(OrganiserPages.statedVersion(CrawlerFixtures.data("rules-v2.html")) == "2.2")
        #expect(OrganiserPages.statedVersion(Data("Rules. Last updated: March 1, 2026.".utf8)) == "March 1, 2026")
        #expect(OrganiserPages.statedVersion(Data("Положение. Редакция от 01.03.2026".utf8)) == "01.03.2026")
        #expect(OrganiserPages.statedVersion(Data("No version here.".utf8)) == nil)
    }

    @Test func aListIsConvertedToTheCommonFormat() throws {
        let config = CrawlConfig.ListSource(id: "example_zones", kind: .CODES, url: "https://example.org/z.csv",
                                            from: "csv", name: "Example zones")
        let list = try OrganiserPages.convert(CrawlerFixtures.data("zones.csv"), config: config,
                                              contests: ["example-dx-cw"], day: "2026-11-20")
        #expect(list.entries == [["01", "Zone one"], ["02", "Zone two"], ["03", "Zone three"]])
        #expect(list.metadata.source == "https://example.org/z.csv")
        #expect(list.metadata.contests == ["example-dx-cw"])
        // The staged file reads back as the same list (the format `mcl-lists check` reads).
        #expect(try ContestList.parse(list.yaml()).entries == list.entries)
        var bad = config
        bad.from = "xlsx"
        #expect(throws: CrawlError.self) {
            try OrganiserPages.convert(Data(), config: bad, contests: [], day: "2026-11-20")
        }
    }
}

/// The whole crawl on saved samples: the calendar page, the organiser's rules and list, over a fake transport.
@Suite struct CrawlPipelineTests {
    static let pageURL = "https://calendar.example.org/contests.html"
    static let rulesURL = "https://example.org/exdx/rules.html"
    static let listURL = "https://example.org/exdx/zones.csv"

    static func transport(rules: String = "rules-v1.html", rulesTag: String = "\"r1\"",
                          page: String = "ua9qcq-table.html") -> FakeTransport {
        FakeTransport([
            "https://example.org/robots.txt": FakeTransport.ok("User-agent: *\nDisallow: /private/\n"),
            pageURL: FakeTransport.ok(CrawlerFixtures.data(page), etag: "\"p1\""),
            rulesURL: FakeTransport.ok(CrawlerFixtures.data(rules), etag: rulesTag),
            listURL: FakeTransport.ok(CrawlerFixtures.data("zones.csv")),
        ])
    }

    static func crawl(_ transport: FakeTransport, previous: ContestCalendar?, files: MemoryFiles,
                      now: Date = CrawlerFixtures.now, state: FetchState = FetchState()) async
        -> (CrawlResult, FetchState) {
        let fetcher = PoliteFetcher(transport: transport, clock: FakeClock(now), state: state, minimumInterval: 5)
        let crawler = CalendarCrawler(config: CrawlerFixtures.config(), fetcher: fetcher, now: now)
        let result = await crawler.crawl(previous: previous, files: files)
        for list in result.stagedLists where list.changed { try? files.write(list.path, list.data) }
        return (result, await fetcher.state)
    }

    @Test func firstCrawlBuildsTheExpectedCalendar() async throws {
        let files = MemoryFiles()
        let transport = Self.transport()
        let (result, _) = await Self.crawl(transport, previous: nil, files: files)
        #expect(result.errors.isEmpty, "\(result.errors)")
        #expect(result.calendarChanged)
        let bytes = try result.calendar.encoded()
        #expect(String(decoding: bytes, as: UTF8.self) == CrawlerFixtures.text("crawl-expected.json"))

        let event = try #require(result.calendar.events.first { $0.id == "example-dx-cw-20261128" })
        #expect(event.definitionId == "example-dx-cw")
        #expect(event.organiser == "Example Radio Club")
        #expect(event.rules?.version == "2.1")
        #expect(event.rules?.sha256 == OrganiserPages.rulesDigest(CrawlerFixtures.data("rules-v1.html")))
        #expect(event.rules?.checkedOn == "2026-11-20")
        #expect(event.sources.map(\.source) == ["organiser", "ua9qcq"])
        #expect(event.lists.map(\.id) == ["example_zones"])
        #expect(event.lists.first?.sha256 == files["staged-lists/example_zones.yml"].map(OrganiserPages.sha256))

        #expect(result.stagedLists.map(\.path) == ["staged-lists/example_zones.yml"])
        #expect(result.changes.added.count == 5)
        #expect(result.notes.contains { $0.contains("Example Summer Contest") })  // no event: not fetched
        #expect(!transport.urls.contains("https://example.org/summer/rules.pdf"))
        let summary = result.summary()
        #expect(summary.contains("### Added"))
        #expect(summary.contains("`example-dx-cw-20261128` Example DX Contest CW (2026-11-28T00:00:00Z)"))
        #expect(summary.contains("### Staged lists"))
    }

    @Test func theOutputDoesNotDependOnTheRun() async throws {
        let (first, _) = await Self.crawl(Self.transport(), previous: nil, files: MemoryFiles())
        let (second, _) = await Self.crawl(Self.transport(), previous: nil, files: MemoryFiles())
        #expect(try first.calendar.encoded() == second.calendar.encoded())
    }

    @Test func anIdleCrawlChangesNoBytes() async throws {
        let files = MemoryFiles()
        let (first, state) = await Self.crawl(Self.transport(), previous: nil, files: files)
        let transport = Self.transport()
        let later = CrawlerFixtures.now.addingTimeInterval(7 * 86_400)
        let (second, _) = await Self.crawl(transport, previous: first.calendar, files: files, now: later, state: state)
        #expect(!second.calendarChanged)
        #expect(second.changes.isEmpty)
        #expect(second.stagedLists.isEmpty)
        #expect(try second.calendar.encoded() == first.calendar.encoded())
        // The page and the rules were asked for conditionally and answered 304.
        let conditional = transport.requests.filter { $0.headers["If-None-Match"] != nil }.map(\.url.absoluteString)
        #expect(Set(conditional) == [Self.pageURL, Self.rulesURL])
        #expect(second.summary().contains("No changes."))
    }

    @Test func aReformattedRulesPageIsNoChange() async throws {
        let files = MemoryFiles()
        let (first, _) = await Self.crawl(Self.transport(), previous: nil, files: files)
        let (second, _) = await Self.crawl(Self.transport(rules: "rules-v1-reformatted.html", rulesTag: "\"r1b\""),
                                           previous: first.calendar, files: files,
                                           now: CrawlerFixtures.now.addingTimeInterval(86_400))
        #expect(second.changes.rulesChanged.isEmpty)
        #expect(!second.calendarChanged)
    }

    @Test func changedRulesAreFlagged() async throws {
        let files = MemoryFiles()
        let (first, state) = await Self.crawl(Self.transport(), previous: nil, files: files)
        let later = CrawlerFixtures.now.addingTimeInterval(14 * 86_400)
        let (second, _) = await Self.crawl(Self.transport(rules: "rules-v2.html", rulesTag: "\"r2\""),
                                           previous: first.calendar, files: files, now: later, state: state)
        #expect(second.changes.rulesChanged == ["example-dx-cw-20261128"])
        let event = try #require(second.calendar.events.first { $0.id == "example-dx-cw-20261128" })
        #expect(event.rules?.version == "2.2")
        #expect(event.rules?.checkedOn == "2026-12-04")
        let summary = second.summary()
        #expect(summary.contains("### Rules changed (check the contest definition)"))
        #expect(summary.contains("https://example.org/exdx/rules.html, version 2.2 — definition `example-dx-cw`"))
    }

    @Test func anUnreachableSourceKeepsItsEntries() async throws {
        let files = MemoryFiles()
        let (first, _) = await Self.crawl(Self.transport(), previous: nil, files: files)
        let broken = Self.transport()
        broken.answer(Self.pageURL, FetchResponse(status: 500))
        let (second, _) = await Self.crawl(broken, previous: first.calendar, files: files)
        #expect(second.changes.removed.isEmpty)
        #expect(second.calendar.events.count == first.calendar.events.count)
        #expect(second.notes.contains { $0.contains("HTTP 500") && $0.contains("kept") })

        // robots.txt that disallows the page: nothing is fetched from it and the entries stay.
        let closed = Self.transport()
        closed.answer("https://calendar.example.org/robots.txt", FakeTransport.ok("User-agent: *\nDisallow: /\n"))
        let (third, _) = await Self.crawl(closed, previous: first.calendar, files: files)
        #expect(!closed.urls.contains(Self.pageURL))
        #expect(third.calendar.events.count == first.calendar.events.count)
        #expect(third.notes.contains { $0.contains("robots.txt") })

        // A page that suddenly yields nothing (a new layout) does not empty the calendar either.
        let empty = Self.transport()
        empty.answer(Self.pageURL, FakeTransport.ok("<html><body>maintenance</body></html>"))
        let (fourth, _) = await Self.crawl(empty, previous: first.calendar, files: files)
        #expect(fourth.calendar.events.count == first.calendar.events.count)
    }

    @Test func anEventGoneFromThePageIsRemoved() async throws {
        let files = MemoryFiles()
        let (first, _) = await Self.crawl(Self.transport(), previous: nil, files: files)
        let shorter = Self.transport(page: "ua9qcq-lines.html")
        shorter.answer(Self.pageURL, FakeTransport.ok(CrawlerFixtures.data("ua9qcq-lines.html"), etag: "\"p2\""))
        let (second, _) = await Self.crawl(shorter, previous: first.calendar, files: files)
        #expect(second.changes.removed.contains("example-160m-20261205"))
        #expect(second.changes.added == ["example-field-day-ssb-20261206"])
        #expect(second.calendar.events.contains { $0.id == "example-dx-cw-20261128" })
    }

    @Test func pastEventsLeaveTheWindow() async throws {
        let files = MemoryFiles()
        let (first, _) = await Self.crawl(Self.transport(), previous: nil, files: files)
        let much = CrawlerFixtures.now.addingTimeInterval(80 * 86_400)
        let (second, _) = await Self.crawl(Self.transport(), previous: first.calendar, files: files, now: much)
        #expect(second.changes.removed.contains("example-dx-cw-20261128"))
        #expect(second.calendar.events.allSatisfy { $0.intervals.contains { $0.end > much.addingTimeInterval(-31 * 86_400) } })
    }

    @Test func theSeedKeepsCrawledEntriesAndMergesItsOwn() async throws {
        let files = MemoryFiles()
        let (first, _) = await Self.crawl(Self.transport(), previous: nil, files: files)
        let crawler = CalendarCrawler(config: CrawlerFixtures.config(),
                                      fetcher: PoliteFetcher(transport: InertTransport()), now: CrawlerFixtures.now)
        let seeded = try crawler.seed(CrawlerFixtures.text("seed-export.ics"), source: "wa7bnm",
                                      previous: first.calendar)
        #expect(seeded.errors.isEmpty, "\(seeded.errors)")
        // The seed's "Example DX Contest, CW" is the same occurrence as the crawled one: one event, both sources.
        let dx = try #require(seeded.calendar.events.first { $0.id == "example-dx-cw-20261128" })
        #expect(dx.sources.map(\.source) == ["organiser", "ua9qcq", "wa7bnm"])
        #expect(seeded.changes.added.sorted() == ["example-qso-party-20261212", "example-weekday-sprint-20261203",
                                                  "example-zoned-rtty-20261219"])
        #expect(seeded.calendar.sources.first { $0.id == "wa7bnm" }?.attribution == "WA7BNM Contest Calendar")

        // A crawl after the seed keeps the seeded entries (the seed is never fetched).
        let (after, _) = await Self.crawl(Self.transport(), previous: seeded.calendar, files: files)
        #expect(after.changes.removed.isEmpty)
        #expect(after.calendar.events.contains { $0.id == "example-qso-party-20261212" })

        #expect(throws: CrawlError.unknownSource("nobody")) {
            try crawler.seed("", source: "nobody", previous: nil)
        }
    }

    @Test func theConfigIsChecked() throws {
        var config = CrawlerFixtures.config()
        #expect(config.problems().isEmpty)
        config.sources[1].pages = ["ftp://x"]
        config.priority.append("ghost")
        config.organisers[0].rules = "not a url"
        let problems = config.problems()
        #expect(problems.count == 3, "\(problems)")
        #expect(throws: CrawlError.self) {
            try CrawlConfig.decode(try JSONEncoder().encode(config))
        }
    }

    /// The published configuration reads and names only well-formed sources.
    @Test func thePublishedSourcesAreValid() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("contest-data/calendar/sources.json")
        guard let data = try? Data(contentsOf: url) else { return }  // source tree not available
        let config = try CrawlConfig.decode(data)
        let calendar = ContestCalendar(sources: config.sources.map(\.calendarSource), events: [])
        #expect(calendar.problems().isEmpty)
        #expect(config.source("ua9qcq")?.attribution == "UA9QCQ contest calendar")
        #expect(config.source("wa7bnm")?.attribution == "WA7BNM Contest Calendar")
        #expect(config.source("wa7bnm")?.adapter == .seed)
        // Every definition the organisers' entries name is published.
        let contests = url.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("contests")
        for id in config.organisers.compactMap(\.definitionId) {
            #expect(FileManager.default.fileExists(atPath: contests.appendingPathComponent(id + ".yaml").path), "\(id)")
        }
    }
}
