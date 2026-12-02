import Foundation
import MCLCore

/// A published contest definition as the calendar sees it: its id and the names it is known by.
public struct DefinitionName: Equatable, Sendable {
    public var id: String
    public var names: [String]

    public init(id: String, names: [String]) {
        self.id = id
        self.names = names
    }

    /// The names of every definition file in `directory` (`contests/*.yaml`): `metadata.name`, and the name without a
    /// trailing parenthesis ("9A DX Contest (Croatian DX Contest)" is also "9A DX Contest"). A file that does not load
    /// is skipped; the result is sorted by id, so the links do not depend on the directory order.
    public static func read(directory: URL) -> [DefinitionName] {
        let files = ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
            .filter { $0.hasSuffix(".yaml") }.sorted()
        var result: [DefinitionName] = []
        for file in files {
            guard let data = try? Data(contentsOf: directory.appendingPathComponent(file)),
                  let definition = try? ContestDefinitionLoader.load(data),
                  let name = definition.metadata?.name, !name.isEmpty else { continue }
            let id = definition.id ?? String(file.dropLast(".yaml".count))
            var names = [name]
            if let open = name.range(of: " (", options: .backwards), name.hasSuffix(")") {
                names.append(String(name[..<open.lowerBound]))
            }
            result.append(DefinitionName(id: id, names: names))
        }
        return result
    }
}
