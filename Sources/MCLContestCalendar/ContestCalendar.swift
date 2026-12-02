import Foundation

/// A source of calendar data and the terms under which it is used. `terms` records the basis (an organiser's own
/// page, a public feed whose terms allow this use, a written permission); `attribution` is the label shown wherever
/// entries of the source are displayed.
public struct CalendarSource: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var url: String
    public var terms: String
    public var attribution: String

    public init(id: String, name: String, url: String, terms: String, attribution: String) {
        self.id = id
        self.name = name
        self.url = url
        self.terms = terms
        self.attribution = attribution
    }
}

/// The published contest calendar (`calendar.json`): the sources it was built from and the contest occurrences.
///
/// `schemaVersion` changes only with an incompatible change (a field removed, renamed or given another meaning). New
/// optional fields keep the version: readers ignore keys they do not know. A reader refuses a newer version instead
/// of guessing.
public struct ContestCalendar: Codable, Equatable, Sendable {
    /// The version this code writes and the newest it reads.
    public static let schemaVersion = 1

    public var schemaVersion: Int
    /// When the file was built (`yyyy-MM-ddTHH:mm:ssZ`); set by the producer, never by encoding.
    public var generatedAt: String?
    public var sources: [CalendarSource]
    public var events: [ContestEvent]

    public init(schemaVersion: Int = ContestCalendar.schemaVersion, generatedAt: String? = nil,
                sources: [CalendarSource], events: [ContestEvent]) {
        self.schemaVersion = schemaVersion
        self.generatedAt = generatedAt
        self.sources = sources
        self.events = events
    }

    public enum Failure: Error, Equatable, CustomStringConvertible {
        case missingSchemaVersion
        case unsupportedSchemaVersion(Int)
        case malformed(String)

        public var description: String {
            switch self {
            case .missingSchemaVersion: return "the calendar has no schemaVersion"
            case .unsupportedSchemaVersion(let version):
                return "calendar schemaVersion \(version) is not supported (newest known: \(ContestCalendar.schemaVersion))"
            case .malformed(let detail): return "malformed calendar: \(detail)"
            }
        }
    }

    private struct VersionProbe: Decodable { var schemaVersion: Int? }

    /// Reads a calendar; the version is checked before anything else, so a newer file fails with a clear reason.
    public static func decode(_ data: Data) throws -> ContestCalendar {
        let probe: VersionProbe
        do {
            probe = try JSONDecoder().decode(VersionProbe.self, from: data)
        } catch {
            throw Failure.malformed(String(describing: error))
        }
        guard let version = probe.schemaVersion else { throw Failure.missingSchemaVersion }
        guard (1...schemaVersion).contains(version) else { throw Failure.unsupportedSchemaVersion(version) }
        do {
            return try JSONDecoder().decode(ContestCalendar.self, from: data)
        } catch {
            throw Failure.malformed(String(describing: error))
        }
    }

    /// The canonical bytes: canonicalised content, sorted keys, two-space indentation, a final newline. Equal
    /// calendars give equal bytes whatever the order they were built in, so a published file only changes when its
    /// content does and its diff shows exactly that.
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        var data = try encoder.encode(canonicalised())
        data.append(0x0A)
        return data
    }

    /// Sources by id, events by start and id, every event canonicalised.
    public func canonicalised() -> ContestCalendar {
        var copy = self
        copy.sources = sources.sorted { $0.id < $1.id }
        copy.events = events.map { $0.canonicalised() }.sorted(by: Self.eventOrder)
        return copy
    }

    static func eventOrder(_ lhs: ContestEvent, _ rhs: ContestEvent) -> Bool {
        switch (lhs.start, rhs.start) {
        case let (left?, right?) where left != right: return left < right
        case (nil, _?): return false
        case (_?, nil): return true
        default: return lhs.id < rhs.id
        }
    }

    /// The events with an interval overlapping `window` (the calendar window of MCL).
    public func events(overlapping window: UtcInterval) -> [ContestEvent] {
        events.filter { event in event.intervals.contains { $0.overlaps(window) } }.sorted(by: Self.eventOrder)
    }
}
