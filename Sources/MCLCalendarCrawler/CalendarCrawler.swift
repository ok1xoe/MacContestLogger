import Foundation
import MCLContestCalendar
import MCLCore

/// Reads and writes the crawler's files relative to its data directory (`contest-data/calendar`).
public protocol CrawlerFiles {
    /// `nil` when the file does not exist.
    func read(_ path: String) throws -> Data?
    func write(_ path: String, _ data: Data) throws
}

public struct DiskFiles: CrawlerFiles {
    public let base: URL

    public init(base: URL) { self.base = base }

    public func read(_ path: String) throws -> Data? {
        let url = base.appendingPathComponent(path)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try Data(contentsOf: url)
    }

    public func write(_ path: String, _ data: Data) throws {
        let url = base.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}

/// A list downloaded and converted by the crawl, staged under `staged-lists/` for review.
public struct StagedList: Equatable, Sendable {
    public var id: String
    public var path: String
    public var data: Data
    public var entries: Int
    /// The content differs from the staged file (a new or changed list).
    public var changed: Bool
}

/// The outcome of a crawl or a seed: the new calendar and what the review needs to know about it.
public struct CrawlResult: Sendable {
    public var calendar: ContestCalendar
    public var changes: CalendarChanges
    public var conflicts: [CalendarMerge.Conflict]
    public var problems: [CalendarProblem]
    public var notes: [String]
    public var stagedLists: [StagedList]
    /// The calendar's bytes differ from the published file.
    public var calendarChanged: Bool
    public var requests: [String]

    public var errors: [CalendarProblem] { problems.filter { $0.severity == .error } }

    /// The change summary (Markdown): the console output of `crawl` and `seed` and the body of the crawl's pull
    /// request.
    public func summary(title: String = "Contest calendar crawl") -> String {
        var out = ["## \(title)", ""]
        let byId = Dictionary(calendar.events.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func describe(_ id: String) -> String {
            guard let event = byId[id] else { return "`\(id)`" }
            let start = event.start.map { UtcStamp.string($0) } ?? "?"
            return "`\(id)` \(event.name) (\(start))"
        }
        out.append("\(calendar.events.count) events; \(changes.added.count) added, \(changes.removed.count) removed, "
                   + "\(changes.changed.count) changed; \(stagedLists.filter(\.changed).count) lists staged.")
        if !calendarChanged && !stagedLists.contains(where: \.changed) { out.append(contentsOf: ["", "No changes."]) }
        func section(_ heading: String, _ lines: [String]) {
            guard !lines.isEmpty else { return }
            out.append("")
            out.append("### \(heading)")
            out.append(contentsOf: lines.map { "- " + $0 })
        }
        section("Rules changed (check the contest definition)", changes.rulesChanged.map { id in
            let event = byId[id]
            let rules = event?.rules.map { " — \($0.url)" + ($0.version.map { ", version \($0)" } ?? "") } ?? ""
            let definition = event?.definitionId.map { " — definition `\($0)`" } ?? ""
            return describe(id) + rules + definition
        })
        section("Added", changes.added.map(describe))
        section("Removed", changes.removed.map { "`\($0)`" })
        section("Changed", changes.changed.map { describe($0.id) + ": " + $0.fields.joined(separator: ", ") })
        section("Merge conflicts", conflicts.map(\.description))
        section("Staged lists", stagedLists.filter(\.changed).map { "`\($0.path)`: \($0.entries) entries" })
        section("Errors", errors.map(\.description))
        section("Warnings", problems.filter { $0.severity == .warning }.map(\.description))
        section("Notes", notes)
        return out.joined(separator: "\n") + "\n"
    }
}

/// The crawl: reads every configured source politely, merges the entries with the published calendar, checks the
/// organisers' rules and lists, validates the result and reports what changed.
///
/// Entries of a page that could not be read this time (an error, `304 Not Modified`, `robots.txt`) are kept from the
/// published calendar, so an unreachable source never removes events; the same holds for a page that suddenly
/// yields nothing (a changed layout). Entries of sources that are not crawled (the seed, maintainer entries) are
/// always kept. A crawl that finds nothing new produces the same bytes.
public struct CalendarCrawler {
    public var config: CrawlConfig
    public var fetcher: PoliteFetcher
    public var now: Date
    /// The names of the published definitions: an event without a definition whose normalised name equals exactly one
    /// definition's name gets that definition (after the explicit `definitionLinks`).
    public var definitionNames: [DefinitionName]

    public init(config: CrawlConfig, fetcher: PoliteFetcher, now: Date, definitionNames: [DefinitionName] = []) {
        self.config = config
        self.fetcher = fetcher
        self.now = now
        self.definitionNames = definitionNames
    }

    var day: String { UtcStamp.day(now) }

    public func crawl(previous: ContestCalendar?, files: CrawlerFiles) async -> CrawlResult {
        var notes: [String] = []
        var fresh: [ContestEvent] = []
        /// (source id, page url) of the pages read this time; their earlier entries are replaced.
        var refreshed = Set<String>()
        let previousEvents = previous?.events ?? []

        for source in config.sources where source.adapter == .ua9qcq {
            for page in source.pages ?? [] {
                guard let url = URL(string: page) else { continue }
                let earlier = previousEvents.filter { event in
                    event.sources.contains { $0.source == source.id && $0.url == page }
                }.count
                switch await fetcher.fetch(url, conditional: earlier > 0) {
                case .fetched(let response):
                    let html = OrganiserPages.decodedText(response.body) ?? ""
                    let parsed = UA9QCQCalendar.parse(html, page: url, source: source.id, retrievedOn: day,
                                                      reference: now)
                    if parsed.events.isEmpty && earlier > 0 {
                        notes.append("\(page): no entries read (\(earlier) before); the earlier entries are kept")
                        continue
                    }
                    if parsed.events.isEmpty { notes.append("\(page): no entries read (check the page layout)") }
                    fresh += parsed.events
                    refreshed.insert(source.id + " " + page)
                    if !parsed.skipped.isEmpty {
                        notes.append("\(page): \(parsed.events.count) entries, \(parsed.skipped.count) rows skipped")
                        notes += parsed.skipped.prefix(10).map { "  skipped: " + $0 }
                    }
                case .notModified:
                    continue
                case .disallowed:
                    notes.append("\(page): disallowed by robots.txt; the earlier entries are kept")
                case .failed(let reason):
                    notes.append("\(reason); the earlier entries are kept")
                }
            }
        }

        // Earlier entries without the references this crawl renews (the pages read again and the organisers' pages,
        // which are applied again below); an entry left without any reference is gone.
        let organiserId = config.organiserSourceId
        let carried: [ContestEvent] = previousEvents.compactMap { event in
            var copy = event
            copy.sources = event.sources.filter { ref in
                ref.source != organiserId && !refreshed.contains(ref.source + " " + (ref.url ?? ""))
            }
            return copy.sources.isEmpty ? nil : copy
        }
        let merged = CalendarMerge.merge(carried + fresh, priority: config.priority)
        var events = merged.events.filter(inWindow)

        var staged: [StagedList] = []
        if let organiserId {
            (events, staged) = await applyOrganisers(to: events, sourceId: organiserId, previous: previous,
                                                     files: files, notes: &notes)
        }
        var result = finish(events: events, conflicts: merged.conflicts, previous: previous, notes: notes)
        result.stagedLists = staged
        result.requests = await fetcher.log
        return result
    }

    /// Imports a calendar export (the one-off seed) into the published calendar.
    public func seed(_ text: String, source: String, previous: ContestCalendar?) throws -> CrawlResult {
        guard config.source(source) != nil else { throw CrawlError.unknownSource(source) }
        let parsed = SeedImport.parse(text, source: source, retrievedOn: day, reference: now)
        var notes = ["\(parsed.events.count) entries read, \(parsed.skipped.count) skipped"]
        notes += parsed.skipped.prefix(20).map { "  skipped: " + $0 }
        let merged = CalendarMerge.merge((previous?.events ?? []) + parsed.events, priority: config.priority)
        return finish(events: merged.events.filter(inWindow), conflicts: merged.conflicts, previous: previous,
                      notes: notes)
    }

    var window: UtcInterval {
        UtcInterval(start: now.addingTimeInterval(-Double(config.pastDays ?? 31) * 86_400),
                    end: now.addingTimeInterval(Double(config.futureDays ?? 400) * 86_400))
    }

    func inWindow(_ event: ContestEvent) -> Bool {
        event.intervals.contains { $0.overlaps(window) }
    }

    // MARK: - organisers

    func applyOrganisers(to input: [ContestEvent], sourceId: String, previous: ContestCalendar?,
                         files: CrawlerFiles, notes: inout [String]) async -> ([ContestEvent], [StagedList]) {
        var events = input
        var staged: [StagedList] = []
        var previousRules: [String: RulesRef] = [:]
        for event in previous?.events ?? [] {
            guard let rules = event.rules, rules.sha256 != nil else { continue }
            if let known = previousRules[rules.url], (known.checkedOn ?? "") >= (rules.checkedOn ?? "") { continue }
            previousRules[rules.url] = rules
        }
        var checkedThisRun: [String: RulesRef] = [:]
        for entry in config.organisers.sorted(by: { $0.name < $1.name }) {
            let names = Set(([entry.name] + (entry.aliases ?? [])).map(ContestNames.normalised))
            let matching = events.indices.filter { index in
                (entry.definitionId != nil && events[index].definitionId == entry.definitionId)
                    || names.contains(ContestNames.normalised(events[index].name))
            }
            guard !matching.isEmpty, let url = URL(string: entry.rules) else {
                notes.append("\(entry.name): no event in the calendar window; rules not checked")
                continue
            }
            let known = previousRules[entry.rules]
            var rules = known ?? RulesRef(url: entry.rules)
            if let done = checkedThisRun[entry.rules] {
                rules = done  // one rules document for several contests (CW and SSB) is read once
            } else {
                switch await fetcher.fetch(url, conditional: known != nil) {
                case .fetched(let response):
                    let hash = OrganiserPages.rulesDigest(response.body)
                    let version = OrganiserPages.statedVersion(response.body)
                    if let known, known.sha256 == hash {
                        rules = known
                        if let version { rules.version = version }
                    } else {
                        rules = RulesRef(url: entry.rules, version: version, sha256: hash, checkedOn: day)
                    }
                case .notModified:
                    break
                case .disallowed:
                    notes.append("\(entry.rules): disallowed by robots.txt; rules not checked")
                case .failed(let reason):
                    notes.append("\(reason); rules not checked")
                }
                checkedThisRun[entry.rules] = rules
            }
            var listRefs: [ListRef] = []
            for list in entry.lists ?? [] {
                if let (ref, stagedList) = await stage(list, entry: entry, files: files, notes: &notes) {
                    listRefs.append(ref)
                    if let stagedList { staged.append(stagedList) }
                }
            }
            for index in matching {
                var event = events[index]
                event.rules = rules
                event.definitionId = event.definitionId ?? entry.definitionId
                if let organiser = entry.organiser { event.organiser = organiser }
                event.lists = listRefs + event.lists.filter { ref in !listRefs.contains { $0.id == ref.id } }
                event.sources.append(SourceRef(source: sourceId, url: entry.rules,
                                               retrievedOn: rules.checkedOn ?? day))
                events[index] = event.canonicalised()
            }
        }
        return (events, staged)
    }

    /// Downloads one list and stages it; the staged file is rewritten only when the content changed.
    func stage(_ list: CrawlConfig.ListSource, entry: CrawlConfig.Organiser, files: CrawlerFiles,
               notes: inout [String]) async -> (ListRef, StagedList?)? {
        let path = "staged-lists/\(list.id).yml"
        let existingData = try? files.read(path)
        let existing = existingData.flatMap { try? ContestList.parse(String(decoding: $0, as: UTF8.self)) }
        guard let url = URL(string: list.url) else { return nil }
        var data = existingData
        var stagedList: StagedList?
        switch await fetcher.fetch(url, conditional: existing != nil) {
        case .fetched(let response):
            do {
                let converted = try OrganiserPages.convert(response.body, config: list,
                                                           contests: entry.definitionId.map { [$0] } ?? [], day: day)
                let problems = converted.problems()
                if !problems.isEmpty {
                    notes.append("list \(list.id): \(problems.count) problems: "
                                 + problems.prefix(5).joined(separator: "; "))
                }
                if let existing, let existingData, OrganiserPages.sameContent(existing, converted) {
                    data = existingData
                } else {
                    let yaml = Data(converted.yaml().utf8)
                    data = yaml
                    stagedList = StagedList(id: list.id, path: path, data: yaml, entries: converted.entries.count,
                                            changed: true)
                }
            } catch {
                notes.append("list \(list.id): not converted: \(error)")
            }
        case .notModified:
            break
        case .disallowed:
            notes.append("\(list.url): disallowed by robots.txt; list not downloaded")
        case .failed(let reason):
            notes.append("\(reason); list not downloaded")
        }
        let kind: ListRef.Kind = list.kind
        return (ListRef(id: list.id, kind: kind, url: list.url, sha256: data.map(OrganiserPages.sha256)), stagedList)
    }

    // MARK: - the result

    /// Events whose name is one of a `definitionLinks` entry get that definition (kept when one is already set).
    func linkingDefinitions(_ events: [ContestEvent]) -> [ContestEvent] {
        var byName: [String: String] = [:]
        for link in config.definitionLinks ?? [] {
            for name in link.names { byName[ContestNames.normalised(name)] = link.definitionId }
        }
        // A name that two definitions share is ambiguous and links nothing; explicit links always win.
        var byDefinition: [String: String] = [:]
        var ambiguous = Set<String>()
        for definition in definitionNames {
            for name in definition.names {
                let key = ContestNames.normalised(name)
                if key.isEmpty { continue }
                if let known = byDefinition[key], known != definition.id { ambiguous.insert(key) }
                byDefinition[key] = definition.id
            }
        }
        for key in ambiguous { byDefinition[key] = nil }
        for (key, id) in byDefinition where byName[key] == nil { byName[key] = id }
        var templates: [String: String] = [:]
        for link in config.templateLinks ?? [] {
            for name in link.names { templates[ContestNames.normalised(name)] = link.templateId }
        }
        guard !byName.isEmpty || !templates.isEmpty else { return events }
        return events.map { event in
            let key = ContestNames.normalised(event.name)
            var linked = event
            if event.definitionId == nil, let id = byName[key] { linked.definitionId = id }
            // A contest with a definition needs no template; one without keeps what a source or the links say.
            linked.templateDefinitionId = linked.definitionId == nil
                ? (event.templateDefinitionId ?? templates[key]) : nil
            return linked
        }
    }

    func finish(events rawEvents: [ContestEvent], conflicts: [CalendarMerge.Conflict], previous: ContestCalendar?,
                notes: [String]) -> CrawlResult {
        let events = linkingDefinitions(rawEvents)
        let previousById = Dictionary((previous?.events ?? []).map { ($0.id, $0) },
                                      uniquingKeysWith: { first, _ in first })
        // An event that did not change keeps the days its sources were read, so an idle crawl changes no bytes.
        let stable = events.map { event -> ContestEvent in
            guard let before = previousById[event.id], Self.withoutReadDays(before) == Self.withoutReadDays(event) else {
                return event
            }
            var copy = event
            copy.sources = before.sources
            return copy.canonicalised()
        }
        let referenced = Set(stable.flatMap { $0.sources.map(\.source) })
        var sources = config.sources.map(\.calendarSource)
        for source in previous?.sources ?? [] where config.source(source.id) == nil && referenced.contains(source.id) {
            sources.append(source)
        }
        var calendar = ContestCalendar(generatedAt: previous?.generatedAt, sources: sources, events: stable)
            .canonicalised()
        let previousBytes = try? previous?.encoded()
        let changed = previousBytes == nil || (try? calendar.encoded()) != previousBytes
        if changed { calendar.generatedAt = UtcStamp.string(now) }
        let changes = CalendarChanges.between(previous ?? ContestCalendar(sources: [], events: []), calendar)
        return CrawlResult(calendar: calendar, changes: changes, conflicts: conflicts, problems: calendar.problems(),
                           notes: notes, stagedLists: [], calendarChanged: changed, requests: [])
    }

    static func withoutReadDays(_ event: ContestEvent) -> ContestEvent {
        var copy = event
        copy.sources = event.sources.map { ref in
            var bare = ref
            bare.retrievedOn = nil
            return bare
        }
        return copy.canonicalised()
    }
}
