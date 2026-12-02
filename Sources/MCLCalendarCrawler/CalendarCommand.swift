import Foundation
import MCLContestCalendar

/// The command line of `mcl-calendar` (MCL-181), testable without the binary or the network: every file and the
/// transport come from `Environment`.
public enum CalendarCommand {

    public struct Output: Equatable, Sendable {
        public var text: String
        public var errors: String
        public var code: Int32
    }

    public struct Environment {
        /// The crawler's files under a data directory.
        public var files: (String) -> CrawlerFiles
        /// Reads a file named on the command line (the seed export, `check`'s calendar).
        public var readFile: (String) throws -> Data
        /// Writes a file named on the command line (`--summary`).
        public var writeFile: (String, Data) throws -> Void
        public var transport: FetchTransport
        public var clock: FetchClock
        /// The published definitions beside a data directory (`../contests`), to link events by name.
        public var definitions: (String) -> [DefinitionName]

        public init(files: @escaping (String) -> CrawlerFiles, readFile: @escaping (String) throws -> Data,
                    writeFile: @escaping (String, Data) throws -> Void, transport: FetchTransport,
                    clock: FetchClock, definitions: @escaping (String) -> [DefinitionName] = { _ in [] }) {
            self.definitions = definitions
            self.files = files
            self.readFile = readFile
            self.writeFile = writeFile
            self.transport = transport
            self.clock = clock
        }
    }

    public static let defaultDataDir = "contest-data/calendar"
    public static let defaultSeedSource = "web-seed"

    public static let usage: String = """
    Usage:
      mcl-calendar crawl [--data <dir>] [--summary <file.md>] [--dry-run] [--now <yyyy-MM-dd|UTC stamp>]
      mcl-calendar seed <export.ics|.rss|.html> [--source <id>] [--data <dir>] [--dry-run] [--now <…>]
      mcl-calendar check [<calendar.json>] [--data <dir>]

    crawl  reads every source of <dir>/sources.json politely, merges with <dir>/calendar.json, checks the
           organisers' rules and lists, validates and writes calendar.json, staged-lists/ and fetch-state.json.
    seed   imports a calendar export from a local file (iCalendar, RSS or an HTML table), once; the entries are
           recorded under the source --source (default \(defaultSeedSource)). Nothing is fetched.
    check  validates a calendar file (default <dir>/calendar.json).
    The data directory defaults to \(defaultDataDir).
    """

    static let flags: Set<String> = ["--dry-run"]

    public static func run(_ argv: [String], environment: Environment) async -> Output {
        guard let command = argv.first else { return Output(text: "", errors: usage, code: 2) }
        var options: [String: String] = [:]
        var positional: [String] = []
        var index = 1
        while index < argv.count {
            let arg = argv[index]
            if flags.contains(arg) {
                options[arg] = "1"
                index += 1
            } else if arg.hasPrefix("--") {
                guard ["--data", "--summary", "--now", "--source"].contains(arg) else {
                    return Output(text: "", errors: "Unknown option \(arg)\n" + usage, code: 2)
                }
                guard index + 1 < argv.count else {
                    return Output(text: "", errors: "Missing value for \(arg)\n" + usage, code: 2)
                }
                options[arg] = argv[index + 1]
                index += 2
            } else {
                positional.append(arg)
                index += 1
            }
        }
        let dataDir = options["--data"] ?? defaultDataDir
        var now = environment.clock.now()
        if let text = options["--now"] {
            guard let parsed = UtcStamp.date(text) ?? UtcStamp.date(text + "T00:00:00Z") else {
                return Output(text: "", errors: "--now takes yyyy-MM-dd or yyyy-MM-ddTHH:mm:ssZ\n" + usage, code: 2)
            }
            now = parsed
        }
        do {
            switch command {
            case "crawl":
                guard positional.isEmpty else { return Output(text: "", errors: usage, code: 2) }
                return try await crawl(dataDir: dataDir, options: options, now: now, environment: environment)
            case "seed":
                guard positional.count == 1 else { return Output(text: "", errors: usage, code: 2) }
                return try seed(positional[0], dataDir: dataDir, options: options, now: now, environment: environment)
            case "check":
                guard positional.count <= 1 else { return Output(text: "", errors: usage, code: 2) }
                let data: Data
                if let path = positional.first {
                    data = try environment.readFile(path)
                } else {
                    guard let found = try environment.files(dataDir).read("calendar.json") else {
                        throw CrawlError.missingFile(dataDir + "/calendar.json")
                    }
                    data = found
                }
                return check(data)
            case "help", "--help", "-h":
                return Output(text: usage + "\n", errors: "", code: 0)
            default:
                return Output(text: "", errors: "Unknown command \(command)\n" + usage, code: 2)
            }
        } catch {
            return Output(text: "", errors: "\(error)", code: 1)
        }
    }

    static func loadConfig(_ files: CrawlerFiles, dataDir: String) throws -> CrawlConfig {
        guard let data = try files.read("sources.json") else { throw CrawlError.missingFile(dataDir + "/sources.json") }
        return try CrawlConfig.decode(data)
    }

    static func loadCalendar(_ files: CrawlerFiles) throws -> ContestCalendar? {
        guard let data = try files.read("calendar.json") else { return nil }
        return try ContestCalendar.decode(data)
    }

    static func crawl(dataDir: String, options: [String: String], now: Date,
                      environment: Environment) async throws -> Output {
        let files = environment.files(dataDir)
        let config = try loadConfig(files, dataDir: dataDir)
        let previous = try loadCalendar(files)
        let stateData = try files.read("fetch-state.json")
        let fetcher = PoliteFetcher(transport: environment.transport, clock: environment.clock,
                                    state: FetchState.decode(stateData),
                                    minimumInterval: config.minimumIntervalSeconds ?? 5)
        let crawler = CalendarCrawler(config: config, fetcher: fetcher, now: now,
                                      definitionNames: environment.definitions(dataDir))
        let result = await crawler.crawl(previous: previous, files: files)
        var summary = result.summary()
        if !result.requests.isEmpty {
            summary += "\n<details><summary>\(result.requests.count) requests</summary>\n\n"
                + result.requests.map { "    " + $0 }.joined(separator: "\n") + "\n\n</details>\n"
        }
        if let path = options["--summary"] { try environment.writeFile(path, Data(summary.utf8)) }
        guard result.errors.isEmpty else {
            return Output(text: summary, errors: "the calendar has errors; nothing written", code: 1)
        }
        if options["--dry-run"] == nil {
            if result.calendarChanged { try files.write("calendar.json", try result.calendar.encoded()) }
            for list in result.stagedLists where list.changed { try files.write(list.path, list.data) }
            let state = try await fetcher.state.encoded()
            if state != stateData { try files.write("fetch-state.json", state) }
        }
        return Output(text: summary, errors: "", code: 0)
    }

    static func seed(_ path: String, dataDir: String, options: [String: String], now: Date,
                     environment: Environment) throws -> Output {
        let files = environment.files(dataDir)
        let config = try loadConfig(files, dataDir: dataDir)
        let previous = try loadCalendar(files)
        let data = try environment.readFile(path)
        let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        let source = options["--source"] ?? defaultSeedSource
        // The seed never fetches: the fetcher is built over a transport that refuses every request.
        let crawler = CalendarCrawler(config: config, fetcher: PoliteFetcher(transport: InertTransport()), now: now,
                                      definitionNames: environment.definitions(dataDir))
        let result = try crawler.seed(text, source: source, previous: previous)
        let summary = result.summary(title: "Contest calendar seed from \(config.source(source)?.name ?? source)")
        guard result.errors.isEmpty else {
            return Output(text: summary, errors: "the calendar has errors; nothing written", code: 1)
        }
        if options["--dry-run"] == nil && result.calendarChanged {
            try files.write("calendar.json", try result.calendar.encoded())
        }
        return Output(text: summary, errors: "", code: 0)
    }

    static func check(_ data: Data) -> Output {
        let calendar: ContestCalendar
        do {
            calendar = try ContestCalendar.decode(data)
        } catch {
            return Output(text: "", errors: "\(error)", code: 1)
        }
        let problems = calendar.problems()
        let errors = problems.filter { $0.severity == .error }.count
        var text = "\(calendar.events.count) events, \(calendar.sources.count) sources"
        text += problems.isEmpty ? ", OK\n" : "\n" + problems.map { "  " + $0.description }.joined(separator: "\n") + "\n"
        if let canonical = try? calendar.encoded(), canonical != data {
            text += "  note: the file is not in canonical form (key order, sorting or indentation)\n"
        }
        return Output(text: text, errors: "", code: errors > 0 ? 1 : 0)
    }
}
