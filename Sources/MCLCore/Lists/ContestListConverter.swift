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

    /// Converts `text` in `format` into a list. `columns` names the columns of `csv` / `eq` / `tsv` input (default:
    /// the type's `[code, name]` / `[call, nr]`); an `n1mm` file names its own (`Call` → `call`, `Exch1` → `nr`).
    public static func convert(_ text: String, format: InputFormat, type: ContestList.ListType, id: String,
                               metadata: ContestList.Metadata = ContestList.Metadata(),
                               columns: [String]? = nil) throws(ContestList.Failure) -> ContestList {
        var cols: [String] = (columns ?? ContestList.defaultColumns(type)).map { $0.lowercased() }
        var rows: [[String]] = []
        let lines: [String] = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        var delimiter: Character = ","
        for raw in lines {
            let line: String = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("\u{FEFF}#") { continue }
            switch format {
            case .csv:
                rows.append(splitCsv(line, ","))
            case .tsv:
                rows.append(raw.components(separatedBy: "\t").map { $0.trimmingCharacters(in: .whitespaces) })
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
        let keep: [Int] = cols.indices.filter { used[$0] }
        let entries: [[String]] = rows.map { row in
            ContestList.trimmed(keep.map { $0 < row.count ? row[$0] : "" })
        }.filter { !($0.first ?? "").isEmpty }
        let list = ContestList(id: id, type: type, metadata: metadata, columns: keep.map { cols[$0] }, entries: entries)
        if type == .MEMBERS {
            return ContestList(id: id, type: type, metadata: metadata, columns: list.columns,
                               entries: list.entries.map { row in [row[0].uppercased()] + row.dropFirst() })
        }
        return list
    }

    /// A list column for an N1MM column: `Call` → `call`, `Exch1` → `nr`, others lower-cased.
    static func listColumn(_ n1mm: String) -> String {
        switch n1mm.trimmingCharacters(in: .whitespaces).lowercased() {
        case "exch1": return "nr"
        case let other: return other
        }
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
