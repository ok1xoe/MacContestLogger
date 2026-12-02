import Foundation

/// DXLog.net contest definition file (`KEY=VALUE` text, see the DXLog documentation "Contest definition") → a contest
/// definition in the YAML language (best effort, a draft for the definition editor). What has no equivalent is listed
/// as a `# TODO(dxlog):` comment at the top of the generated text (point rules that cannot be translated stay as a
/// comment at their place in the rule list), so nothing is dropped silently.
///
/// Mapped: `CONTESTNAME`, `CONTESTRULES` / `CONTESTWEB`, `CONTEST_INFORMATION`, `CATEGORIES` (into the description),
/// `BANDS`, `MODES`, `CONTEST_LENGTH`, `PERIOD` / `PERIOD_LENGTH` / `CONTEST_FIRST_HOUR`, `MIN_OFF_TIME`,
/// `QSO_NUMBER`, `DOUBLE_QSO` (+ `DOUBLE_QSO_MINUTE_DIFFERENCE`), the received fields (`FIELD_RCVD_*`,
/// `FIELD_RECINFO*_*` incl. the per-DXCC type `DXCC:regex=MULT;!DXCC:regex=NR` → station classes), the sent
/// fields and the Cabrillo order from `CABRILLO_LINE`, `CABRILLO_CONTEST_NAME`, `MULT1..3_TYPE / COUNT / FIELD /
/// EXCEPTION (…;NONE) / BAND_BONUS`, the inline `[MULTIPLIERS START]` list (→ a multiplier set + CSV values file),
/// `POINTS_TYPE` (`CALC`, `QRB`), `POINTS_FIELD_BAND_MODE` (in order → `FIRST_MATCH` rules), `POINTS_BAND_BONUS`
/// and a plain `SCORE_TOTAL_FX`.
///
/// Conditions: `SOURCE/DEST->DXCC:` with a regex that lists prefixes (`^O[KM]$`, `^(K|VE)$`) → `ownDxccIn` /
/// `dxccIn` (or `ownEntityIn` / `entityIn` when `countries` knows every entity number), `DEST->DXCC:SOURCE->DXCC` →
/// `ownDxcc` (with `countries`, any DXCC regex is matched against all primary prefixes, like DXLog does),
/// `DEST->CONT:SOURCE->CONT` → `sameContinent` (negated → `otherContinent`), `SOURCE/DEST->CONT:regex`
/// → `ownContinentIs` / `continentIs`, `DEST->CALL:/[AM]M$` → `workedMaritimeMobile`, `DEST->TIME_HOUR:regex` →
/// `timeBetween`, `DEST->MODE:regex` → `mode`, `DEST->RCVD/RECINFO*:regex` → `fieldMatches`, `!` → negation.
/// `FX(…)` expressions, `CONFIG->…` (the own station's setup) and the other keys are reported as unsupported.
public enum DxlogImport {

    /// One `KEY=VALUE` line with the comment lines right above it; `block` counts the blank-line separated blocks.
    public struct Entry: Equatable, Sendable {
        public let key: String
        public let value: String
        public let comments: [String]
        public var block: Int = 0
    }

    /// The parsed file: the entries in file order (a key may repeat) and the raw lines of the inline multiplier list.
    public struct File: Equatable, Sendable {
        public var entries: [Entry]
        public var multiplierLines: [String]

        /// Every value of the key, in file order.
        public func values(_ key: String) -> [String] {
            let wanted = key.uppercased()
            return entries.filter { $0.key == wanted }.map(\.value)
        }

        /// The last value of the key (`""` when missing).
        public func value(_ key: String) -> String {
            values(key).last ?? ""
        }

        public func entry(_ key: String) -> Entry? {
            let wanted = key.uppercased()
            return entries.last { $0.key == wanted }
        }

        /// The comments of every entry in the key's block (`# District multiplier` above `OWN_MULT_VALID=YES`
        /// describes the `MULT1_*` lines below it too).
        public func blockComments(_ key: String) -> [String] {
            guard let entry = entry(key) else { return [] }
            return entries.filter { $0.block == entry.block }.flatMap(\.comments)
        }
    }

    /// Something the import could not map: `construct` is a short name for statistics (`CONFIG->EXCHANGE
    /// condition`), `detail` the full text.
    public struct Note: Equatable, Hashable, Sendable {
        public let construct: String
        public let detail: String
    }

    /// The DXCC entities of the country file: primary prefix (as in `cty.dat`, which DXLog uses) → ADIF number
    /// (`nil` when the source has none).
    public struct Countries: Sendable {
        public let prefixes: [String]
        public let numbers: [String: Int]

        public init(_ table: [String: Int?]) {
            prefixes = table.keys.sorted()
            numbers = table.compactMapValues { $0 }
        }

        public init(_ dxcc: any DxccLookup) {
            var table: [String: Int?] = [:]
            for entity in dxcc.entities() {
                guard let prefix = entity.primaryPrefix, !prefix.isEmpty, table[prefix] == nil else { continue }
                table[prefix] = entity.adifDxcc
            }
            self.init(table)
        }
    }

    public struct Result: Equatable, Sendable {
        public let id: String
        public let yaml: String
        /// Multiplier sets the definition needs and that are generated with it (`id` → YAML).
        public let sets: [String: String]
        /// Values files of the generated sets (file name → CSV text `KEY,Name`).
        public let files: [String: String]
        /// What could not be mapped (also in the YAML's top comment).
        public let notes: [Note]
    }

    // MARK: - parsing

    /// A DXLog file's text: UTF-8 (a BOM is dropped) when it decodes, otherwise Windows-1252.
    public static func decode(_ data: Data) -> String {
        var text: String = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252)
            ?? String(decoding: data, as: UTF8.self)
        if text.hasPrefix("\u{FEFF}") {
            text.removeFirst()
        }
        return text
    }

    /// Splits the text into entries (`#` comments, blank lines and lines without `=` are skipped; keys are
    /// upper-cased) and the lines between `[MULTIPLIERS START]` and `[MULTIPLIERS END]`.
    public static func parse(_ text: String) -> File {
        var entries: [Entry] = []
        var list: [String] = []
        var comments: [String] = []
        var inList = false
        var block = 0
        let body = (text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text)
            .replacingOccurrences(of: "\r\n", with: "\n")
        for raw in body.components(separatedBy: CharacterSet(charactersIn: "\r\n")) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            let upper = line.uppercased()
            if upper == "[MULTIPLIERS START]" {
                inList = true
                continue
            }
            if upper == "[MULTIPLIERS END]" {
                inList = false
                continue
            }
            if inList {
                if !line.isEmpty && !line.hasPrefix("#") {
                    list.append(line)
                }
                continue
            }
            if line.isEmpty {
                comments = []
                block += 1
                continue
            }
            if line.hasPrefix("#") {
                let comment = line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
                if !comment.isEmpty {
                    comments.append(comment)
                }
                continue
            }
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = line[..<eq].trimmingCharacters(in: .whitespaces).uppercased()
            guard !key.isEmpty else { continue }
            entries.append(Entry(key: key, value: line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces),
                                 comments: comments, block: block))
            comments = []
        }
        return File(entries: entries, multiplierLines: list)
    }

    /// The definition id from a file name: `OKOM.txt` → `okom`, `AGCW_HNY.txt` → `agcw-hny`.
    public static func id(fileName: String) -> String {
        var stem = fileName
        if let dot = stem.lastIndex(of: "."), dot != stem.startIndex {
            stem = String(stem[..<dot])
        }
        return slugify(stem, fallback: "dxlog-contest")
    }

    /// Maps the parsed file. With `countries` a DXCC regex is matched against every primary prefix (any regex
    /// works) and the conditions use entity numbers when all are known; without it only a regex that lists
    /// prefixes (`^O[KM]$`, `^(K|VE)$`) is understood and the conditions use the prefixes.
    public static func convert(_ file: File, id: String, countries: Countries? = nil) -> Result {
        var converter = Converter(file: file, id: id, countries: countries)
        return converter.run()
    }

    // MARK: - converter

    private struct Field {
        let id: String
        let type: String
        var source: String?
        var required = false
        var workedClass: String?
        var regex: String?
        /// `normalize` expression (DXLog `FIELD_…_FORMAT_FX`; MCL-202).
        var normalize: String?
    }

    /// A received DXLog slot (`RCVD`, `RECINFO`…) → its field(s); a per-DXCC typed slot has one field per class.
    private struct SlotField {
        let id: String
        let dxType: String
    }

    /// A DXLog `MULTn_FX` C# expression as an MCL key expression, `nil` when it is not supported (MCL-202).
    static func csharpKey(_ fx: String) -> String? {
        Converter.csharpKey(fx)
    }

    /// A DXLog distance formula / test as an MCL expression of `km`, `nil` when not supported (MCL-202).
    static func distanceExpression(_ text: String) -> String? {
        Converter.distanceExpression(text)
    }

    private struct Converter {
        let file: File
        let id: String
        let countries: Countries?
        var notes: [Note] = []
        var sets: [String: String] = [:]
        var files: [String: String] = [:]
        var dxModes: [String] = []
        var modes: [String] = []
        var dxBands: [String] = []
        var bands: [String] = []
        var sent: [Field] = []
        /// `OWN_MULT_VALID=NO` became a `receivedEqualsSent` exception on the multipliers.
        var ownMultMapped = false
        /// A condition reads my sent exchange (`CONFIG->EXCHANGE`): the sent field `exch` must exist. When the
        /// Cabrillo line has no exchange column it is added to the sent exchange only (not to `sentOrder`).
        var usesOwnExchange = false
        /// The sent fields that are not Cabrillo columns.
        var sentOnly: [Field] = []
        /// `DOUBLE_QSO` per period / per UTC day and multipliers counted per period (`MULTn_COUNT=PER_PERIOD…`),
        /// mapped to `period.sessions` (MCL-201).
        var dupePerPeriod = false
        var dupePerDay = false
        var multPerPeriod: [Int] = []
        var multCount = 0
        /// The `[VALID FOR=<test>]` parts of the multiplier list: each its own set (MCL-201).
        var listParts: [(test: String, set: String)] = []
        var received: [Field] = []
        var slots: [String: [SlotField]] = [:]
        var classes: [(id: String, when: Cond)] = []
        var receivedOrder: [String] = []
        var multIds: [Int: String] = [:]

        init(file: File, id: String, countries: Countries?) {
            self.file = file
            self.id = id
            self.countries = countries
        }

        func value(_ key: String) -> String { file.value(key) }

        func has(_ key: String) -> Bool { !value(key).isEmpty }

        func yes(_ key: String) -> Bool { value(key).uppercased() == "YES" }

        mutating func note(_ construct: String, _ detail: String) {
            let item = Note(construct: construct, detail: detail)
            if !notes.contains(item) {
                notes.append(item)
            }
        }

        mutating func run() -> Result {
            mapModes()
            mapBands()
            mapReceived()
            mapSent()
            let multLines: [String] = multipliers()
            let pointLines: [String] = points()
            addOwnExchangeField()
            let dupeLine: String = dupe()
            let total: String = totalFormula(hasMultipliers: !multIds.isEmpty && value("MULT_SUM").uppercased() != "NO")
            let periodLines: [String] = period()
            otherKeys()

            var lines: [String] = []
            lines.append("schemaVersion: 1")
            lines.append("id: " + id)
            lines.append("metadata:")
            lines.append("  name: " + quote(first(value("CONTESTNAME"), id.uppercased())))
            var description = "Imported from the DXLog.net contest definition."
            if has("CONTEST_INFORMATION") {
                description += " " + value("CONTEST_INFORMATION")
            }
            if has("CATEGORIES") {
                description += " DXLog categories: " + list("CATEGORIES").joined(separator: "; ") + "."
            }
            lines.append("  description: " + quote(description))
            let url = first(value("CONTESTRULES"), value("CONTESTWEB"))
            if !url.isEmpty {
                lines.append("  officialUrl: " + quote(url))
            }
            lines += periodLines
            lines.append("bands: [" + bands.joined(separator: ", ") + "]")
            lines.append("modes: [" + modes.joined(separator: ", ") + "]")
            lines.append("")
            if !classes.isEmpty {
                lines.append("stationClasses:")
                for item in classes {
                    lines.append("  - { id: \(item.id), when: \(item.when.render()) }")
                }
                lines.append("")
            }
            lines += exchangeLines()
            lines.append("")
            lines.append("scoring:")
            lines += pointLines
            lines.append("  total: " + quote(total))
            lines.append("")
            lines += multLines
            lines.append(dupeLine)
            lines += numbering()
            lines += operating()
            lines.append("")
            lines.append("cabrillo: { contestName: " + quote(cabrilloName()) + ", sentOrder: ["
                         + sent.map(\.id).joined(separator: ", ") + "], receivedOrder: ["
                         + receivedOrder.joined(separator: ", ") + "] }")
            let entry: [String] = ["call"] + received.filter { $0.type != "RST" && $0.type != "RS" }.map(\.id)
            lines.append("ui:")
            lines.append("  entryOrder: [" + entry.joined(separator: ", ") + "]")
            lines.append("  logColumns: [time, call, band, mode, " + received.map(\.id).joined(separator: ", ")
                         + ", points, mult]")
            var header: [String] = ["# Imported from a DXLog.net contest definition — review it, then save."]
            for item in notes {
                header.append("# TODO(dxlog): " + item.detail)
            }
            // A draft using a key an older app would get wrong says so (`requires`, MCL-201).
            let body = lines.joined(separator: "\n")
            // The band 4m is unknown to level 1 as well (MCL-224).
            if ContestDefinition.engineLevel2Keys.contains(where: { body.contains($0 + ":") }) || bands.contains("4m"),
               let index = lines.firstIndex(of: "schemaVersion: 1") {
                lines.insert("requires: { engine: 2 }", at: index + 1)
            }
            let yaml = (header + lines).joined(separator: "\n") + "\n"
            return Result(id: id, yaml: yaml, sets: sets, files: files, notes: notes)
        }

        func list(_ key: String) -> [String] {
            value(key).split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }

        // MARK: bands, modes, period

        mutating func mapModes() {
            dxModes = list("MODES").map { $0.uppercased() }
            if dxModes.isEmpty {
                dxModes = ["CW", "SSB"]
            }
            for mode in dxModes {
                let mapped = Self.mode(mode)
                if !modes.contains(mapped) {
                    modes.append(mapped)
                }
            }
        }

        mutating func mapBands() {
            dxBands = list("BANDS").map { $0.uppercased() }
            if dxBands.isEmpty {
                dxBands = ["160", "80", "40", "20", "15", "10"]
            }
            for band in dxBands {
                if let mapped = Self.band(band) {
                    if !bands.contains(mapped) {
                        bands.append(mapped)
                    }
                } else {
                    note("band \(band)", "Band '\(band)' has no equivalent and is left out.")
                }
            }
            if bands.isEmpty {
                bands = ["20m"]
                note("no bands", "No band of the file is known; 20m is used.")
            }
        }

        mutating func period() -> [String] {
            var parts: [String] = []
            if has("CONTEST_LENGTH") {
                if let minutes = Int(value("CONTEST_LENGTH")), minutes > 0 {
                    parts.append("durationHours: \((minutes + 59) / 60)")
                    if minutes % 60 != 0 {
                        // The exact length; older apps keep the hours rounded up (MCL-211).
                        parts.append("durationMinutes: \(minutes)")
                    }
                } else {
                    note("CONTEST_LENGTH",
                         "CONTEST_LENGTH=\(value("CONTEST_LENGTH")) is not a positive number of minutes.")
                }
            }
            var periods = false
            if value("PERIOD").uppercased() == "ON", let length = Int(value("PERIOD_LENGTH")), length > 0 {
                // CONTEST_FIRST_HOUR: H, HH, HMM or HHMM; a negative value = from the first QSO (not representable).
                if let hour = Int(value("CONTEST_FIRST_HOUR")), hour >= 0, length >= 5 {
                    let hhmm = hour < 24 ? hour * 100 : hour
                    if hhmm < 2400 && hhmm % 100 < 60 {
                        parts.append("sessions: { start: \"" + String(format: "%04d", hhmm) + "\", minutes: \(length)"
                                     + sessionFlags(perPeriod: true) + " }")
                        periods = true
                    }
                }
                if !periods {
                    note("PERIOD", "Periods (PERIOD_LENGTH=\(length), CONTEST_FIRST_HOUR=\(value("CONTEST_FIRST_HOUR"))) "
                         + "without a fixed start are not mapped.")
                }
            }
            if !periods && dupePerDay {
                // Dupes per UTC day: one-day sessions from midnight; the multipliers count over the contest.
                parts.append("sessions: { start: \"0000\", minutes: 1440 }")
                if !multPerPeriod.isEmpty {
                    note("MULT COUNT PER_PERIOD", "Multipliers per period without contest periods are not mapped.")
                }
            } else if periods && dupePerDay {
                note("DOUBLE_QSO DAY", "Dupes per day in a contest with periods are not mapped (dupes per period).")
            } else if !periods && (dupePerPeriod || !multPerPeriod.isEmpty) {
                note("PERIOD", "Dupes or multipliers per period without contest periods are not mapped.")
            }
            return parts.isEmpty ? [] : ["period: { " + parts.joined(separator: ", ") + " }"]
        }

        func operating() -> [String] {
            guard let minutes = Int(value("MIN_OFF_TIME")), minutes > 0 else { return [] }
            return ["operating:", "  offTime: { minimumMinutes: \(minutes) }"]
        }

        mutating func numbering() -> [String] {
            let kinds = list("QSO_NUMBER").map { $0.uppercased() }
            guard !kinds.isEmpty, kinds.contains(where: { $0 != "ALL" }) else { return [] }
            if kinds.allSatisfy({ $0 == "PER_BAND" }) {
                return ["numbering: { perBand: true }"]
            }
            if kinds.allSatisfy({ $0 == "ALL" || $0 == "PER_BAND" }) {
                note("QSO_NUMBER", "QSO_NUMBER=\(value("QSO_NUMBER")): serials per band only in some categories; "
                     + "mapped to multi-transmitter categories.")
                return ["numbering: { perBand: true, multiOpOnly: true }"]
            }
            note("QSO_NUMBER", "QSO_NUMBER=\(value("QSO_NUMBER")) is not mapped (serials run through the log).")
            return []
        }

        // MARK: exchange

        var phoneOnly: Bool {
            modes.allSatisfy { ["SSB", "FM", "AM"].contains($0) }
        }

        func uniqueId(_ base: String, among taken: [String]) -> String {
            if !taken.contains(base) {
                return base
            }
            var index = 2
            while taken.contains(base + String(index)) {
                index += 1
            }
            return base + String(index)
        }

        mutating func mapReceived() {
            if value("FIELD_RST_VISIBLE").uppercased() != "NO" {
                received.append(Field(id: "rst", type: phoneOnly ? "RS" : "RST", required: true))
            }
            var slotNames: [String] = ["RCVD"]
            for slot in ["RECINFO", "RECINFO2", "RECINFO3"] {
                let visible = value("FIELD_\(slot)_VISIBLE").uppercased()
                if visible == "YES" || visible == "READONLY" {
                    slotNames.append(slot)
                }
            }
            for slot in slotNames {
                let spec = first(value("FIELD_\(slot)_TYPE"), "CUSTOM").uppercased()
                if spec.contains("=") {
                    mapPerDxccSlot(slot, spec: value("FIELD_\(slot)_TYPE"))
                } else {
                    let field = makeField(slot, dxType: spec, workedClass: nil)
                    slots[slot] = [SlotField(id: field.id, dxType: spec)]
                }
            }
        }

        /// `DXCC:^O[KM]$=MULT;!DXCC:^O[KM]$=NR`: one station class and one received field per alternative.
        mutating func mapPerDxccSlot(_ slot: String, spec: String) {
            var alternatives: [(cond: Cond, type: String)] = []
            var failed = false
            for part in spec.split(separator: ";").map({ String($0).trimmingCharacters(in: .whitespaces) }) {
                guard let eq = part.lastIndex(of: "=") else {
                    failed = true
                    break
                }
                let type = part[part.index(after: eq)...].trimmingCharacters(in: .whitespaces).uppercased()
                var test = String(part[..<eq])
                var negate = false
                if test.hasPrefix("!") {
                    negate = true
                    test.removeFirst()
                }
                guard test.uppercased().hasPrefix("DXCC:") else {
                    failed = true
                    break
                }
                let regex = String(test.dropFirst(5))
                let cond: Cond
                if regex == "." || regex == ".*" {
                    cond = Cond()
                } else if let prefixes = prefixList(regex) {
                    cond = dxccCondition(prefixes, own: false)
                } else {
                    failed = true
                    break
                }
                alternatives.append((negate ? cond.negated() : cond, type))
            }
            guard !failed, !alternatives.isEmpty else {
                let firstType = spec.split(separator: ";").first.flatMap { $0.split(separator: "=").last }
                    .map { String($0).uppercased() } ?? "CUSTOM"
                note("per-DXCC field type", "FIELD_\(slot)_TYPE=\(spec) cannot be expressed; one \(firstType) field "
                     + "is used for everybody.")
                let field = makeField(slot, dxType: firstType, workedClass: nil)
                slots[slot] = [SlotField(id: field.id, dxType: firstType)]
                return
            }
            var earlier: [Cond] = []
            var fields: [SlotField] = []
            for alternative in alternatives {
                let classId = uniqueId(Self.classBase(alternative.type), among: classes.map(\.id))
                // A station takes the first matching alternative, so each class excludes the earlier ones.
                var when = alternative.cond
                for previous in earlier {
                    when = when.and(previous.negated())
                }
                classes.append((classId, when))
                let field = makeField(slot, dxType: alternative.type, workedClass: classId)
                fields.append(SlotField(id: field.id, dxType: alternative.type))
                if !alternative.cond.parts.isEmpty {
                    earlier.append(alternative.cond)
                }
            }
            slots[slot] = fields
        }

        static func classBase(_ type: String) -> String {
            switch type {
            case "NR": return "serial"
            case "MULT": return "mult"
            case "CQZONE", "ITUZONE": return "zone"
            case "GRID", "GRID4", "GRID6": return "grid"
            default: return slugify(type, fallback: "other")
            }
        }

        @discardableResult
        mutating func makeField(_ slot: String, dxType: String, workedClass: String?) -> Field {
            let (base, type): (String, String)
            switch dxType {
            case "NR": (base, type) = ("nr", "SERIAL")
            case "GRID", "GRID4", "GRID6": (base, type) = ("grid", "LOCATOR")
            case "CQZONE": (base, type) = ("zone", "CQ_ZONE")
            case "ITUZONE": (base, type) = ("zone", "ITU_ZONE")
            case "NAME": (base, type) = ("name", "TEXT")
            case "CONT": (base, type) = ("cont", "TEXT")
            default: (base, type) = ("exch", "TEXT")
            }
            var field = Field(id: uniqueId(base, among: received.map(\.id)), type: type)
            field.required = yes("FIELD_\(slot)_MANDATORY")
            field.workedClass = workedClass
            if type == "TEXT" {
                if yes("FIELD_\(slot)_NUMERIC") {
                    field.regex = "^[0-9]+$"
                } else if let regex = validationRegex(slot) {
                    field.regex = regex
                }
            }
            received.append(field)
            return field
        }

        /// A single `DEST->RCVD:regex` (RCVD) or a plain regex (RECINFO*) of the slot's check, as a whole-value regex.
        func validationRegex(_ slot: String) -> String? {
            let check = value("FIELD_\(slot)_RGX_CHECK")
            guard !check.isEmpty, !check.contains("CUSTOM_MULT_LIST"), !check.contains(";") else { return nil }
            var regex = check
            if slot == "RCVD" {
                guard check.uppercased().hasPrefix("DEST->RCVD:") else { return nil }
                regex = String(check.dropFirst("DEST->RCVD:".count))
            }
            guard (try? NSRegularExpression(pattern: regex)) != nil, (try? JavaRegex(regex)) != nil else { return nil }
            return Self.wholeValue(regex)
        }

        mutating func mapSent() {
            let line = value("CABRILLO_LINE")
            let tokens: [String] = line.split(separator: ";").map { Self.cabrilloToken(String($0)) }
            let myCall = tokens.firstIndex(of: "MYCALL")
            let call = tokens.lastIndex(of: "CALL")
            if let myCall, let call, myCall < call {
                for token in tokens[(myCall + 1)..<call] {
                    addSent(token)
                }
                for token in tokens[(call + 1)...] {
                    addReceivedColumn(token)
                }
            } else {
                if !line.isEmpty {
                    note("CABRILLO_LINE", "CABRILLO_LINE has no MYCALL … CALL columns; the sent exchange is RST + serial.")
                }
                addSent("SENT")
                addSent("NR")
                receivedOrder = received.map(\.id)
            }
            if sent.isEmpty {
                addSent("SENT")
            }
        }

        /// A condition reads my sent exchange but the Cabrillo line has no exchange column: `exch` becomes a sent
        /// field from the station data (not a Cabrillo column).
        mutating func addOwnExchangeField() {
            guard usesOwnExchange, !sent.contains(where: { $0.id == "exch" }) else { return }
            sentOnly.append(Field(id: "exch", type: "TEXT", source: "FROM_STATION"))
        }

        mutating func addSent(_ token: String) {
            let field: Field
            if token.hasPrefix("*") {
                // A conditional column (`*RGX:…>>A/B`, `*9A>A/B`): one text field from the station data.
                field = Field(id: "exch", type: "TEXT", source: "FROM_STATION")
            } else {
                switch token {
                case "SENT": field = Field(id: "rst", type: phoneOnly ? "RS" : "RST", source: "AUTO_RST")
                case "NR": field = Field(id: "nr", type: "SERIAL", source: "AUTO_SERIAL")
                case "EXCHANGE", "MYDXCC", "STATE", "POWER", "CLASS": field = Field(id: "exch", type: "TEXT",
                                                                                  source: "FROM_STATION")
                case "GRID", "GRID4": field = Field(id: "grid", type: "LOCATOR", source: "FROM_STATION")
                case "MYCQZONE": field = Field(id: "zone", type: "CQ_ZONE", source: "FROM_STATION")
                case "MYITUZONE": field = Field(id: "zone", type: "ITU_ZONE", source: "FROM_STATION")
                case "OPNAME": field = Field(id: "name", type: "TEXT", source: "FROM_STATION")
                case "DUMMY", "NOTHING", "FREQ", "FREQMHZ", "MODE", "DATE", "TIME", "PERIOD", "STN", "":
                    return
                default:
                    note("sent column \(token)", "Sent Cabrillo column '\(token)' is not mapped.")
                    return
                }
            }
            if !sent.contains(where: { $0.id == field.id }) {
                sent.append(field)
            }
        }

        mutating func addReceivedColumn(_ token: String) {
            var ids: [String] = []
            switch token {
            case "RCVD1":
                if received.contains(where: { $0.id == "rst" }) {
                    ids = ["rst"]
                }
            case "RCVD", "RCVD2":
                ids = slots["RCVD"]?.map(\.id) ?? []
            case "RECINFO", "RECINFO2", "RECINFO3":
                ids = slots[token]?.map(\.id) ?? []
            default:
                return
            }
            for id in ids where !receivedOrder.contains(id) {
                receivedOrder.append(id)
            }
        }

        /// A `CABRILLO_LINE` column without its `{F=…}` formatting, `( )` (optional column) and a trailing `*`.
        static func cabrilloToken(_ raw: String) -> String {
            var token = raw.trimmingCharacters(in: .whitespaces)
            if token.hasPrefix("*") {
                return token
            }
            if let brace = token.firstIndex(of: "{") {
                token = String(token[..<brace])
            }
            token = token.trimmingCharacters(in: CharacterSet(charactersIn: "()* "))
            return token.uppercased()
        }

        func exchangeLines() -> [String] {
            func render(_ field: Field, sent isSent: Bool) -> String {
                var parts: [String] = ["id: " + field.id, "type: " + field.type]
                if isSent {
                    parts.append("source: " + (field.source ?? "MANUAL"))
                } else {
                    parts.append("required: " + (field.required ? "true" : "false"))
                    if let workedClass = field.workedClass {
                        parts.append("appliesWhen: { workedClass: \(workedClass) }")
                    }
                    if let regex = field.regex {
                        parts.append("validation: { regex: " + quote(regex) + " }")
                    }
                    if let normalize = field.normalize {
                        parts.append("normalize: " + quote(normalize))
                    }
                }
                return "    - { " + parts.joined(separator: ", ") + " }"
            }
            return ["exchange:", "  sent:"] + (sent + sentOnly).map { render($0, sent: true) }
                + ["  received:"] + received.map { render($0, sent: false) }
        }

        func cabrilloName() -> String {
            var name = first(value("CABRILLO_CONTEST_NAME"), id.uppercased())
            if name.contains("{MODE}") {
                let mode = modes.first ?? "CW"
                name = name.replacingOccurrences(of: "{MODE}", with: mode)
            }
            return name
        }

        // MARK: multipliers

        /// Field id for a multiplier source slot; for a per-DXCC typed slot the field of `prefer` type.
        func fieldId(_ slot: String, prefer: String? = nil) -> SlotField? {
            guard let fields = slots[slot], !fields.isEmpty else { return nil }
            if let prefer, let match = fields.first(where: { $0.dxType == prefer }) {
                return match
            }
            return fields[0]
        }

        mutating func multipliers() -> [String] {
            var lines: [String] = []
            var customSet: String?
            // OWN_MULT_VALID=NO (the DXLog default): my own exchange multiplier (the value in my sent exchange
            // field) does not count. Only listed / field multipliers, not derived ones (DXCC, WPX, zones).
            let ownSent: String? = sent.first(where: { $0.id == "exch" && $0.source == "FROM_STATION" })?.id
            let ownExcluded: Bool = !yes("OWN_MULT_VALID") && ownSent != nil
            var ownApplied = false
            for index in 1...3 {
                let type = value("MULT\(index)_TYPE").uppercased()
                guard !type.isEmpty else { continue }
                let source = value("MULT\(index)_FIELD").uppercased()
                let comments = file.blockComments("MULT\(index)_TYPE").joined(separator: " ")
                var multId: String
                var set: String
                var from: String
                var appliesWhen: String?
                var keyExpression: String?
                if has("MULT\(index)_FX") {
                    guard let translated = Self.csharpKey(value("MULT\(index)_FX")) else {
                        note("MULT FX", "MULT\(index)_FX (a C# expression) is not supported; multiplier \(index) is left out.")
                        continue
                    }
                    keyExpression = translated
                }
                func slotSource(prefer: String?) -> SlotField? {
                    guard ["RCVD", "RECINFO", "RECINFO2", "RECINFO3"].contains(source) else { return nil }
                    return fieldId(source, prefer: prefer)
                }
                switch type {
                case "PFX_AREA", "CONT":
                    // The prefix area (`SM.0`) / the continent of the worked station (MCL-202).
                    (multId, from) = (type == "CONT" ? "continents" : "areas", "callsign")
                    keyExpression = type == "CONT" ? "continent" : "prefixArea"
                    set = openSet("\(Self.setBase(id))_mult\(index)", name: "\(value("CONTESTNAME")) multiplier \(index)")
                case "FX":
                    // A multiplier computed by an expression over a field or the call (MCL-202).
                    if source == "CALLSIGN" {
                        from = "callsign"
                    } else if let slot = slotSource(prefer: "MULT") {
                        from = slot.id
                    } else {
                        note("MULT FX from \(source)", "Multiplier \(index) (FX from \(source)) has no equivalent and is left out.")
                        continue
                    }
                    multId = "mult\(index)"
                    set = openSet("\(Self.setBase(id))_mult\(index)", name: "\(value("CONTESTNAME")) multiplier \(index)")
                case "DXCC":
                    let wae = comments.uppercased().contains("WAE") && !yes("DXCC_DB_USE_ARRL_LIST")
                    (multId, set, from) = ("countries", wae ? "cqww_countries" : "dxcc_entities", "callsign")
                case "WPX":
                    (multId, set, from) = ("prefixes", "wpx_prefixes", "callsign")
                case "CALLSIGN" where source == "CALLSIGN":
                    (multId, set, from) = ("calls", "worked_calls", "callsign")
                case "LASTLETTER" where source == "CALLSIGN":
                    (multId, set, from) = ("letters", "last_letters", "callsign")
                case "CUSTOM" where source == "CALLSIGN" && keyExpression != nil:
                    // A listed multiplier computed from the call (`Helpers.GetLastLetter`).
                    (multId, from) = ("mult\(index)", "callsign")
                    if let existing = customSet {
                        set = existing
                    } else {
                        set = customListSet()
                        customSet = set
                    }
                case "CQZONE", "ITUZONE", "HQ", "CUSTOM", "FIELD", "NUM", "CALLSIGN":
                    let prefer: String? = type == "CQZONE" || type == "ITUZONE" ? type
                        : (type == "HQ" || type == "CALLSIGN" ? nil : "MULT")
                    guard let slot = slotSource(prefer: prefer) else {
                        note("MULT \(type) from \(source)", "Multiplier \(index) (\(type) from \(source)) has no "
                             + "equivalent and is left out.")
                        continue
                    }
                    from = slot.id
                    if let field = received.first(where: { $0.id == slot.id }), let workedClass = field.workedClass {
                        appliesWhen = workedClass
                    }
                    switch type {
                    case "CQZONE": (multId, set) = ("zones", "cq_zones")
                    case "ITUZONE": (multId, set) = ("zones", "itu_zones")
                    case "HQ":
                        (multId, set) = ("hq", "iaru_hq")
                        note("MULT HQ", "Multiplier \(index) (HQ) counts even when a lower multiplier counts.")
                    case "CUSTOM":
                        multId = "mult\(index)"
                        if let existing = customSet {
                            set = existing
                        } else {
                            set = customListSet()
                            customSet = set
                        }
                    default:
                        multId = "mult\(index)"
                        set = openSet("\(Self.setBase(id))_mult\(index)", name: "\(value("CONTESTNAME")) multiplier \(index)")
                        if type == "NUM" {
                            note("MULT NUM", "Multiplier \(index) (NUM): leading zeros are not stripped.")
                        }
                    }
                default:
                    note("MULT \(type)", "Multiplier \(index) (\(type)) has no equivalent and is left out.")
                    continue
                }
                multId = uniqueId(multId, among: Array(multIds.values))
                multCount += 1
                let scope = multScope(value("MULT\(index)_COUNT"), index: index)
                var when = Cond()
                if ownExcluded, let ownSent, ["CUSTOM", "FIELD", "NUM"].contains(type) {
                    when = when.and(Cond("receivedEqualsSent", "{ field: \(from), sent: \(ownSent) }").negated())
                    ownApplied = true
                }
                var extra: [String] = []
                for exception in file.values("MULT\(index)_EXCEPTION") {
                    guard let semicolon = exception.lastIndex(of: ";") else {
                        note("MULT exception", "MULT\(index)_EXCEPTION=\(exception) is unreadable.")
                        continue
                    }
                    let result = exception[exception.index(after: semicolon)...].trimmingCharacters(in: .whitespaces)
                    let test = String(exception[..<semicolon])
                    let kind = result.split(separator: ":").first.map { String($0).uppercased() } ?? ""
                    let cond: Cond
                    switch translate(test) {
                    case .ok(let translated):
                        cond = translated
                    case .unsupported(let construct):
                        note(construct, "MULT\(index)_EXCEPTION=\(exception): \(construct) is not supported.")
                        continue
                    }
                    if kind == "NONE" {
                        when = when.and(cond.negated())
                        continue
                    }
                    // Another source for the QSOs meeting the test: a binding counting into this multiplier.
                    let alternative: (set: String, source: String)?
                    switch kind {
                    case "VALUE" where result.contains(":"):
                        let fixed = String(result[result.index(after: result.firstIndex(of: ":")!)...])
                            .trimmingCharacters(in: .whitespaces).uppercased()
                        if type == "DXCC" && set == "dxcc_entities" {
                            // A WAE entity counted as its DXCC entity (TA1 → TA): the DXCC set already does it (MCL-176).
                            alternative = nil
                            continue
                        }
                        alternative = fixed.isEmpty || type == "DXCC" ? nil
                            : (valueSet(), "value: " + quote(fixed))
                    case "DXCC":
                        alternative = ("dxcc_entities", "from: callsign")
                    case "WPX":
                        alternative = ("wpx_prefixes", "from: callsign")
                    case "PFX_AREA":
                        alternative = (openSet("\(Self.setBase(id))_areas", name: "\(value("CONTESTNAME")) prefix areas"),
                                       "from: callsign, key: prefixArea")
                    case "CUSTOM_MULT_LIST":
                        let listField = type == "CUSTOM" ? from : fieldId("RCVD", prefer: "MULT")?.id
                        if let listField, from != "callsign" || type != "CUSTOM" {
                            let listSet = customSet ?? customListSet()
                            customSet = listSet
                            alternative = (listSet, "from: " + listField)
                        } else {
                            alternative = nil
                        }
                    default:
                        alternative = nil
                    }
                    guard let alternative else {
                        note("MULT exception -> \(kind)", "MULT\(index)_EXCEPTION=\(exception) is not supported.")
                        continue
                    }
                    when = when.and(cond.negated())
                    let extraId = "\(multId)_\(extra.count + 1)"
                    var line = "  - { id: \(extraId), countsAs: \(multId), set: \(alternative.set), \(alternative.source), "
                        + "scope: \(scope)"
                    if let appliesWhen {
                        line += ", appliesWhen: { workedClass: \(appliesWhen) }"
                    }
                    extra.append(line + ", when: \(cond.render()) }")
                }
                if type == "CUSTOM", !listParts.isEmpty {
                    // `[VALID FOR]`: the first part is this binding, the others count into it.
                    var tests: [Cond] = []
                    for part in listParts {
                        switch translate(part.test) {
                        case .ok(let cond): tests.append(cond)
                        case .unsupported(let construct):
                            note(construct, "[VALID FOR=\(part.test)]: \(construct) is not supported (union used).")
                        }
                    }
                    if tests.count == listParts.count {
                        set = listParts[0].set
                        when = when.and(tests[0])
                        for (offset, part) in listParts.enumerated().dropFirst() {
                            var line = "  - { id: \(multId)_v\(offset + 1), countsAs: \(multId), set: \(part.set), "
                                + "from: \(from), scope: \(scope)"
                            if let appliesWhen {
                                line += ", appliesWhen: { workedClass: \(appliesWhen) }"
                            }
                            extra.append(line + ", when: \(tests[offset].render()) }")
                        }
                    } else {
                        set = unionListSet()
                    }
                }
                var text = "  - { id: \(multId), set: \(set), from: \(from), scope: \(scope)"
                if let keyExpression {
                    text += ", key: " + quote(keyExpression)
                }
                if let appliesWhen {
                    text += ", appliesWhen: { workedClass: \(appliesWhen) }"
                }
                if let weights = bandWeights(index, scope: scope) {
                    text += ", bandWeights: " + weights
                }
                if !when.parts.isEmpty {
                    text += ", when: " + when.render()
                }
                if !comments.isEmpty {
                    lines.append("  # " + comments)
                }
                lines.append(text + " }")
                lines += extra
                multIds[index] = multId
            }
            ownMultMapped = ownApplied
            if value("MULT_SUM").uppercased() == "NO" {
                // Multipliers are only shown (e.g. a worked-DXCC window), the score is the QSO points.
            } else if !value("MULT_SUM").isEmpty, value("MULT_SUM").uppercased() != "ALL" {
                note("MULT_SUM", "MULT_SUM=\(value("MULT_SUM")) is not mapped (multipliers are summed over the log).")
            }
            for index in 1...3 {
                for key in ["MULTIPLIER", "REPEAT", "ADD_DXCC", "ADD_WPX"] where has("MULT\(index)_\(key)") {
                    if (key == "ADD_DXCC" || key == "ADD_WPX") && !yes("MULT\(index)_\(key)") { continue }
                    note("MULT \(key)", "MULT\(index)_\(key)=\(value("MULT\(index)_\(key)")) is not mapped.")
                }
            }
            return lines.isEmpty ? [] : ["multipliers:"] + lines + [""]
        }

        mutating func bandWeights(_ index: Int, scope: String) -> String? {
            let entries = file.values("MULT\(index)_BAND_BONUS")
            guard !entries.isEmpty else { return nil }
            var parts: [String] = []
            for entry in entries {
                let items = entry.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
                guard items.count == 2, let band = Self.band(items[0].uppercased()), let factor = Double(items[1]),
                      factor == factor.rounded(), scope.hasPrefix("PER_BAND") else {
                    note("MULT BAND_BONUS", "MULT\(index)_BAND_BONUS=\(entry) is not mapped.")
                    continue
                }
                parts.append("\(band): \(Int(factor))")
            }
            return parts.isEmpty ? nil : "{ " + parts.joined(separator: ", ") + " }"
        }

        mutating func multScope(_ count: String, index: Int) -> String {
            switch count.uppercased() {
            case "PER_BAND": return "PER_BAND"
            case "PER_MODE": return "PER_MODE"
            case "PER_BAND_MODE": return "PER_BAND_MODE"
            case "ALL", "": return "ONCE"
            case let other:
                if other.hasPrefix("PER_PERIOD") {
                    multPerPeriod.append(index)    // checked in period(): needs sessions
                } else {
                    note("MULT COUNT \(other)", "MULT\(index)_COUNT=\(other) is not supported.")
                }
                let rest = other.replacingOccurrences(of: "PER_PERIOD", with: "").replacingOccurrences(of: "__", with: "_")
                    .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
                switch rest {
                case "BAND": return "PER_BAND"
                case "MODE": return "PER_MODE"
                case "BAND_MODE": return "PER_BAND_MODE"
                default: return "ONCE"
                }
            }
        }

        /// `resetMultipliers` / `resetDupes` of the contest periods: DXLog counts dupes per period only with
        /// `DOUBLE_QSO=PER_PERIOD…` and multipliers only with `MULTn_COUNT=PER_PERIOD…`.
        mutating func sessionFlags(perPeriod: Bool) -> String {
            var flags = ""
            if !multPerPeriod.isEmpty {
                flags += ", resetMultipliers: true"
                if multPerPeriod.count < multCount {
                    note("MULT COUNT PER_PERIOD", "Only some multipliers count per period; all are reset per period.")
                }
            }
            if !dupePerPeriod {
                flags += ", resetDupes: false"
            }
            return flags
        }

        static func setBase(_ id: String) -> String {
            "dxlog_" + id.replacingOccurrences(of: "-", with: "_")
        }

        /// The inline `[MULTIPLIERS START]` list → a set + a `CODES` list file in the common list format (MCL-179),
        /// other spellings (`NK{NK;NR}=Norwich`, `Group->G: EF/EFF`) in its `aliases` column. An open set when the
        /// file has no list.
        mutating func customListSet() -> String {
            let setId = Self.setBase(id)
            let name = first(value("WINDOWS_CML_NAME"), value("CONTESTNAME") + " multipliers")
            // Lines outside a `[VALID FOR]` part, then each part's lines.
            var common: [String] = []
            var parts: [(test: String, lines: [String])] = []
            var inPart = false
            for line in file.multiplierLines {
                let upper = line.uppercased()
                if upper.hasPrefix("[VALID FOR") {
                    let test = line.drop(while: { $0 != "=" }).dropFirst().trimmingCharacters(in: CharacterSet(charactersIn: " ]"))
                    parts.append((test, []))
                    inPart = true
                    continue
                }
                if upper.hasPrefix("[END VALID") {
                    inPart = false
                    continue
                }
                if inPart {
                    parts[parts.count - 1].lines.append(line)
                } else {
                    common.append(line)
                }
            }
            guard !parts.isEmpty else {
                return writeList(setId, name: name, lines: common) ?? openSet(setId, name: name)
            }
            // Each part with the common lines: its own set; the multipliers() bindings pick by the test.
            var first: String?
            for (index, part) in parts.enumerated() {
                let partId = "\(setId)_\(index + 1)"
                guard let written = writeList(partId, name: "\(name) (\(index + 1))", lines: common + part.lines) else {
                    continue
                }
                listParts.append((part.test, written))
                if first == nil { first = written }
            }
            return first ?? openSet(setId, name: name)
        }

        /// Writes a `CODES` list (MCL-179) and its set from multiplier list lines; `nil` for no values.
        mutating func writeList(_ setId: String, name: String, lines: [String]) -> String? {
            var keys: [(key: String, label: String, aliases: [String])] = []
            func add(_ key: String, _ label: String, aliases: [String] = []) {
                let clean = key.trimmingCharacters(in: .whitespaces).uppercased()
                guard !clean.isEmpty else { return }
                let others = aliases.map { $0.trimmingCharacters(in: .whitespaces).uppercased() }
                    .filter { !$0.isEmpty && $0 != clean }
                if let index = keys.firstIndex(where: { $0.key == clean }) {
                    for alias in others where !keys[index].aliases.contains(alias) {
                        keys[index].aliases.append(alias)
                    }
                    return
                }
                keys.append((clean, label.trimmingCharacters(in: .whitespaces), others))
            }
            let padding = Int(value("CUSTOM_MULT_LENGTH")) ?? 0
            for line in lines {
                let upper = line.uppercased()
                if upper.hasPrefix("GROUP->") {
                    guard let colon = line.firstIndex(of: ":") else { continue }
                    for item in line[line.index(after: colon)...].split(separator: ",") {
                        let names = item.split(separator: "/").map(String.init)
                        if let key = names.first { add(key, key, aliases: Array(names.dropFirst())) }
                    }
                    continue
                }
                if line.hasPrefix("=") {
                    let range = line.dropFirst().split(separator: "-").map { Int($0.trimmingCharacters(in: .whitespaces)) }
                    if range.count == 2, let low = range[0], let high = range[1], low <= high, high - low < 20_000 {
                        for number in low...high {
                            let key = padding > 0 ? String(format: "%0\(padding)d", number) : String(number)
                            add(key, key)
                        }
                    } else {
                        note("multiplier list range", "Multiplier list line '\(line)' is not a number range.")
                    }
                    continue
                }
                guard let eq = line.firstIndex(of: "=") else {
                    add(line, line)
                    continue
                }
                var key = String(line[..<eq])
                var aliases: [String] = []
                if let brace = key.firstIndex(of: "{") {
                    aliases = key[key.index(after: brace)...].replacingOccurrences(of: "}", with: "")
                        .split(separator: ";").map(String.init)
                    key = String(key[..<brace])
                }
                add(key, String(line[line.index(after: eq)...]), aliases: aliases)
            }
            guard !keys.isEmpty else { return nil }
            let withAliases = keys.contains { !$0.aliases.isEmpty }
            let list = ContestList(
                id: setId, type: .CODES,
                metadata: .init(name: name, description: "Generated by the DXLog import from the contest file's multiplier list."),
                columns: withAliases ? ["code", "name", "aliases"] : ["code", "name"],
                entries: keys.map { entry in
                    withAliases ? [entry.key, entry.label, entry.aliases.joined(separator: " ")] : [entry.key, entry.label]
                })
            files[setId + ".yml"] = list.yaml()
            sets[setId] = """
                schemaVersion: 1
                id: \(setId)
                kind: FIXED
                keyType: TEXT
                enumerable: true
                metadata: { name: \(quote(name)), description: "Generated by the DXLog import from the contest file's multiplier list." }
                valuesFile: \(setId).yml

                """
            return setId
        }

        /// All parts of a `[VALID FOR]` list as one set (when a part's test has no equivalent).
        mutating func unionListSet() -> String {
            let setId = Self.setBase(id)
            note("conditional multiplier list", "The multiplier list has [VALID FOR] parts; their union is used.")
            let lines = file.multiplierLines.filter {
                !$0.uppercased().hasPrefix("[VALID FOR") && !$0.uppercased().hasPrefix("[END VALID")
            }
            return writeList(setId, name: first(value("WINDOWS_CML_NAME"), value("CONTESTNAME") + " multipliers"),
                             lines: lines) ?? openSet(setId, name: setId)
        }

        /// The open set for the fixed values of the multiplier exceptions (`VALUE:DX`).
        mutating func valueSet() -> String {
            let setId = Self.setBase(id) + "_values"
            if sets[setId] == nil {
                _ = openSet(setId, name: "\(value("CONTESTNAME")) fixed multiplier values")
            }
            return setId
        }

        mutating func openSet(_ setId: String, name: String) -> String {
            sets[setId] = """
                schemaVersion: 1
                id: \(setId)
                kind: FIXED
                keyType: TEXT
                enumerable: false
                metadata: { name: \(quote(name)), description: "Open set generated by the DXLog import; replace it with the list of valid values when you have one." }
                validation: { keyPattern: "^[A-Z0-9/]{1,12}$" }

                """
            return setId
        }

        // MARK: points

        mutating func points() -> [String] {
            let type = first(value("POINTS_TYPE"), "CALC").uppercased()
            var lines: [String] = ["  qsoPoints:", "    mode: FIRST_MATCH"]
            var rules: [String] = []
            if type == "QRB" || type.hasPrefix("QRB+") || type.hasPrefix("QRB_") {
                guard let grid = received.first(where: { $0.type == "LOCATOR" }) else {
                    note("POINTS_TYPE \(type)", "POINTS_TYPE=\(type) needs a received locator field; 1 point per QSO.")
                    return lines + ["    default: 1"]
                }
                if type.hasSuffix("+CALCF"), let calc = calcRules(grid: grid.id) {
                    // POINTS_CALC_F: the first matching formula (MCL-202). QRB_EXCHANGE takes my grid from the
                    // exchange; MCL uses the station grid (the same in practice).
                    return lines + ["    default: 0", "    rules:"] + calc + pointFactors()
                }
                if type != "QRB" {
                    note("POINTS_TYPE \(type)", "POINTS_TYPE=\(type): the POINTS_CALC_F formulas are not mapped; "
                         + "1 point per km is used.")
                }
                rules.append("      - { when: {}, value: { perKm: { field: \(grid.id), factor: 1, round: CEIL, min: 1 } } }")
                return lines + ["    default: 0", "    rules:"] + rules
            }
            if type != "CALC" {
                note("POINTS_TYPE \(type.split(separator: "(").first.map(String.init) ?? type)",
                     "POINTS_TYPE=\(type) is not supported; 1 point per QSO.")
                return lines + ["    default: 1"]
            }
            let entries = file.entries.filter { $0.key == "POINTS_FIELD_BAND_MODE" }
            if entries.isEmpty {
                lines.append("    default: 1")
            } else {
                lines.append("    default: 0")
                for entry in entries {
                    for comment in entry.comments {
                        rules.append("      # " + comment)
                    }
                    rules.append(pointRule(entry.value))
                }
                lines.append("    rules:")
                lines += rules
            }
            lines += pointFactors()
            return lines
        }

        /// One `POINTS_FIELD_BAND_MODE=src;dest;band;mode;points[;extra]` → a rule (or a TODO comment).
        mutating func pointRule(_ text: String) -> String {
            let parts = text.split(separator: ";", omittingEmptySubsequences: false)
                .map { String($0).trimmingCharacters(in: .whitespaces) }
            func skip(_ construct: String) -> String {
                note(construct, "POINTS_FIELD_BAND_MODE=\(text): \(construct) is not supported (rule left out).")
                return "      # TODO(dxlog): POINTS_FIELD_BAND_MODE=\(text) — \(construct)"
            }
            guard parts.count >= 5 else { return skip("short POINTS_FIELD_BAND_MODE") }
            var when = Cond()
            for index in [0, 1] + (parts.count > 5 ? [5] : []) {
                switch translate(parts[index]) {
                case .ok(let cond): when = when.and(cond)
                case .unsupported(let construct): return skip(construct)
                }
            }
            switch bandCondition(parts[2]) {
            case .ok(let cond): when = when.and(cond)
            case .unsupported(let construct): return skip(construct)
            }
            switch modeCondition(parts[3]) {
            case .ok(let cond): when = when.and(cond)
            case .unsupported(let construct): return skip(construct)
            }
            guard var points = Int(parts[4]) else { return skip("points expression") }
            var remark = ""
            if points < 0 {
                // DXLog's negative points: a QSO that does not count. In MCL that is a rule worth 0 points.
                points = 0
                remark = "   # DXLog: \(parts[4]) (QSO does not count)"
            }
            return "      - { when: \(when.render()), value: { fixed: \(points) } }" + remark
        }

        /// `POINTS_CALC_F=<test>;<points>[;<band>[;<distance test>]]` → FIRST_MATCH rules (MCL-202): the points are
        /// a number or a formula of the distance (`VALUE` = km), the distance test (`QRB>500&&QRB<=2500`) a
        /// `distanceMatches`. `nil` when a part has no equivalent (the caller keeps the TODO).
        mutating func calcRules(grid: String) -> [String]? {
            var rules: [String] = []
            for entry in file.values("POINTS_CALC_F") {
                let parts = entry.split(separator: ";", omittingEmptySubsequences: false)
                    .map { String($0).trimmingCharacters(in: .whitespaces) }
                guard parts.count >= 2 else { return nil }
                var when = Cond()
                switch translate(parts[0]) {
                case .ok(let cond): when = when.and(cond)
                case .unsupported: return nil
                }
                if parts.count > 2 {
                    switch bandCondition(parts[2]) {
                    case .ok(let cond): when = when.and(cond)
                    case .unsupported: return nil
                    }
                }
                if parts.count > 3, !parts[3].isEmpty {
                    guard let test = Self.distanceExpression(parts[3]) else { return nil }
                    when = when.and(Cond("distanceMatches", "{ field: \(grid), expr: \(quote(test)) }"))
                }
                let value: String
                if let number = Double(parts[1]) {
                    value = "{ fixed: \(max(0, Int(number.rounded()))) }"
                } else if parts[1].uppercased() == "VALUE" {
                    value = "{ perKm: { field: \(grid), factor: 1, round: CEIL, min: 1 } }"
                } else if let formula = Self.distanceExpression(parts[1]) {
                    value = "{ perKm: { field: \(grid), factor: 1, formula: \(quote(formula)) } }"
                } else {
                    return nil
                }
                rules.append("      - { when: \(when.render()), value: \(value) }")
            }
            return rules.isEmpty ? nil : rules
        }

        /// A DXLog distance formula / test in the MCL expression language: `VALUE` / `QRB` → `km`, `Floor`,
        /// `Ceiling`, `Round`, `Math.` dropped; `nil` for anything else.
        static func distanceExpression(_ text: String) -> String? {
            var out = text.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "Math.", with: "")
            for (from, to) in [("VALUE", "km"), ("QRB", "km"), ("Floor(", "floor("), ("Ceiling(", "ceil("),
                               ("Round(", "round(")] {
                out = out.replacingOccurrences(of: from, with: to)
            }
            let words = out.components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
            guard words.allSatisfy({ ["km", "floor", "ceil", "round"].contains($0) }),
                  out.unicodeScalars.allSatisfy({ CharacterSet(charactersIn: "0123456789.+-*/()<>=&|! ").contains($0)
                      || CharacterSet.letters.contains($0) }) else { return nil }
            return out
        }

        mutating func pointFactors() -> [String] {
            var lines: [String] = []
            for entry in file.values("POINTS_BAND_BONUS") {
                let items = entry.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
                guard items.count == 2, let band = Self.band(items[0].uppercased()), let factor = Double(items[1]) else {
                    note("POINTS_BAND_BONUS", "POINTS_BAND_BONUS=\(entry) is not mapped.")
                    continue
                }
                lines.append("      - { when: { bandIn: [\(band)] }, factor: \(Self.number(factor)) }")
            }
            return lines.isEmpty ? [] : ["    factors:"] + lines
        }

        mutating func totalFormula(hasMultipliers: Bool) -> String {
            let fx = value("SCORE_TOTAL_FX")
            guard !fx.isEmpty else { return hasMultipliers ? "qsoPoints * multTotal" : "qsoPoints" }
            var text = fx.replacingOccurrences(of: " ", with: "")
            text = text.replacingOccurrences(of: "$FIELDVALUE.Points", with: "qsoPoints")
            text = Self.ifToMax(text)
            for index in 1...3 {
                let name = "$FIELDVALUE.Mult\(index)"
                guard text.contains(name) else { continue }
                guard let multId = multIds[index] else {
                    note("SCORE_TOTAL_FX", "SCORE_TOTAL_FX=\(fx) uses Mult\(index), which is not mapped.")
                    return hasMultipliers ? "qsoPoints * multTotal" : "qsoPoints"
                }
                text = text.replacingOccurrences(of: name, with: "mult." + multId)
            }
            let allowed = CharacterSet(charactersIn: "0123456789.,+-*/() _").union(.letters)
            if text.contains("$") || text.contains("If(") || !text.unicodeScalars.allSatisfy(allowed.contains) {
                note("SCORE_TOTAL_FX", "SCORE_TOTAL_FX=\(fx) is not supported.")
                return hasMultipliers ? "qsoPoints * multTotal" : "qsoPoints"
            }
            return text
        }

        /// `If(x<1,1,x)` (and `If(x<N,N,x)`) is `max(N,x)` — the only `If` form the DXLog files use.
        static func ifToMax(_ text: String) -> String {
            let pattern = #"If\(([A-Za-z0-9_.$]+)<([0-9]+),\2,\1\)"#
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
            let range = NSRange(text.startIndex..., in: text)
            return regex.stringByReplacingMatches(in: text, range: range, withTemplate: "max($2,$1)")
        }

        // MARK: dupe and other keys

        mutating func dupe() -> String {
            let kind = first(value("DOUBLE_QSO"), "PER_BAND").uppercased()
            var parts: [String] = []
            switch kind {
            case "PER_BAND", "PER_MODE", "PER_BAND_MODE":
                parts.append("scope: " + kind)
            case "PER_BAND_MODE_RCVD", "PER_BAND_MODE_RECINFO":
                parts.append("scope: PER_BAND_MODE")
                if let field = fieldId(kind.hasSuffix("RCVD") ? "RCVD" : "RECINFO") {
                    parts.append("byField: " + field.id)
                }
            case "PER_MINUTE_DIFFERENCE":
                parts.append("scope: PER_BAND_MODE")
                if let minutes = Int(value("DOUBLE_QSO_MINUTE_DIFFERENCE")), minutes > 0 {
                    parts.append("reworkMinutes: \(minutes)")
                }
            default:
                var rest = kind
                for part in ["PER_PERIOD", "PER_", "_DAY", "_RCVD", "_RECINFO"] {
                    rest = rest.replacingOccurrences(of: part, with: "_")
                }
                rest = rest.split(separator: "_").joined(separator: "_")
                let scope = ["BAND": "PER_BAND", "MODE": "PER_MODE", "BAND_MODE": "PER_BAND_MODE"][rest] ?? "ONCE"
                if kind.contains("_RCVD") || kind.contains("_RECINFO") {
                    note("DOUBLE_QSO \(kind)", "DOUBLE_QSO=\(kind): the received field is not part of the dupe; "
                         + "dupes \(scope).")
                } else if kind.hasPrefix("PER_PERIOD") {
                    dupePerPeriod = true    // checked in period(): needs sessions
                } else if kind.hasSuffix("_DAY") {
                    dupePerDay = true
                } else {
                    note("DOUBLE_QSO \(kind)", "DOUBLE_QSO=\(kind) is not supported; dupes \(scope).")
                }
                parts.append("scope: " + scope)
            }
            for key in ["DOUBLE_QSO_RULE_DURATION", "MIN_VALID_QSO_DIFFERENCE"] {
                if let minutes = Int(value(key)), minutes > 0 {
                    if key == "DOUBLE_QSO_RULE_DURATION", !parts.contains(where: { $0.hasPrefix("reworkMinutes") }) {
                        parts.append("reworkMinutes: \(minutes)")
                    } else {
                        note(key, "\(key)=\(minutes) is not mapped.")
                    }
                }
            }
            return "dupe: { " + parts.joined(separator: ", ") + " }"
        }

        mutating func otherKeys() {
            if has("CABRILLO_QTC_LINE") || file.entries.contains(where: { $0.key.hasPrefix("QTC") }) {
                note("QTC", "QTC traffic is not mapped (add scoring.qtc by hand).")
            }
            let fieldMultipliers = (1...3).contains { ["CUSTOM", "FIELD", "NUM"].contains(value("MULT\($0)_TYPE").uppercased()) }
            if fieldMultipliers && !yes("OWN_MULT_VALID") && !ownMultMapped {
                note("OWN_MULT_VALID", "OWN_MULT_VALID is NO: a station with my own exchange multiplier counts in "
                     + "DXLog as no multiplier; not mapped.")
            }
            // FIELD_<slot>_[CHECK_]FORMAT_FX: a `normalize` expression on the slot's received fields (MCL-202).
            for slot in ["RCVD", "RECINFO", "RECINFO2", "RECINFO3"] {
                let fxs = ["FIELD_\(slot)_CHECK_FORMAT_FX", "FIELD_\(slot)_FORMAT_FX"].map(value).filter { !$0.isEmpty }
                guard !fxs.isEmpty else { continue }
                let translated = fxs.map(Self.fieldNormalize)
                guard translated.allSatisfy({ $0 != nil }), let ids = slots[slot]?.map(\.id), !ids.isEmpty else {
                    note("FIELD FX", "FIELD_\(slot) FX formatting (\(fxs.joined(separator: "; "))) is not mapped.")
                    continue
                }
                // CHECK runs before FORMAT in DXLog: the FORMAT expression over the CHECK result.
                var expression = "value"
                for item in translated.compactMap({ $0 }) {
                    expression = item.replacingOccurrences(of: "value", with: expression)
                }
                for index in received.indices where ids.contains(received[index].id) {
                    received[index].normalize = expression
                }
            }
        }

        // MARK: conditions

        enum Translation {
            case ok(Cond)
            case unsupported(String)

            func negatedIf(_ negate: Bool) -> Translation {
                guard negate, case .ok(let cond) = self else { return self }
                return .ok(cond.negated())
            }
        }

        mutating func translate(_ raw: String) -> Translation {
            var text = raw.trimmingCharacters(in: .whitespaces)
            if text.isEmpty || text.uppercased() == "ALL" {
                return .ok(Cond())
            }
            var negate = false
            if text.hasPrefix("!") {
                negate = true
                text.removeFirst()
            }
            if text.uppercased().hasPrefix("FX(") {
                return .unsupported("FX() expression")
            }
            let keyPattern = Self.compile(#"^((?:CONFIG|SOURCE|DEST)->[A-Za-z0-9_]+)(\{[^}]*\})?:(.*)$"#)
            guard let match = keyPattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let leftRange = Range(match.range(at: 1), in: text),
                  let rightRange = Range(match.range(at: 3), in: text) else {
                return .unsupported("unreadable condition")
            }
            if match.range(at: 2).location != NSNotFound {
                return .unsupported("formatting suffix {F=…}")
            }
            let left = String(text[leftRange]).uppercased()
            let right = String(text[rightRange])
            let pieces = left.components(separatedBy: "->")
            let origin = pieces[0]
            let key = pieces[1]
            let rightUpper = right.uppercased()
            let rightIsKey = rightUpper.range(of: #"^(CONFIG|SOURCE|DEST)->[A-Z0-9_]+$"#, options: .regularExpression) != nil
            var cond: Cond
            if rightUpper.range(of: #"^(CONFIG|SOURCE|DEST)->"#, options: .regularExpression) != nil && !rightIsKey {
                return .unsupported("extension suffix")
            }
            if rightIsKey {
                let other = rightUpper.components(separatedBy: "->")
                let pair = Set([origin, other[0]])
                if key == other[1] && pair == ["SOURCE", "DEST"] && key == "DXCC" {
                    cond = Cond("ownDxcc", "true")
                } else if key == other[1] && pair == ["SOURCE", "DEST"] && key == "CONT" {
                    cond = Cond("sameContinent", "true")
                } else if pair == ["CONFIG", "DEST"], let received = Self.receivedSlot(origin == "DEST" ? key : other[1]),
                          (origin == "CONFIG" ? key : other[1]) == "EXCHANGE", let field = fieldId(received) {
                    // My own exchange equals the received field (`CONFIG->EXCHANGE:DEST->RCVD`).
                    usesOwnExchange = true
                    cond = Cond("receivedEqualsSent", "{ field: \(field.id), sent: exch }")
                } else {
                    return .unsupported("comparison \(origin)->\(key):\(other[0])->\(other[1])")
                }
                return .ok(negate ? cond.negated() : cond)
            }
            guard (try? NSRegularExpression(pattern: right)) != nil else {
                return .unsupported("invalid regex")
            }
            if origin == "CONFIG" {
                if let mapped = configCondition(key, right) {
                    return .ok(negate ? mapped.negated() : mapped)
                }
                guard key == "EXCHANGE", (try? JavaRegex(right)) != nil else {
                    return .unsupported("CONFIG->\(key) condition")
                }
                usesOwnExchange = true
                cond = Cond("sentMatches", "{ field: exch, regex: \(quote(Self.wholeValue(right))) }")
                return .ok(negate ? cond.negated() : cond)
            }
            switch (origin, key) {
            case (_, "DXCC"):
                guard let prefixes = prefixList(right) else {
                    return .unsupported(countries == nil ? "DXCC regex that is not a plain prefix list"
                                        : "DXCC regex matching no entity")
                }
                cond = dxccCondition(prefixes, own: origin == "SOURCE")
            case (_, "CONT"):
                let continents = ["EU", "NA", "SA", "AS", "AF", "OC", "AN"].filter { Self.search(right, $0) }
                if continents.isEmpty {
                    return .unsupported("continent regex without a continent")
                }
                let name = origin == "SOURCE" ? "ownContinentIs" : "continentIs"
                cond = Self.anyOf(continents.count == 7 ? [] : continents.map { Cond(name, $0) })
            case ("DEST", "CALL"):
                let maritime = ["/[AM]M$", "/MM$", "/(AM|MM)$", "/(MM|AM)$", "/[MA]M$"]
                if maritime.contains(right.uppercased()) {
                    cond = Cond("workedMaritimeMobile", "true")
                } else {
                    guard (try? JavaRegex(right)) != nil else { return .unsupported("DEST->CALL regex") }
                    cond = Cond("callMatches", quote(Self.wholeValue(right)))
                }
            case ("SOURCE", "CALL"):
                guard (try? JavaRegex(right)) != nil else { return .unsupported("SOURCE->CALL condition") }
                cond = Cond("ownCallMatches", quote(Self.wholeValue(right)))
            case (_, "PFX_AREA"):
                guard (try? JavaRegex(right)) != nil else { return .unsupported("\(origin)->PFX_AREA condition") }
                cond = Cond(origin == "SOURCE" ? "ownPrefixAreaMatches" : "prefixAreaMatches", quote(Self.wholeValue(right)))
            case ("DEST", "TIME_HOUR"):
                let hours = (0..<24).filter { Self.search(right, String($0)) }
                guard !hours.isEmpty else { return .unsupported("TIME_HOUR regex without an hour") }
                cond = Self.anyOf(hours.count == 24 ? [] : Self.windows(hours).map { Cond("timeBetween", quote($0)) })
            case ("DEST", "MODE"):
                return modeCondition(right).negatedIf(negate)
            case ("DEST", "RCVD"), ("DEST", "RECINFO"), ("DEST", "RECINFO2"), ("DEST", "RECINFO3"):
                guard let field = fieldId(key) else { return .unsupported("DEST->\(key) without the field") }
                if right.contains("CUSTOM_MULT_LIST") {
                    return .unsupported("CUSTOM_MULT_LIST test")
                }
                if right == "^$" {
                    cond = Cond(parts: [.not(Cond("fieldPresent", field.id))])
                } else {
                    guard (try? JavaRegex(right)) != nil else { return .unsupported("invalid regex") }
                    cond = Cond("fieldMatches", "{ field: \(field.id), regex: \(quote(Self.wholeValue(right))) }")
                }
            default:
                return .unsupported("\(origin)->\(key) condition")
            }
            return .ok(negate ? cond.negated() : cond)
        }

        /// The primary prefixes a DXCC regex matches (all known ones searched, else the regex expanded).
        func prefixList(_ regex: String) -> [String]? {
            guard let countries else { return Self.expand(regex) }
            guard (try? NSRegularExpression(pattern: regex)) != nil else { return nil }
            let matching = countries.prefixes.filter { Self.search(regex, $0) }
            return matching.isEmpty ? nil : matching
        }

        /// DXCC prefixes → `entityIn` / `ownEntityIn` (all numbers known) or `dxccIn` / `ownDxccIn`.
        func dxccCondition(_ prefixes: [String], own: Bool) -> Cond {
            if let countries {
                let numbers = prefixes.map { countries.numbers[$0] }
                if !numbers.isEmpty, numbers.allSatisfy({ $0 != nil }) {
                    var unique: [Int] = []
                    for number in numbers.compactMap({ $0 }) where !unique.contains(number) {
                        unique.append(number)
                    }
                    return Cond(own ? "ownEntityIn" : "entityIn", "[" + unique.map(String.init).joined(separator: ", ") + "]")
                }
            }
            let items = prefixes.map { $0.range(of: "^[A-Z0-9]+$", options: .regularExpression) != nil ? $0 : quote($0) }
            return Cond(own ? "ownDxccIn" : "dxccIn", "[" + items.joined(separator: ", ") + "]")
        }

        mutating func bandCondition(_ raw: String) -> Translation {
            let text = raw.trimmingCharacters(in: .whitespaces)
            if text.isEmpty || text.uppercased() == "ALL" {
                return .ok(Cond())
            }
            let matching: [String]
            if text.allSatisfy(\.isNumber) {
                matching = dxBands.filter { $0 == text }
            } else {
                guard (try? NSRegularExpression(pattern: text)) != nil else { return .unsupported("invalid band regex") }
                matching = dxBands.filter { Self.search(text, $0) }
            }
            let mapped = matching.compactMap(Self.band)
            if mapped.isEmpty {
                return .unsupported("band regex without a contest band")
            }
            if Set(mapped) == Set(bands) {
                return .ok(Cond())
            }
            return .ok(Cond("bandIn", "[" + mapped.joined(separator: ", ") + "]"))
        }

        mutating func modeCondition(_ raw: String) -> Translation {
            let text = raw.trimmingCharacters(in: .whitespaces)
            if text.isEmpty || text.uppercased() == "ALL" {
                return .ok(Cond())
            }
            guard (try? NSRegularExpression(pattern: text)) != nil else { return .unsupported("invalid mode regex") }
            let candidates = dxModes + ["CW", "SSB", "FM", "AM", "RTTY", "PSK31", "PSK63", "FT8", "FT4"]
            var mapped: [String] = []
            for mode in candidates where Self.search(text, mode) {
                let name = Self.mode(mode)
                if !mapped.contains(name) {
                    mapped.append(name)
                }
            }
            mapped = mapped.filter(modes.contains)
            if mapped.isEmpty {
                return .unsupported("mode regex without a contest mode")
            }
            if Set(mapped) == Set(modes) {
                return .ok(Cond())
            }
            return .ok(Self.anyOf(mapped.map { Cond("mode", $0) }))
        }

        static func compile(_ pattern: String) -> NSRegularExpression {
            do {
                return try NSRegularExpression(pattern: pattern)
            } catch {
                preconditionFailure("fixed pattern must compile: \(error)")
            }
        }

        /// .NET `Regex.IsMatch`: the regex found anywhere in the text.
        static func search(_ pattern: String, _ text: String) -> Bool {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return false }
            return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
        }

        /// A search regex as a whole-value regex (the definition's regexes must match the whole value).
        /// A `CONFIG->…` test on my own station other than the exchange: my DXCC entity, my call, or a category of
        /// the contest setup (`ownCategoryMatches`). `nil` when it has no equivalent.
        mutating func configCondition(_ key: String, _ regex: String) -> Cond? {
            guard (try? JavaRegex(regex)) != nil else { return nil }
            switch key {
            case "DXCC":
                guard let prefixes = prefixList(regex) else { return nil }
                return dxccCondition(prefixes, own: true)
            case "CALL", "CALLSIGN":
                return Cond("ownCallMatches", quote(Self.wholeValue(regex)))
            case "CLASS", "POWER":
                // DXLog's power class: QRP / LOW / HIGH (other classes, e.g. ARRL Field Day 1A, have no equivalent).
                let powers = ["QRP", "LOW", "HIGH"].filter { Self.search(regex, $0) }
                guard !powers.isEmpty, key == "POWER" || regex.uppercased().contains(powers[0]) else { return nil }
                return Cond("ownCategoryMatches", "{ field: POWER, regex: \(quote(powers.joined(separator: "|"))) }")
            case "OVERLAY", "STATION":
                return Cond("ownCategoryMatches", "{ field: \(key), regex: \(quote(Self.wholeValue(regex))) }")
            default:
                return nil
            }
        }

        /// A DXLog `MULTn_FX` C# expression as an MCL key expression (MCL-202), `nil` when it is not one of the
        /// supported shapes: `$FIELDVALUE` with `.Substring(a[,b])`, `.PadLeft(n,'0')`, `.ToUpper()`, `.Trim()`,
        /// a `"text"+` prefix, `Helpers.GetLastLetter($FIELDVALUE)`.
        static func csharpKey(_ fx: String) -> String? {
            var text = fx.trimmingCharacters(in: .whitespaces)
            if text == "Helpers.GetLastLetter($FIELDVALUE)" || text == "Helpers.GetLastLetterPure($FIELDVALUE)" {
                return "lastLetter(value)"
            }
            var prefix: String?
            if let match = text.range(of: #"^"([A-Za-z0-9]*)"\s*\+\s*"#, options: .regularExpression) {
                prefix = String(text[match]).components(separatedBy: "\"")[1]
                text = String(text[match.upperBound...])
            }
            guard text.hasPrefix("$FIELDVALUE") else { return nil }
            text.removeFirst("$FIELDVALUE".count)
            var expression = "value"
            let method = try? NSRegularExpression(pattern: #"^\.(Substring|PadLeft|ToUpper|Trim)\(([^()]*)\)"#)
            while !text.isEmpty {
                guard let method, let match = method.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                      let nameRange = Range(match.range(at: 1), in: text), let argsRange = Range(match.range(at: 2), in: text),
                      let whole = Range(match.range, in: text) else { return nil }
                let args = text[argsRange].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                switch String(text[nameRange]) {
                case "Substring":
                    guard let start = args.first.flatMap({ Int($0) }) else { return nil }
                    let skipped = start == 0 ? expression : "skip(\(expression), \(start))"
                    if args.count == 2 {
                        guard let length = Int(args[1]) else { return nil }
                        expression = "left(\(skipped), \(length))"
                    } else {
                        expression = skipped
                    }
                case "PadLeft":
                    guard args.count == 2, let width = Int(args[0]), args[1] == "'0'" else { return nil }
                    expression = "pad(\(expression), \(width))"
                case "ToUpper":
                    expression = "upper(\(expression))"
                default:    // Trim: the values are trimmed already
                    break
                }
                text = String(text[whole.upperBound...])
            }
            if let prefix {
                expression = "concat('\(prefix)', \(expression))"
            }
            return expression
        }

        /// A DXLog field FX (`FIELD_…_FORMAT_FX`) as a `normalize` expression, `nil` when not supported (MCL-202).
        static func fieldNormalize(_ fx: String) -> String? {
            switch fx.replacingOccurrences(of: " ", with: "") {
            case "Helpers.Canada13($FIELDVALUE)": return "alias(value, 'NF=NL;LB=NL')"
            case "Helpers.PadNumber3($FIELDVALUE)": return "pad(value, 3)"
            case "Helpers.PadNumber2($FIELDVALUE)": return "pad(value, 2)"
            default: return fx.contains(">>") ? nil : csharpKey(fx)
            }
        }

        /// `RCVD`, `RECINFO`, `RECINFO2`, `RECINFO3` (a received slot), otherwise `nil`.
        static func receivedSlot(_ key: String) -> String? {
            ["RCVD", "RECINFO", "RECINFO2", "RECINFO3"].contains(key) ? key : nil
        }

        static func wholeValue(_ regex: String) -> String {
            if regex.hasPrefix("^") && regex.hasSuffix("$") && !regex.contains("|") {
                return regex
            }
            return ".*(?:" + regex + ").*"
        }

        static func anyOf(_ items: [Cond]) -> Cond {
            switch items.count {
            case 0: return Cond()
            case 1: return items[0]
            default: return Cond(parts: [.anyOf(items)])
            }
        }

        /// Hours of the day → `HHMM-HHMM` windows (a run through midnight is one window).
        static func windows(_ hours: [Int]) -> [String] {
            var runs: [(Int, Int)] = []
            for hour in hours.sorted() {
                if let last = runs.last, last.1 == hour - 1 {
                    runs[runs.count - 1].1 = hour
                } else {
                    runs.append((hour, hour))
                }
            }
            if runs.count > 1, let firstRun = runs.first, let lastRun = runs.last, firstRun.0 == 0, lastRun.1 == 23 {
                runs[runs.count - 1].1 = firstRun.1
                runs.removeFirst()
            }
            return runs.map { String(format: "%02d00-%02d59", $0.0, $0.1) }
        }

        // MARK: helpers

        static func band(_ text: String) -> String? {
            let map: [String: String] = ["160": "160m", "80": "80m", "60": "60m", "40": "40m", "30": "30m",
                                         "20": "20m", "17": "17m", "15": "15m", "12": "12m", "10": "10m",
                                         "50": "6m", "70": "4m", "144": "2m", "222": "1.25m", "432": "70cm", "902": "33cm",
                                         "1296": "23cm", "2300": "13cm", "2320": "13cm", "3400": "9cm",
                                         "5650": "6cm", "5760": "6cm", "10G": "3cm", "24G": "1.25cm",
                                         "47G": "6mm", "76G": "4mm", "122G": "2.5mm", "134G": "2mm", "241G": "1mm"]
            return map[text.uppercased()]
        }

        static func mode(_ text: String) -> String {
            switch text.uppercased() {
            case "CW": return "CW"
            case "SSB", "USB", "LSB", "PH": return "SSB"
            case "FM": return "FM"
            case "AM": return "AM"
            case "RTTY", "RTTYM": return "RTTY"
            case let psk where psk.hasPrefix("PSK") || psk.hasPrefix("BPSK"): return "PSK"
            case "FT8": return "FT8"
            case "FT4": return "FT4"
            case "FT2": return "FT2"
            case "JT65": return "JT65"
            case "Q65": return "Q65"
            default: return "DIGITAL"
            }
        }

        static func number(_ value: Double) -> String {
            value == value.rounded() ? String(Int(value)) : String(value)
        }

        func first(_ values: String...) -> String {
            values.first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
        }

        // MARK: regex → prefix list

        /// The finite set of strings a simple regex matches (`^O[KM]$`, `^(K|KH6|KL)$`, `^A$|^B$`), or `nil` when
        /// the regex is not such a list (an alternative not anchored at both ends, `.`, `*`, `+`…).
        static func expand(_ regex: String) -> [String]? {
            var parser = ListParser(Array(regex))
            guard let items = parser.alternatives(), parser.atEnd else { return nil }
            var out: [String] = []
            for item in items {
                guard item.hasPrefix("^"), item.hasSuffix("$"), item.count > 2 else { return nil }
                let body = String(item.dropFirst().dropLast())
                guard !body.contains("^"), !body.contains("$") else { return nil }
                if !out.contains(body) {
                    out.append(body)
                }
            }
            return out.isEmpty ? nil : out
        }
    }

    /// Recursive descent over the regex subset of `expand` (`|`, `( )`, `(?: )`, `[ ]`, `?`, literals, `^`, `$`).
    private struct ListParser {
        let chars: [Character]
        var index = 0
        static let limit = 2_000

        init(_ chars: [Character]) {
            self.chars = chars
        }

        var atEnd: Bool { index >= chars.count }

        mutating func alternatives() -> [String]? {
            var out: [String] = []
            guard let first = sequence() else { return nil }
            out += first
            while index < chars.count, chars[index] == "|" {
                index += 1
                guard let next = sequence() else { return nil }
                out += next
            }
            return out.count > Self.limit ? nil : out
        }

        mutating func sequence() -> [String]? {
            var out: [String] = [""]
            while index < chars.count, chars[index] != "|", chars[index] != ")" {
                guard var atom = atom() else { return nil }
                if index < chars.count, chars[index] == "?" {
                    index += 1
                    atom.append("")
                }
                var next: [String] = []
                for prefix in out {
                    for suffix in atom {
                        next.append(prefix + suffix)
                    }
                }
                guard next.count <= Self.limit else { return nil }
                out = next
            }
            return out
        }

        mutating func atom() -> [String]? {
            let char = chars[index]
            switch char {
            case "(":
                index += 1
                if index + 1 < chars.count, chars[index] == "?", chars[index + 1] == ":" {
                    index += 2
                }
                guard let inner = alternatives(), index < chars.count, chars[index] == ")" else { return nil }
                index += 1
                return inner
            case "[":
                index += 1
                var members: [String] = []
                while index < chars.count, chars[index] != "]" {
                    let low = chars[index]
                    guard low.isLetter || low.isNumber || low == "/" else { return nil }
                    if index + 2 < chars.count, chars[index + 1] == "-", chars[index + 2] != "]" {
                        let high = chars[index + 2]
                        guard let a = low.unicodeScalars.first?.value, let b = high.unicodeScalars.first?.value,
                              a <= b, b - a < 40 else { return nil }
                        for value in a...b {
                            if let scalar = Unicode.Scalar(value) { members.append(String(Character(scalar))) }
                        }
                        index += 3
                    } else {
                        members.append(String(low))
                        index += 1
                    }
                }
                guard index < chars.count else { return nil }
                index += 1
                return members.isEmpty ? nil : members
            case "\\":
                guard index + 1 < chars.count, !chars[index + 1].isLetter, !chars[index + 1].isNumber else { return nil }
                index += 2
                return [String(chars[index - 1])]
            case "^", "$":
                index += 1
                return [String(char)]
            default:
                guard char.isLetter || char.isNumber || char == "/" || char == "-" else { return nil }
                index += 1
                return [String(char)]
            }
        }
    }

    // MARK: - condition text

    /// A condition being built: its parts are AND-ed; rendered as a YAML flow mapping (`allOf` when a key repeats).
    struct Cond {
        indirect enum Part {
            case kv(String, String)
            case not(Cond)
            case anyOf([Cond])
        }

        var parts: [Part] = []

        init() {}

        init(parts: [Part]) {
            self.parts = parts
        }

        init(_ key: String, _ value: String) {
            parts = [.kv(key, value)]
        }

        /// Both conditions (a part already present is not repeated).
        func and(_ other: Cond) -> Cond {
            var out = parts
            for part in other.parts where !out.contains(where: { Self.entry($0) == Self.entry(part) }) {
                out.append(part)
            }
            return Cond(parts: out)
        }

        func negated() -> Cond {
            if parts.count == 1 {
                switch parts[0] {
                case .kv("ownDxcc", "true"): return Cond("ownDxcc", "false")
                case .kv("sameContinent", "true"): return Cond("otherContinent", "true")
                case .kv("workedMaritimeMobile", "true"): return Cond("workedMaritimeMobile", "false")
                case .not(let inner): return inner
                default: break
                }
            }
            return Cond(parts: [.not(self)])
        }

        private static func key(_ part: Part) -> String {
            switch part {
            case .kv(let key, _): return key
            case .not: return "not"
            case .anyOf: return "anyOf"
            }
        }

        private static func entry(_ part: Part) -> String {
            switch part {
            case .kv(let key, let value): return key + ": " + value
            case .not(let inner): return "not: " + inner.render()
            case .anyOf(let items): return "anyOf: [" + items.map { $0.render() }.joined(separator: ", ") + "]"
            }
        }

        func render() -> String {
            let flat = parts
            if flat.isEmpty {
                return "{}"
            }
            let keys = flat.map(Self.key)
            if Set(keys).count == keys.count {
                return "{ " + flat.map(Self.entry).joined(separator: ", ") + " }"
            }
            return "{ allOf: [" + flat.map { "{ " + Self.entry($0) + " }" }.joined(separator: ", ") + "] }"
        }
    }

}

private func slugify(_ text: String, fallback: String) -> String {
    var out = ""
    var dash = false
    for scalar in text.lowercased().unicodeScalars {
        if (scalar >= "a" && scalar <= "z") || (scalar >= "0" && scalar <= "9") {
            out.unicodeScalars.append(scalar)
            dash = false
        } else if !dash && !out.isEmpty {
            out += "-"
            dash = true
        }
    }
    while out.hasSuffix("-") { out.removeLast() }
    return out.isEmpty ? fallback : out
}

private func quote(_ text: String) -> String {
    "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
}
