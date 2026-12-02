import Foundation

/// The command line of `mcl-lists` (MCL-179), testable without the binary: converts organisers' lists into the common
/// list format, exports a list back to CSV / N1MM call history, and checks a list.
public enum ContestListCommand {

    public struct Output: Equatable, Sendable {
        public var text: String
        public var errors: String
        public var code: Int32
    }

    public static let usage: String = """
    Usage:
      mcl-lists convert --type CODES|MEMBERS --from csv|n1mm|eq|tsv <input> --id <id>
                        [--columns code,name] [--delimiter <char>] [--skip <lines>] [--select Header=column,…]
                        [--clean] [--contests <id,…>] [--name <name>] [--description <text>] [--source <url>] [--updated YYYY-MM-DD] [-o <out.yaml>]
      mcl-lists epc-areas <euareas.csv> [--delimiter <char>] [--out-dir <folder>]
      mcl-lists export --to csv|n1mm <list.yaml> [-o <out>]
      mcl-lists check <list.yaml>…
    """

    /// Runs `argv` (without the program name); `read` reads an input file, `write` writes an output file.
    public static func run(_ argv: [String], read: (String) throws -> String,
                           write: (String, String) throws -> Void) -> Output {
        guard let command = argv.first else { return Output(text: "", errors: usage, code: 2) }
        var options: [String: String] = [:]
        var positional: [String] = []
        var index = 1
        while index < argv.count {
            let arg = argv[index]
            if arg == "--clean" {
                options[arg] = "1"
                index += 1
            } else if arg.hasPrefix("-") && arg.count > 1 {
                guard index + 1 < argv.count else { return Output(text: "", errors: "Missing value for \(arg)\n" + usage, code: 2) }
                options[arg] = argv[index + 1]
                index += 2
            } else {
                positional.append(arg)
                index += 1
            }
        }
        do {
            switch command {
            case "convert":
                guard let input = positional.first, let id = options["--id"],
                      let typeText = options["--type"], let type = ContestList.ListType(rawValue: typeText.uppercased()),
                      let formatText = options["--from"], let format = ContestListConverter.InputFormat(rawValue: formatText.lowercased())
                else { return Output(text: "", errors: usage, code: 2) }
                let contests = options["--contests"].map(commaList) ?? []
                let metadata = ContestList.Metadata(name: options["--name"], description: options["--description"],
                                                    source: options["--source"],
                                                    updated: options["--updated"], contests: contests)
                let columns = options["--columns"].map(commaList)
                var delimiter: Character?
                if let text = options["--delimiter"] {
                    guard let parsed = delimiterCharacter(text) else {
                        return Output(text: "", errors: "--delimiter takes one character (or tab)\n" + usage, code: 2)
                    }
                    delimiter = parsed
                }
                var skip = 0
                if let text = options["--skip"] {
                    guard let count = Int(text), count >= 0 else {
                        return Output(text: "", errors: "--skip takes a number of lines\n" + usage, code: 2)
                    }
                    skip = count
                }
                let list = try ContestListConverter.convert(try read(input), format: format, type: type, id: id,
                                                            metadata: metadata, columns: columns,
                                                            delimiter: delimiter, skip: skip,
                                                            select: options["--select"].map(ContestListConverter.Selection.parse),
                                                            clean: options["--clean"] != nil)
                let problems = list.problems()
                let report = "\(list.entries.count) entries" + (problems.isEmpty ? "" : ", \(problems.count) problems:\n"
                    + problems.prefix(20).joined(separator: "\n"))
                return try emit(list.yaml(), to: options["-o"], write: write, report: report)
            case "epc-areas":
                guard let input = positional.first else { return Output(text: "", errors: usage, code: 2) }
                var delimiter: Character = ","
                if let text = options["--delimiter"] {
                    guard let parsed = delimiterCharacter(text) else {
                        return Output(text: "", errors: "--delimiter takes one character (or tab)\n" + usage, code: 2)
                    }
                    delimiter = parsed
                }
                let result = try EpcAreas.convert(try read(input), delimiter: delimiter)
                let directory = options["--out-dir"] ?? EpcAreas.defaultDirectory().path
                try write(directory + "/" + EpcAreas.listFileName, result.list.yaml())
                try write(directory + "/" + EpcAreas.setFileName, EpcAreas.setYaml())
                var report = "\(result.list.entries.count) EU Areas written to \(directory)"
                if !result.skipped.isEmpty {
                    report += "\n\(result.skipped.count) rows skipped:\n" + result.skipped.prefix(20).joined(separator: "\n")
                }
                return Output(text: "", errors: report, code: 0)
            case "export":
                guard let input = positional.first, let to = options["--to"] else { return Output(text: "", errors: usage, code: 2) }
                let list = try ContestList.parse(try read(input))
                let lines: [String]
                switch to.lowercased() {
                case "csv": lines = list.csvLines()
                case "n1mm": lines = list.n1mmLines()
                default: return Output(text: "", errors: usage, code: 2)
                }
                return try emit(lines.joined(separator: "\n") + "\n", to: options["-o"], write: write,
                                report: "\(list.entries.count) entries")
            case "check":
                guard !positional.isEmpty else { return Output(text: "", errors: usage, code: 2) }
                var text = ""
                var failed = false
                for path in positional {
                    let list = try ContestList.parse(try read(path))
                    let problems = list.problems()
                    failed = failed || !problems.isEmpty
                    text += "\(path): \(list.type.rawValue) \(list.entries.count) entries"
                        + (problems.isEmpty ? ", OK\n" : "\n" + problems.map { "  " + $0 }.joined(separator: "\n") + "\n")
                }
                return Output(text: text, errors: "", code: failed ? 1 : 0)
            default:
                return Output(text: "", errors: usage, code: 2)
            }
        } catch let failure as ContestList.Failure {
            return Output(text: "", errors: failure.description, code: 1)
        } catch {
            return Output(text: "", errors: "\(error)", code: 1)
        }
    }

    private static func commaList(_ text: String) -> [String] {
        text.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }
    }

    /// `--delimiter`: one character, or `tab` / `\t` for a tab.
    static func delimiterCharacter(_ text: String) -> Character? {
        switch text.lowercased() {
        case "tab", "\\t": return "\t"
        default: return text.count == 1 ? text.first : nil
        }
    }

    private static func emit(_ text: String, to path: String?, write: (String, String) throws -> Void,
                             report: String) throws -> Output {
        if let path {
            try write(path, text)
            return Output(text: "", errors: report, code: 0)
        }
        return Output(text: text, errors: report, code: 0)
    }
}
