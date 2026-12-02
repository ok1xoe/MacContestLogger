import Foundation
import MCLCalendarCrawler

// Command line of `mcl-calendar`: the logic lives in `CalendarCommand` (testable without the binary or the network).
// The real transport is used only here; `MCL_INERT_NETWORK=1` switches it off.

let inert = ProcessInfo.processInfo.environment["MCL_INERT_NETWORK"] == "1"
let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
func resolve(_ path: String) -> URL {
    path.hasPrefix("/") ? URL(fileURLWithPath: path) : cwd.appendingPathComponent(path)
}
let environment = CalendarCommand.Environment(
    files: { DiskFiles(base: resolve($0)) },
    readFile: { try Data(contentsOf: resolve($0)) },
    writeFile: { path, data in try data.write(to: resolve(path), options: .atomic) },
    transport: inert ? InertTransport() : URLSessionTransport(),
    clock: SystemClock(),
    definitions: { DefinitionName.read(directory: resolve($0).deletingLastPathComponent().appendingPathComponent("contests")) })
let output = await CalendarCommand.run(Array(CommandLine.arguments.dropFirst()), environment: environment)
if !output.text.isEmpty { FileHandle.standardOutput.write(Data(output.text.utf8)) }
if !output.errors.isEmpty { FileHandle.standardError.write(Data((output.errors + "\n").utf8)) }
exit(output.code)
