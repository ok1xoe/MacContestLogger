import Foundation

/// The App Store build carries `contest-data` and puts it into the data folder of a fresh installation, so there are
/// contests to choose from before the first update from the internet (the Developer ID build ships none and behaves
/// as before).
public enum ContestDataSeed {

    /// Copies the files the index of `source` lists to `target` and records their hashes in the updater's manifest,
    /// so a later „Update definitions from the internet" updates them (and keeps the user's edits). Nothing happens
    /// when `target` already exists or `source` has no index. The folder appears complete or not at all. Returns the
    /// number of files copied.
    @discardableResult
    public static func install(from source: URL, to target: URL) throws -> Int {
        let files = FileManager.default
        guard !files.fileExists(atPath: target.path) else { return 0 }
        let index: URL = source.appendingPathComponent(DefinitionUpdater.indexName)
        guard let text = try? String(contentsOf: index, encoding: .utf8) else { return 0 }
        let parent: URL = target.deletingLastPathComponent()
        try files.createDirectory(at: parent, withIntermediateDirectories: true)
        let staging: URL = parent.appendingPathComponent("." + target.lastPathComponent + ".seed", isDirectory: true)
        try? files.removeItem(at: staging)
        defer { try? files.removeItem(at: staging) }
        try files.createDirectory(at: staging, withIntermediateDirectories: true)
        var manifest = JavaProperties()
        var count = 0
        for path in DefinitionUpdater.indexLines(text) where DefinitionUpdater.isSafe(path) {
            guard let body = try? Data(contentsOf: source.appendingPathComponent(path)) else { continue }
            let file: URL = staging.appendingPathComponent(path)
            try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try body.write(to: file)
            manifest[path] = DefinitionUpdater.sha256(body)
            count += 1
        }
        try DefinitionUpdater.saveManifest(RawFileSystem.javaPath(of: staging), manifest)
        try files.moveItem(at: staging, to: target)
        return count
    }
}
