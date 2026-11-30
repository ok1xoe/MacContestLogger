import Foundation

/// Batch conversion of DXLog.net contest definition files (`mcl-dxlog`): every file is converted by `DxlogImport`,
/// the draft is written to `<out>/contests/<id>.yaml` (generated sets to `<out>/multipliers/`), checked like the
/// definition editor does (`DefinitionEditing.check`) and, with DXCC data, a few sample QSOs are scored. The result is
/// a summary table (`summary.tsv`) and the most common unsupported constructs (`constructs.tsv`).
public enum DxlogBatch {

    public enum Status: String, Sendable {
        /// The draft passes the editor check and nothing was left out.
        case ok
        /// The draft passes the editor check, but some constructs could not be mapped (TODO comments).
        case partial
        /// The draft does not pass the editor check or a sample QSO cannot be scored.
        case fail
    }

    public struct Row: Equatable, Sendable {
        public let file: String
        public let id: String
        public let status: Status
        public let notes: [DxlogImport.Note]
        public let errors: [String]
    }

    public struct Summary: Equatable, Sendable {
        public let rows: [Row]

        public func count(_ status: Status) -> Int {
            rows.filter { $0.status == status }.count
        }

        /// Unsupported constructs by the number of files they occur in (most common first, then by name).
        public var constructs: [(construct: String, files: Int)] {
            var counts: [String: Int] = [:]
            for row in rows {
                for construct in Set(row.notes.map(\.construct)) {
                    counts[construct, default: 0] += 1
                }
            }
            return counts.map { ($0.key, $0.value) }.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
        }

        public var tsv: String {
            var lines = ["file\tid\tstatus\tunsupported\terrors\tconstructs"]
            for row in rows {
                lines.append([row.file, row.id, row.status.rawValue, String(row.notes.count),
                              clean(row.errors.joined(separator: " | ")),
                              clean(Array(Set(row.notes.map(\.construct))).sorted().joined(separator: ", "))]
                    .joined(separator: "\t"))
            }
            return lines.joined(separator: "\n") + "\n"
        }

        public var constructsTsv: String {
            (["construct\tfiles"] + constructs.map { "\(clean($0.construct))\t\($0.files)" }).joined(separator: "\n") + "\n"
        }

        private func clean(_ text: String) -> String {
            text.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: " ")
        }
    }

    /// Converts `inputs` (files) into `outDir`. `contestData` (a directory with `multipliers/`) provides the known
    /// sets for the check and the scoring; `dxcc` lets any DXCC regex be translated (`DxlogImport.Countries`) and
    /// enables the sample QSOs.
    public static func run(inputs: [URL], outDir: URL, contestData: URL?,
                           dxcc: (any DxccLookup)?) throws -> Summary {
        let fileManager = FileManager.default
        let contestsDir = outDir.appendingPathComponent("contests")
        let setsDir = outDir.appendingPathComponent("multipliers")
        try fileManager.createDirectory(at: contestsDir, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: setsDir, withIntermediateDirectories: true)
        let baseSets = contestData?.appendingPathComponent("multipliers")
        let known: [String] = DefinitionEditing.knownSets(baseSets)
        let countries = dxcc.map { DxlogImport.Countries($0) }
        var rows: [Row] = []
        var usedIds: Set<String> = []
        for input in inputs.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let name = input.lastPathComponent
            let text = DxlogImport.decode(try Data(contentsOf: input))
            var id = DxlogImport.id(fileName: name)
            if usedIds.contains(id) {
                var index = 2
                while usedIds.contains("\(id)-\(index)") { index += 1 }
                id = "\(id)-\(index)"
            }
            usedIds.insert(id)
            let result = DxlogImport.convert(DxlogImport.parse(text), id: id, countries: countries)
            try Data(result.yaml.utf8).write(to: contestsDir.appendingPathComponent(id + ".yaml"), options: .atomic)
            for (setId, yaml) in result.sets {
                try Data(yaml.utf8).write(to: setsDir.appendingPathComponent(setId + ".yaml"), options: .atomic)
            }
            for (fileName, content) in result.files {
                try Data(content.utf8).write(to: setsDir.appendingPathComponent(fileName), options: .atomic)
            }
            let check = DefinitionEditing.check(result.yaml, fileId: id,
                                                knownSets: (known + result.sets.keys).sorted())
            var errors: [String] = check.issues.filter { $0.severity == .error }.map(\.message)
            if check.hasErrors && errors.isEmpty {
                errors.append("the definition does not load")
            }
            if errors.isEmpty, let definition = check.definition, let dxcc {
                errors += sampleErrors(definition, result: result, baseSets: baseSets, dxcc: dxcc)
            }
            let status: Status = !errors.isEmpty ? .fail : (result.notes.isEmpty ? .ok : .partial)
            rows.append(Row(file: name, id: id, status: status, notes: result.notes, errors: errors))
        }
        let summary = Summary(rows: rows)
        try Data(summary.tsv.utf8).write(to: outDir.appendingPathComponent("summary.tsv"), options: .atomic)
        try Data(summary.constructsTsv.utf8).write(to: outDir.appendingPathComponent("constructs.tsv"),
                                                   options: .atomic)
        return summary
    }

    /// Logs three sample QSOs (`DL1ABC`, `W1AW`, `OK1ABC` from `OK1XOE`) and computes the score; the errors.
    static func sampleErrors(_ definition: ContestDefinition, result: DxlogImport.Result, baseSets: URL?,
                             dxcc: any DxccLookup) -> [String] {
        let fileManager = FileManager.default
        let staging = fileManager.temporaryDirectory.appendingPathComponent("mcl-dxlog-" + UUID().uuidString)
        defer { try? fileManager.removeItem(at: staging) }
        let registry: MultiplierSetRegistry
        do {
            try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
            for (setId, yaml) in result.sets {
                try Data(yaml.utf8).write(to: staging.appendingPathComponent(setId + ".yaml"))
            }
            for (fileName, content) in result.files {
                try Data(content.utf8).write(to: staging.appendingPathComponent(fileName))
            }
            registry = try MultiplierSetRegistry(dxcc: dxcc).loadDir(baseSets).loadDir(staging)
        } catch {
            return ["multiplier sets: \(error)"]
        }
        let session = ContestSession(definition: definition, dxcc: dxcc, registry: registry, myCall: "OK1XOE",
                                     myGrid: "JO70")
        let band: String = definition.bands?.compactMap { $0 }.first ?? "20m"
        let mode: String = definition.modes?.compactMap { $0 }.first ?? "CW"
        var raw = JavaLinkedMap<String>()
        for case let field? in definition.exchange?.received ?? [] {
            raw.put(field.id, sample(field))
        }
        var errors: [String] = []
        for call in ["DL1ABC", "W1AW", "OK1ABC"] {
            do {
                _ = try session.log(call: call, band: band, mode: mode, receivedRaw: raw,
                                    at: Date(timeIntervalSince1970: 1_795_867_500))
            } catch {
                errors.append("QSO \(call): \(error)")
            }
        }
        do {
            _ = try session.score()
        } catch {
            errors.append("score: \(error)")
        }
        return errors
    }

    static func sample(_ field: ContestDefinition.ExchangeField) -> String {
        switch field.type {
        case .RST: return "599"
        case .RS: return "59"
        case .SERIAL, .INTEGER: return "12"
        case .LOCATOR: return "JO62"
        case .CQ_ZONE: return "14"
        case .ITU_ZONE: return "28"
        default: return "AB"
        }
    }
}
