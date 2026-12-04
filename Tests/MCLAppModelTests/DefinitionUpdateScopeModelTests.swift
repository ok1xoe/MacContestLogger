import Foundation
import MCLContestCalendar
import MCLCore
import Testing
@testable import MCLAppModel

/// A fetcher over a few in-memory files; the download of `blockedPath` waits until the task is cancelled (no
/// timers: the test learns from `reached` that it started and cancels then).
final class ScopedFetcher: DataFetcher, @unchecked Sendable {
    private let lock = NSLock()
    private var files: [String: Data]
    private var requested: [String] = []
    private let blockedPath: String?
    private var waiting: CheckedContinuation<(status: Int, data: Data), any Error>?
    private var cancelledEarly = false
    let reached: AsyncStream<Void>
    private let reachedSignal: AsyncStream<Void>.Continuation

    init(files: [String: String], blocking path: String? = nil) {
        self.files = files.mapValues { Data($0.utf8) }
        blockedPath = path
        (reached, reachedSignal) = AsyncStream.makeStream(of: Void.self)
    }

    var paths: [String] { lock.withLock { requested } }

    func fetch(_ url: URL) async throws -> (status: Int, data: Data) {
        let path: String = String(url.path(percentEncoded: false).dropFirst("/data/".count))
        lock.withLock { requested.append(path) }
        if let blockedPath, path == blockedPath {
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    let early = lock.withLock { () -> Bool in
                        if cancelledEarly { return true }
                        waiting = continuation
                        return false
                    }
                    if early {
                        continuation.resume(throwing: CancellationError())
                    } else {
                        reachedSignal.yield()
                    }
                }
            } onCancel: {
                let continuation = lock.withLock { () -> CheckedContinuation<(status: Int, data: Data), any Error>? in
                    cancelledEarly = true
                    defer { waiting = nil }
                    return waiting
                }
                continuation?.resume(throwing: CancellationError())
            }
        }
        guard let body = lock.withLock({ files[path] }) else { return (404, Data()) }
        return (200, body)
    }
}

/// MCL-261: the calendar's button updates one definition; the update window can cancel the run.
@MainActor @Suite struct DefinitionUpdateScopeModelTests {

    static let base = URL(string: "http://127.0.0.1:1/data/")!

    static func files() throws -> [String: String] {
        [
            "index-v2.txt": "contests/test-a.yaml\ncontests/test-b.yaml\n",
            "contests/test-a.yaml": try DataToolsModelTests.definitionYaml("test-a"),
            "contests/test-b.yaml": try DataToolsModelTests.definitionYaml("test-b"),
        ]
    }

    static func make(_ fetcher: ScopedFetcher) async throws -> TestApp {
        try await DataToolsModelTests.makeWithDataCopy(
            definitionSource: DataToolsModel.DefinitionSource(fetcher: fetcher, base: base))
    }

    static func contestFile(_ app: TestApp, _ name: String) throws -> Bool {
        let root = URL(fileURLWithPath: try #require(app.model.config.config.contestDataDir))
        return FileManager.default.fileExists(atPath: root.appendingPathComponent("contests/" + name).path)
    }

    @Test func updatingOneContestDownloadsOnlyItsDefinition() async throws {
        let fetcher = ScopedFetcher(files: try Self.files())
        let app = try await Self.make(fetcher)

        app.model.dataTools.updateDefinitions(contest: "test-a")
        await app.model.dataTools.settle()

        #expect(fetcher.paths == ["index-v2.txt", "contests/test-a.yaml"])
        #expect(try Self.contestFile(app, "test-a.yaml"))
        #expect(!(try Self.contestFile(app, "test-b.yaml")))
        let session = try #require(app.model.dataTools.definitionUpdate)
        #expect(session.report?.files.map(\.path) == ["contests/test-a.yaml"])
        #expect(app.model.contest.environment.catalog.contains { $0.id == "test-a" })
        #expect(!app.model.contest.environment.catalog.contains { $0.id == "test-b" })

        // Without a contest the whole index is downloaded, as before.
        app.model.dataTools.updateDefinitions()
        await app.model.dataTools.settle()
        #expect(try Self.contestFile(app, "test-b.yaml"))
    }

    @Test func theCalendarButtonUpdatesOnlyTheDefinitionOfTheEvent() async throws {
        let app = try await TestApp.make(fixedNow: CalendarSamples.now)
        let model: ContestCalendarModel = app.model.contestCalendar
        var one: [String] = []
        var all = 0
        model.onUpdateDefinition = { one.append($0) }
        model.onUpdateDefinitions = { all += 1 }
        let vhf: ContestEvent = CalendarSamples.base().events[1]
        #expect(model.offersDefinitionUpdate(vhf))

        model.updateDefinition(for: vhf)
        #expect(one == [try #require(vhf.definitionId)])
        #expect(all == 0)
        // The window-level button still updates everything.
        model.updateDefinitions()
        #expect(all == 1 && one.count == 1)
    }

    @Test func cancellingARunningUpdateEndsItAndStoresNothing() async throws {
        let fetcher = ScopedFetcher(files: try Self.files(), blocking: "contests/test-b.yaml")
        let app = try await Self.make(fetcher)

        app.model.dataTools.updateDefinitions()
        var started = fetcher.reached.makeAsyncIterator()
        _ = await started.next()
        let session = try #require(app.model.dataTools.definitionUpdate)
        #expect(session.isRunning && !session.isCancelling)

        session.requestCancel()
        #expect(session.isCancelling)
        await app.model.dataTools.settle()

        #expect(session.phase == .cancelled)
        #expect(!session.isRunning)
        #expect(session.report == nil)
        #expect(!session.hasProblems)
        let texts: [String] = session.lines.map { app.model.language.text($0.message) }
        #expect(texts.contains("Rušení aktualizace…"))
        #expect(texts.last == "Aktualizace definic zrušena")
        #expect(app.model.status.message == "Aktualizace definic zrušena")
        // Nothing was stored: not the file downloaded before the cancel, not the manifest.
        #expect(!(try Self.contestFile(app, "test-a.yaml")))
        let root = URL(fileURLWithPath: try #require(app.model.config.config.contestDataDir))
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(".update-manifest.properties").path))
        // The window stays open until the user closes it; a second cancel does nothing.
        #expect(app.model.dialogs.isOpen(.definitionUpdate))
        session.requestCancel()
        #expect(session.phase == .cancelled)
    }

    @Test func closingTheWindowWhileItRunsCancelsTheUpdate() async throws {
        let fetcher = ScopedFetcher(files: try Self.files(), blocking: "contests/test-b.yaml")
        let app = try await Self.make(fetcher)

        app.model.dataTools.updateDefinitions()
        var started = fetcher.reached.makeAsyncIterator()
        _ = await started.next()
        let session = try #require(app.model.dataTools.definitionUpdate)
        #expect(app.model.dialogs.isOpen(.definitionUpdate))

        app.model.dialogs.setOpen(.definitionUpdate, false)
        #expect(session.isCancelling)
        await app.model.dataTools.settle()

        #expect(session.phase == .cancelled)
        #expect(!app.model.dialogs.isOpen(.definitionUpdate))
        #expect(!(try Self.contestFile(app, "test-a.yaml")))
    }

    @Test func closingTheWindowAfterTheUpdateCancelsNothing() async throws {
        let fetcher = ScopedFetcher(files: try Self.files())
        let app = try await Self.make(fetcher)

        app.model.dataTools.updateDefinitions()
        await app.model.dataTools.settle()
        let session = try #require(app.model.dataTools.definitionUpdate)
        app.model.dialogs.setOpen(.definitionUpdate, false)

        #expect(!session.isCancelling)
        #expect(session.report?.count(.new) == 2)
    }
}
