import Foundation

/// A saved window layout (N1MM Tools › Save / Restore Window Positions, also per operator): the open windows and
/// their geometry as `config.json` keeps them, and when and in which contest it was saved (older files have neither).
public struct WindowLayout: Codable, Equatable, Sendable {
    public var openWindows: [String]
    public var windowGeometry: [String: WindowGeometry]
    /// When it was saved; `nil` in a file saved before the gallery (the file's date stands in).
    public var savedAt: Date?
    /// The contest open when it was saved (its id and display name); `nil` = none or an older file.
    public var contestId: String?
    public var contestName: String?

    public init(openWindows: [String], windowGeometry: [String: WindowGeometry], savedAt: Date? = nil,
                contestId: String? = nil, contestName: String? = nil) {
        self.openWindows = openWindows
        self.windowGeometry = windowGeometry
        self.savedAt = savedAt
        self.contestId = contestId
        self.contestName = contestName
    }

    enum CodingKeys: String, CodingKey {
        case openWindows, windowGeometry, savedAt, contestId, contestName
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        openWindows = c.value(.openWindows, default: [])
        windowGeometry = c.value(.windowGeometry, default: [:])
        savedAt = (try? c.decodeIfPresent(String.self, forKey: .savedAt)).flatMap { $0 }.flatMap(Self.parseDate)
        contestId = (try? c.decodeIfPresent(String.self, forKey: .contestId)).flatMap { $0 }
        contestName = (try? c.decodeIfPresent(String.self, forKey: .contestName)).flatMap { $0 }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(openWindows, forKey: .openWindows)
        try c.encode(windowGeometry, forKey: .windowGeometry)
        try c.encodeIfPresent(savedAt.map(Self.formatDate), forKey: .savedAt)
        try c.encodeIfPresent(contestId, forKey: .contestId)
        try c.encodeIfPresent(contestName, forKey: .contestName)
    }

    /// `savedAt` in the file: ISO 8601 UTC to the second (`2026-11-29T19:51:00Z`).
    static func formatDate(_ date: Date) -> String {
        ISO8601DateFormatter().string(from: date)
    }

    static func parseDate(_ text: String) -> Date? {
        ISO8601DateFormatter().date(from: text)
    }

    /// The layout of a configuration now; `savedAt` and the contest are the caller's.
    public static func of(_ config: AppConfig, savedAt: Date? = nil, contestId: String? = nil,
                          contestName: String? = nil) -> WindowLayout {
        WindowLayout(openWindows: config.openWindows, windowGeometry: config.windowGeometry, savedAt: savedAt,
                     contestId: contestId, contestName: contestName)
    }

    /// The configuration with the layout's geometry over its own (a window the layout does not know keeps its place)
    /// and the layout's windows added to the open ones (none is closed), in the layout's order.
    public func applied(to config: AppConfig) -> AppConfig {
        var out: AppConfig = config
        out.windowGeometry.merge(windowGeometry) { _, saved in saved }
        for id in openWindows where !out.openWindows.contains(id) {
            out.openWindows.append(id)
        }
        return out
    }
}

/// The saved layouts: `<data>/layouts/<name>.json`. A name is trimmed; characters a file name cannot hold become
/// `_`. Every method touches the disk: call them off the main thread.
public struct WindowLayouts: Sendable {

    public static let dirName = "layouts"

    public let dir: URL

    public init(dataDir: URL) {
        dir = dataDir.appendingPathComponent(Self.dirName, isDirectory: true)
    }

    /// The file name of a layout name (`OK1ABC`, `Home/Field` → `Home_Field`); `nil` for a blank name.
    public static func fileName(_ name: String) -> String? {
        let trimmed: String = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let safe = String(trimmed.map { "/:\\".contains($0) || $0.isNewline ? "_" : $0 })
        return (safe.hasPrefix(".") ? "_" + safe.dropFirst() : Substring(safe)) + ".json"
    }

    public func save(_ layout: WindowLayout, name: String) throws {
        guard let file = Self.fileName(name) else { return }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(layout).write(to: dir.appendingPathComponent(file), options: .atomic)
    }

    /// The layout of a name, `nil` = none saved.
    public func load(name: String) throws -> WindowLayout? {
        guard let file = Self.fileName(name) else { return nil }
        let url: URL = dir.appendingPathComponent(file)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(WindowLayout.self, from: Data(contentsOf: url))
    }

    /// The saved names, sorted.
    public func names() throws -> [String] {
        guard FileManager.default.fileExists(atPath: dir.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(atPath: dir.path)
            .filter { $0.hasSuffix(".json") }
            .map { String($0.dropLast(".json".count)) }
            .sorted()
    }

    /// A saved layout as the gallery lists it.
    public struct Entry: Equatable, Sendable, Identifiable {
        public let name: String
        public let layout: WindowLayout
        /// `layout.savedAt`, or the file's modification date for an older file.
        public let savedAt: Date?

        public var id: String { name }

        public init(name: String, layout: WindowLayout, savedAt: Date?) {
            self.name = name
            self.layout = layout
            self.savedAt = savedAt
        }
    }

    /// Every saved layout, newest first (then by name); a file that cannot be read is left out.
    public func entries() throws -> [Entry] {
        try names().compactMap { name -> Entry? in
            guard let layout = try? load(name: name) else { return nil }
            let url: URL = dir.appendingPathComponent(name + ".json")
            let modified: Date? = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate]
                as? Date
            return Entry(name: name, layout: layout, savedAt: layout.savedAt ?? modified)
        }
        .sorted { a, b in
            switch (a.savedAt, b.savedAt) {
            case let (x?, y?) where x != y: return x > y
            case (.some, nil): return true
            case (nil, .some): return false
            default: return a.name < b.name
            }
        }
    }

    /// Deletes a layout; a missing one is no error.
    public func delete(name: String) throws {
        guard let file = Self.fileName(name) else { return }
        let url: URL = dir.appendingPathComponent(file)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.removeItem(at: url)
    }

    public enum RenameError: Error, Equatable {
        case blankName
        case missing
        case exists
    }

    /// Renames a layout (its file); the new name must be free (a name differing only in letter case is the same
    /// file on macOS and may be renamed).
    public func rename(_ name: String, to newName: String) throws {
        guard let from = Self.fileName(name) else { throw RenameError.missing }
        guard let to = Self.fileName(newName) else { throw RenameError.blankName }
        guard from != to else { return }
        let source: URL = dir.appendingPathComponent(from)
        let target: URL = dir.appendingPathComponent(to)
        guard FileManager.default.fileExists(atPath: source.path) else { throw RenameError.missing }
        if from.lowercased() != to.lowercased() && FileManager.default.fileExists(atPath: target.path) {
            throw RenameError.exists
        }
        try FileManager.default.moveItem(at: source, to: target)
    }
}

/// The schematic preview of a layout: each window's rectangle scaled into a unit square (`0...1` on both axes, the
/// aspect ratio of the whole layout kept), so no screenshot is needed. The main (entry) window is always drawn; a
/// window saved without a size (the main window keeps only its place) gets its usual size.
public struct WindowLayoutPreview: Equatable, Sendable {

    public struct Item: Equatable, Sendable {
        public let id: String
        /// x, y (from the top left), width, height in `0...1` of the preview.
        public let x: Double
        public let y: Double
        public let width: Double
        public let height: Double
    }

    /// The windows, back to front (the main window last, on top).
    public let items: [Item]
    /// Width / height of the area the windows cover (1 for an empty layout).
    public let aspectRatio: Double

    /// The size a window without a saved one is drawn with.
    public static func defaultSize(_ id: String) -> (width: Int, height: Int) {
        id == "main" ? (820, 370) : (480, 360)
    }

    public init(_ layout: WindowLayout) {
        var ids: [String] = layout.openWindows.filter { $0 != "main" && layout.windowGeometry[$0] != nil }
        if layout.windowGeometry["main"] != nil {
            ids.append("main")
        }
        let frames: [(id: String, x: Double, y: Double, w: Double, h: Double)] = ids.compactMap { id in
            guard let g = layout.windowGeometry[id] else { return nil }
            let size = Self.defaultSize(id)
            let w: Int = g.width > 0 ? g.width : size.width
            let h: Int = g.height > 0 ? g.height : size.height
            return (id, Double(g.x), Double(g.y), Double(w), Double(h))
        }
        guard let minX = frames.map(\.x).min(), let minY = frames.map(\.y).min(),
              let maxX = frames.map({ $0.x + $0.w }).max(), let maxY = frames.map({ $0.y + $0.h }).max(),
              maxX > minX, maxY > minY else {
            items = []
            aspectRatio = 1
            return
        }
        let width: Double = maxX - minX
        let height: Double = maxY - minY
        aspectRatio = width / height
        items = frames.map { frame in
            Item(id: frame.id, x: (frame.x - minX) / width, y: (frame.y - minY) / height, width: frame.w / width,
                 height: frame.h / height)
        }
    }
}
