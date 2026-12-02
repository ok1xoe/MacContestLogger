import CryptoKit
import Foundation
import MCLContestCalendar
import MCLCore

/// The organisers' rules documents and lists. Of a rules document only its SHA-256, the day it was checked and the
/// version the organiser states are kept; the document itself is never stored. A published list is converted into
/// the common list format (`mcl-lists convert`) and staged for review.
public enum OrganiserPages {

    public static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// The bytes the rules hash is taken over: an HTML page as its visible text with white space collapsed (so a
    /// changed script, counter or layout does not count as a change of the rules), any other document as it is.
    public static func rulesDigest(_ body: Data) -> String {
        guard !body.starts(with: Data("%PDF".utf8)), let text = decodedText(body), isHTML(text) else {
            return sha256(body)
        }
        let visible = HTMLText.text(text).split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return sha256(Data(visible.utf8))
    }

    static func isHTML(_ text: String) -> Bool {
        let head = text.prefix(2048).lowercased()
        return head.contains("<html") || head.contains("<!doctype html") || head.contains("<body")
            || head.contains("<head")
    }

    static func decodedText(_ data: Data) -> String? {
        String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1250)
            ?? String(data: data, encoding: .isoLatin1)
    }

    /// The version as the organiser states it in a text document: `Version 2.1`, `Rev. 3`, `Revised: 1 March 2026`,
    /// `Last updated 2026-03-01`. `nil` for a PDF or when the text names none.
    public static func statedVersion(_ body: Data) -> String? {
        guard !body.starts(with: Data("%PDF".utf8)), let raw = decodedText(body) else { return nil }
        let text = isHTML(raw) ? HTMLText.text(raw) : raw
        let patterns = [
            "(?i)\\b(?:rules\\s+)?(?:version|revision|rev\\.)\\s*[:#]?\\s*(v?\\d+(?:\\.\\d+){0,3}[a-z]?)\\b",
            "(?i)\\b(?:last\\s+)?(?:updated|revised|amended)(?:\\s+on)?\\s*:?\\s*"
                + "(\\d{4}-\\d{2}-\\d{2}|\\d{1,2}\\s+[a-z]+\\s+\\d{4}|[a-z]+\\s+\\d{1,2},?\\s+\\d{4})",
            "(?i)(?:редакция|версия)\\s*(?:от)?\\s*:?\\s*(\\d{1,2}\\.\\d{1,2}\\.\\d{4}|\\d+(?:\\.\\d+)*)",
        ]
        for pattern in patterns {
            if let value = HTMLText.firstMatch(pattern, in: text)?[1] {
                return value.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            }
        }
        return nil
    }

    /// A downloaded list in the common list format: read as is (`yaml`) or converted with the `mcl-lists convert`
    /// options of `config`.
    public static func convert(_ body: Data, config: CrawlConfig.ListSource, contests: [String],
                               day: String) throws -> ContestList {
        let text = decodedText(body) ?? String(decoding: body, as: UTF8.self)
        let type: ContestList.ListType = config.kind == .MEMBERS ? .MEMBERS : .CODES
        if config.from.lowercased() == "yaml" {
            var list = try ContestList.parse(text)
            if list.metadata.source == nil { list.metadata.source = config.url }
            return list
        }
        guard let format = CrawlConfig.convertFormat(config.from).flatMap(ContestListConverter.InputFormat.init) else {
            throw CrawlError.config(["list \(config.id): unknown format '\(config.from)'"])
        }
        let metadata = ContestList.Metadata(name: config.name, source: config.url, updated: day, contests: contests)
        let delimiter: Character? = config.delimiter.flatMap { text in
            ["tab", "\\t"].contains(text.lowercased()) ? "\t" : (text.count == 1 ? text.first : nil)
        }
        return try ContestListConverter.convert(
            text, format: format, type: type, id: config.id, metadata: metadata,
            columns: config.columns.map { $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) } },
            delimiter: delimiter, skip: config.skip ?? 0,
            select: config.select.map(ContestListConverter.Selection.parse))
    }

    /// The same list content (type, columns, entries), whatever the metadata says.
    static func sameContent(_ lhs: ContestList, _ rhs: ContestList) -> Bool {
        lhs.id == rhs.id && lhs.type == rhs.type && lhs.columns == rhs.columns && lhs.entries == rhs.entries
    }
}
