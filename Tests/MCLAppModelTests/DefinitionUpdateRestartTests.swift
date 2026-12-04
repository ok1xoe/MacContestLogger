import Foundation
import MCLContestCalendar
import MCLCore
import Testing
@testable import MCLAppModel

/// A real `URLSession` fetcher that records what the updater asks of it: the order of the calls (a discard is an
/// event of its own), and how many downloads run at the same time.
final class RecordingFetcher: DataFetcher, @unchecked Sendable {
    private let inner = URLSessionDataFetcher()
    private let lock = NSLock()
    private var log: [String] = []
    private var inFlight = 0
    private var highest = 0

    var events: [String] { lock.withLock { log } }
    var peak: Int { lock.withLock { highest } }

    func discardCache() async {
        lock.withLock { log.append("discard") }
        await inner.discardCache()
    }

    func fetch(_ url: URL) async throws -> (status: Int, data: Data) {
        lock.withLock {
            log.append("fetch " + url.path)
            inFlight += 1
            highest = max(highest, inFlight)
        }
        defer { lock.withLock { inFlight -= 1 } }
        return try await inner.fetch(url)
    }
}

/// Lets a progress handler (called on the worker's thread) cancel the task that runs the update.
private final class TaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var task: Task<Void, Never>?

    func set(_ task: Task<Void, Never>) { lock.withLock { self.task = task } }
    func cancel() { lock.withLock { task }?.cancel() }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func bump() -> Int { lock.withLock { count += 1; return count } }
}

/// MCL-263: an update that follows a cancelled one starts from scratch (nothing is kept, nothing runs on in the
/// background), every update says so first, and nothing is stored before the whole set is downloaded.
@MainActor @Suite struct DefinitionUpdateRestartTests {

    static let fileCount = 60

    static func routes() -> [String: LocalHttpServer.Response] {
        var routes: [String: LocalHttpServer.Response] = [
            "/data/index-v2.txt": .init(body: names().joined(separator: "\n") + "\n"),
        ]
        for name in names() {
            routes["/data/" + name] = .init(body: "body of " + name,
                                            headers: ["Cache-Control": "max-age=3600", "ETag": "\"v1\""])
        }
        return routes
    }

    nonisolated static func stored(_ root: URL) -> [String] {
        ((try? FileManager.default.subpathsOfDirectory(atPath: root.path)) ?? []).filter { !$0.isEmpty }.sorted()
    }

    static func names() -> [String] {
        (1...fileCount).map { "multipliers/set-" + String(format: "%02d", $0) + ".yaml" }
    }

    /// The updater's network phases (index and downloads), reported through `progress`.
    static func download(_ fetcher: any DataFetcher, base: URL,
                         progress: @escaping DefinitionUpdater.ProgressHandler) async
        -> Result<DefinitionUpdater.Downloaded, DefinitionUpdaterError> {
        let updater = DefinitionUpdater(fetcher: fetcher)
        do {
            let index = try await updater.fetchIndex(base, progress: progress)
            return .success(try await updater.download(index, progress: progress))
        } catch {
            return .failure(error)
        }
    }

    /// The measurement behind the question „why do the first files of a restarted update go by so fast?": a run is
    /// cancelled after a dozen files and started again over a real `URLSession` against a local server. The
    /// restarted run must ask the server for the index and every file again, once each, in order, one at a time,
    /// and the cancelled run must leave no request behind (a request that arrived late would show up inside the
    /// restarted run's requests).
    @Test func aRestartedUpdateDownloadsEverythingAgainOneFileAtATime() async throws {
        let server = try LocalHttpServer(routes: Self.routes())
        defer { server.stop() }
        let base: URL = try #require(URL(string: server.url("/data/")))
        let fetcher = RecordingFetcher()

        let box = TaskBox()
        let task = Task {
            _ = await Self.download(fetcher, base: base) { progress in
                if case .downloading(_, let number, _) = progress, number == 12 { box.cancel() }
            }
        }
        box.set(task)
        await task.value
        let cancelledRun: [String] = server.requestedPaths
        #expect(cancelledRun.first == "/data/index-v2.txt")
        #expect(cancelledRun.count < Self.fileCount, "the cancelled run stopped early")

        let restarted: Result<DefinitionUpdater.Downloaded, DefinitionUpdaterError> =
            await Self.download(fetcher, base: base) { _ in }
        if case .failure(let error) = restarted { Issue.record("the restarted update failed: \(error.message)") }

        let expected: [String] = ["/data/index-v2.txt"] + Self.names().map { "/data/" + $0 }
        #expect(Array(server.requestedPaths.dropFirst(cancelledRun.count)) == expected)
        #expect(fetcher.peak == 1)
        // Both runs began with a discard, before their first download.
        let events: [String] = fetcher.events
        #expect(events.filter { $0 == "discard" }.count == 2)
        #expect(events.first == "discard")
        #expect(events[events.firstIndex(of: "discard")! + 1] == "fetch /data/index-v2.txt")
    }

    @Test func theRealFetcherDiscardsItsSessionAndKeepsWorking() async throws {
        let server = try LocalHttpServer(routes: Self.routes())
        defer { server.stop() }
        let fetcher = URLSessionDataFetcher()
        let url: URL = try #require(URL(string: server.url("/data/index-v2.txt")))

        let first = try await fetcher.fetch(url)
        await fetcher.discardCache()
        let second = try await fetcher.fetch(url)

        #expect(first.status == 200 && second.status == 200 && first.data == second.data)
        #expect(server.requestedPaths == ["/data/index-v2.txt", "/data/index-v2.txt"])
    }

    @Test func everyUpdateStartsByDiscardingTheCacheBeforeTheIndex() async throws {
        let fetcher = ScopedFetcher(files: try DefinitionUpdateScopeModelTests.files())
        let app = try await DefinitionUpdateScopeModelTests.make(fetcher)

        for scope in [nil, "test-a"] as [String?] {
            app.model.dataTools.updateDefinitions(contest: scope)
            await app.model.dataTools.settle()
            let session = try #require(app.model.dataTools.definitionUpdate)
            let texts: [String] = session.lines.map { app.model.language.text($0.message) }
            #expect(texts.prefix(2) == ["Zahazuji data z mezipaměti…", "Stahuji index definic (index-v2.txt)…"])
        }
    }

    @Test func nothingIsStoredUntilTheWholeSetIsDownloadedAndACancelLaterComesTooLate() async throws {
        let files: [String: String] = try DefinitionUpdateScopeModelTests.files()
        let fetcher = ScopedFetcher(files: files)
        let root: URL = FileManager.default.temporaryDirectory
            .appendingPathComponent("mcl-263-" + UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let source = DataToolsModel.DefinitionSource(fetcher: fetcher, base: DefinitionUpdateScopeModelTests.base)

        let beforeLastDownload = Snapshot()
        let afterFirstWrite = Snapshot()
        let box = TaskBox()
        let applied = Counter()
        let task = Task {
            let result = await DataToolsModel.downloadAndApply(source, root: root) { progress in
                switch progress {
                case .downloading(_, let number, let total) where number == total:
                    beforeLastDownload.set(Self.stored(root))
                case .applied:
                    if applied.bump() == 1 {
                        afterFirstWrite.set(Self.stored(root))
                        box.cancel() // too late: the files are being stored
                    }
                default: break
                }
            }
            #expect((try? result.get().count(.new)) == 2)
        }
        box.set(task)
        await task.value

        #expect(beforeLastDownload.value == [], "the last file is being downloaded and nothing is on disk yet")
        #expect(afterFirstWrite.value.contains("contests/test-a.yaml"))
        #expect(Self.stored(root).contains(".update-manifest.properties"))
        #expect(Self.stored(root).contains("contests/test-b.yaml"))
    }

    @Test func aCancelledDownloadStoresNoFileAndNoManifest() async throws {
        let fetcher = ScopedFetcher(files: try DefinitionUpdateScopeModelTests.files(),
                                    blocking: "contests/test-b.yaml")
        let app = try await DefinitionUpdateScopeModelTests.make(fetcher)
        let root = URL(fileURLWithPath: try #require(app.model.config.config.contestDataDir))
        let before: [String] = (try FileManager.default.subpathsOfDirectory(atPath: root.path)).sorted()

        app.model.dataTools.updateDefinitions()
        var started = fetcher.reached.makeAsyncIterator()
        _ = await started.next() // test-a is downloaded, test-b is in flight
        try #require(app.model.dataTools.definitionUpdate).requestCancel()
        await app.model.dataTools.settle()

        #expect(try FileManager.default.subpathsOfDirectory(atPath: root.path).sorted() == before)
    }

    /// MCL-263: the calendar's one-definition update opens the window with the log, keeps it open when the update
    /// ends (the user confirms with Zavřít) and the detail then offers „Vytvořit závod".
    @Test func theCalendarUpdateKeepsTheWindowOpenUntilTheUserClosesIt() async throws {
        let fetcher = ScopedFetcher(files: try DefinitionUpdateScopeModelTests.files())
        let app = try await DefinitionUpdateScopeModelTests.make(fetcher)
        let model: ContestCalendarModel = app.model.contestCalendar
        var event: ContestEvent = CalendarSamples.base().events[1]
        event.definitionId = "test-a"
        #expect(!app.model.dialogs.isOpen(.definitionUpdate))
        #expect(!model.canCreateContest(event))

        model.updateDefinition(for: event)
        await app.model.dataTools.settle()

        #expect(app.model.dialogs.isOpen(.definitionUpdate))
        let session = try #require(app.model.dataTools.definitionUpdate)
        #expect(!session.isRunning && session.report?.count(.new) == 1)
        #expect(!session.lines.isEmpty)
        #expect(model.canCreateContest(event))

        app.model.dialogs.setOpen(.definitionUpdate, false) // Zavřít
        #expect(!app.model.dialogs.isOpen(.definitionUpdate))
        #expect(model.canCreateContest(event))
        #expect(session.report?.count(.new) == 1, "closing a finished update cancels nothing")
    }
}

private final class Snapshot: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String]?

    func set(_ items: [String]) { lock.withLock { self.items = items } }
    var value: [String] { lock.withLock { items ?? ["<never set>"] } }
}
