import Foundation

/// Reads the formats organisers and other loggers publish control lists in, into a `ContestList` (MCL-179).
public enum ContestListConverter {

    public enum InputFormat: String, Sendable, CaseIterable {
        /// `KEY,Name[,more…]` lines (a multiplier set's `valuesFile`); `#` comments.
        case csv
        /// N1MM call history: `!!Order!!,Call,…` then the rows; `#` comments.
        case n1mm
        /// `CALL=CODE` lines (the ČRK OK-OM DX database, DXLog database files); `#` comments.
        case eq
        /// Tab-separated columns.
        case tsv
    }

    /// One column `select` takes from the input: the header cell `source` (matched ignoring case and runs of
    /// white space) becomes the list column `column`.
    public struct Selection: Equatable, Sendable {
        public let source: String
        public let column: String

        public init(source: String, column: String) {
            self.source = source
            self.column = column
        }

        /// `Callsign=call,Number=nr` (a bare `call` keeps its name).
        public static func parse(_ text: String) -> [Selection] {
            text.split(separator: ",").compactMap { part in
                let pieces = part.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                guard let source = pieces.first, !source.isEmpty else { return nil }
                return Selection(source: source, column: pieces.count > 1 ? pieces[1] : source)
            }
        }
    }

    /// The column name that leaves a column of the input out (`--columns nr,call,-` drops the third column).
    public static let droppedColumn: String = "-"

    /// Converts `text` in `format` into a list. `columns` names the columns of `csv` / `eq` / `tsv` input (default:
    /// the type's `[code, name]` / `[call, nr]`); an `n1mm` file names its own (`Call` → `call`, `Exch1` → `nr`).
    /// A column named `-` is left out, and the key column (`code` / `call`) is moved first when the input has it
    /// elsewhere (`AGCW#;RUFZ;VORNAME` read with `nr,call,-` gives `[call, nr]`). A quoted `csv` cell may span
    /// lines (a spreadsheet export).
    ///
    /// - Parameters:
    ///   - delimiter: the column separator of `csv` (default `,`) and `tsv` (default tab) input, e.g. `;` or `|`
    ///   - skip: how many leading lines (not counting empty lines and `#` comments) to skip, e.g. a header row
    ///   - select: reads a file with a header row (a roster exported from a spreadsheet): the first row holding
    ///     every `source` is the header, the rows above it and the header itself are skipped, and only the selected
    ///     columns are kept, in the order given. A file without such a row is an error.
    ///   - clean: for a `MEMBERS` list, cleans the key column of a hand-kept roster (MCL-204): every call found in
    ///     the cell becomes its own row with the same other columns (`OS2AD (ON2AD, OO2AD)` gives three), and a cell
    ///     with no call (`RESERVED`, blank, `n/a`) leaves the row out.
    public static func convert(_ text: String, format: InputFormat, type: ContestList.ListType, id: String,
                               metadata: ContestList.Metadata = ContestList.Metadata(),
                               columns: [String]? = nil, delimiter custom: Character? = nil,
                               skip: Int = 0, select: [Selection]? = nil,
                               clean: Bool = false) throws(ContestList.Failure) -> ContestList {
        let csvDelimiter: Character = custom ?? ","
        var cols: [String] = (columns ?? ContestList.defaultColumns(type)).map { $0.lowercased() }
        var rows: [[String]] = []
        let body: String = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        let lines: [String] = body.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        var delimiter: Character = ","
        var pending: String?  // a CSV record whose quoted cell continues on the next line
        var skipped = 0
        for raw in lines {
            if format == .csv, let open = pending {
                let joined = open + "\n" + raw
                if hasOpenQuote(joined) {
                    pending = joined
                } else {
                    pending = nil
                    rows.append(splitCsv(joined.trimmingCharacters(in: .whitespaces), csvDelimiter))
                }
                continue
            }
            let line: String = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("\u{FEFF}#") { continue }
            if skipped < skip {
                skipped += 1
                continue
            }
            switch format {
            case .csv:
                if hasOpenQuote(line) {
                    pending = line
                } else {
                    rows.append(splitCsv(line, csvDelimiter))
                }
            case .tsv:
                rows.append(raw.components(separatedBy: String(custom ?? "\t"))
                    .map { $0.trimmingCharacters(in: .whitespaces) })
            case .eq:
                guard let eq = line.firstIndex(of: "=") else { continue }
                let call = line[..<eq].trimmingCharacters(in: .whitespaces)
                let code = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
                // `CALL=CODE=` (a typo in a database) keeps the code before the next `=`.
                rows.append([call, code.split(separator: "=").first.map(String.init) ?? ""])
            case .n1mm:
                if line.uppercased().hasPrefix("!!ORDER!!") {
                    let rest = line.dropFirst("!!Order!!".count)
                    delimiter = rest.first == ";" ? ";" : ","
                    cols = splitCsv(String(rest.dropFirst()), delimiter).map(listColumn)
                    continue
                }
                if line.hasPrefix("!!") { continue }  // other N1MM directives
                if columns == nil && cols == ContestList.defaultColumns(type) && rows.isEmpty {
                    // No `!!Order!!` (yet): N1MM's default order.
                    cols = ["Call", "Name", "Loc1", "Loc2", "Sect", "State", "CK", "BirthDate", "Exch1", "Misc",
                            "UserText"].map(listColumn)
                }
                rows.append(splitCsv(line, delimiter))
            }
        }
        if let open = pending {
            rows.append(splitCsv(open.trimmingCharacters(in: .whitespaces), csvDelimiter))
        }
        if let select, !select.isEmpty {
            func normal(_ text: String) -> String {
                text.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
            }
            var header: (row: Int, indices: [Int])?
            for (index, row) in rows.enumerated() {
                let cells: [String] = row.map(normal)
                let indices: [Int] = select.compactMap { cells.firstIndex(of: normal($0.source)) }
                if indices.count == select.count {
                    header = (index, indices)
                    break
                }
            }
            guard let header else {
                throw ContestList.Failure("no header row with " + select.map(\.source).joined(separator: ", "))
            }
            cols = select.map { $0.column.lowercased() }
            rows = rows.dropFirst(header.row + 1).map { row in header.indices.map { $0 < row.count ? row[$0] : "" } }
        }
        // Drop the columns no row fills (an N1MM file lists columns it leaves empty).
        var used: [Bool] = cols.indices.map { $0 == 0 }
        for row in rows {
            for (index, value) in row.enumerated() where index < cols.count && !value.isEmpty {
                used[index] = true
            }
        }
        if rows.contains(where: { $0.count > cols.count }) {
            let widest = rows.map(\.count).max() ?? cols.count
            for extra in cols.count..<widest {
                cols.append("col\(extra + 1)")
                used.append(true)
            }
        }
        var keep: [Int] = cols.indices.filter { used[$0] && cols[$0] != droppedColumn }
        let key: String = ContestList.defaultColumns(type)[0]
        if let keyIndex = cols.firstIndex(of: key), keyIndex != 0 {
            keep.removeAll { $0 == keyIndex }
            keep.insert(keyIndex, at: 0)
        }
        guard !keep.isEmpty else { throw ContestList.Failure("Seznam \(id): nezůstal žádný sloupec") }
        var seen: Set<[String]> = []
        var built: [[String]] = rows.map { row in
            ContestList.trimmed(keep.map { $0 < row.count ? row[$0] : "" })
        }
        if clean && type == .MEMBERS {
            built = built.flatMap { row in
                cleanCalls(row.first ?? "").map { [$0] + row.dropFirst() }
            }
        }
        let entries: [[String]] = built.filter { !($0.first ?? "").isEmpty && seen.insert($0).inserted }  // a row repeated word for word: once
        let list = ContestList(id: id, type: type, metadata: metadata, columns: keep.map { cols[$0] }, entries: entries)
        if type == .MEMBERS {
            return ContestList(id: id, type: type, metadata: metadata, columns: list.columns,
                               entries: list.entries.map { row in [row[0].uppercased()] + row.dropFirst() })
        }
        return list
    }

    /// The calls in a roster cell (`clean`): upper-cased, the words that look like a call (letters and digits with
    /// `/`, at least one of each), each once, in order. `OS2AD (ON2AD, OO2AD …)` gives three, `RESERVED` none.
    static func cleanCalls(_ cell: String) -> [String] {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789/")
        var out: [String] = []
        for word in cell.uppercased().unicodeScalars.split(whereSeparator: { !allowed.contains($0) }) {
            let call = String(String.UnicodeScalarView(word)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if ContestList.looksLikeCall(call) && !out.contains(call) { out.append(call) }
        }
        return out
    }

    /// A list column for an N1MM column: `Call` → `call`, `Exch1` → `nr`, others lower-cased.
    static func listColumn(_ n1mm: String) -> String {
        switch n1mm.trimmingCharacters(in: .whitespaces).lowercased() {
        case "exch1": return "nr"
        case let other: return other
        }
    }

    /// Does `text` end inside a `"…"` cell (an odd number of quotes)?
    static func hasOpenQuote(_ text: String) -> Bool {
        text.reduce(0) { $1 == "\"" ? $0 + 1 : $0 } % 2 == 1
    }

    /// One CSV line: `delimiter`-separated, `"…"` quotes with `""` for a quote; cells trimmed.
    static func splitCsv(_ line: String, _ delimiter: Character) -> [String] {
        var cells: [String] = []
        var cell = ""
        var quoted = false
        var iterator = Array(line)
        var index = 0
        while index < iterator.count {
            let char = iterator[index]
            if quoted {
                if char == "\"" {
                    if index + 1 < iterator.count && iterator[index + 1] == "\"" {
                        cell.append("\"")
                        index += 1
                    } else {
                        quoted = false
                    }
                } else {
                    cell.append(char)
                }
            } else if char == "\"" && cell.trimmingCharacters(in: .whitespaces).isEmpty {
                quoted = true
                cell = ""
            } else if char == delimiter {
                cells.append(cell.trimmingCharacters(in: .whitespaces))
                cell = ""
            } else {
                cell.append(char)
            }
            index += 1
        }
        cells.append(cell.trimmingCharacters(in: .whitespaces))
        iterator.removeAll()
        return cells
    }
}
