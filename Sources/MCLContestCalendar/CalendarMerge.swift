import Foundation

/// Unifies entries read from several sources into one event per contest occurrence.
///
/// Two entries are the same occurrence when their intervals overlap and either both name the same contest
/// definition, or neither names a different one and their normalised names are equal (`ContestNames`). Entries naming
/// two different definitions are never merged.
///
/// The merged event takes each single value (name, organiser, dates, rules…) from the most authoritative entry that
/// has it, by the order of `priority` (source ids, most authoritative first; an unknown source comes last). Lists
/// (modes, bands, categories, lists) are united, and every `SourceRef` is kept. Where two entries disagree on the
/// dates, the rules or the definition, a `Conflict` is reported for the human review of the change.
public enum CalendarMerge {

    public struct Conflict: Equatable, Sendable, CustomStringConvertible {
        public var eventId: String
        /// `intervals`, `rules.url`, `rules.version`, `rules.sha256` or `definitionId`.
        public var field: String
        /// Source id → the value that source gives.
        public var values: [String: String]

        public var description: String {
            let listed = values.keys.sorted().map { "\($0)=\(values[$0]!)" }.joined(separator: ", ")
            return "\(eventId): \(field) differs (\(listed))"
        }
    }

    public struct Result: Equatable, Sendable {
        public var events: [ContestEvent]
        public var conflicts: [Conflict]
    }

    public static func merge(_ events: [ContestEvent], priority: [String]) -> Result {
        let rank: (ContestEvent) -> Int = { event in
            event.sources.compactMap { priority.firstIndex(of: $0.source) }.min() ?? priority.count
        }
        // Most authoritative first; the id and the bytes break ties, so the input order never matters.
        let ordered = events.map { $0.canonicalised() }.sorted { lhs, rhs in
            let (left, right) = (rank(lhs), rank(rhs))
            if left != right { return left < right }
            if lhs.id != rhs.id { return lhs.id < rhs.id }
            return Self.fingerprint(lhs) < Self.fingerprint(rhs)
        }
        var clusters: [[ContestEvent]] = []
        for event in ordered {
            if let index = clusters.firstIndex(where: { cluster in cluster.contains { sameOccurrence($0, event) } }) {
                clusters[index].append(event)
            } else {
                clusters.append([event])
            }
        }
        var merged: [ContestEvent] = []
        var conflicts: [Conflict] = []
        for cluster in clusters {
            let (event, found) = combine(cluster)
            merged.append(event)
            conflicts += found
        }
        let calendar = ContestCalendar(sources: [], events: merged).canonicalised()
        let sortedConflicts = conflicts.sorted { ($0.eventId, $0.field) < ($1.eventId, $1.field) }
        return Result(events: calendar.events, conflicts: sortedConflicts)
    }

    /// The test of the merge: the same contest occurrence.
    public static func sameOccurrence(_ lhs: ContestEvent, _ rhs: ContestEvent) -> Bool {
        let overlap = lhs.intervals.contains { left in rhs.intervals.contains { left.overlaps($0) } }
        guard overlap else { return false }
        switch (lhs.definitionId, rhs.definitionId) {
        case let (left?, right?): return left == right
        default:
            let name = ContestNames.normalised(lhs.name)
            return !name.isEmpty && name == ContestNames.normalised(rhs.name)
        }
    }

    static func combine(_ cluster: [ContestEvent]) -> (ContestEvent, [Conflict]) {
        var event = cluster[0]
        func first<T>(_ value: (ContestEvent) -> T?) -> T? { cluster.lazy.compactMap(value).first }
        event.organiser = first(\.organiser)
        event.sponsor = first(\.sponsor)
        event.recurrence = first(\.recurrence)
        event.exchange = first(\.exchange)
        event.multipliers = first(\.multipliers)
        event.rules = first(\.rules)
        event.definitionId = first(\.definitionId)
        event.templateDefinitionId = first(\.templateDefinitionId)
        event.modes = cluster.flatMap(\.modes)
        event.bands = cluster.flatMap(\.bands)
        event.categories = cluster.flatMap(\.categories)
        event.lists = cluster.flatMap(\.lists)
        event.sources = cluster.flatMap(\.sources)
        event = event.canonicalised()

        var conflicts: [Conflict] = []
        func check(_ field: String, _ value: (ContestEvent) -> String?) {
            var values: [String: String] = [:]
            for member in cluster {
                guard let text = value(member) else { continue }
                let label = member.sources.first?.source ?? member.id
                if values[label] == nil { values[label] = text }
            }
            if Set(values.values).count > 1 {
                conflicts.append(Conflict(eventId: event.id, field: field, values: values))
            }
        }
        check("intervals") { member in
            member.intervals.map { UtcStamp.string($0.start) + "/" + UtcStamp.string($0.end) }.joined(separator: " ")
        }
        check("rules.url") { $0.rules?.url }
        check("rules.version") { $0.rules?.version }
        check("rules.sha256") { $0.rules?.sha256 }
        check("definitionId") { $0.definitionId }
        return (event, conflicts)
    }

    static func fingerprint(_ event: ContestEvent) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(event)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }
}
