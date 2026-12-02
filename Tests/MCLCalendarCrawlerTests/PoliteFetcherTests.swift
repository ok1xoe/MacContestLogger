import Foundation
import Testing
@testable import MCLCalendarCrawler

/// The polite fetcher over a fake transport and a clock that never waits.
@Suite struct PoliteFetcherTests {
    let page = URL(string: "https://example.org/rules/a.html")!

    func fetcher(_ transport: FakeTransport, clock: FakeClock = FakeClock(),
                 state: FetchState = FetchState()) -> PoliteFetcher {
        PoliteFetcher(transport: transport, clock: clock, state: state, minimumInterval: 5)
    }

    @Test func readsRobotsTxtOnceAndSendsTheUserAgent() async {
        let transport = FakeTransport([
            "https://example.org/rules/a.html": FakeTransport.ok("a"),
            "https://example.org/rules/b.html": FakeTransport.ok("b"),
        ])
        let polite = fetcher(transport)
        _ = await polite.fetch(page)
        _ = await polite.fetch(URL(string: "https://example.org/rules/b.html")!)
        #expect(transport.urls == ["https://example.org/robots.txt", "https://example.org/rules/a.html",
                                   "https://example.org/rules/b.html"])
        #expect(transport.requests.allSatisfy {
            $0.headers["User-Agent"] == "MacContestLogger-calendar (+https://github.com/ok1xoe/MacContestLogger)"
        })
        #expect(transport.requests.allSatisfy { $0.timeout > 0 && $0.timeout <= 60 })
    }

    @Test func robotsTxtDisallowStopsTheRequest() async {
        let transport = FakeTransport([
            "https://example.org/robots.txt": FakeTransport.ok("User-agent: *\nDisallow: /rules/\nAllow: /rules/open\n"),
            "https://example.org/rules/a.html": FakeTransport.ok("a"),
            "https://example.org/rules/open.html": FakeTransport.ok("open"),
        ])
        let polite = fetcher(transport)
        #expect(await polite.fetch(page) == .disallowed)
        #expect(await polite.fetch(URL(string: "https://example.org/rules/open.html")!)
                == .fetched(FakeTransport.ok("open")))
        #expect(!transport.urls.contains("https://example.org/rules/a.html"))
    }

    @Test func theCrawlersOwnGroupWinsOverTheWildcard() async {
        let robots = "User-agent: *\nAllow: /\n\nUser-agent: MacContestLogger-calendar\nDisallow: /\n"
        let transport = FakeTransport(["https://example.org/robots.txt": FakeTransport.ok(robots),
                                       "https://example.org/rules/a.html": FakeTransport.ok("a")])
        #expect(await fetcher(transport).fetch(page) == .disallowed)
    }

    @Test func anUnreachableRobotsTxtDisallowsTheHost() async {
        let transport = FakeTransport(["https://example.org/robots.txt": FetchResponse(status: 503),
                                       "https://example.org/rules/a.html": FakeTransport.ok("a")])
        #expect(await fetcher(transport).fetch(page) == .disallowed)
        let timeout = FakeTransport(["https://example.org/rules/a.html": FakeTransport.ok("a")])
        timeout.fail("https://example.org/robots.txt")
        #expect(await fetcher(timeout).fetch(page) == .disallowed)
        // A missing file (404) allows everything.
        let missing = FakeTransport(["https://example.org/rules/a.html": FakeTransport.ok("a")])
        #expect(await fetcher(missing).fetch(page) == .fetched(FakeTransport.ok("a")))
    }

    @Test func keepsTheMinimumIntervalPerHost() async {
        let transport = FakeTransport([
            "https://example.org/rules/a.html": FakeTransport.ok("a"),
            "https://example.org/rules/b.html": FakeTransport.ok("b"),
            "https://other.example.net/x.html": FakeTransport.ok("x"),
        ])
        let clock = FakeClock()
        let polite = fetcher(transport, clock: clock)
        _ = await polite.fetch(page)  // robots.txt, then the page 5 s later
        _ = await polite.fetch(URL(string: "https://other.example.net/x.html")!)  // another host: robots.txt at once
        _ = await polite.fetch(URL(string: "https://example.org/rules/b.html")!)
        // example.org: robots.txt at 0 s, the page at 5 s; other.example.net: robots.txt at 5 s, the page at 10 s;
        // example.org again at 10 s, already 5 s after its last request.
        #expect(clock.sleeps == [5, 5])
        // No two requests to one host closer than the interval (measured on the fake clock's time line).
        let time = clock.now().timeIntervalSince(CrawlerFixtures.now)
        #expect(time >= 10)
    }

    @Test func conditionalRequestsUseTheStoredValidators() async {
        let transport = FakeTransport([
            "https://example.org/rules/a.html": FakeTransport.ok(Data("a".utf8), etag: "\"v1\"",
                                                                 lastModified: "Sun, 01 Nov 2026 00:00:00 GMT"),
        ])
        let first = fetcher(transport)
        #expect(await first.fetch(page)
                == .fetched(FakeTransport.ok(Data("a".utf8), etag: "\"v1\"", lastModified: "Sun, 01 Nov 2026 00:00:00 GMT")))
        let state = await first.state
        #expect(state.entries[page.absoluteString] == FetchState.Validators(
            etag: "\"v1\"", lastModified: "Sun, 01 Nov 2026 00:00:00 GMT"))

        // The state survives the round trip through its file.
        let reloaded = FetchState.decode(try? state.encoded())
        #expect(reloaded == state)

        let second = fetcher(transport, state: reloaded)
        #expect(await second.fetch(page) == .notModified)
        let last = transport.requests.last!
        #expect(last.headers["If-None-Match"] == "\"v1\"")
        #expect(last.headers["If-Modified-Since"] == "Sun, 01 Nov 2026 00:00:00 GMT")

        // Without `conditional` the validators are not sent and the body comes back.
        let third = fetcher(transport, state: reloaded)
        if case .fetched = await third.fetch(page, conditional: false) {} else { Issue.record("expected a body") }
        #expect(transport.requests.last!.headers["If-None-Match"] == nil)
    }

    @Test func neverRetriesAndRestsAHostThatAskedToSlowDown() async {
        let transport = FakeTransport([
            "https://example.org/rules/a.html": FetchResponse(status: 503),
            "https://example.org/rules/b.html": FakeTransport.ok("b"),
        ])
        let polite = fetcher(transport)
        #expect(await polite.fetch(page) == .failed("https://example.org/rules/a.html: HTTP 503"))
        if case .failed = await polite.fetch(URL(string: "https://example.org/rules/b.html")!) {} else {
            Issue.record("a host that answered 503 is left alone for the rest of the crawl")
        }
        #expect(transport.urls.filter { $0.hasSuffix("a.html") }.count == 1)
        #expect(!transport.urls.contains("https://example.org/rules/b.html"))
    }

    @Test func failuresAreReportedNotThrown() async {
        let transport = FakeTransport()
        transport.fail("https://example.org/rules/a.html")
        let polite = fetcher(transport)
        if case .failed = await polite.fetch(page) {} else { Issue.record("a timeout is a failure") }
        #expect(await polite.fetch(URL(string: "https://example.org/rules/missing.html")!)
                == .failed("https://example.org/rules/missing.html: HTTP 404"))
        #expect(await polite.fetch(URL(string: "ftp://example.org/x")!) == .failed("not an http(s) URL: ftp://example.org/x"))
        let big = FakeTransport(["https://example.org/rules/a.html": FakeTransport.ok(Data(count: 2048))])
        let small = PoliteFetcher(transport: big, clock: FakeClock(), minimumInterval: 5, maximumBytes: 1024)
        if case .failed = await small.fetch(page) {} else { Issue.record("an oversized body is refused") }
    }

    @Test func theInertTransportRefusesEverything() async {
        let polite = PoliteFetcher(transport: InertTransport(), clock: FakeClock())
        #expect(await polite.fetch(page) == .disallowed)  // robots.txt unreachable: nothing is fetched
    }

    @Test func robotsPatterns() {
        let robots = RobotsTxt("""
        # comment
        User-agent: OtherBot
        Disallow: /

        User-agent: *
        Disallow: /private/
        Disallow: /*.pdf$
        Allow: /private/public*
        Disallow:
        """)
        #expect(robots.isAllowed("/", agent: "maccontestlogger-calendar"))
        #expect(!robots.isAllowed("/private/x", agent: "maccontestlogger-calendar"))
        #expect(robots.isAllowed("/private/public/x", agent: "maccontestlogger-calendar"))
        #expect(!robots.isAllowed("/rules/a.pdf", agent: "maccontestlogger-calendar"))
        #expect(robots.isAllowed("/rules/a.pdf?x=1", agent: "maccontestlogger-calendar"))
        #expect(!robots.isAllowed("/", agent: "otherbot"))
        #expect(RobotsTxt("").isAllowed("/anything", agent: "x"))
        #expect(PoliteFetcher.robotsPath(URL(string: "https://example.org/a%20b?q=1")!) == "/a%20b?q=1")
        #expect(PoliteFetcher.robotsPath(URL(string: "https://example.org")!) == "/")
    }
}
