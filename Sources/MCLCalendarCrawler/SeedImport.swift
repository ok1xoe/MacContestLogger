import Foundation
import MCLContestCalendar

/// The one-off seed of the calendar from an exported calendar file (`mcl-calendar seed <file>`): an iCalendar file
/// (`.ics`), an RSS feed or an HTML page of contest rows. The format is recognised from the content. Every entry is
/// recorded with the seed's source id, so it keeps its attribution through every later merge.
public enum SeedImport {
    public static let attribution = "Seed calendar"

    public enum Format: String, Sendable { case ics, rss, html }

    public static func detect(_ text: String) -> Format {
        let head = text.prefix(4096).lowercased()
        if head.contains("begin:vcalendar") { return .ics }
        if head.contains("<rss") || head.contains("<rdf:rdf") || head.contains("<channel") { return .rss }
        return .html
    }

    /// Reads `text`; `reference` resolves dates without a year (RSS and HTML exports): the year that puts the date
    /// nearest to the feed's own date (`lastBuildDate`/`pubDate`) or else to `reference`.
    public static func parse(_ text: String, source: String, retrievedOn: String, reference: Date,
                             page: URL? = nil) -> ParsedPage {
        var parsed: ParsedPage
        switch detect(text) {
        case .ics: parsed = parseICS(text, source: source, retrievedOn: retrievedOn)
        case .rss: parsed = parseRSS(text, source: source, retrievedOn: retrievedOn, reference: reference)
        case .html: parsed = parseHTML(text, source: source, retrievedOn: retrievedOn, reference: reference, page: page)
        }
        parsed.events = mergingSameDay(parsed.events)
        return parsed
    }

    /// A contest with several sessions on one UTC day (e.g. a weekly test run twice) is one event with several
    /// intervals, so the ids stay unique.
    static func mergingSameDay(_ events: [ContestEvent]) -> [ContestEvent] {
        var order: [String] = []
        var byId: [String: ContestEvent] = [:]
        for event in events {
            if var existing = byId[event.id] {
                existing.intervals = Array(Set(existing.intervals + event.intervals)).sorted()
                for ref in event.sources where !existing.sources.contains(ref) { existing.sources.append(ref) }
                byId[event.id] = existing
            } else {
                order.append(event.id)
                byId[event.id] = event
            }
        }
        return order.compactMap { byId[$0] }
    }

    // MARK: - iCalendar

    struct Property {
        var name: String
        var parameters: [String: String]
        var value: String
    }

    /// `VEVENT`s with `SUMMARY`, `DTSTART`, `DTEND` or `DURATION`, `UID`, `URL`. Times in UTC (`…Z`), floating times
    /// (read as UTC, as contest calendars give UTC), times with a `TZID`, and all-day dates.
    static func parseICS(_ text: String, source: String, retrievedOn: String) -> ParsedPage {
        var result = ParsedPage()
        var event: [Property]?
        for line in unfold(text) {
            let upper = line.uppercased()
            if upper == "BEGIN:VEVENT" { event = []; continue }
            if upper == "END:VEVENT" {
                if let properties = event { add(properties, to: &result, source: source, retrievedOn: retrievedOn) }
                event = nil
                continue
            }
            if event != nil, let property = property(line) { event?.append(property) }
        }
        return result
    }

    static func add(_ properties: [Property], to result: inout ParsedPage, source: String, retrievedOn: String) {
        func first(_ name: String) -> Property? { properties.first { $0.name == name } }
        let name = first("SUMMARY").map { unescape($0.value) }?.trimmingCharacters(in: .whitespaces) ?? ""
        guard !name.isEmpty else { result.skipped.append("VEVENT without SUMMARY"); return }
        guard let startProperty = first("DTSTART"), let (start, allDay) = icsDate(startProperty) else {
            result.skipped.append("no DTSTART: \(name)")
            return
        }
        var end: Date?
        if let endProperty = first("DTEND") {
            end = icsDate(endProperty)?.0
        } else if let duration = first("DURATION").flatMap({ icsDuration($0.value) }) {
            end = start.addingTimeInterval(duration)
        } else if allDay {
            end = start.addingTimeInterval(86_400)
        }
        guard let end, end > start else { result.skipped.append("no end: \(name)"); return }
        let url = first("URL").flatMap { HTMLText.absolute(unescape($0.value), base: nil) }
        let uid = first("UID").map { unescape($0.value) }
        result.events.append(ContestEvent(
            id: ContestEvent.makeId(name: name, start: start), name: name,
            intervals: [UtcInterval(start: start, end: end)], modes: CalendarText.modes(in: name),
            sources: [SourceRef(source: source, externalId: uid, url: url, retrievedOn: retrievedOn)]))
    }

    /// Joins folded lines (a line starting with a space or tab continues the previous one).
    static func unfold(_ text: String) -> [String] {
        var lines: [String] = []
        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n") {
            if let first = raw.first, first == " " || first == "\t", !lines.isEmpty {
                lines[lines.count - 1] += raw.dropFirst()
            } else if !raw.isEmpty {
                lines.append(raw)
            }
        }
        return lines
    }

    static func property(_ line: String) -> Property? {
        guard let colon = colonOutsideQuotes(line) else { return nil }
        let head = line[..<colon].split(separator: ";").map(String.init)
        guard let name = head.first?.uppercased(), !name.isEmpty else { return nil }
        var parameters: [String: String] = [:]
        for parameter in head.dropFirst() {
            let pair = parameter.split(separator: "=", maxSplits: 1).map(String.init)
            if pair.count == 2 { parameters[pair[0].uppercased()] = pair[1].trimmingCharacters(in: ["\""]) }
        }
        return Property(name: name, parameters: parameters, value: String(line[line.index(after: colon)...]))
    }

    static func colonOutsideQuotes(_ line: String) -> String.Index? {
        var quoted = false
        for index in line.indices {
            if line[index] == "\"" { quoted.toggle() } else if line[index] == ":" && !quoted { return index }
        }
        return nil
    }

    static func unescape(_ value: String) -> String {
        var out = ""
        var escaped = false
        for char in value {
            if escaped {
                out.append(char == "n" || char == "N" ? "\n" : char)
                escaped = false
            } else if char == "\\" {
                escaped = true
            } else {
                out.append(char)
            }
        }
        return out
    }

    /// (instant, all day).
    static func icsDate(_ property: Property) -> (Date, Bool)? {
        let value = property.value.trimmingCharacters(in: .whitespaces)
        let digits = value.filter(\.isNumber)
        guard digits.count >= 8, let year = Int(digits.prefix(4)), let month = Int(digits.dropFirst(4).prefix(2)),
              let day = Int(digits.dropFirst(6).prefix(2)) else { return nil }
        if property.parameters["VALUE"]?.uppercased() == "DATE" || digits.count == 8 {
            return CalendarText.date(year, month, day).map { ($0, true) }
        }
        guard digits.count >= 12, let hour = Int(digits.dropFirst(8).prefix(2)),
              let minute = Int(digits.dropFirst(10).prefix(2)),
              var date = CalendarText.date(year, month, day, hour, minute) else { return nil }
        if !value.hasSuffix("Z"), let zone = property.parameters["TZID"].flatMap(TimeZone.init(identifier:)) {
            date = date.addingTimeInterval(-TimeInterval(zone.secondsFromGMT(for: date)))
        }
        return (date, false)
    }

    /// `PT48H`, `P2D`, `P1DT12H30M`, `PT90M`.
    static func icsDuration(_ text: String) -> TimeInterval? {
        guard let groups = HTMLText.firstMatch("^P(?:(\\d+)W)?(?:(\\d+)D)?(?:T(?:(\\d+)H)?(?:(\\d+)M)?(?:(\\d+)S)?)?$",
                                               in: text.trimmingCharacters(in: .whitespaces).uppercased()) else {
            return nil
        }
        let values = groups.dropFirst().map { $0.flatMap(Int.init) ?? 0 }
        let seconds = values[0] * 604_800 + values[1] * 86_400 + values[2] * 3600 + values[3] * 60 + values[4]
        return seconds > 0 ? TimeInterval(seconds) : nil
    }

    // MARK: - RSS and HTML

    /// `<item>`s: the title names the contest, the description holds the times as the calendar writes them
    /// (`0000Z, Nov 28 to 2400Z, Nov 29`, `1900Z-2030Z, Dec 2 and 1900Z-2030Z, Dec 9`), the link and guid identify
    /// the entry.
    static func parseRSS(_ text: String, source: String, retrievedOn: String, reference: Date) -> ParsedPage {
        var result = ParsedPage()
        let feedDate = ["lastBuildDate", "pubDate", "dc:date"].lazy.compactMap { tag in
            element(tag, in: text).flatMap(rfc822)
        }.first ?? reference
        for groups in HTMLText.matches("(?is)<item\\b[^>]*>(.*?)</item\\s*>", in: text) {
            let item = groups[1] ?? ""
            let name = element("title", in: item).map(HTMLText.inline) ?? ""
            guard !name.isEmpty else { result.skipped.append("item without title"); continue }
            let description = element("description", in: item).map(HTMLText.inline) ?? ""
            let intervals = calendarTimes(description, reference: feedDate)
            guard !intervals.isEmpty else { result.skipped.append("no times '\(description)': \(name)"); continue }
            let link = element("link", in: item).flatMap { HTMLText.absolute(HTMLText.inline($0), base: nil) }
            let guid = element("guid", in: item).map(HTMLText.inline)
            result.events.append(event(name: name, intervals: intervals, url: link, externalId: guid ?? link,
                                       source: source, retrievedOn: retrievedOn))
        }
        return result
    }

    /// Table rows with a link naming the contest and a cell with its times in the calendar's form.
    static func parseHTML(_ text: String, source: String, retrievedOn: String, reference: Date,
                          page: URL?) -> ParsedPage {
        var result = ParsedPage()
        for cells in HTMLText.rows(text) {
            let rowText = cells.map(\.text).joined(separator: " | ")
            // The calendar's rows start with a "+" details link; the contest name is the rest of that cell.
            guard let link = cells.lazy.flatMap(\.links).first(where: { !$0.text.isEmpty && $0.text != "+" })
                    ?? cells.lazy.flatMap(\.links).first(where: { !$0.text.isEmpty }) else { continue }
            let cellName = cells.first.map { $0.text.trimmingCharacters(in: CharacterSet(charactersIn: "+ \u{00A0}\t\n")) } ?? ""
            let name = link.text == "+" ? cellName : link.text
            guard !name.isEmpty else { continue }
            let intervals = calendarTimes(rowText, reference: reference)
            guard !intervals.isEmpty else {
                if !cells.allSatisfy(\.isHeader) { result.skipped.append("no times: \(rowText)") }
                continue
            }
            let url = HTMLText.absolute(link.href, base: page)
            result.events.append(event(name: name, intervals: intervals, url: url, externalId: url,
                                       source: source, retrievedOn: retrievedOn))
        }
        return result
    }

    static func event(name: String, intervals: [UtcInterval], url: String?, externalId: String?, source: String,
                      retrievedOn: String) -> ContestEvent {
        ContestEvent(id: ContestEvent.makeId(name: name, start: intervals[0].start), name: name,
                     intervals: intervals, modes: CalendarText.modes(in: name),
                     sources: [SourceRef(source: source, externalId: externalId, url: url, retrievedOn: retrievedOn)])
    }

    static func element(_ tag: String, in text: String) -> String? {
        guard let body = HTMLText.firstMatch("(?is)<\(tag)\\b[^>]*>(.*?)</\(tag)\\s*>", in: text)?[1] else { return nil }
        if let cdata = HTMLText.firstMatch("(?s)^\\s*<!\\[CDATA\\[(.*)\\]\\]>\\s*$", in: body)?[1] { return cdata }
        return HTMLText.decodeEntities(body)
    }

    static func rfc822(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in ["EEE, dd MMM yyyy HH:mm:ss Z", "EEE, d MMM yyyy HH:mm:ss Z", "dd MMM yyyy HH:mm:ss Z",
                       "yyyy-MM-dd'T'HH:mm:ssZ"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text.trimmingCharacters(in: .whitespacesAndNewlines)) { return date }
        }
        return nil
    }

    /// The calendar's time text: `0000Z, Nov 28 to 2400Z, Nov 29` and `1900Z-2030Z, Dec 2`, several joined by
    /// `and`; the year is the one nearest to `reference`.
    static func calendarTimes(_ text: String, reference: Date) -> [UtcInterval] {
        var spans: [UtcInterval] = []
        var rest = text
        let across = "(\\d{4})Z,?\\s*([A-Za-z]{3})[a-z]*\\.?\\s+(\\d{1,2})\\s*(?:to|-|–)\\s*(\\d{4})Z,?\\s*([A-Za-z]{3})[a-z]*\\.?\\s+(\\d{1,2})"
        for groups in HTMLText.matches(across, in: rest) {
            guard let start = instant(groups[1], groups[2], groups[3], reference: reference),
                  var end = instant(groups[4], groups[5], groups[6], reference: start) else { continue }
            if end <= start { end = CalendarText.utc.date(byAdding: .year, value: 1, to: end) ?? end }
            spans.append(UtcInterval(start: start, end: end))
        }
        rest = HTMLText.replace(across, in: rest, with: " ")
        let sameDay = "(\\d{4})Z?\\s*-\\s*(\\d{4})Z,?\\s*(?:[A-Za-z]+\\s*\\(\\s*)?([A-Za-z]{3})[a-z]*\\.?\\s+(\\d{1,2})"
        for groups in HTMLText.matches(sameDay, in: rest) {
            guard let start = instant(groups[1], groups[3], groups[4], reference: reference),
                  var end = instant(groups[2], groups[3], groups[4], reference: start) else { continue }
            if end <= start { end = end.addingTimeInterval(86_400) }
            spans.append(UtcInterval(start: start, end: end))
        }
        let unique = Array(Set(spans)).sorted()
        // Overlapping sessions would be refused by validation; keep the first of each overlap.
        var kept: [UtcInterval] = []
        for span in unique where !(kept.last.map { $0.overlaps(span) } ?? false) { kept.append(span) }
        return kept
    }

    static func instant(_ time: String?, _ monthText: String?, _ dayText: String?, reference: Date) -> Date? {
        guard let time, let (hour, minute) = CalendarText.clock(time), let monthText,
              let month = CalendarText.month(monthText), let day = dayText.flatMap(Int.init),
              let year = CalendarText.nearestYear(month: month, day: day, reference: reference) else { return nil }
        return CalendarText.date(year, month, day, hour, minute)
    }
}
