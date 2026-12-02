import Foundation

/// Just enough HTML reading for calendar pages and rules documents: visible text, tables, links. Tolerant of
/// unclosed cells and rows, upper-case tags and attributes in any order; it never executes or follows anything.
enum HTMLText {

    struct Link: Equatable, Sendable {
        var href: String
        var text: String
    }

    struct Cell: Equatable, Sendable {
        var text: String
        var links: [Link]
        var isHeader: Bool
    }

    /// The visible text: scripts, styles and comments removed, block ends as new lines, entities decoded, runs of
    /// white space collapsed within each line, empty lines dropped.
    static func text(_ html: String) -> String {
        var body = html
        for pattern in ["(?is)<!--.*?-->", "(?is)<script\\b.*?</script\\s*>", "(?is)<style\\b.*?</style\\s*>",
                        "(?is)<head\\b.*?</head\\s*>"] {
            body = replace(pattern, in: body, with: " ")
        }
        body = replace("(?i)<br\\s*/?>|</(p|div|tr|li|h[1-6]|table|ul|ol|section|article)\\s*>", in: body, with: "\n")
        body = replace("(?s)<[^>]*>", in: body, with: " ")
        body = decodeEntities(body)
        return body.components(separatedBy: .newlines)
            .map { $0.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ") }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    /// The text of an inline fragment on one line.
    static func inline(_ html: String) -> String {
        text(html).replacingOccurrences(of: "\n", with: " ")
    }

    /// Every table row of the document, in order, as cells (`<td>` and `<th>`); rows of nested tables are listed
    /// on their own. A row without cells is left out.
    static func rows(_ html: String) -> [[Cell]] {
        let cleaned = replace("(?is)<!--.*?-->|<script\\b.*?</script\\s*>|<style\\b.*?</style\\s*>", in: html, with: " ")
        let rowStarts = ranges("(?i)<tr\\b[^>]*>", in: cleaned)
        var result: [[Cell]] = []
        for (index, start) in rowStarts.enumerated() {
            let end = index + 1 < rowStarts.count ? rowStarts[index + 1].lowerBound : cleaned.endIndex
            var row = String(cleaned[start.upperBound..<end])
            if let close = row.range(of: "</tr", options: .caseInsensitive) { row = String(row[..<close.lowerBound]) }
            let cells = cellsOf(row)
            if !cells.isEmpty { result.append(cells) }
        }
        return result
    }

    static func cellsOf(_ row: String) -> [Cell] {
        let starts = ranges("(?i)<t[dh]\\b[^>]*>", in: row)
        var cells: [Cell] = []
        for (index, start) in starts.enumerated() {
            let end = index + 1 < starts.count ? starts[index + 1].lowerBound : row.endIndex
            var inner = String(row[start.upperBound..<end])
            if let close = inner.range(of: "</t[dh]\\s*>", options: [.regularExpression, .caseInsensitive]) {
                inner = String(inner[..<close.lowerBound])
            }
            let isHeader = row[start].lowercased().hasPrefix("<th")
            cells.append(Cell(text: inline(inner), links: links(inner), isHeader: isHeader))
        }
        return cells
    }

    /// `<a href=…>text</a>` in order; `href` with entities decoded, text as visible text.
    static func links(_ html: String) -> [Link] {
        matches("(?is)<a\\b[^>]*?href\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s>]+))[^>]*>(.*?)</a\\s*>", in: html)
            .compactMap { groups in
                let href = groups[1] ?? groups[2] ?? groups[3] ?? ""
                guard !href.isEmpty else { return nil }
                return Link(href: decodeEntities(href).trimmingCharacters(in: .whitespaces),
                            text: inline(groups[4] ?? ""))
            }
    }

    /// An absolute http(s) URL for `href` read on `page`; `nil` for other schemes (`mailto:`, `javascript:`).
    static func absolute(_ href: String, base page: URL?) -> String? {
        let trimmed = href.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { return nil }
        let resolved = URL(string: trimmed, relativeTo: page)?.absoluteURL
            ?? trimmed.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed)
                .flatMap { URL(string: $0, relativeTo: page)?.absoluteURL }
        guard let url = resolved, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              url.host != nil else { return nil }
        return url.absoluteString
    }

    static let namedEntities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "ndash": "–", "mdash": "—",
        "laquo": "«", "raquo": "»", "hellip": "…", "minus": "−", "deg": "°", "copy": "©", "rsquo": "’",
        "lsquo": "‘", "rdquo": "”", "ldquo": "„", "bdquo": "„", "thinsp": " ", "ensp": " ", "emsp": " ",
    ]

    static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var out = ""
        var index = text.startIndex
        while index < text.endIndex {
            let char = text[index]
            guard char == "&", let semicolon = text[index...].prefix(12).firstIndex(of: ";") else {
                out.append(char)
                index = text.index(after: index)
                continue
            }
            let name = String(text[text.index(after: index)..<semicolon])
            var replacement: String?
            if name.hasPrefix("#x") || name.hasPrefix("#X") {
                replacement = UInt32(name.dropFirst(2), radix: 16).flatMap(Unicode.Scalar.init).map { String($0) }
            } else if name.hasPrefix("#") {
                replacement = UInt32(name.dropFirst()).flatMap(Unicode.Scalar.init).map { String($0) }
            } else {
                replacement = namedEntities[name.lowercased()]
            }
            if let replacement {
                out += replacement
                index = text.index(after: semicolon)
            } else {
                out.append(char)
                index = text.index(after: index)
            }
        }
        return out
    }

    // MARK: - regular expressions

    static func replace(_ pattern: String, in text: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        return regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text),
                                              withTemplate: template)
    }

    static func ranges(_ pattern: String, in text: String) -> [Range<String.Index>] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
            .compactMap { Range($0.range, in: text) }
    }

    /// Every match with its capture groups (index 0 = the whole match; `nil` for a group that did not take part).
    static func matches(_ pattern: String, in text: String) -> [[String?]] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { match in
            (0..<match.numberOfRanges).map { group in
                Range(match.range(at: group), in: text).map { String(text[$0]) }
            }
        }
    }

    static func firstMatch(_ pattern: String, in text: String) -> [String?]? {
        matches(pattern, in: text).first
    }
}
