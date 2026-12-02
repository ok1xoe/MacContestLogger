import Foundation
import MCLContestCalendar

/// The local copy of the contest calendar in the data directory (`contest-calendar/`): the bytes of the last
/// calendar that was downloaded and read without an error (`calendar.json`), and the state of the download
/// (`state.json`: the server's ETag and when the server was last asked). Blocking file work: the model calls it on
/// `BlockingQueue`.
public struct ContestCalendarStore: Sendable {

    /// What is kept beside the calendar.
    public struct State: Codable, Equatable, Sendable {
        /// The ETag of the stored copy (sent as `If-None-Match`).
        public var etag: String?
        /// When the server last answered (200, 304 or 404); the daily check waits a day from it.
        public var checkedAt: Date?

        public init(etag: String? = nil, checkedAt: Date? = nil) {
            self.etag = etag
            self.checkedAt = checkedAt
        }
    }

    public static let folderName = "contest-calendar"

    public let dir: URL

    public init(dataDir: URL) {
        dir = dataDir.appendingPathComponent(Self.folderName, isDirectory: true)
    }

    var calendarFile: URL { dir.appendingPathComponent("calendar.json") }
    var stateFile: URL { dir.appendingPathComponent("state.json") }

    /// The stored calendar; `nil` when there is none or it cannot be read (a copy written by a newer version).
    public func loadCalendar() -> ContestCalendar? {
        guard let data = try? Data(contentsOf: calendarFile) else { return nil }
        return try? ContestCalendar.decode(data)
    }

    /// The stored state (empty when missing or unreadable).
    public func loadState() -> State {
        guard let data = try? Data(contentsOf: stateFile),
              let state = try? Self.decoder.decode(State.self, from: data) else { return State() }
        return state
    }

    /// Stores a calendar that was read without an error, with its state.
    public func save(calendar data: Data, state: State) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try data.write(to: calendarFile, options: .atomic)
        try saveState(state)
    }

    public func saveState(_ state: State) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Self.encoder.encode(state).write(to: stateFile, options: .atomic)
    }

    /// The server has no calendar (404): the copy goes, only the time of the answer stays.
    public func removeCalendar(checkedAt: Date) throws {
        if FileManager.default.fileExists(atPath: calendarFile.path) {
            try FileManager.default.removeItem(at: calendarFile)
        }
        try saveState(State(etag: nil, checkedAt: checkedAt))
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
