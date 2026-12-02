import Foundation
import MCLContestCalendar

/// `contest-data/calendar/sources.json`: the sources of the calendar, their merge priority and the organisers' rules
/// pages and lists the crawl checks.
public struct CrawlConfig: Codable, Equatable, Sendable {
    public static let schemaVersion = 1

    /// How a source is read.
    public enum Adapter: String, Codable, Sendable {
        /// The UA9QCQ contest calendar pages (`pages`), every crawl.
        case ua9qcq
        /// Organisers' rules pages and lists (the `organisers` entries), every crawl.
        case organiser
        /// A calendar imported once from a file (`mcl-calendar seed`); never fetched by the crawl.
        case seed
    }

    public struct Source: Codable, Equatable, Sendable {
        public var id: String
        public var name: String
        public var url: String
        /// What the source is and how it is read, in a sentence (the calendar's `terms`).
        public var terms: String
        public var attribution: String
        public var adapter: Adapter
        /// The pages the crawl reads (`ua9qcq`).
        public var pages: [String]?

        public var calendarSource: CalendarSource {
            CalendarSource(id: id, name: name, url: url, terms: terms, attribution: attribution)
        }
    }

    /// A published list of a contest, converted to the common list format (`docs/contest-lists.md`).
    public struct ListSource: Codable, Equatable, Sendable {
        public var id: String
        public var kind: ListRef.Kind
        public var url: String
        /// `yaml` (already in the common list format) or an `mcl-lists convert --from` format: `csv`, `n1mm`, `eq`,
        /// `tsv`.
        public var from: String
        /// `mcl-lists convert` options: `--columns`, `--delimiter`, `--skip`, `--select`.
        public var columns: String?
        public var delimiter: String?
        public var skip: Int?
        public var select: String?
        public var name: String?
    }

    /// One contest whose rules page the crawl checks. It applies to every calendar event that names `definitionId`
    /// or whose normalised name equals `name` or one of `aliases`.
    public struct Organiser: Codable, Equatable, Sendable {
        public var name: String
        public var aliases: [String]?
        public var definitionId: String?
        public var organiser: String?
        /// The rules document (a page or a PDF).
        public var rules: String
        public var lists: [ListSource]?
    }

    /// The names under which calendars list a contest, and the definition that scores it.
    public struct DefinitionLink: Codable, Equatable, Sendable {
        public var definitionId: String
        public var names: [String]
    }

    /// The generic published definition (`dx-serial`, `vhf-dx`…) that the rules of these contests correspond to; set
    /// as `templateDefinitionId` on events that have no definition of their own.
    public struct TemplateLink: Codable, Equatable, Sendable {
        public var templateId: String
        public var names: [String]
    }

    public var schemaVersion: Int
    /// Source ids, most authoritative first (`CalendarMerge.merge`).
    public var priority: [String]
    public var sources: [Source]
    public var organisers: [Organiser]
    /// Calendar names that are the contests the app has a definition of (`ContestNames` compares them), for
    /// events no organiser entry names, e.g. the weekly tests of the seed calendar.
    public var definitionLinks: [DefinitionLink]?
    /// Calendar names of contests without a definition → the generic definition to start one from.
    public var templateLinks: [TemplateLink]?
    /// Seconds between two requests to one host (at least 1; default 5).
    public var minimumIntervalSeconds: Double?
    /// The window of the published calendar: days back and days ahead of the crawl (default 31 and 400).
    public var pastDays: Int?
    public var futureDays: Int?

    public static func decode(_ data: Data) throws -> CrawlConfig {
        let config = try JSONDecoder().decode(CrawlConfig.self, from: data)
        let problems = config.problems()
        if !problems.isEmpty { throw CrawlError.config(problems) }
        return config
    }

    public func source(_ id: String) -> Source? { sources.first { $0.id == id } }

    /// The id of the organisers' source (rules hashes and lists are recorded under it).
    public var organiserSourceId: String? { sources.first { $0.adapter == .organiser }?.id }

    public func problems() -> [String] {
        var found: [String] = []
        if schemaVersion != Self.schemaVersion { found.append("schemaVersion \(schemaVersion) is not supported") }
        var ids = Set<String>()
        for source in sources {
            if !ids.insert(source.id).inserted { found.append("source \(source.id) listed twice") }
            if source.adapter == .ua9qcq && (source.pages ?? []).isEmpty {
                found.append("source \(source.id) has no pages")
            }
            for page in source.pages ?? [] where !Self.isWebUrl(page) {
                found.append("source \(source.id): page '\(page)' is not http(s)")
            }
        }
        if sources.filter({ $0.adapter == .organiser }).count > 1 { found.append("more than one organiser source") }
        if !organisers.isEmpty && organiserSourceId == nil { found.append("organisers listed without an organiser source") }
        for id in priority where !ids.contains(id) && id != "maintainer" {
            found.append("priority names unknown source \(id)")
        }
        for link in templateLinks ?? [] where !ContestCalendar.isSlug(link.templateId) {
            found.append("template link '\(link.templateId)' is not a slug")
        }
        var listIds = Set<String>()
        for entry in organisers {
            if !Self.isWebUrl(entry.rules) { found.append("\(entry.name): rules '\(entry.rules)' is not http(s)") }
            if ContestNames.normalised(entry.name).isEmpty { found.append("organiser entry without a name") }
            for list in entry.lists ?? [] {
                if !listIds.insert(list.id).inserted { found.append("list \(list.id) listed twice") }
                if !Self.isWebUrl(list.url) { found.append("list \(list.id): url is not http(s)") }
                if list.from != "yaml" && Self.convertFormat(list.from) == nil {
                    found.append("list \(list.id): unknown format '\(list.from)'")
                }
                if list.id.isEmpty || !list.id.allSatisfy({ $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "_") }) {
                    found.append("list id '\(list.id)' is not lower-case letters, digits and _")
                }
            }
        }
        return found
    }

    static func convertFormat(_ text: String) -> String? {
        ["csv", "n1mm", "eq", "tsv"].contains(text.lowercased()) ? text.lowercased() : nil
    }

    static func isWebUrl(_ text: String) -> Bool {
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(), url.host != nil else { return false }
        return scheme == "http" || scheme == "https"
    }
}

public enum CrawlError: Error, Equatable, CustomStringConvertible {
    case config([String])
    case missingFile(String)
    case unknownSource(String)
    case invalidCalendar([String])

    public var description: String {
        switch self {
        case .config(let problems): return "sources.json: " + problems.joined(separator: "; ")
        case .missingFile(let path): return "\(path) not found"
        case .unknownSource(let id): return "source '\(id)' is not in sources.json"
        case .invalidCalendar(let errors): return "the calendar has errors:\n" + errors.joined(separator: "\n")
        }
    }
}
