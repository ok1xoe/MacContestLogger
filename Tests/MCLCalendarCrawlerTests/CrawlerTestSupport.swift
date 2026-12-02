import Foundation
@testable import MCLCalendarCrawler
import MCLContestCalendar

/// Saved samples, fake network and in-memory files for the crawler tests. Nothing here opens a socket: every
/// answer comes from `FakeTransport`, and an unexpected URL is answered with 404 and recorded.
enum CrawlerFixtures {
    static func url(_ name: String) -> URL {
        Bundle.module.url(forResource: "Fixtures", withExtension: nil)!.appendingPathComponent(name)
    }

    static func data(_ name: String) -> Data { try! Data(contentsOf: url(name)) }

    static func text(_ name: String) -> String { String(decoding: data(name), as: UTF8.self) }

    static func at(_ stamp: String) -> Date { UtcStamp.date(stamp)! }

    /// The day the sample crawls run.
    static let now = at("2026-11-20T06:00:00Z")

    static func config() -> CrawlConfig { try! CrawlConfig.decode(data("crawl-sources.json")) }
}

/// Canned answers by URL; records every request. `conditional` answers `304` when the request carries a validator
/// that matches the one the answer would send.
final class FakeTransport: FetchTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [String: FetchResponse] = [:]
    private var thrown: Set<String> = []
    private var sent: [FetchRequest] = []

    init(_ answers: [String: FetchResponse] = [:]) { self.answers = answers }

    func answer(_ url: String, _ response: FetchResponse) {
        lock.withLock { answers[url] = response }
    }

    func fail(_ url: String) {
        lock.withLock { _ = thrown.insert(url) }
    }

    var requests: [FetchRequest] { lock.withLock { sent } }
    var urls: [String] { requests.map(\.url.absoluteString) }

    func send(_ request: FetchRequest) async throws -> FetchResponse {
        let key = request.url.absoluteString
        let (answer, fails): (FetchResponse?, Bool) = lock.withLock {
            sent.append(request)
            return (answers[key], thrown.contains(key))
        }
        if fails { throw URLError(.timedOut) }
        guard let answer else { return FetchResponse(status: 404) }
        if answer.status == 200 {
            if let etag = answer.header("ETag"), request.headers["If-None-Match"] == etag {
                return FetchResponse(status: 304, headers: ["ETag": etag])
            }
            if let modified = answer.header("Last-Modified"), request.headers["If-Modified-Since"] == modified {
                return FetchResponse(status: 304)
            }
        }
        return answer
    }

    static func ok(_ body: Data, etag: String? = nil, lastModified: String? = nil) -> FetchResponse {
        var headers: [String: String] = [:]
        if let etag { headers["ETag"] = etag }
        if let lastModified { headers["Last-Modified"] = lastModified }
        return FetchResponse(status: 200, headers: headers, body: body)
    }

    static func ok(_ text: String, etag: String? = nil) -> FetchResponse { ok(Data(text.utf8), etag: etag) }
}

/// A clock that never waits: `sleep` moves the time forward and is recorded.
final class FakeClock: FetchClock, @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date
    private var slept: [TimeInterval] = []

    init(_ start: Date = CrawlerFixtures.now) { current = start }

    func now() -> Date { lock.withLock { current } }

    func sleep(seconds: TimeInterval) async {
        lock.withLock {
            slept.append(seconds)
            current = current.addingTimeInterval(seconds)
        }
    }

    func advance(_ seconds: TimeInterval) { lock.withLock { current = current.addingTimeInterval(seconds) } }

    var sleeps: [TimeInterval] { lock.withLock { slept } }
}

final class MemoryFiles: CrawlerFiles, @unchecked Sendable {
    private let lock = NSLock()
    private var store: [String: Data]

    init(_ store: [String: Data] = [:]) { self.store = store }

    func read(_ path: String) throws -> Data? { lock.withLock { store[path] } }

    func write(_ path: String, _ data: Data) throws { lock.withLock { store[path] = data } }

    var paths: [String] { lock.withLock { store.keys.sorted() } }

    subscript(_ path: String) -> Data? { lock.withLock { store[path] } }
}
