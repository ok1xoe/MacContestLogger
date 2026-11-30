import Foundation

/// A contest control list in the common YAML format (MCL-179): either codes with names (`CODES`, e.g. the OK-OM DX
/// districts — a multiplier set's values) or calls with a number or code (`MEMBERS`, e.g. a club's member numbers —
/// a call history for the exchange). One file per list, one row per entry:
///
/// ```yaml
/// schemaVersion: 1
/// id: ok_om_districts
/// type: CODES
/// metadata: { name: "OK-OM DX districts", source: "http://…", updated: 2026-11-30 }
/// columns: [code, name]
/// entries:
///   - [APA, "Praha 1"]
/// ```
///
/// The first column is the key (`code` / `call`); a row may leave out trailing columns. `ContestList.convert` reads
/// the formats organisers publish lists in (CSV, N1MM call history, `CALL=CODE`, tab-separated).
public struct ContestList: Equatable, Sendable {

    public enum ListType: String, Sendable, CaseIterable {
        case CODES, MEMBERS
    }

    public struct Metadata: Equatable, Sendable {
        public var name: String?
        public var description: String?
        public var source: String?
        public var updated: String?
        /// The contests a `MEMBERS` list is the call history of (contest ids, e.g. `agcw-qrp`). Its N1MM lines name
        /// them as `#<id>` comments, so the call history lookup turns on in those contests (N1MM `#CONTEST` lines).
        public var contests: [String]

        public init(name: String? = nil, description: String? = nil, source: String? = nil, updated: String? = nil,
                    contests: [String] = []) {
            self.name = name
            self.description = description
            self.source = source
            self.updated = updated
            self.contests = contests
        }
    }

    public struct Failure: Error, Equatable, CustomStringConvertible, Sendable {
        public let description: String
        init(_ description: String) { self.description = description }
    }

    public static let schemaVersion: Int = 1

    public var id: String
    public var type: ListType
    public var metadata: Metadata
    /// Column names in lower case; the first is the key (`code` for `CODES`, `call` for `MEMBERS`).
    public var columns: [String]
    /// The rows; each holds at most `columns.count` values (trailing ones may be missing).
    public var entries: [[String]]

    public init(id: String, type: ListType, metadata: Metadata = Metadata(), columns: [String]? = nil,
                entries: [[String]] = []) {
        self.id = id
        self.type = type
        self.metadata = metadata
        self.columns = columns ?? Self.defaultColumns(type)
        self.entries = entries
    }

    public static func defaultColumns(_ type: ListType) -> [String] {
        switch type {
        case .CODES: return ["code", "name"]
        case .MEMBERS: return ["call", "nr"]
        }
    }

    /// The value of `column` in a row, `nil` when the column or the value is missing or empty.
    public func value(_ row: [String], _ column: String) -> String? {
        guard let index = columns.firstIndex(of: column.lowercased()), index < row.count else { return nil }
        let value: String = row[index]
        return value.isEmpty ? nil : value
    }

    // MARK: - YAML

    /// Parses a list file.
    public static func parse(_ text: String) throws(Failure) -> ContestList {
        let root: YamlValue
        do {
            root = try YamlParser.parse(text)
        } catch {
            throw Failure("Neplatný YAML: \(error)")
        }
        guard case .mapping(let map) = root else { throw Failure("Seznam musí být mapa YAML") }
        if let version = map["schemaVersion"], scalar(version) != String(schemaVersion) {
            throw Failure("Nepodporovaná verze seznamu: \(scalar(version) ?? "?")")
        }
        guard let id = map["id"].flatMap(scalar), !id.isEmpty else { throw Failure("Seznamu chybí id") }
        guard let typeText = map["type"].flatMap(scalar), let type = ListType(rawValue: typeText.uppercased()) else {
            throw Failure("Seznam \(id): type musí být CODES nebo MEMBERS")
        }
        var metadata = Metadata()
        if case .mapping(let meta)? = map["metadata"] {
            metadata.name = meta["name"].flatMap(scalar)
            metadata.description = meta["description"].flatMap(scalar)
            metadata.source = meta["source"].flatMap(scalar)
            metadata.updated = meta["updated"].flatMap(scalar)
            switch meta["contests"] {
            case .sequence(let items)?: metadata.contests = items.compactMap(scalar).filter { !$0.isEmpty }
            case let value?: metadata.contests = scalar(value).map { [$0] } ?? []
            case nil: break
            }
        }
        var columns: [String] = defaultColumns(type)
        if let value = map["columns"] {
            guard case .sequence(let items) = value else { throw Failure("Seznam \(id): columns musí být seznam") }
            columns = items.compactMap(scalar).map { $0.lowercased() }
            guard !columns.isEmpty else { throw Failure("Seznam \(id): columns je prázdné") }
        }
        var entries: [[String]] = []
        if let value = map["entries"] {
            guard case .sequence(let rows) = value else { throw Failure("Seznam \(id): entries musí být seznam") }
            for (index, row) in rows.enumerated() {
                switch row {
                case .sequence(let cells):
                    let values: [String] = cells.map { scalar($0) ?? "" }
                    guard values.count <= columns.count else {
                        throw Failure("Seznam \(id): řádek \(index + 1) má víc hodnot než sloupců")
                    }
                    entries.append(values)
                case .mapping(let cells):
                    entries.append(trimmed(columns.map { cells[$0].flatMap(scalar) ?? "" }))
                case .null:
                    continue
                default:
                    // A bare scalar: a list of keys only.
                    entries.append([scalar(row) ?? ""])
                }
            }
        }
        return ContestList(id: id, type: type, metadata: metadata, columns: columns, entries: entries)
    }

    /// Reads a list file.
    public static func load(_ url: URL) throws(Failure) -> ContestList {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw Failure("Nelze načíst seznam \(url.lastPathComponent)")
        }
        guard let text = String(data: data, encoding: .utf8) else {
            throw Failure("Seznam \(url.lastPathComponent) není v UTF-8")
        }
        return try parse(text)
    }

    /// The canonical file text: the header, then one flow row per entry (diff-friendly, stable).
    public func yaml() -> String {
        var out: [String] = ["schemaVersion: \(Self.schemaVersion)", "id: \(Self.quote(id))", "type: \(type.rawValue)"]
        let meta: [(String, String?)] = [("name", metadata.name), ("description", metadata.description),
                                         ("source", metadata.source), ("updated", metadata.updated)]
        let present = meta.filter { $0.1 != nil }
        if !present.isEmpty || !metadata.contests.isEmpty {
            out.append("metadata:")
            for (key, value) in present {
                out.append("  \(key): \(Self.quote(value ?? "", always: true))")
            }
            if !metadata.contests.isEmpty {
                out.append("  contests: [" + metadata.contests.map { Self.quote($0) }.joined(separator: ", ") + "]")
            }
        }
        out.append("columns: [" + columns.map { Self.quote($0) }.joined(separator: ", ") + "]")
        if entries.isEmpty {
            out.append("entries: []")
        } else {
            out.append("entries:")
            for row in entries {
                out.append("  - [" + Self.trimmed(row).map { Self.quote($0) }.joined(separator: ", ") + "]")
            }
        }
        return out.joined(separator: "\n") + "\n"
    }

    // MARK: - checks

    /// Problems of the list: empty or repeated keys, malformed calls of a `MEMBERS` list.
    public func problems() -> [String] {
        var out: [String] = []
        var seen: [String: Int] = [:]
        for (index, row) in entries.enumerated() {
            let line = index + 1
            let key: String = row.first?.trimmingCharacters(in: .whitespaces) ?? ""
            if key.isEmpty {
                out.append("řádek \(line): prázdný klíč")
                continue
            }
            let normal = key.uppercased()
            if let first = seen[normal] {
                out.append("řádek \(line): \(key) už je na řádku \(first)")
            } else {
                seen[normal] = line
            }
            for alias in aliases(row) {
                let upper = alias.uppercased()
                if upper == normal { continue }
                if let first = seen[upper] {
                    out.append("řádek \(line): alias \(alias) už je na řádku \(first)")
                } else {
                    seen[upper] = line
                }
            }
            if type == .MEMBERS && !Self.looksLikeCall(normal) {
                out.append("řádek \(line): \(key) nevypadá jako volací značka")
            }
        }
        return out
    }

    static func looksLikeCall(_ text: String) -> Bool {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789/")
        return text.count >= 3 && text.unicodeScalars.allSatisfy(allowed.contains)
            && text.contains(where: \.isNumber) && text.contains(where: \.isLetter)
    }

    // MARK: - multiplier values and call history

    /// A `CODES` list as multiplier values: the key, `name` as the label, the other columns as attributes.
    ///
    /// The `aliases` column holds other spellings of the code, separated by spaces, commas or semicolons
    /// (`[NK, Norwich, "NR"]`): each becomes a value with the attribute `countsAs: <code>`, so it counts as that
    /// multiplier (see `FixedMultiplierSet`).
    public func multiplierValues() -> [MultiplierValue] {
        var out: [MultiplierValue] = []
        for row in entries {
            guard let key = row.first?.trimmingCharacters(in: .whitespaces), !key.isEmpty else { continue }
            let label = value(row, "name") ?? key
            var attributes: [String: String] = [:]
            for (index, column) in columns.enumerated().dropFirst()
            where column != "name" && column != "aliases" && index < row.count {
                if !row[index].isEmpty { attributes[column == "countsas" ? "countsAs" : column] = row[index] }
            }
            out.append(MultiplierValue(key: key, label: label, attributes: attributes))
            for alias in aliases(row) where alias.uppercased() != key.uppercased() {
                out.append(MultiplierValue(key: alias, label: label, attributes: ["countsAs": key]))
            }
        }
        return out
    }

    /// Where the multiplier values of the list differ from those of a set's `valuesFile` CSV (`key,label[,calls]`),
    /// one line each; empty = the CSV is an exact copy of the list. Guards the CSV copies v0.9.0-rc1 reads. A CSV row
    /// without a label matches its code: the list format names a code without a name by the code.
    public func valueDifferences(csv text: String) -> [String] {
        let fromList = multiplierValues()
        let fromCsv = MultiplierSetRegistry.parseCsv(text).map { value in
            value.label?.isEmpty == true ? MultiplierValue(key: value.key, label: value.key, attributes: value.attributes)
                                         : value
        }
        var out: [String] = []
        for index in 0..<max(fromList.count, fromCsv.count) {
            let a = index < fromList.count ? fromList[index] : nil
            let b = index < fromCsv.count ? fromCsv[index] : nil
            guard a != b else { continue }
            out.append("row \(index + 1): list \(Self.describe(a)), CSV \(Self.describe(b))")
        }
        return out
    }

    private static func describe(_ value: MultiplierValue?) -> String {
        guard let value else { return "-" }
        let attributes = value.attributes.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
        return ([value.key ?? "", value.label ?? ""] + attributes).joined(separator: " | ")
    }

    /// The other spellings of a row's code (the `aliases` column).
    public func aliases(_ row: [String]) -> [String] {
        guard let text = value(row, "aliases") else { return [] }
        return text.split(whereSeparator: { $0 == " " || $0 == "," || $0 == ";" }).map(String.init)
    }

    /// N1MM call history columns for the list's columns: `call` → Call, `nr` → Exch1, a known N1MM column by its
    /// name (any case), anything else → UserText.
    static func n1mmColumn(_ column: String) -> String {
        switch column.lowercased() {
        case "call": return "Call"
        case "nr", "number", "exch", "exch1": return "Exch1"
        case "name": return "Name"
        case "state": return "State"
        case "sect", "section": return "Sect"
        case "loc", "loc1", "grid", "locator": return "Loc1"
        case "loc2": return "Loc2"
        case "cqzone": return "CQZone"
        case "ituzone": return "ITUZone"
        case "ck": return "CK"
        case "exch2": return "Exch2"
        case "exch3": return "Exch3"
        case "misc": return "Misc"
        default: return "UserText"
        }
    }

    /// The list as N1MM call history lines (a `MEMBERS` list; a `CODES` list gives its codes as calls).
    public func n1mmLines() -> [String] {
        var order: [String] = []
        var source: [Int] = []
        // Without a column for Exch1, the second column is the exchange (e.g. the district of a call).
        let exchOfSecond: Bool = columns.count > 1 && !columns.dropFirst().contains { Self.n1mmColumn($0) == "Exch1" }
        for (index, column) in columns.enumerated() {
            let name = index == 0 ? "Call" : (index == 1 && exchOfSecond ? "Exch1" : Self.n1mmColumn(column))
            if !order.contains(name) {
                order.append(name)
                source.append(index)
            }
        }
        var lines: [String] = ["# " + (metadata.name ?? id)]
        if let source = metadata.source { lines.append("# source: " + source) }
        lines += metadata.contests.map { "#" + $0 }
        lines.append("!!Order!!," + order.joined(separator: ","))
        for row in entries {
            lines.append(source.map { $0 < row.count ? Self.csvCell(row[$0]) : "" }.joined(separator: ","))
        }
        return lines
    }

    /// The list as `KEY,Name` CSV lines (the `valuesFile` format of a multiplier set). A `CODES` list with a `calls`
    /// column writes it as the third column (`KEY,Name,CALL;CALL`).
    public func csvLines() -> [String] {
        let calls: Bool = type == .CODES && columns.contains("calls")
        var lines: [String] = ["# " + (metadata.name ?? id) + (calls ? " (key,label,calls)" : " (key,label)")]
        if let source = metadata.source { lines.append("# source: " + source) }
        for row in entries {
            let key = row.first ?? ""
            let label = value(row, type == .CODES ? "name" : (columns.count > 1 ? columns[1] : "")) ?? key
            var line = Self.csvCell(key) + "," + Self.csvCell(label)
            if calls, let text = value(row, "calls") { line += "," + Self.csvCell(text) }
            lines.append(line)
        }
        return lines
    }

    // MARK: - text helpers

    static func scalar(_ value: YamlValue) -> String? {
        switch value {
        case .null: return nil
        case .bool(_, let raw), .int(_, let raw), .double(_, let raw): return raw
        case .string(let text): return text
        case .sequence, .mapping: return nil
        }
    }

    /// Drops the trailing empty values of a row.
    static func trimmed(_ row: [String]) -> [String] {
        var row = row
        while let last = row.last, last.isEmpty { row.removeLast() }
        return row
    }

    /// A YAML flow scalar: plain when safe, otherwise double-quoted.
    static func quote(_ text: String, always: Bool = false) -> String {
        let plainSafe = !text.isEmpty && !always
            && text.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || "-_./ ".unicodeScalars.contains($0) }
            && text.first != " " && text.last != " " && text.first != "-"
            && !["true", "false", "yes", "no", "on", "off", "null", "~"].contains(text.lowercased())
            && Double(text) == nil
        if plainSafe { return text }
        let escaped = text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return "\"" + escaped + "\""
    }

    static func csvCell(_ text: String) -> String {
        guard text.contains(",") || text.contains("\"") else { return text }
        return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
