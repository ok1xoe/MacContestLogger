import Foundation

/// Dates and times as calendar tables write them: `28-29.11.2026`, `28.11-29.11`, `28 ноября 2026`,
/// `5, 12, 19` (sessions), `2026-11-28`; times `00:00-24:00`, `1200-1600 UTC`, `12.00 - 13.59 МСК`.
enum DayRanges {

    struct Day: Equatable, Sendable {
        var year: Int?
        var month: Int?
        var day: Int
    }

    struct Times: Equatable, Sendable {
        var start: (Int, Int)
        var end: (Int, Int)?
        /// Moscow time (`МСК`, `MSK`): three hours ahead of UTC.
        var moscow: Bool

        static func == (lhs: Times, rhs: Times) -> Bool {
            lhs.start == rhs.start && lhs.end?.0 == rhs.end?.0 && lhs.end?.1 == rhs.end?.1 && lhs.moscow == rhs.moscow
        }
    }

    /// The day ranges in a date text (first and last day of each; one range per session); `month` and `year` fill
    /// what the text leaves out, then the year nearest to `reference`.
    static func parse(_ raw: String, month context: Int? = nil, year yearContext: Int? = nil,
                      reference: Date) -> [(Date, Date)] {
        var text = normalise(raw)
        if let iso = isoRanges(text) { return iso }
        text = HTMLText.replace("\\d{1,2}:\\d{2}", in: text, with: " ")
        let parts = text.components(separatedBy: ",").flatMap { $0.components(separatedBy: ";") }
            .flatMap { $0.components(separatedBy: " и ") }.flatMap { $0.components(separatedBy: " and ") }
        var groups: [[Day]] = parts.map(points).filter { !$0.isEmpty }
        guard !groups.isEmpty else { return [] }
        // A month or year written once applies to the days before it (`28-29.11.2026`) …
        var month: Int?
        var year: Int?
        for g in groups.indices.reversed() {
            for p in groups[g].indices.reversed() {
                if let known = groups[g][p].month { month = known } else { groups[g][p].month = month }
                if let known = groups[g][p].year { year = known } else { groups[g][p].year = year }
            }
        }
        // … and the month of a section heading to days without one.
        var ranges: [(Date, Date)] = []
        for group in groups {
            let resolved = group.compactMap { point -> Date? in
                guard let month = point.month ?? context else { return nil }
                guard let year = point.year ?? yearContext
                        ?? CalendarText.nearestYear(month: month, day: point.day, reference: reference) else { return nil }
                return CalendarText.date(year, month, point.day)
            }
            guard resolved.count == group.count, let first = resolved.first, let last = resolved.last else { continue }
            // `30.12-2.01` without a year on the second day: the range crosses the new year.
            var end = last
            if end < first, group.last?.year == nil || group.first?.year == nil {
                end = CalendarText.utc.date(byAdding: .year, value: 1, to: end) ?? end
            }
            guard end >= first, end.timeIntervalSince(first) < 40 * 86_400 else { continue }
            ranges.append((first, end))
        }
        return ranges
    }

    static func normalise(_ text: String) -> String {
        var lower = " " + text.lowercased() + " "
        for dash in ["–", "—", "−", "‒"] { lower = lower.replacingOccurrences(of: dash, with: "-") }
        for word in [" по ", " to ", " до ", " until "] { lower = lower.replacingOccurrences(of: word, with: " - ") }
        lower = lower.replacingOccurrences(of: " с ", with: " ").replacingOccurrences(of: " from ", with: " ")
        return lower.replacingOccurrences(of: "\u{00A0}", with: " ")
    }

    static func isoRanges(_ text: String) -> [(Date, Date)]? {
        let found = HTMLText.matches("(\\d{4})-(\\d{1,2})-(\\d{1,2})", in: text).compactMap { groups -> Date? in
            guard let y = groups[1].flatMap(Int.init), let m = groups[2].flatMap(Int.init),
                  let d = groups[3].flatMap(Int.init) else { return nil }
            return CalendarText.date(y, m, d)
        }
        guard let first = found.first, let last = found.last, last >= first else { return nil }
        return [(first, last)]
    }

    /// The day points of one part, in order.
    static func points(_ part: String) -> [Day] {
        let pattern = "(?<![\\d.])(\\d{1,2})(?:\\.(\\d{1,2})(?:\\.(\\d{4}|\\d{2}))?)?(?!\\d)\\.?"
            + "(?:\\s*([a-zа-яё]{3,})\\.?)?(?:\\s*(\\d{4})(?!\\d))?"
        return HTMLText.matches(pattern, in: part).compactMap { groups in
            guard let day = groups[1].flatMap(Int.init), (1...31).contains(day) else { return nil }
            var point = Day(year: nil, month: nil, day: day)
            if let month = groups[2].flatMap(Int.init) {
                guard (1...12).contains(month) else { return nil }
                point.month = month
                if let year = groups[3].flatMap(Int.init) { point.year = year < 100 ? 2000 + year : year }
            } else if let word = groups[4], let month = CalendarText.month(word) {
                point.month = month
            }
            if point.year == nil, point.month != nil, let year = groups[5].flatMap(Int.init) { point.year = year }
            return point
        }
    }

    /// The operating time in a text (`00:00-24:00 UTC`, `1200-1559Z`, `12.00 - 13.59 МСК`, `с 06:00`).
    static func times(_ raw: String) -> Times? {
        let text = normalise(raw)
        let moscow = text.contains("мск") || text.contains("msk")
        let range = "(?<![\\d.])(\\d{1,2}[:.]\\d{2}|\\d{4})\\s*(?:utc|z|мск|msk)?\\s*-\\s*(\\d{1,2}[:.]\\d{2}|\\d{4})(?![\\d.])"
        if let groups = HTMLText.firstMatch(range, in: text), let start = groups[1].flatMap(CalendarText.clock),
           let end = groups[2].flatMap(CalendarText.clock) {
            return Times(start: start, end: end, moscow: moscow)
        }
        if let groups = HTMLText.firstMatch("(?<![\\d.])(\\d{1,2}:\\d{2})(?![\\d.])", in: text),
           let start = groups[1].flatMap(CalendarText.clock) {
            return Times(start: start, end: nil, moscow: moscow)
        }
        return nil
    }

    /// The UTC operating periods of the day ranges at `times` (whole days without a time).
    static func intervals(_ days: [(Date, Date)], _ times: Times?) -> [(Date, Date)] {
        days.compactMap { first, last in
            var start: Date
            var end: Date
            if let times {
                start = first.addingTimeInterval(TimeInterval(times.start.0 * 3600 + times.start.1 * 60))
                if let close = times.end {
                    end = last.addingTimeInterval(TimeInterval(close.0 * 3600 + close.1 * 60))
                    if end <= start { end = end.addingTimeInterval(86_400) }
                } else {
                    end = last.addingTimeInterval(86_400)
                }
                if times.moscow {
                    start = start.addingTimeInterval(-3 * 3600)
                    end = end.addingTimeInterval(-3 * 3600)
                }
            } else {
                start = first
                end = last.addingTimeInterval(86_400)
            }
            return end > start ? (start, end) : nil
        }
    }
}
