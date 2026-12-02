import Foundation

/// One HTTP GET as the crawler sends it.
public struct FetchRequest: Equatable, Sendable {
    public var url: URL
    public var headers: [String: String]
    public var timeout: TimeInterval

    public init(url: URL, headers: [String: String] = [:], timeout: TimeInterval = 30) {
        self.url = url
        self.headers = headers
        self.timeout = timeout
    }
}

/// The answer to a `FetchRequest`. Header names are compared ignoring case (`header(_:)`).
public struct FetchResponse: Equatable, Sendable {
    public var status: Int
    public var headers: [String: String]
    public var body: Data

    public init(status: Int, headers: [String: String] = [:], body: Data = Data()) {
        self.status = status
        self.headers = headers
        self.body = body
    }

    public func header(_ name: String) -> String? {
        headers.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
    }
}

/// Sends one request and returns the answer; the only place bytes leave the machine. The crawler's tests use a fake
/// transport with canned answers; the real one (`URLSessionTransport`) is used only by the `mcl-calendar` executable.
public protocol FetchTransport: Sendable {
    func send(_ request: FetchRequest) async throws -> FetchResponse
}

/// The time source of the fetcher: tests pass a clock that advances instantly instead of sleeping.
public protocol FetchClock: Sendable {
    func now() -> Date
    func sleep(seconds: TimeInterval) async
}

public struct SystemClock: FetchClock {
    public init() {}
    public func now() -> Date { Date() }
    public func sleep(seconds: TimeInterval) async {
        guard seconds > 0 else { return }
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }
}

/// A transport that refuses every request (`MCL_INERT_NETWORK=1`).
public struct InertTransport: FetchTransport {
    public struct Refused: Error, CustomStringConvertible {
        public var description: String { "network access is switched off (MCL_INERT_NETWORK)" }
    }
    public init() {}
    public func send(_ request: FetchRequest) async throws -> FetchResponse { throw Refused() }
}

/// The real transport: an ephemeral `URLSession` without a local cache, so the conditional headers the fetcher sets
/// are exactly what is sent and a `304` reaches the fetcher.
public struct URLSessionTransport: FetchTransport {
    public init() {}

    public func send(_ request: FetchRequest) async throws -> FetchResponse {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = request.timeout
        configuration.timeoutIntervalForResource = request.timeout * 2
        configuration.httpCookieStorage = nil
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        var urlRequest = URLRequest(url: request.url, cachePolicy: .reloadIgnoringLocalCacheData,
                                    timeoutInterval: request.timeout)
        for (name, value) in request.headers { urlRequest.setValue(value, forHTTPHeaderField: name) }
        let (data, response) = try await session.data(for: urlRequest)
        guard let http = response as? HTTPURLResponse else { return FetchResponse(status: 0, body: data) }
        var headers: [String: String] = [:]
        for (key, value) in http.allHeaderFields {
            if let key = key as? String, let value = value as? String { headers[key] = value }
        }
        return FetchResponse(status: http.statusCode, headers: headers, body: data)
    }
}

/// The validators of the last successful answer per URL (`ETag`, `Last-Modified`), kept between crawls in a small
/// JSON file so the next crawl asks with `If-None-Match` / `If-Modified-Since`.
public struct FetchState: Codable, Equatable, Sendable {
    public struct Validators: Codable, Equatable, Sendable {
        public var etag: String?
        public var lastModified: String?

        public init(etag: String? = nil, lastModified: String? = nil) {
            self.etag = etag
            self.lastModified = lastModified
        }
    }

    public var schemaVersion: Int
    public var entries: [String: Validators]

    public init(entries: [String: Validators] = [:]) {
        self.schemaVersion = 1
        self.entries = entries
    }

    public static func decode(_ data: Data?) -> FetchState {
        guard let data, let state = try? JSONDecoder().decode(FetchState.self, from: data), state.schemaVersion == 1
        else { return FetchState() }
        return state
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        var data = try encoder.encode(self)
        data.append(0x0A)
        return data
    }
}

/// What a polite fetch ended with.
public enum FetchOutcome: Equatable, Sendable {
    /// `200`: the body.
    case fetched(FetchResponse)
    /// `304`: the document did not change since the validators in `FetchState`.
    case notModified
    /// `robots.txt` of the host does not allow the path for the crawler.
    case disallowed
    /// Anything else (an HTTP error, a timeout, a host that asked to slow down); never retried in the same crawl.
    case failed(String)
}

/// All network access of the crawler goes through here. It
///
/// - reads `robots.txt` of each host once per crawl and fetches nothing the file disallows for the crawler (a missing
///   file allows everything; an unreachable one or a server error disallows the host for this crawl);
/// - keeps a minimum interval between two requests to one host (`robots.txt` included);
/// - asks with `If-None-Match` / `If-Modified-Since` from `state` and records the validators of each answer;
/// - sends a descriptive `User-Agent`, sets a timeout and caps the size of a body;
/// - never retries: a failed request is reported and the crawl goes on; after `429` or a `5xx` the host is left alone
///   for the rest of the crawl.
public actor PoliteFetcher {
    public static let userAgent = "MacContestLogger-calendar (+https://github.com/ok1xoe/MacContestLogger)"
    /// The token `robots.txt` groups are matched against.
    public static let robotsToken = "maccontestlogger-calendar"

    public private(set) var state: FetchState
    /// One line per request sent, in order (`GET <url> -> 200`), for the crawl log.
    public private(set) var log: [String] = []

    let transport: FetchTransport
    let clock: FetchClock
    let minimumInterval: TimeInterval
    let timeout: TimeInterval
    let maximumBytes: Int
    private var lastRequest: [String: Date] = [:]
    private var robots: [String: RobotsTxt] = [:]
    private var resting: Set<String> = []

    public init(transport: FetchTransport, clock: FetchClock = SystemClock(), state: FetchState = FetchState(),
                minimumInterval: TimeInterval = 5, timeout: TimeInterval = 30, maximumBytes: Int = 8 << 20) {
        self.transport = transport
        self.clock = clock
        self.state = state
        self.minimumInterval = max(minimumInterval, 1)
        self.timeout = timeout
        self.maximumBytes = maximumBytes
    }

    /// Fetches `url` politely; `conditional: false` asks without validators (when the caller has nothing to fall
    /// back on after a `304`).
    public func fetch(_ url: URL, conditional: Bool = true) async -> FetchOutcome {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = Self.hostKey(url) else { return .failed("not an http(s) URL: \(url.absoluteString)") }
        if resting.contains(host) { return .failed("\(host) asked to slow down earlier in this crawl") }
        let rules = await robotsTxt(for: url, host: host)
        guard rules.isAllowed(Self.robotsPath(url), agent: Self.robotsToken) else {
            log.append("SKIP \(url.absoluteString) (robots.txt)")
            return .disallowed
        }
        var headers = ["User-Agent": Self.userAgent, "Accept": "*/*"]
        let key = url.absoluteString
        if conditional, let validators = state.entries[key] {
            if let etag = validators.etag { headers["If-None-Match"] = etag }
            if let modified = validators.lastModified { headers["If-Modified-Since"] = modified }
        }
        let response: FetchResponse
        do {
            response = try await send(FetchRequest(url: url, headers: headers, timeout: timeout), host: host)
        } catch {
            log.append("GET \(key) -> error")
            return .failed("\(key): \(error)")
        }
        log.append("GET \(key) -> \(response.status)")
        switch response.status {
        case 200:
            guard response.body.count <= maximumBytes else {
                return .failed("\(key): body larger than \(maximumBytes) bytes")
            }
            let validators = FetchState.Validators(etag: response.header("ETag"),
                                                   lastModified: response.header("Last-Modified"))
            state.entries[key] = validators.etag == nil && validators.lastModified == nil ? nil : validators
            return .fetched(response)
        case 304:
            return headers["If-None-Match"] != nil || headers["If-Modified-Since"] != nil
                ? .notModified : .failed("\(key): 304 to an unconditional request")
        case 429, 500...599:
            resting.insert(host)
            return .failed("\(key): HTTP \(response.status)")
        default:
            return .failed("\(key): HTTP \(response.status)")
        }
    }

    private func robotsTxt(for url: URL, host: String) async -> RobotsTxt {
        if let cached = robots[host] { return cached }
        var components = URLComponents()
        components.scheme = url.scheme?.lowercased()
        components.host = url.host
        components.port = url.port
        components.path = "/robots.txt"
        let parsed: RobotsTxt
        if let robotsURL = components.url {
            let request = FetchRequest(url: robotsURL, headers: ["User-Agent": Self.userAgent], timeout: timeout)
            do {
                let response = try await send(request, host: host)
                log.append("GET \(robotsURL.absoluteString) -> \(response.status)")
                switch response.status {
                case 200: parsed = RobotsTxt(String(decoding: response.body.prefix(512 << 10), as: UTF8.self))
                case 400...499 where response.status != 429: parsed = .allowAll
                default: parsed = .disallowAll
                }
            } catch {
                log.append("GET \(robotsURL.absoluteString) -> error")
                parsed = .disallowAll
            }
        } else {
            parsed = .disallowAll
        }
        robots[host] = parsed
        return parsed
    }

    /// Waits out the host's interval, then sends.
    private func send(_ request: FetchRequest, host: String) async throws -> FetchResponse {
        if let last = lastRequest[host] {
            let wait = last.addingTimeInterval(minimumInterval).timeIntervalSince(clock.now())
            if wait > 0 { await clock.sleep(seconds: wait) }
        }
        lastRequest[host] = clock.now()
        return try await transport.send(request)
    }

    static func hostKey(_ url: URL) -> String? {
        guard let host = url.host?.lowercased(), !host.isEmpty else { return nil }
        return (url.scheme?.lowercased() ?? "") + "://" + host + (url.port.map { ":\($0)" } ?? "")
    }

    /// The path and query as sent, which `robots.txt` patterns are matched against.
    static func robotsPath(_ url: URL) -> String {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return "/" }
        let path = components.percentEncodedPath.isEmpty ? "/" : components.percentEncodedPath
        return components.percentEncodedQuery.map { path + "?" + $0 } ?? path
    }
}

/// The rules of a `robots.txt` (RFC 9309): groups of `User-agent` lines with `Allow` / `Disallow` rules; the group of
/// the crawler's own token wins over `*`; the longest matching rule decides, `Allow` on a tie; `*` and `$` patterns.
public struct RobotsTxt: Equatable, Sendable {
    struct Rule: Equatable, Sendable {
        var allow: Bool
        var pattern: String
    }

    struct Group: Equatable, Sendable {
        var agents: [String]
        var rules: [Rule]
    }

    var groups: [Group]
    var everything: Bool?

    public static let allowAll = RobotsTxt(everything: true)
    public static let disallowAll = RobotsTxt(everything: false)

    private init(everything: Bool) {
        self.groups = []
        self.everything = everything
    }

    public init(_ text: String) {
        everything = nil
        groups = []
        var agents: [String] = []
        var rules: [Rule] = []
        var readingAgents = false
        func close() {
            if !agents.isEmpty { groups.append(Group(agents: agents, rules: rules)) }
            agents = []
            rules = []
        }
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first
                .map(String.init) ?? ""
            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2 else { continue }
            let field = parts[0].lowercased()
            let value = parts[1]
            switch field {
            case "user-agent":
                if !readingAgents { close() }
                agents.append(value.lowercased())
                readingAgents = true
            case "allow", "disallow":
                readingAgents = false
                guard !agents.isEmpty, !value.isEmpty else { continue }
                rules.append(Rule(allow: field == "allow", pattern: value))
            default:
                continue
            }
        }
        close()
    }

    public func isAllowed(_ path: String, agent: String) -> Bool {
        if let everything { return everything }
        let token = agent.lowercased()
        var chosen = groups.filter { group in group.agents.contains { $0 != "*" && token.hasPrefix($0) } }
        if chosen.isEmpty { chosen = groups.filter { $0.agents.contains("*") } }
        let rules = chosen.flatMap(\.rules)
        var best: Rule?
        for rule in rules where Self.matches(rule.pattern, path) {
            guard let current = best else { best = rule; continue }
            let (length, currentLength) = (rule.pattern.count, current.pattern.count)
            if length > currentLength || (length == currentLength && rule.allow && !current.allow) { best = rule }
        }
        return best?.allow ?? true
    }

    /// A `robots.txt` pattern: a path prefix where `*` matches any run of characters and a final `$` anchors the end.
    static func matches(_ pattern: String, _ path: String) -> Bool {
        var body = Substring(pattern)
        let anchored = body.hasSuffix("$")
        if anchored { body = body.dropLast() }
        let pieces = body.split(separator: "*", omittingEmptySubsequences: false).map(String.init)
        var rest = Substring(path)
        for (index, piece) in pieces.enumerated() {
            if index == 0 {
                guard rest.hasPrefix(piece) else { return false }
                rest = rest.dropFirst(piece.count)
            } else if piece.isEmpty {
                continue
            } else if index == pieces.count - 1 && anchored {
                return rest.hasSuffix(piece)
            } else {
                guard let range = rest.range(of: piece) else { return false }
                rest = rest[range.upperBound...]
            }
        }
        if anchored { return rest.isEmpty || (pieces.count > 1 && pieces.last == "") }
        return true
    }
}
