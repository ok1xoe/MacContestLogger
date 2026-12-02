import Foundation
import MCLCore

// Command line of `mcl-lists`: the logic lives in `ContestListCommand` (testable without the binary).

let output = ContestListCommand.run(
    Array(CommandLine.arguments.dropFirst()),
    read: { path in
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        // Organisers' files are often Windows-1250 / Latin-1: fall back when the bytes are not UTF-8.
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1250)
            ?? String(decoding: data, as: UTF8.self)
    },
    write: { path, text in
        let url = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url) })
if !output.text.isEmpty { FileHandle.standardOutput.write(Data(output.text.utf8)) }
if !output.errors.isEmpty { FileHandle.standardError.write(Data((output.errors + "\n").utf8)) }
exit(output.code)
