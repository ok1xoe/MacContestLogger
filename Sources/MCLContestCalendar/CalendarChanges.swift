import Foundation

/// What changed between two calendars: the summary of a crawl for the review of its pull request, and the input of
/// the change alerts in MCL (a contest's dates or rules changed).
public struct CalendarChanges: Equatable, Sendable {
    public struct Change: Equatable, Sendable {
        public var id: String
        /// Changed fields, sorted (`bands`, `intervals`, `rules`…).
        public var fields: [String]
    }

    public var added: [String]
    public var removed: [String]
    public var changed: [Change]

    public var isEmpty: Bool { added.isEmpty && removed.isEmpty && changed.isEmpty }

    /// Events whose rules (url, version or hash) changed: these need a look at the contest definition.
    public var rulesChanged: [String] { changed.filter { $0.fields.contains("rules") }.map(\.id) }

    /// Events matched by id; both calendars are canonicalised first, so order alone is never a change.
    public static func between(_ old: ContestCalendar, _ new: ContestCalendar) -> CalendarChanges {
        let before = Dictionary(old.canonicalised().events.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let after = Dictionary(new.canonicalised().events.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let added = after.keys.filter { before[$0] == nil }.sorted()
        let removed = before.keys.filter { after[$0] == nil }.sorted()
        var changed: [Change] = []
        for id in after.keys.sorted() {
            guard let old = before[id], let new = after[id], old != new else { continue }
            changed.append(Change(id: id, fields: fields(old, new)))
        }
        return CalendarChanges(added: added, removed: removed, changed: changed)
    }

    static func fields(_ old: ContestEvent, _ new: ContestEvent) -> [String] {
        var fields: [String] = []
        func compare<T: Equatable>(_ name: String, _ value: (ContestEvent) -> T) {
            if value(old) != value(new) { fields.append(name) }
        }
        compare("name") { $0.name }
        compare("organiser") { $0.organiser }
        compare("sponsor") { $0.sponsor }
        compare("intervals") { $0.intervals }
        compare("recurrence") { $0.recurrence }
        compare("modes") { $0.modes }
        compare("bands") { $0.bands }
        compare("categories") { $0.categories }
        compare("exchange") { $0.exchange }
        compare("multipliers") { $0.multipliers }
        compare("rules") { $0.rules }
        compare("definitionId") { $0.definitionId }
        compare("templateDefinitionId") { $0.templateDefinitionId }
        compare("lists") { $0.lists }
        compare("sources") { $0.sources }
        return fields.sorted()
    }
}
