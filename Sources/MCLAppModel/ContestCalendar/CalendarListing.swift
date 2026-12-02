import Foundation
import MCLContestCalendar

/// The filters of the calendar window: band, mode, text and how many days ahead.
public struct CalendarFilter: Equatable, Sendable {
    /// The choices of „Příštích N dní"; `0` = everything ahead.
    public static let dayChoices: [Int] = [7, 30, 90, 365, 0]

    /// A band name as in the definitions (`20m`); `nil` = every band.
    public var band: String?
    /// A mode name (`CW`); `nil` = every mode.
    public var mode: String?
    /// Matches the name, organiser, sponsor, id and definition id (case and diacritics ignored).
    public var search: String
    /// Events starting within this many days from now; `0` = no limit.
    public var days: Int

    public init(band: String? = nil, mode: String? = nil, search: String = "", days: Int = 30) {
        self.band = band
        self.mode = mode
        self.search = search
        self.days = days
    }
}

/// A change of a followed contest found by a refresh: its dates or its rules (url, version or hash) changed.
public struct CalendarAlert: Equatable, Identifiable, Sendable {
    public var id: String { eventId }
    public let eventId: String
    public let name: String
    public let definitionId: String
    public let datesChanged: Bool
    public let rulesChanged: Bool

    public init(eventId: String, name: String, definitionId: String, datesChanged: Bool, rulesChanged: Bool) {
        self.eventId = eventId
        self.name = name
        self.definitionId = definitionId
        self.datesChanged = datesChanged
        self.rulesChanged = rulesChanged
    }
}

/// The pure part of the calendar window: the listing, the filter options, the alerts and the date texts.
public enum CalendarListing {

    /// The events not over yet at `now` that pass `filter`, by UTC start (then id).
    public static func events(_ calendar: ContestCalendar?, filter: CalendarFilter, now: Date) -> [ContestEvent] {
        guard let calendar else { return [] }
        let horizon: Date? = filter.days > 0 ? now.addingTimeInterval(Double(filter.days) * 86_400) : nil
        let needle: String = fold(filter.search.trimmingCharacters(in: .whitespacesAndNewlines))
        let band: String? = filter.band?.lowercased()
        let mode: String? = filter.mode?.uppercased()
        return calendar.events.filter { event in
            guard let start = event.start, let end = event.intervals.map(\.end).max(), end > now else { return false }
            if let horizon, start > horizon { return false }
            if let band, !event.bands.contains(where: { $0.lowercased() == band }) { return false }
            if let mode, !event.modes.contains(where: { $0.uppercased() == mode }) { return false }
            if !needle.isEmpty {
                let haystack: [String] = [event.name, event.organiser ?? "", event.sponsor ?? "", event.id,
                                          event.definitionId ?? ""]
                guard haystack.contains(where: { fold($0).contains(needle) }) else { return false }
            }
            return true
        }.sorted(by: order)
    }

    /// By start, then id (events without dates last).
    static func order(_ lhs: ContestEvent, _ rhs: ContestEvent) -> Bool {
        switch (lhs.start, rhs.start) {
        case let (left?, right?) where left != right: return left < right
        case (nil, _?): return false
        case (_?, nil): return true
        default: return lhs.id < rhs.id
        }
    }

    /// Lower case without diacritics.
    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    /// The bands of the calendar's events, longest wavelength first (`160m` … `10m`, `6m`, `2m`, `70cm`).
    public static func bands(_ calendar: ContestCalendar?) -> [String] {
        let names: Set<String> = Set((calendar?.events ?? []).flatMap { $0.bands.map { $0.lowercased() } })
        return names.sorted { lhs, rhs in
            let left: Double = metres(lhs) ?? 0
            let right: Double = metres(rhs) ?? 0
            return left != right ? left > right : lhs < rhs
        }
    }

    /// The modes of the calendar's events, sorted.
    public static func modes(_ calendar: ContestCalendar?) -> [String] {
        Set((calendar?.events ?? []).flatMap { $0.modes.map { $0.uppercased() } }).sorted()
    }

    /// `160m` → 160, `70cm` → 0.7, `3mm` → 0.003; `nil` for anything else.
    static func metres(_ band: String) -> Double? {
        let text: String = band.lowercased()
        for (suffix, scale) in [("mm", 0.001), ("cm", 0.01), ("m", 1.0)] where text.hasSuffix(suffix) {
            return Double(text.dropLast(suffix.count)).map { $0 * scale }
        }
        return nil
    }

    /// The attribution labels of the sources an event came from, in the event's order, each once. A source the
    /// calendar does not list is shown by its id.
    public static func attributions(_ event: ContestEvent, in calendar: ContestCalendar?) -> [String] {
        var seen: Set<String> = []
        var out: [String] = []
        for ref in event.sources {
            let label: String = calendar?.sources.first { $0.id == ref.source }?.attribution ?? ref.source
            if !label.isEmpty, seen.insert(label).inserted {
                out.append(label)
            }
        }
        return out
    }

    /// The rules page of an event (http or https only).
    public static func rulesUrl(_ event: ContestEvent) -> URL? {
        guard let text = event.rules?.url, let url = URL(string: text),
              let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else { return nil }
        return url
    }

    /// The alerts of a refresh: the changed events whose dates or rules changed, whose definition is followed (the
    /// open contest or a contest in the log) and which are not over yet.
    public static func alerts(_ changes: CalendarChanges, new: ContestCalendar, followed: Set<String>,
                              now: Date) -> [CalendarAlert] {
        let events: [String: ContestEvent] = Dictionary(new.events.map { ($0.id, $0) },
                                                        uniquingKeysWith: { first, _ in first })
        return changes.changed.compactMap { change in
            let dates: Bool = change.fields.contains("intervals")
            let rules: Bool = change.fields.contains("rules")
            guard dates || rules, let event = events[change.id], let definition = event.definitionId,
                  followed.contains(definition) else { return nil }
            if let end = event.intervals.map(\.end).max(), end <= now { return nil }
            return CalendarAlert(eventId: event.id, name: event.name, definitionId: definition,
                                 datesChanged: dates, rulesChanged: rules)
        }
    }

    /// `yyyy-MM-dd HH:mm` in `timeZone`.
    public static func text(_ date: Date, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }

    /// The operating periods as `start – end`, one per interval, in `timeZone`.
    public static func periods(_ event: ContestEvent, timeZone: TimeZone) -> [String] {
        event.intervals.sorted().map { text($0.start, timeZone: timeZone) + " – " + text($0.end, timeZone: timeZone) }
    }

    /// The UTC form the new-contest window uses (`yyyy-MM-dd HH:mm`).
    public static func formStamp(_ date: Date) -> String {
        text(date, timeZone: TimeZone(identifier: "UTC") ?? .gmt)
    }
}
