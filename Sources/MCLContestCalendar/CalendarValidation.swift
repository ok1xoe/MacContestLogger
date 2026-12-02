import Foundation

/// One finding of `ContestCalendar.problems()`. An error keeps the calendar from being published; a warning goes
/// into the review of the change.
public struct CalendarProblem: Equatable, Sendable, CustomStringConvertible {
    public enum Severity: String, Sendable { case error, warning }

    public enum Code: String, Sendable {
        case unsupportedSchemaVersion, badGeneratedAt
        case badSourceId, duplicateSourceId, emptySourceName, badSourceUrl, emptySourceTerms, emptyAttribution
        case badEventId, duplicateEventId, emptyName, noIntervals, emptyInterval, longInterval, overlappingIntervals
        case badRecurrence, unknownMode, unknownBand, badRulesUrl, badHash, badDay, badDefinitionId
        case badListId, badListUrl, duplicateList, noSources, unknownSource, badSourceRefUrl
    }

    public var severity: Severity
    public var code: Code
    /// The event or source the finding is about (`nil` for the calendar itself).
    public var subject: String?
    public var message: String

    public var description: String {
        "\(severity.rawValue): \(subject.map { $0 + ": " } ?? "")\(message) [\(code.rawValue)]"
    }
}

extension ContestCalendar {

    /// Mode names of the contest definitions (`modes:` in `contest-data/contests/`), plus a few calendars use.
    public static let knownModes: Set<String> = [
        "AM", "CW", "DIGITAL", "FM", "FT4", "FT8", "JT65", "PSK", "Q65", "RTTY", "SSB", "SSTV",
    ]

    /// Band names of the contest definitions, from 2200 m to 1 mm.
    public static let knownBands: Set<String> = [
        "2200m", "630m", "160m", "80m", "60m", "40m", "30m", "20m", "17m", "15m", "12m", "10m", "6m", "4m", "2m",
        "1.25m", "70cm", "33cm", "23cm", "13cm", "9cm", "6cm", "3cm", "1.25cm", "6mm", "4mm", "2.5mm", "2mm", "1mm",
    ]

    /// An interval longer than this is suspicious (a misread end date); the longest contests run for a week or two.
    public static let longIntervalMinutes = 16 * 24 * 60

    /// Everything wrong with the calendar, in a stable order (calendar, sources, then events as listed).
    public func problems() -> [CalendarProblem] {
        var found: [CalendarProblem] = []
        func add(_ severity: CalendarProblem.Severity, _ code: CalendarProblem.Code, _ subject: String?,
                 _ message: String) {
            found.append(CalendarProblem(severity: severity, code: code, subject: subject, message: message))
        }

        if schemaVersion != Self.schemaVersion {
            add(.error, .unsupportedSchemaVersion, nil,
                "schemaVersion \(schemaVersion), this build writes \(Self.schemaVersion)")
        }
        if let generatedAt, UtcStamp.date(generatedAt) == nil {
            add(.error, .badGeneratedAt, nil, "generatedAt '\(generatedAt)' is not a UTC stamp")
        }

        var sourceIds = Set<String>()
        for source in sources {
            if !Self.isSlug(source.id) { add(.error, .badSourceId, source.id, "source id is not a slug") }
            if !sourceIds.insert(source.id).inserted {
                add(.error, .duplicateSourceId, source.id, "source listed twice")
            }
            if source.name.trimmed.isEmpty { add(.error, .emptySourceName, source.id, "source has no name") }
            if !Self.isWebUrl(source.url) { add(.error, .badSourceUrl, source.id, "source url is not http(s)") }
            if source.terms.trimmed.isEmpty {
                add(.error, .emptySourceTerms, source.id, "source has no description (terms)")
            }
            if source.attribution.trimmed.isEmpty {
                add(.error, .emptyAttribution, source.id, "source has no attribution label")
            }
        }

        var eventIds = Set<String>()
        for event in events {
            let id = event.id
            if !Self.isSlug(id) { add(.error, .badEventId, id, "event id is not a slug") }
            if !eventIds.insert(id).inserted { add(.error, .duplicateEventId, id, "event listed twice") }
            if event.name.trimmed.isEmpty { add(.error, .emptyName, id, "event has no name") }

            if event.intervals.isEmpty { add(.error, .noIntervals, id, "event has no dates") }
            let sorted = event.intervals.sorted()
            for interval in sorted {
                if interval.end <= interval.start {
                    add(.error, .emptyInterval, id, "interval ends before it starts: \(UtcStamp.string(interval.start))")
                } else if interval.durationMinutes > Self.longIntervalMinutes {
                    add(.warning, .longInterval, id, "interval longer than 16 days: \(UtcStamp.string(interval.start))")
                }
            }
            for (left, right) in zip(sorted, sorted.dropFirst()) where left.overlaps(right) {
                add(.error, .overlappingIntervals, id, "intervals overlap at \(UtcStamp.string(right.start))")
            }

            if let recurrence = event.recurrence {
                for issue in Self.recurrenceIssues(recurrence) { add(.error, .badRecurrence, id, issue) }
            }
            for mode in event.modes where !Self.knownModes.contains(mode.uppercased()) {
                add(.warning, .unknownMode, id, "unknown mode '\(mode)'")
            }
            for band in event.bands where !Self.knownBands.contains(band.lowercased()) {
                add(.warning, .unknownBand, id, "unknown band '\(band)'")
            }

            if let rules = event.rules {
                if !Self.isWebUrl(rules.url) { add(.error, .badRulesUrl, id, "rules url is not http(s)") }
                if let hash = rules.sha256, !Self.isSha256(hash) {
                    add(.error, .badHash, id, "rules sha256 is not 64 lower-case hex digits")
                }
                if let day = rules.checkedOn, !UtcStamp.isDay(day) {
                    add(.error, .badDay, id, "rules checkedOn '\(day)' is not yyyy-MM-dd")
                }
            }
            if let definition = event.definitionId, !Self.isSlug(definition) {
                add(.error, .badDefinitionId, id, "definitionId '\(definition)' is not a slug")
            }
            if let template = event.templateDefinitionId, !Self.isSlug(template) {
                add(.error, .badDefinitionId, id, "templateDefinitionId '\(template)' is not a slug")
            }

            var listIds = Set<String>()
            for list in event.lists {
                if !Self.isListId(list.id) { add(.error, .badListId, id, "list id '\(list.id)' is not valid") }
                if !listIds.insert(list.id).inserted { add(.error, .duplicateList, id, "list '\(list.id)' twice") }
                if !Self.isWebUrl(list.url) { add(.error, .badListUrl, id, "list '\(list.id)' url is not http(s)") }
                if let hash = list.sha256, !Self.isSha256(hash) {
                    add(.error, .badHash, id, "list '\(list.id)' sha256 is not 64 lower-case hex digits")
                }
            }

            if event.sources.isEmpty { add(.error, .noSources, id, "event names no source") }
            for ref in event.sources {
                if !sourceIds.contains(ref.source) {
                    add(.error, .unknownSource, id, "source '\(ref.source)' is not in the calendar's sources")
                }
                if let url = ref.url, !Self.isWebUrl(url) {
                    add(.error, .badSourceRefUrl, id, "source '\(ref.source)' url is not http(s)")
                }
                if let day = ref.retrievedOn, !UtcStamp.isDay(day) {
                    add(.error, .badDay, id, "source '\(ref.source)' retrievedOn '\(day)' is not yyyy-MM-dd")
                }
            }
        }
        return found
    }

    /// No errors (warnings allowed).
    public var isPublishable: Bool { !problems().contains { $0.severity == .error } }

    static func recurrenceIssues(_ recurrence: Recurrence) -> [String] {
        var issues: [String] = []
        if let month = recurrence.month, !(1...12).contains(month) { issues.append("recurrence month \(month)") }
        if let ordinal = recurrence.ordinal, ordinal != -1, !(1...5).contains(ordinal) {
            issues.append("recurrence ordinal \(ordinal) (1…5 or -1)")
        }
        if let time = recurrence.startTime, !isHhmm(time) { issues.append("recurrence startTime '\(time)' is not HHMM") }
        if let minutes = recurrence.durationMinutes, minutes <= 0 { issues.append("recurrence duration \(minutes)") }
        return issues
    }

    /// Lower-case letters and digits in groups joined by single hyphens (`cq-ww-dx-cw-20261128`).
    public static func isSlug(_ text: String) -> Bool {
        !text.isEmpty && text.split(separator: "-", omittingEmptySubsequences: false).allSatisfy { part in
            !part.isEmpty && part.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber) }
        }
    }

    /// The list ids of the common list format: lower-case letters, digits, `_` and `-` (`ok_om_districts`).
    static func isListId(_ text: String) -> Bool {
        !text.isEmpty && text.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "_" || $0 == "-") }
    }

    static func isWebUrl(_ text: String) -> Bool {
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(), let host = url.host,
              !host.isEmpty else { return false }
        return scheme == "https" || scheme == "http"
    }

    static func isSha256(_ text: String) -> Bool {
        text.count == 64 && text.allSatisfy { $0.isASCII && ($0.isNumber || ("a"..."f").contains($0)) }
    }

    static func isHhmm(_ text: String) -> Bool {
        guard text.count == 4, text.allSatisfy({ $0.isASCII && $0.isNumber }), let value = Int(text) else {
            return false
        }
        return value / 100 < 24 && value % 100 < 60
    }
}

extension String {
    fileprivate var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
