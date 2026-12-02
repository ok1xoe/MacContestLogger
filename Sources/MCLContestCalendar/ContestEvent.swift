import Foundation

/// A time span in UTC: `start` inclusive, `end` exclusive. In JSON both ends are ISO 8601 strings with a `Z`
/// (`"2026-11-28T00:00:00Z"`), whole seconds, so the encoded form does not depend on the encoder's date strategy.
public struct UtcInterval: Codable, Hashable, Comparable, Sendable {
    public var start: Date
    public var end: Date

    public init(start: Date, end: Date) {
        self.start = start
        self.end = end
    }

    /// Parses two ISO 8601 UTC stamps (`2026-11-28T00:00:00Z`); `nil` when either does not parse.
    public init?(_ start: String, _ end: String) {
        guard let from = UtcStamp.date(start), let to = UtcStamp.date(end) else { return nil }
        self.init(start: from, end: to)
    }

    /// Two intervals share at least one instant (touching ends do not count).
    public func overlaps(_ other: UtcInterval) -> Bool {
        start < other.end && other.start < end
    }

    public var durationMinutes: Int { Int(end.timeIntervalSince(start) / 60) }

    public static func < (lhs: UtcInterval, rhs: UtcInterval) -> Bool {
        lhs.start != rhs.start ? lhs.start < rhs.start : lhs.end < rhs.end
    }

    private enum CodingKeys: String, CodingKey { case start, end }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func stamp(_ key: CodingKeys) throws -> Date {
            let text = try container.decode(String.self, forKey: key)
            guard let date = UtcStamp.date(text) else {
                throw DecodingError.dataCorruptedError(forKey: key, in: container,
                                                       debugDescription: "not an ISO 8601 UTC stamp: \(text)")
            }
            return date
        }
        self.init(start: try stamp(.start), end: try stamp(.end))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(UtcStamp.string(start), forKey: .start)
        try container.encode(UtcStamp.string(end), forKey: .end)
    }
}

/// ISO 8601 stamps in UTC (`yyyy-MM-ddTHH:mm:ssZ`) and calendar days (`yyyy-MM-dd`).
public enum UtcStamp {
    private static let style = Date.ISO8601FormatStyle(timeZone: TimeZone(identifier: "UTC")!)

    public static func string(_ date: Date) -> String { date.formatted(style) }

    /// Only the `Z` form is accepted: the calendar never carries local times.
    public static func date(_ text: String) -> Date? {
        guard text.hasSuffix("Z") else { return nil }
        return try? style.parse(text)
    }

    /// `yyyy-MM-dd` of the date in UTC.
    public static func day(_ date: Date) -> String { String(string(date).prefix(10)) }

    /// A valid `yyyy-MM-dd` calendar day.
    public static func isDay(_ text: String) -> Bool {
        guard text.count == 10 else { return false }
        return date(text + "T00:00:00Z").map { day($0) == text } ?? false
    }
}

/// Days of the week, spelled as in the contest definitions (`startWeekday: SAT`).
public enum CalendarWeekday: String, Codable, CaseIterable, Sendable {
    case MON, TUE, WED, THU, FRI, SAT, SUN
}

/// How a contest repeats, as far as a source says. It is information for people and for the crawler's plausibility
/// check; the calendar always carries the concrete `intervals` of each occurrence.
public struct Recurrence: Codable, Equatable, Sendable {
    public enum Frequency: String, Codable, CaseIterable, Sendable {
        case once, weekly, monthly, annual, irregular
    }

    public var frequency: Frequency
    /// 1…12 for an annual contest.
    public var month: Int?
    public var weekday: CalendarWeekday?
    /// 1…5 = the n-th `weekday` of the month, -1 = the last one.
    public var ordinal: Int?
    /// Counts full weekends only ("the first full weekend of June").
    public var fullWeekend: Bool?
    /// Start in UTC, `HHMM`.
    public var startTime: String?
    public var durationMinutes: Int?
    /// The rule in the source's words ("Last full weekend of November").
    public var text: String?

    public init(frequency: Frequency, month: Int? = nil, weekday: CalendarWeekday? = nil, ordinal: Int? = nil,
                fullWeekend: Bool? = nil, startTime: String? = nil, durationMinutes: Int? = nil, text: String? = nil) {
        self.frequency = frequency
        self.month = month
        self.weekday = weekday
        self.ordinal = ordinal
        self.fullWeekend = fullWeekend
        self.startTime = startTime
        self.durationMinutes = durationMinutes
        self.text = text
    }
}

/// The rules a calendar entry was checked against. `sha256` is the hash of the rules document as fetched, so a
/// change of the rules is noticed even when the organiser does not change a version number.
public struct RulesRef: Codable, Equatable, Sendable {
    public var url: String
    public var version: String?
    public var sha256: String?
    /// The day (`yyyy-MM-dd`) the rules were last read.
    public var checkedOn: String?

    public init(url: String, version: String? = nil, sha256: String? = nil, checkedOn: String? = nil) {
        self.url = url
        self.version = version
        self.sha256 = sha256
        self.checkedOn = checkedOn
    }
}

/// A control list of the contest in the common list format (`docs/contest-lists.md`).
public struct ListRef: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case CODES, MEMBERS }

    public var id: String
    public var kind: Kind
    public var url: String
    public var sha256: String?

    public init(id: String, kind: Kind, url: String, sha256: String? = nil) {
        self.id = id
        self.kind = kind
        self.url = url
        self.sha256 = sha256
    }
}

/// Where an entry came from: the source (an id of `ContestCalendar.sources`), the source's own id of the entry and
/// the page it was read from. Kept through every merge, so each published entry names all of its sources.
public struct SourceRef: Codable, Hashable, Sendable {
    public var source: String
    public var externalId: String?
    public var url: String?
    /// The day (`yyyy-MM-dd`) the entry was read.
    public var retrievedOn: String?

    public init(source: String, externalId: String? = nil, url: String? = nil, retrievedOn: String? = nil) {
        self.source = source
        self.externalId = externalId
        self.url = url
        self.retrievedOn = retrievedOn
    }
}

/// One occurrence of a contest in the calendar (CQ WW DX CW 2026), with what MCL needs to offer it: the dates, the
/// rules, the contest definition it is logged with and the lists it uses.
public struct ContestEvent: Codable, Equatable, Identifiable, Sendable {
    /// A stable slug (`cq-ww-dx-cw-20261128`), see `ContestEvent.makeId`.
    public var id: String
    public var name: String
    /// Who runs the contest (adjudication, results).
    public var organiser: String?
    /// Who sponsors it, when different (a magazine, a society).
    public var sponsor: String?
    /// The operating periods; usually one, several for a contest run in sessions.
    public var intervals: [UtcInterval]
    public var recurrence: Recurrence?
    /// Mode names as in the contest definitions (`CW`, `SSB`, `RTTY`, `FT8`…).
    public var modes: [String]
    /// Band names as in the contest definitions (`160m`, `2m`, `70cm`…).
    public var bands: [String]
    /// Entry categories as the rules name them (`SO-AB-HIGH`, `M/S`…).
    public var categories: [String]
    /// The exchange in a few words ("RST + CQ zone").
    public var exchange: String?
    /// The multipliers in a few words ("CQ zones and DXCC countries per band").
    public var multipliers: String?
    public var rules: RulesRef?
    /// The id of the contest definition in `contest-data/contests/` that logs this contest.
    public var definitionId: String?
    /// For an event without `definitionId`: the id of a generic published definition (`dx-serial`, `vhf-dx`…) of the
    /// type the rules correspond to. The window offers to define the contest from it; it never makes the contest
    /// loggable on its own.
    public var templateDefinitionId: String?
    public var lists: [ListRef]
    public var sources: [SourceRef]

    public init(id: String, name: String, organiser: String? = nil, sponsor: String? = nil,
                intervals: [UtcInterval], recurrence: Recurrence? = nil, modes: [String] = [], bands: [String] = [],
                categories: [String] = [], exchange: String? = nil, multipliers: String? = nil,
                rules: RulesRef? = nil, definitionId: String? = nil, templateDefinitionId: String? = nil,
                lists: [ListRef] = [], sources: [SourceRef]) {
        self.id = id
        self.name = name
        self.organiser = organiser
        self.sponsor = sponsor
        self.intervals = intervals
        self.recurrence = recurrence
        self.modes = modes
        self.bands = bands
        self.categories = categories
        self.exchange = exchange
        self.multipliers = multipliers
        self.rules = rules
        self.definitionId = definitionId
        self.templateDefinitionId = templateDefinitionId
        self.lists = lists
        self.sources = sources
    }

    /// The first instant of the contest (`nil` without intervals).
    public var start: Date? { intervals.min()?.start }

    /// The slug of the normalised name and the UTC day of the start: `cq-ww-dx-cw-20261128`.
    public static func makeId(name: String, start: Date) -> String {
        let slug = ContestNames.normalised(name).replacingOccurrences(of: " ", with: "-")
        let day = UtcStamp.day(start).replacingOccurrences(of: "-", with: "")
        return slug.isEmpty ? day : slug + "-" + day
    }

    /// Sorted, duplicate-free lists, so equal events encode to equal bytes.
    public func canonicalised() -> ContestEvent {
        var copy = self
        copy.intervals = Array(Set(intervals)).sorted()
        copy.modes = Self.sortedUnique(modes.map { $0.uppercased() })
        copy.bands = Self.sortedUnique(bands.map { $0.lowercased() })
        copy.categories = Self.sortedUnique(categories)
        var seenLists = Set<String>()
        copy.lists = lists.filter { seenLists.insert($0.id).inserted }.sorted { $0.id < $1.id }
        copy.sources = Array(Set(sources)).sorted(by: Self.sourceOrder)
        return copy
    }

    static func sortedUnique(_ values: [String]) -> [String] { Array(Set(values)).sorted() }

    static func sourceOrder(_ lhs: SourceRef, _ rhs: SourceRef) -> Bool {
        let left = [lhs.source, lhs.externalId ?? "", lhs.url ?? "", lhs.retrievedOn ?? ""]
        let right = [rhs.source, rhs.externalId ?? "", rhs.url ?? "", rhs.retrievedOn ?? ""]
        return left.lexicographicallyPrecedes(right)
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, organiser, sponsor, intervals, recurrence, modes, bands, categories, exchange, multipliers,
             rules, definitionId, templateDefinitionId, lists, sources
    }

    /// Missing lists read as empty, so a producer may leave them out.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(String.self, forKey: .id),
                  name: try c.decode(String.self, forKey: .name),
                  organiser: try c.decodeIfPresent(String.self, forKey: .organiser),
                  sponsor: try c.decodeIfPresent(String.self, forKey: .sponsor),
                  intervals: try c.decodeIfPresent([UtcInterval].self, forKey: .intervals) ?? [],
                  recurrence: try c.decodeIfPresent(Recurrence.self, forKey: .recurrence),
                  modes: try c.decodeIfPresent([String].self, forKey: .modes) ?? [],
                  bands: try c.decodeIfPresent([String].self, forKey: .bands) ?? [],
                  categories: try c.decodeIfPresent([String].self, forKey: .categories) ?? [],
                  exchange: try c.decodeIfPresent(String.self, forKey: .exchange),
                  multipliers: try c.decodeIfPresent(String.self, forKey: .multipliers),
                  rules: try c.decodeIfPresent(RulesRef.self, forKey: .rules),
                  definitionId: try c.decodeIfPresent(String.self, forKey: .definitionId),
                  templateDefinitionId: try c.decodeIfPresent(String.self, forKey: .templateDefinitionId),
                  lists: try c.decodeIfPresent([ListRef].self, forKey: .lists) ?? [],
                  sources: try c.decodeIfPresent([SourceRef].self, forKey: .sources) ?? [])
    }

    /// Empty lists and absent values are left out; `intervals` and `sources` are always written.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encodeIfPresent(organiser, forKey: .organiser)
        try c.encodeIfPresent(sponsor, forKey: .sponsor)
        try c.encode(intervals, forKey: .intervals)
        try c.encodeIfPresent(recurrence, forKey: .recurrence)
        if !modes.isEmpty { try c.encode(modes, forKey: .modes) }
        if !bands.isEmpty { try c.encode(bands, forKey: .bands) }
        if !categories.isEmpty { try c.encode(categories, forKey: .categories) }
        try c.encodeIfPresent(exchange, forKey: .exchange)
        try c.encodeIfPresent(multipliers, forKey: .multipliers)
        try c.encodeIfPresent(rules, forKey: .rules)
        try c.encodeIfPresent(definitionId, forKey: .definitionId)
        try c.encodeIfPresent(templateDefinitionId, forKey: .templateDefinitionId)
        if !lists.isEmpty { try c.encode(lists, forKey: .lists) }
        try c.encode(sources, forKey: .sources)
    }
}
