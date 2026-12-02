import Foundation
import Testing
@testable import MCLCalendarCrawler
import MCLContestCalendar

/// The source adapters on saved samples (synthetic pages in the sources' layouts).
@Suite struct UA9QCQCalendarTests {
    let page = URL(string: "https://calendar.example.org/contests.html")!

    func parse(_ fixture: String) -> ParsedPage {
        UA9QCQCalendar.parse(CrawlerFixtures.text(fixture), page: page, source: "ua9qcq", retrievedOn: "2026-11-20",
                             reference: CrawlerFixtures.now)
    }

    func span(_ event: ContestEvent?) -> [String] {
        (event?.intervals ?? []).map { UtcStamp.string($0.start) + "/" + UtcStamp.string($0.end) }
    }

    @Test func readsTheTableWithMonthHeadings() throws {
        let result = parse("ua9qcq-table.html")
        let byName = Dictionary(result.events.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        #expect(result.events.count == 5)

        let dx = try #require(byName["Example DX Contest CW"])
        #expect(dx.id == "example-dx-cw-20261128")
        #expect(span(dx) == ["2026-11-28T00:00:00Z/2026-11-30T00:00:00Z"])
        #expect(dx.modes == ["CW"])
        #expect(dx.bands == ["10m", "15m", "160m", "20m", "40m", "80m"])
        #expect(dx.rules?.url == "https://example.org/exdx/rules.html")
        #expect(dx.sources == [SourceRef(source: "ua9qcq", url: page.absoluteString, retrievedOn: "2026-11-20")])

        // A month heading without a year keeps the page's year; a relative rules link is resolved.
        let top = try #require(byName["Example 160m Contest"])
        #expect(span(top) == ["2026-12-05T12:00:00Z/2026-12-06T12:00:00Z"])
        #expect(top.bands == ["160m"])
        #expect(top.rules?.url == "https://calendar.example.org/rules/160.html")

        // Moscow time is converted to UTC; Russian mode names map to the definitions' names.
        let cup = try #require(result.events.first { $0.name.hasPrefix("Кубок") })
        #expect(cup.name == "Кубок Примера «Зима»")
        #expect(cup.id == "kubok-primera-zima-20261212")
        #expect(span(cup) == ["2026-12-12T03:00:00Z/2026-12-12T06:59:00Z"])
        #expect(cup.modes == ["CW", "SSB"])
        #expect(cup.bands == ["40m", "80m"])
        #expect(cup.rules == nil)

        // A day without a time runs the whole day; the month name in the date is read.
        let sprint = try #require(byName["Example Sprint RTTY"])
        #expect(span(sprint) == ["2026-12-19T00:00:00Z/2026-12-20T00:00:00Z"])
        #expect(sprint.modes == ["RTTY"])
        #expect(sprint.bands == ["80m"])

        // The heading of the next year sets the year; 24:00 ends at midnight of the next day; "КВ" is HF.
        let newYear = try #require(byName["Example New Year Contest"])
        #expect(span(newYear) == ["2027-01-02T00:00:00Z/2027-01-04T00:00:00Z"])
        #expect(newYear.bands.count == 6)
    }

    @Test func rowsWithoutANameOrADateAreSkippedAndReported() {
        let result = parse("ua9qcq-table.html")
        #expect(result.skipped.count == 2)
        #expect(result.skipped.contains { $0.hasPrefix("no name") })
        #expect(result.skipped.contains { $0.contains("Example TBA Contest") })
        #expect(!result.events.contains { $0.name == "Example TBA Contest" })
    }

    @Test func aPageWithoutATableIsReadLineByLine() throws {
        let result = parse("ua9qcq-lines.html")
        #expect(result.events.map(\.name).sorted() == ["Example DX Contest CW", "Example Field Day SSB"])
        let dx = try #require(result.events.first { $0.name == "Example DX Contest CW" })
        #expect(span(dx) == ["2026-11-28T00:00:00Z/2026-11-30T00:00:00Z"])
        #expect(dx.rules?.url == "https://example.org/exdx/rules.html")
        let field = try #require(result.events.first { $0.name == "Example Field Day SSB" })
        #expect(span(field) == ["2026-12-06T09:00:00Z/2026-12-06T11:00:00Z"])
        #expect(field.modes == ["SSB"])
    }

    @Test func emptyOrForeignPagesGiveNothing() {
        for html in ["", "<html><body><p>Нет данных</p></body></html>", "<table><tr><td>a</td><td>b</td></tr></table>"] {
            let result = UA9QCQCalendar.parse(html, page: page, source: "ua9qcq", retrievedOn: "2026-11-20",
                                              reference: CrawlerFixtures.now)
            #expect(result.events.isEmpty)
        }
    }

    @Test func aTableWithoutAHeaderRowFindsTheDateAndNameColumns() throws {
        let html = """
        <table><tr><td>1</td><td>26.12.2026</td><td>Example Boxing Day Sprint</td><td>80 м</td></tr></table>
        """
        let result = UA9QCQCalendar.parse(html, page: page, source: "ua9qcq", retrievedOn: "2026-11-20",
                                          reference: CrawlerFixtures.now)
        let event = try #require(result.events.first)
        #expect(event.name == "Example Boxing Day Sprint")
        #expect(span(event) == ["2026-12-26T00:00:00Z/2026-12-27T00:00:00Z"])
    }
}

@Suite struct CalendarTextTests {
    let reference = CrawlerFixtures.now

    func days(_ text: String, month: Int? = nil, year: Int? = nil) -> [String] {
        DayRanges.parse(text, month: month, year: year, reference: reference)
            .map { UtcStamp.day($0.0) + ".." + UtcStamp.day($0.1) }
    }

    @Test func dateForms() {
        #expect(days("28-29.11.2026") == ["2026-11-28..2026-11-29"])
        #expect(days("28.11-29.11") == ["2026-11-28..2026-11-29"])
        #expect(days("с 28 по 29 ноября 2026") == ["2026-11-28..2026-11-29"])
        #expect(days("28 – 29 Nov") == ["2026-11-28..2026-11-29"])
        #expect(days("2026-11-28 - 2026-11-29") == ["2026-11-28..2026-11-29"])
        #expect(days("5, 12, 19", month: 12) == ["2026-12-05..2026-12-05", "2026-12-12..2026-12-12",
                                                 "2026-12-19..2026-12-19"])
        #expect(days("30.12-2.01") == ["2026-12-30..2027-01-02"])
        #expect(days("3.1.27") == ["2027-01-03..2027-01-03"])
        // A month without a year goes to the year nearest the crawl (a page lists the coming months).
        #expect(days("10.02") == ["2027-02-10..2027-02-10"])
        #expect(days("31.04.2026").isEmpty)
        #expect(days("уточняется").isEmpty)
        #expect(days("12").isEmpty)
    }

    @Test func timeForms() {
        func times(_ text: String) -> String? {
            DayRanges.times(text).map { t in
                String(format: "%02d%02d-", t.start.0, t.start.1)
                    + (t.end.map { String(format: "%02d%02d", $0.0, $0.1) } ?? "") + (t.moscow ? " MSK" : "")
            }
        }
        #expect(times("00:00 - 24:00") == "0000-2400")
        #expect(times("1200-1559Z") == "1200-1559")
        #expect(times("12.00 – 13.59 МСК") == "1200-1359 MSK")
        #expect(times("с 06:00") == "0600-")
        #expect(times("весь день") == nil)
    }

    @Test func modesAndBands() {
        #expect(CalendarText.modes(in: "CW/SSB") == ["CW", "SSB"])
        #expect(CalendarText.modes(in: "ТЛГ, ТЛФ, Digi") == ["CW", "DIGITAL", "SSB"])
        #expect(CalendarText.modes(in: "Example Contest") == [])
        #expect(CalendarText.bands(in: "160-10 м") == ["10m", "15m", "160m", "20m", "40m", "80m"])
        #expect(CalendarText.bands(in: "1.8, 3.5 МГц") == ["160m", "80m"])
        #expect(CalendarText.bands(in: "144/432 MHz") == ["2m", "70cm"])
        #expect(CalendarText.bands(in: "10 GHz") == ["3cm"])
        #expect(CalendarText.bands(in: "70cm, 23 см") == ["23cm", "70cm"])
        #expect(CalendarText.bands(in: "УКВ") == [])
    }

    @Test func htmlText() {
        #expect(HTMLText.decodeEntities("A &amp; B &#8211; &#x41; &laquo;x&raquo; &bogus;") == "A & B – A «x» &bogus;")
        #expect(HTMLText.text("<p>One<br>Two</p><script>x()</script><!-- c -->") == "One\nTwo")
        #expect(HTMLText.absolute("mailto:a@example.org", base: nil) == nil)
        #expect(HTMLText.absolute("../r.html", base: URL(string: "https://example.org/a/b/c.html"))
                == "https://example.org/a/r.html")
        let rows = HTMLText.rows("<TABLE><TR><TD>a<TD>b<tr><td>c</td></table>")
        #expect(rows.map { $0.map(\.text) } == [["a", "b"], ["c"]])
    }
}

@Suite struct SeedImportTests {
    func span(_ event: ContestEvent?) -> [String] {
        (event?.intervals ?? []).map { UtcStamp.string($0.start) + "/" + UtcStamp.string($0.end) }
    }

    func parse(_ fixture: String) -> ParsedPage {
        SeedImport.parse(CrawlerFixtures.text(fixture), source: "web-seed", retrievedOn: "2026-11-20",
                         reference: CrawlerFixtures.now)
    }

    @Test func detectsTheFormat() {
        #expect(SeedImport.detect(CrawlerFixtures.text("seed-export.ics")) == .ics)
        #expect(SeedImport.detect(CrawlerFixtures.text("seed-feed.rss")) == .rss)
        #expect(SeedImport.detect(CrawlerFixtures.text("seed-page.html")) == .html)
    }

    @Test func readsAnICalendarExport() throws {
        let result = parse("seed-export.ics")
        let byName = Dictionary(result.events.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        #expect(result.events.count == 4)
        #expect(result.skipped == ["no end: Example Without End", "VEVENT without SUMMARY"])

        let dx = try #require(byName["Example DX Contest, CW"])  // escaped comma
        #expect(span(dx) == ["2026-11-28T00:00:00Z/2026-11-30T00:00:00Z"])
        #expect(dx.modes == ["CW"])
        #expect(dx.sources == [SourceRef(source: "web-seed", externalId: "exdx-cw-2026@example.org",
                                         url: "https://example.org/calendar/exdx", retrievedOn: "2026-11-20")])
        // A folded SUMMARY line and a DURATION.
        #expect(span(byName["Example Weekday Sprint"]) == ["2026-12-03T02:00:00Z/2026-12-03T04:00:00Z"])
        // An all-day date without an end lasts the day.
        #expect(span(byName["Example QSO Party"]) == ["2026-12-12T00:00:00Z/2026-12-13T00:00:00Z"])
        // A time zone (Prague, UTC+1 in December) is converted.
        #expect(span(byName["Example Zoned RTTY Contest"]) == ["2026-12-19T09:00:00Z/2026-12-19T13:00:00Z"])
    }

    @Test func readsAnRssFeed() throws {
        let result = parse("seed-feed.rss")
        let byName = Dictionary(result.events.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        #expect(result.events.count == 4)
        #expect(result.skipped.count == 1)
        #expect(span(byName["Example Weekday Sprint"]) == ["2026-12-03T02:00:00Z/2026-12-03T04:00:00Z"])
        #expect(span(byName["Example DX Contest, CW"]) == ["2026-11-28T00:00:00Z/2026-11-30T00:00:00Z"])
        #expect(span(byName["Example Weekly Series"]) == ["2026-12-09T19:00:00Z/2026-12-09T20:00:00Z",
                                                          "2026-12-16T19:00:00Z/2026-12-16T20:00:00Z"])
        // Across the new year: the end falls in the next year.
        #expect(span(byName["Example New Year Contest"]) == ["2026-12-31T15:00:00Z/2027-01-01T15:00:00Z"])
        #expect(byName["Example Weekday Sprint"]?.sources.first?.externalId == "https://example.org/calendar/sprint")
    }

    @Test func readsAnHtmlTable() {
        let result = SeedImport.parse(CrawlerFixtures.text("seed-page.html"), source: "web-seed",
                                      retrievedOn: "2026-11-20", reference: CrawlerFixtures.now,
                                      page: URL(string: "https://seed.example.org/weekly.html"))
        #expect(result.events.map(\.name).sorted() == ["Example DX Contest, CW", "Example Weekday Sprint"])
        #expect(result.events.first { $0.name == "Example Weekday Sprint" }?.sources.first?.url
                == "https://seed.example.org/contestdetails?ref=1")
        #expect(result.skipped.count == 1)
    }

    @Test func icsDurations() {
        #expect(SeedImport.icsDuration("PT48H") == 172_800)
        #expect(SeedImport.icsDuration("P1DT12H30M") == 131_400)
        #expect(SeedImport.icsDuration("P1W") == 604_800)
        #expect(SeedImport.icsDuration("PT0S") == nil)
        #expect(SeedImport.icsDuration("junk") == nil)
    }
}

@Suite struct SeedSameDayTests {
    @Test func twoSessionsOnOneDayBecomeOneEvent() {
        let ics = """
        BEGIN:VCALENDAR
        BEGIN:VEVENT
        UID:a
        SUMMARY:Weekly Test
        DTSTART:20261202T130000Z
        DTEND:20261202T140000Z
        END:VEVENT
        BEGIN:VEVENT
        UID:b
        SUMMARY:Weekly Test
        DTSTART:20261202T190000Z
        DTEND:20261202T200000Z
        END:VEVENT
        END:VCALENDAR
        """
        let page = SeedImport.parse(ics, source: "web-seed", retrievedOn: "2026-12-02", reference: CrawlerFixtures.now)
        #expect(page.events.count == 1)
        #expect(page.events[0].intervals.count == 2)
        #expect(page.events[0].sources.count == 2)
    }
}

@Suite struct SeedFiveWeekPageTests {
    let html = """
    <table>
    <tr ><td><span class="expandlink"><a href="contestdetails.php?ref=681">+</a></span> K1USN Slow Speed Test</td>
    <td>0000Z-0100Z, Monday ( Nov 30)</td><tr class="x"><td><span class="expandlink"><a href="contestdetails.php?ref=720">+</a></span> ICWC Medium Speed Test</td>
    <td>1300Z-1400Z, Monday ( Nov 30)</td></tr>
    <tr><td><span class="expandlink"><a href="contestdetails.php?ref=194">+</a></span> ARRL 160-Meter Contest</td><td>2200Z, Dec 4 to 1600Z, Dec 6</td></tr>
    </table>
    """

    @Test func plusLinkRowsKeepTheContestName() {
        let page = SeedImport.parse(html, source: "web-seed", retrievedOn: "2026-12-02",
                                    reference: CrawlerFixtures.now)
        let names = page.events.map(\.name).sorted()
        #expect(names == ["ARRL 160-Meter Contest", "ICWC Medium Speed Test", "K1USN Slow Speed Test"])
    }

    @Test func weekdayDatesAreRead() {
        let page = SeedImport.parse(html, source: "web-seed", retrievedOn: "2026-12-02",
                                    reference: CrawlerFixtures.now)
        let k1usn = page.events.first { $0.name == "K1USN Slow Speed Test" }
        #expect(k1usn?.intervals.count == 1)
        #expect(k1usn.map { $0.intervals[0].end.timeIntervalSince($0.intervals[0].start) } == 3600)
    }
}

@Suite struct DefinitionLinkTests {
    @Test func linkedNamesGetTheirDefinition() throws {
        var config = CrawlerFixtures.config()
        config.definitionLinks = [.init(definitionId: "cwops-cwt", names: ["CWops Test", "CWops Test (CWT)"])]
        let crawler = CalendarCrawler(config: config, fetcher: PoliteFetcher(transport: InertTransport()),
                                      now: CrawlerFixtures.now)
        let ics = """
        BEGIN:VCALENDAR
        BEGIN:VEVENT
        UID:a
        SUMMARY:CWops Test
        DTSTART:20261125T130000Z
        DTEND:20261125T140000Z
        END:VEVENT
        BEGIN:VEVENT
        UID:b
        SUMMARY:Unknown Sprint
        DTSTART:20261126T130000Z
        DTEND:20261126T140000Z
        END:VEVENT
        END:VCALENDAR
        """
        let result = try crawler.seed(ics, source: "web-seed", previous: nil)
        let byName = Dictionary(uniqueKeysWithValues: result.calendar.events.map { ($0.name, $0.definitionId) })
        #expect(byName["CWops Test"] == "cwops-cwt")
        #expect(byName["Unknown Sprint"] == .some(nil))
    }

    /// Every published link names a definition that exists.
    @Test func thePublishedLinksNameExistingDefinitions() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("contest-data")
        guard let data = try? Data(contentsOf: root.appendingPathComponent("calendar/sources.json")) else { return }
        let config = try CrawlConfig.decode(data)
        for link in config.definitionLinks ?? [] {
            #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("contests/\(link.definitionId).yaml").path),
                    "\(link.definitionId)")
        }
    }

    /// MCL-217: events without a definition get the generic template of the link; events with one get none.
    @Test func templateLinksApplyOnlyToEventsWithoutADefinition() throws {
        var config = CrawlerFixtures.config()
        config.definitionLinks = [.init(definitionId: "cwops-cwt", names: ["CWops Test"])]
        config.templateLinks = [.init(templateId: "dx-serial", names: ["Unknown Sprint", "CWops Test"])]
        let crawler = CalendarCrawler(config: config, fetcher: PoliteFetcher(transport: InertTransport()),
                                      now: CrawlerFixtures.now)
        let ics = """
        BEGIN:VCALENDAR
        BEGIN:VEVENT
        UID:a
        SUMMARY:CWops Test
        DTSTART:20261125T130000Z
        DTEND:20261125T140000Z
        END:VEVENT
        BEGIN:VEVENT
        UID:b
        SUMMARY:unknown  sprint
        DTSTART:20261126T130000Z
        DTEND:20261126T140000Z
        END:VEVENT
        BEGIN:VEVENT
        UID:c
        SUMMARY:Other Sprint
        DTSTART:20261127T130000Z
        DTEND:20261127T140000Z
        END:VEVENT
        END:VCALENDAR
        """
        let result = try crawler.seed(ics, source: "web-seed", previous: nil)
        let byName = Dictionary(uniqueKeysWithValues: result.calendar.events.map { ($0.name, $0) })
        #expect(byName["CWops Test"]?.definitionId == "cwops-cwt")
        #expect(byName["CWops Test"]?.templateDefinitionId == nil, "a defined contest needs no template")
        #expect(byName["unknown  sprint"]?.templateDefinitionId == "dx-serial")
        #expect(byName["unknown  sprint"]?.definitionId == nil)
        #expect(byName["Other Sprint"]?.templateDefinitionId == nil)
        #expect(result.problems.isEmpty, "\(result.problems)")
    }

    @Test func aTemplateLinkMustBeASlug() {
        var config = CrawlerFixtures.config()
        config.templateLinks = [.init(templateId: "Dx Serial", names: ["X"])]
        #expect(config.problems().contains { $0.contains("template link") })
    }

    /// Every published template link names a definition that exists, and no name is both linked to a definition
    /// and given a template.
    @Test func thePublishedTemplateLinksNameExistingDefinitions() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("contest-data")
        guard let data = try? Data(contentsOf: root.appendingPathComponent("calendar/sources.json")) else { return }
        let config = try CrawlConfig.decode(data)
        #expect(!(config.templateLinks ?? []).isEmpty)
        var defined = Set<String>()
        for link in config.definitionLinks ?? [] { for name in link.names { defined.insert(ContestNames.normalised(name)) } }
        for link in config.templateLinks ?? [] {
            #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("contests/\(link.templateId).yaml").path),
                    "\(link.templateId)")
            for name in link.names { #expect(!defined.contains(ContestNames.normalised(name)), "\(name)") }
        }
    }

    /// The published calendar carries a template for each event that has no definition, and none for the others.
    @Test func thePublishedCalendarGivesEveryUndefinedEventATemplate() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("contest-data")
        guard let data = try? Data(contentsOf: root.appendingPathComponent("calendar/calendar.json")) else { return }
        let calendar = try ContestCalendar.decode(data)
        for event in calendar.events {
            if event.definitionId != nil {
                #expect(event.templateDefinitionId == nil, "\(event.name)")
            } else {
                let template = try #require(event.templateDefinitionId, "\(event.name)")
                #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("contests/\(template).yaml").path))
            }
        }
    }
}

@Suite struct DefinitionNameLinkTests {
    let ics = """
    BEGIN:VCALENDAR
    BEGIN:VEVENT
    UID:a
    SUMMARY:Alpha Sprint
    DTSTART:20261125T130000Z
    DTEND:20261125T140000Z
    END:VEVENT
    BEGIN:VEVENT
    UID:b
    SUMMARY:Twin Contest
    DTSTART:20261126T130000Z
    DTEND:20261126T140000Z
    END:VEVENT
    BEGIN:VEVENT
    UID:c
    SUMMARY:Beta Cup
    DTSTART:20261127T130000Z
    DTEND:20261127T140000Z
    END:VEVENT
    BEGIN:VEVENT
    UID:d
    SUMMARY:Unlisted Event
    DTSTART:20261128T130000Z
    DTEND:20261128T140000Z
    END:VEVENT
    END:VCALENDAR
    """

    func definitionIds(_ names: [DefinitionName], links: [CrawlConfig.DefinitionLink] = []) throws -> [String: String?] {
        var config = CrawlerFixtures.config()
        config.definitionLinks = links
        let crawler = CalendarCrawler(config: config, fetcher: PoliteFetcher(transport: InertTransport()),
                                      now: CrawlerFixtures.now, definitionNames: names)
        let result = try crawler.seed(ics, source: "web-seed", previous: nil)
        return Dictionary(uniqueKeysWithValues: result.calendar.events.map { ($0.name, $0.definitionId) })
    }

    @Test func aDefinitionWithTheSameNameIsLinked() throws {
        let ids = try definitionIds([DefinitionName(id: "alpha-sprint", names: ["Alpha Sprint"])])
        #expect(ids["Alpha Sprint"] == "alpha-sprint")
        #expect(ids["Unlisted Event"] == .some(nil))
    }

    @Test func aNameTwoDefinitionsShareLinksNothing() throws {
        let ids = try definitionIds([DefinitionName(id: "twin-a", names: ["Twin Contest"]),
                                     DefinitionName(id: "twin-b", names: ["Twin Contest"])])
        #expect(ids["Twin Contest"] == .some(nil))
    }

    @Test func anExplicitLinkWinsOverTheName() throws {
        let ids = try definitionIds([DefinitionName(id: "beta-cup", names: ["Beta Cup"])],
                                    links: [.init(definitionId: "beta-special", names: ["Beta Cup"])])
        #expect(ids["Beta Cup"] == "beta-special")
    }

    @Test func definitionNamesAreReadFromDisk() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mcl-names-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let yaml = """
        schemaVersion: 1
        id: sample-dx
        metadata:
          name: "Sample DX Contest (Sample Cup)"
        bands: [20m]
        modes: [CW]
        exchange:
          sent:
            - { id: rst, type: RST, source: AUTO_RST }
          received:
            - { id: rst, type: RST, required: true }
        scoring:
          qsoPoints: { mode: FIRST_MATCH, default: 1 }
          total: "qsoPoints"
        """
        try Data(yaml.utf8).write(to: dir.appendingPathComponent("sample-dx.yaml"))
        try Data("not: [valid".utf8).write(to: dir.appendingPathComponent("broken.yaml"))
        let read = DefinitionName.read(directory: dir)
        #expect(read == [DefinitionName(id: "sample-dx", names: ["Sample DX Contest (Sample Cup)", "Sample DX Contest"])])
    }
}
