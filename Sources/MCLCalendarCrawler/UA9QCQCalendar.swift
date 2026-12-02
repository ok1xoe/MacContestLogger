import Foundation
import MCLContestCalendar

/// What an adapter read from one page: the entries and the rows it could not use (with the reason), for the log.
public struct ParsedPage: Equatable, Sendable {
    public var events: [ContestEvent]
    public var skipped: [String]

    public init(events: [ContestEvent] = [], skipped: [String] = []) {
        self.events = events
        self.skipped = skipped
    }
}

/// The adapter of the UA9QCQ contest calendar (ua9qcq.com): Russian and regional contests in an HTML table, one row
/// per contest, often grouped under month headings.
///
/// The page layout is read loosely, so a changed layout degrades to fewer rows instead of wrong data:
///
/// - the header row names the columns (`Дата`/`Date`, `Время`/`Time`, `Название`/`Соревнование`/`Contest`,
///   `Диапазоны`/`Bands`, `Вид`/`Mode`, `Положение`/`Rules`, `Организатор`); without one, the date column is the
///   first cell that reads as a date and the name is the first other cell with words;
/// - a row with a single month name (`Ноябрь 2026`) sets the month and year for the rows below it;
/// - dates in any of the usual forms (`28-29.11.2026`, `28.11-29.11`, `28 ноября`, `5, 12, 19`), times
///   (`00:00-24:00`, `1200-1600 UTC`, `МСК` converted to UTC); without a time a contest runs whole days;
/// - a page without a table (a list of lines `28-29.11 CQ WW DX CW`) is read line by line;
/// - a row without a name or a readable date is skipped and reported; missing bands, modes or rules are left out.
public enum UA9QCQCalendar {
    public static let attribution = "UA9QCQ contest calendar"

    enum Role: CaseIterable {
        case date, time, name, bands, modes, rules, organiser
    }

    static let keywords: [(Role, [String])] = [
        (.date, ["дата", "date", "число", "когда"]),
        (.time, ["время", "time", "utc"]),
        (.name, ["название", "наименование", "соревнован", "contest", "name", "событие", "мероприятие", "тест"]),
        (.bands, ["диапазон", "band"]),
        (.modes, ["вид", "mode", "модуляц", "излучен"]),
        (.rules, ["положение", "rules", "регламент", "ссылк", "link", "условия"]),
        (.organiser, ["организатор", "organizer", "organiser", "sponsor", "спонсор"]),
    ]

    public static func parse(_ html: String, page: URL, source: String, retrievedOn: String,
                             reference: Date) -> ParsedPage {
        let year = pageYear(html)
        var result = parseTables(html, page: page, source: source, retrievedOn: retrievedOn, reference: reference,
                                 year: year)
        if result.events.isEmpty {
            let lines = parseLines(html, page: page, source: source, retrievedOn: retrievedOn, reference: reference,
                                   year: year)
            result.events += lines.events
            result.skipped += lines.skipped
        }
        return result
    }

    /// The year in the page title or first heading (`Календарь соревнований 2026`).
    static func pageYear(_ html: String) -> Int? {
        for pattern in ["(?is)<title[^>]*>(.*?)</title", "(?is)<h1[^>]*>(.*?)</h1", "(?is)<h2[^>]*>(.*?)</h2"] {
            if let heading = HTMLText.firstMatch(pattern, in: html)?[1],
               let year = HTMLText.firstMatch("(?<!\\d)(20\\d\\d)(?!\\d)", in: HTMLText.inline(heading))?[1] {
                return Int(year)
            }
        }
        return nil
    }

    static func role(_ header: String) -> Role? {
        let lower = header.lowercased()
        return keywords.first { _, words in words.contains { lower.contains($0) } }?.0
    }

    // MARK: - tables

    static func parseTables(_ html: String, page: URL, source: String, retrievedOn: String, reference: Date,
                            year pageYear: Int?) -> ParsedPage {
        var result = ParsedPage()
        var columns: [Role: Int] = [:]
        var month: Int?
        var year = pageYear
        for cells in HTMLText.rows(html) {
            let texts = cells.map(\.text)
            let nonEmpty = texts.filter { !$0.isEmpty }
            // A header row: cells naming columns (two in `<th>` cells, else three), at least a date or a name, and
            // no digits (a data row has a date).
            let roles = texts.map(role)
            let named = roles.compactMap { $0 }.count
            if named >= (cells.allSatisfy(\.isHeader) ? 2 : 3), !texts.contains(where: { $0.contains(where: \.isNumber) }),
               roles.contains(.date) || roles.contains(.name) {
                columns = [:]
                for (index, role) in roles.enumerated() {
                    if let role, columns[role] == nil { columns[role] = index }
                }
                continue
            }
            // A month heading.
            if nonEmpty.count == 1, let heading = monthHeading(nonEmpty[0]) {
                month = heading.month
                if let headingYear = heading.year { year = headingYear }
                continue
            }
            guard nonEmpty.count >= 2 else { continue }
            let dateIndex = columns[.date] ?? texts.firstIndex(where: looksLikeDate)
            guard let dateIndex, dateIndex < cells.count else {
                result.skipped.append("no date: \(nonEmpty.joined(separator: " | "))")
                continue
            }
            let nameIndex = columns[.name].flatMap { $0 < cells.count ? $0 : nil }
                ?? texts.indices.first { $0 != dateIndex && $0 != columns[.time] && hasWords(texts[$0]) }
            guard let nameIndex, !texts[nameIndex].isEmpty else {
                result.skipped.append("no name: \(nonEmpty.joined(separator: " | "))")
                continue
            }
            func cell(_ role: Role) -> HTMLText.Cell? {
                columns[role].flatMap { $0 < cells.count ? cells[$0] : nil }
            }
            let dateText = texts[dateIndex]
            let timeText = cell(.time)?.text ?? dateText
            let days = DayRanges.parse(dateText, month: month, year: year, reference: reference)
            let intervals = DayRanges.intervals(days, DayRanges.times(timeText))
            guard !intervals.isEmpty else {
                result.skipped.append("unreadable date '\(dateText)': \(texts[nameIndex])")
                continue
            }
            let name = texts[nameIndex]
            let linkCells = [cell(.rules), cells[nameIndex]].compactMap { $0 }
            let rules = linkCells.lazy.flatMap(\.links).compactMap { HTMLText.absolute($0.href, base: page) }.first
            let modesText = cell(.modes)?.text ?? ""
            var modes = CalendarText.modes(in: modesText)
            if modes.isEmpty { modes = CalendarText.modes(in: name) }
            let bands = CalendarText.bands(in: cell(.bands)?.text ?? "")
            let organiser = cell(.organiser)?.text
            result.events.append(makeEvent(name: name, intervals: intervals, modes: modes, bands: bands,
                                           organiser: organiser, rules: rules, page: page, source: source,
                                           retrievedOn: retrievedOn))
        }
        return result
    }

    static func makeEvent(name: String, intervals: [(Date, Date)], modes: [String], bands: [String],
                          organiser: String?, rules: String?, page: URL, source: String,
                          retrievedOn: String) -> ContestEvent {
        let spans = intervals.map { UtcInterval(start: $0.0, end: $0.1) }.sorted()
        return ContestEvent(
            id: ContestEvent.makeId(name: name, start: spans[0].start), name: name,
            organiser: organiser.flatMap { $0.isEmpty ? nil : $0 }, intervals: spans, modes: modes, bands: bands,
            rules: rules.map { RulesRef(url: $0) },
            sources: [SourceRef(source: source, url: page.absoluteString, retrievedOn: retrievedOn)])
    }

    static func looksLikeDate(_ text: String) -> Bool {
        let lower = text.lowercased()
        if HTMLText.firstMatch("(?<![\\d.])\\d{1,2}\\.\\d{1,2}(?![\\d])", in: lower) != nil { return true }
        if HTMLText.firstMatch("\\d{4}-\\d{2}-\\d{2}", in: lower) != nil { return true }
        let words = lower.split { !($0.isLetter || $0.isNumber) }
        return words.contains { word in word.allSatisfy(\.isNumber) && word.count <= 2 }
            && words.contains { CalendarText.month(String($0)) != nil && $0.count >= 3 && !$0.allSatisfy(\.isNumber) }
    }

    static func hasWords(_ text: String) -> Bool {
        text.split { !$0.isLetter }.contains { $0.count >= 3 && CalendarText.month(String($0)) == nil }
    }

    static func monthHeading(_ text: String) -> (month: Int, year: Int?)? {
        let words = text.split { $0.isWhitespace || $0 == "," }.map(String.init)
        guard (1...2).contains(words.count), let month = CalendarText.month(words[0]),
              words[0].count >= 3, words[0].allSatisfy(\.isLetter) else { return nil }
        let year = words.count == 2 ? Int(words[1]) : nil
        if words.count == 2, year == nil { return nil }
        return (month, year)
    }

    // MARK: - lines

    /// A page without a table: one contest per list item, paragraph or line, the date first.
    static func parseLines(_ html: String, page: URL, source: String, retrievedOn: String, reference: Date,
                           year pageYear: Int?) -> ParsedPage {
        var result = ParsedPage()
        var month: Int?
        var year = pageYear
        let body = HTMLText.replace("(?is)<head\\b.*?</head\\s*>", in: html, with: " ")
        let chunks = body.components(separatedBy: "\n").flatMap { line in
            HTMLText.replace("(?i)<(li|p|br|div|tr|h[1-6])\\b[^>]*>", in: line, with: "\u{1}")
                .components(separatedBy: "\u{1}")
        }
        for chunk in chunks {
            let text = HTMLText.inline(chunk)
            guard !text.isEmpty else { continue }
            if let heading = monthHeading(text) {
                month = heading.month
                if let headingYear = heading.year { year = headingYear }
                continue
            }
            guard let (dateText, name) = splitLeadingDate(text), hasWords(name) else { continue }
            let days = DayRanges.parse(dateText, month: month, year: year, reference: reference)
            let intervals = DayRanges.intervals(days, DayRanges.times(dateText))
            guard !intervals.isEmpty else {
                result.skipped.append("unreadable date '\(dateText)': \(name)")
                continue
            }
            let rules = HTMLText.links(chunk).compactMap { HTMLText.absolute($0.href, base: page) }.first
            result.events.append(makeEvent(name: name, intervals: intervals, modes: CalendarText.modes(in: name),
                                           bands: [], organiser: nil, rules: rules, page: page, source: source,
                                           retrievedOn: retrievedOn))
        }
        return result
    }

    /// `28-29.11.2026 12:00-12:00 CQ WW DX Contest` → (`28-29.11.2026 12:00-12:00`, `CQ WW DX Contest`); `nil`
    /// when the text does not start with a date.
    static func splitLeadingDate(_ text: String) -> (String, String)? {
        let tokens = text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        var taken = 0
        var sawDay = false
        for token in tokens {
            let bare = token.trimmingCharacters(in: CharacterSet(charactersIn: ",.:;–—-()"))
            let isNumeric = !token.isEmpty && token.allSatisfy { $0.isNumber || ".:-–—,/".contains($0) }
            let isMonth = CalendarText.month(bare) != nil && bare.count >= 3 && bare.allSatisfy(\.isLetter)
            let isFiller = ["-", "–", "—", "utc", "z", "мск", "msk", "по", "до", "с", "и"].contains(bare.lowercased())
                || bare.isEmpty
            if isNumeric || isMonth || isFiller {
                if isNumeric && token.contains(where: \.isNumber) { sawDay = true }
                taken += 1
            } else {
                break
            }
        }
        guard sawDay, taken < tokens.count else { return nil }
        let name = tokens[taken...].joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " -–—:"))
        return (tokens[..<taken].joined(separator: " "), name)
    }
}
