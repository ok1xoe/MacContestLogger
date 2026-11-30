import Foundation
import MCLCore

// Command line of `mcl-dxlog`: the logic lives in `DxlogImport` / `DxlogBatch` (testable without the binary).

let usage = """
Usage: mcl-dxlog <file|directory>... --out <directory> [options]
  Converts DXLog.net contest definition files into draft contest definitions.
  --out <dir>            output directory (contests/, multipliers/, summary.tsv, constructs.tsv)
  --contest-data <dir>   directory with multipliers/ (known sets for the check and the sample QSOs)
  --cty <cty.dat>        DXCC data: conditions use entity numbers and sample QSOs are scored
"""

func fail(_ message: String, code: Int32 = 2) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

func parseArguments() -> (inputs: [String], outPath: String, contestData: String?, ctyPath: String?) {
    var inputs: [String] = []
    var outPath: String?
    var contestData: String?
    var ctyPath: String?
    let argv = Array(CommandLine.arguments.dropFirst())
    var index = 0
    func value(_ flag: String) -> String {
        index += 1
        guard index < argv.count else { fail("Missing value for \(flag)\n\(usage)") }
        return argv[index]
    }
    while index < argv.count {
        let arg = argv[index]
        switch arg {
        case "--out": outPath = value(arg)
        case "--contest-data": contestData = value(arg)
        case "--cty": ctyPath = value(arg)
        case "-h", "--help":
            print(usage)
            exit(0)
        default:
            if arg.hasPrefix("--") { fail("Unknown argument \(arg)\n\(usage)") }
            inputs.append(arg)
        }
        index += 1
    }
    guard let outPath, !inputs.isEmpty else { fail(usage) }
    return (inputs, outPath, contestData, ctyPath)
}

let (inputs, outPath, contestData, ctyPath) = parseArguments()

var files: [URL] = []
for input in inputs {
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: input, isDirectory: &isDirectory) else { fail("Not found: \(input)") }
    let url = URL(fileURLWithPath: input)
    if isDirectory.boolValue {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: input)) ?? []
        files += names.filter { $0.lowercased().hasSuffix(".txt") }.map { url.appendingPathComponent($0) }
    } else {
        files.append(url)
    }
}

var dxcc: (any DxccLookup)?
if let ctyPath {
    guard let data = FileManager.default.contents(atPath: ctyPath) else { fail("Cannot read \(ctyPath)") }
    dxcc = CtyDxccResolver.fromData(data)
}

do {
    let summary = try DxlogBatch.run(inputs: files, outDir: URL(fileURLWithPath: outPath),
                                     contestData: contestData.map { URL(fileURLWithPath: $0) }, dxcc: dxcc)
    print("\(summary.rows.count) files: ok \(summary.count(.ok)), partial \(summary.count(.partial)), "
          + "fail \(summary.count(.fail))")
    print("Most common unsupported constructs (files):")
    for item in summary.constructs.prefix(25) {
        print("  \(item.files)\t\(item.construct)")
    }
} catch {
    fail("\(error)", code: 1)
}
