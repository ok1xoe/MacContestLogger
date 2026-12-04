import Foundation
import Testing
@testable import MCLCore

/// A fetcher whose download of `blockedPath` waits until the task is cancelled (no timers: the test learns that the
/// download started from `reached` and then cancels the task).
final class GateFetcher: DataFetcher, @unchecked Sendable {
    private let inner: FakeFetcher
    private let blockedPath: String
    private let lock = NSLock()
    private var waiting: CheckedContinuation<(status: Int, data: Data), any Error>?
    private var cancelledEarly = false
    let reached: AsyncStream<Void>
    private let reachedSignal: AsyncStream<Void>.Continuation

    init(_ inner: FakeFetcher, blocking path: String) {
        self.inner = inner
        blockedPath = path
        (reached, reachedSignal) = AsyncStream.makeStream(of: Void.self)
    }

    func fetch(_ url: URL) async throws -> (status: Int, data: Data) {
        guard url.path(percentEncoded: false).hasSuffix("/" + blockedPath) else { return try await inner.fetch(url) }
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
}

/// MCL-261: the update of one contest downloads only its files; a cancelled update stores nothing.
@Suite struct DefinitionUpdaterScopeTests {

    /// A server with two contests: `abc` (set `abc_set` with the values file `abc_set.csv`, the member list
    /// `abc_members.yml`) and `other` (set `other_set`), and a file no contest needs.
    static func server() -> FakeFetcher {
        let fetcher = FakeFetcher()
        fetcher["contests/abc.yaml"] = DefinitionEditing.template("abc", "ABC")
            .replacingOccurrences(of: "set: dxcc_entities", with: "set: abc_set")
            .replacingOccurrences(of: "dupe: {", with: "callHistory: abc_members.yml\ndupe: {")
        fetcher["contests/other.yaml"] = DefinitionEditing.template("other", "Other")
            .replacingOccurrences(of: "set: dxcc_entities", with: "set: other_set")
        fetcher["multipliers/abc_set.yaml"] = "schemaVersion: 1\nid: abc_set\nkind: FIXED\nvaluesFile: abc_set.csv\n"
        fetcher["multipliers/abc_set.csv"] = "A\nB\n"
        fetcher["multipliers/abc_members.yml"] = "OK1ABC: {}\n"
        fetcher["multipliers/other_set.yaml"] = "schemaVersion: 1\nid: other_set\nkind: FIXED\n"
        fetcher["multipliers/dxcc_entities.yaml"] = DefinitionUpdaterTests.multiplier
        fetcher["bandplan.yaml"] = "b"
        let all = ["contests/abc.yaml", "contests/other.yaml", "multipliers/abc_set.yaml", "multipliers/abc_set.csv",
                   "multipliers/abc_members.yml", "multipliers/other_set.yaml", "multipliers/dxcc_entities.yaml",
                   "bandplan.yaml"]
        fetcher["index-v2.txt"] = "# index\n" + all.joined(separator: "\n") + "\n"
        return fetcher
    }

    static func runContest(_ id: String, _ fetcher: any DataFetcher, _ dir: URL) async throws -> DefinitionUpdater.Report {
        let updater = DefinitionUpdater(fetcher: fetcher)
        let index = try await updater.fetchIndex(DefinitionUpdaterTests.base)
        let manifest = try DefinitionUpdater.loadManifest(dataDir: dir)
        let downloaded = try await updater.download(index, contest: id)
        return try DefinitionUpdater.apply(downloaded, manifest: manifest, dataDir: dir)
    }

    @Test func oneContestDownloadsOnlyItsFileAndTheFilesItNeeds() async throws {
        let fetcher = Self.server()
        let dir = try DefinitionUpdaterTests.tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let report = try await Self.runContest("abc", fetcher, dir)

        let expected = ["contests/abc.yaml", "multipliers/abc_set.yaml", "multipliers/abc_set.csv",
                        "multipliers/abc_members.yml"]
        #expect(Set(report.files.map(\.path)) == Set(expected))
        #expect(report.files.allSatisfy { $0.status == .new })
        // Only those files were requested (and the index), nothing else.
        let requested = Set(fetcher.requests.map { URL(string: $0)!.path(percentEncoded: false) })
        #expect(requested == Set(["/data/index-v2.txt"] + expected.map { "/data/" + $0 }))
        for path in expected { #expect(DefinitionUpdaterTests.exists(dir, path)) }
        for path in ["contests/other.yaml", "multipliers/other_set.yaml", "bandplan.yaml"] {
            #expect(!DefinitionUpdaterTests.exists(dir, path))
        }
        // The manifest lists only the downloaded files.
        #expect(try DefinitionUpdaterTests.manifestEntries(dir).count == expected.count)
    }

    @Test func oneContestKeepsLocalEditsAndOtherFilesAlone() async throws {
        let fetcher = Self.server()
        let dir = try DefinitionUpdaterTests.tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        _ = try await DefinitionUpdaterTests.run(fetcher, dir) // everything is downloaded first (manifest written)
        // abc.yaml edited locally, the server then publishes a newer version of it and of the other contest.
        let edited = dir.appendingPathComponent("contests/abc.yaml")
        try Data("# mine\n".utf8).write(to: edited)
        fetcher["contests/abc.yaml"] = DefinitionEditing.template("abc", "ABC2")
            .replacingOccurrences(of: "set: dxcc_entities", with: "set: abc_set")
        fetcher["multipliers/abc_set.csv"] = "A\nB\nC\n"
        fetcher["contests/other.yaml"] = DefinitionEditing.template("other", "Other2")
            .replacingOccurrences(of: "set: dxcc_entities", with: "set: other_set")
        let otherBefore = try DefinitionUpdaterTests.read(dir, "contests/other.yaml")

        let report = try await Self.runContest("abc", fetcher, dir)

        #expect(DefinitionUpdaterTests.statuses(report)["contests/abc.yaml"] == .skippedLocalChanges)
        #expect(DefinitionUpdaterTests.statuses(report)["multipliers/abc_set.csv"] == .updated)
        #expect(try DefinitionUpdaterTests.read(dir, "contests/abc.yaml") == "# mine\n")
        // The other contest was not touched (still the old copy), and no stale cleanup happened.
        #expect(try DefinitionUpdaterTests.read(dir, "contests/other.yaml") == otherBefore)
        #expect(report.count(.removed) + report.count(.keptStale) == 0)
        #expect(Set(report.files.map(\.path)).isDisjoint(with: ["contests/other.yaml", "bandplan.yaml"]))
    }

    @Test func aContestTheIndexDoesNotListFailsTheUpdate() async throws {
        let fetcher = Self.server()
        let dir = try DefinitionUpdaterTests.tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        await #expect(throws: DefinitionUpdaterError.self) {
            _ = try await Self.runContest("nope", fetcher, dir)
        }
        #expect(!DefinitionUpdaterTests.exists(dir, ".update-manifest.properties"))
    }

    @Test func theLegacyIndexIsUsedWhenTheFullOneIsMissing() async throws {
        let fetcher = Self.server()
        fetcher["index.txt"] = fetcher["index-v2.txt"]
        fetcher["index-v2.txt"] = nil
        let dir = try DefinitionUpdaterTests.tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let report = try await Self.runContest("other", fetcher, dir)
        #expect(Set(report.files.map(\.path)) == ["contests/other.yaml", "multipliers/other_set.yaml"])
    }

    // MARK: - cancelling

    @Test func cancellingTheDownloadsStopsTheUpdateAndStoresNothing() async throws {
        let fetcher = GateFetcher(Self.server(), blocking: "contests/other.yaml")
        let dir = try DefinitionUpdaterTests.tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let updater = DefinitionUpdater(fetcher: fetcher)
        let task = Task { () async throws -> DefinitionUpdater.Report in
            try await updater.update(DefinitionUpdaterTests.base, dataDir: dir)
        }
        // The files before the blocked one are downloaded when the blocked download starts.
        var signal = fetcher.reached.makeAsyncIterator()
        _ = await signal.next()
        task.cancel()
        let result = await task.result
        guard case .failure(let error) = result else {
            Issue.record("the cancelled update succeeded")
            return
        }
        #expect((error as? DefinitionUpdaterError) == DefinitionUpdaterError.cancelled)
        // Nothing was stored and no manifest was written: the data directory is as before.
        #expect(!DefinitionUpdaterTests.exists(dir, ".update-manifest.properties"))
        #expect(!DefinitionUpdaterTests.exists(dir, "contests/abc.yaml"))
    }

    @Test func aCancelledUpdateKeepsTheFilesOfAnEarlierOne() async throws {
        let plain = Self.server()
        let dir = try DefinitionUpdaterTests.tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        _ = try await DefinitionUpdaterTests.run(plain, dir)
        let manifestBefore = try Data(contentsOf: dir.appendingPathComponent(".update-manifest.properties"))
        let abcBefore = try DefinitionUpdaterTests.read(dir, "contests/abc.yaml")
        plain["contests/abc.yaml"] = DefinitionEditing.template("abc", "NEWER")
            .replacingOccurrences(of: "set: dxcc_entities", with: "set: abc_set")

        let fetcher = GateFetcher(plain, blocking: "bandplan.yaml")
        let updater = DefinitionUpdater(fetcher: fetcher)
        let task = Task { () async throws -> DefinitionUpdater.Report in
            try await updater.update(DefinitionUpdaterTests.base, dataDir: dir)
        }
        var signal = fetcher.reached.makeAsyncIterator()
        _ = await signal.next()
        task.cancel()
        _ = await task.result

        #expect(try DefinitionUpdaterTests.read(dir, "contests/abc.yaml") == abcBefore)
        #expect(try Data(contentsOf: dir.appendingPathComponent(".update-manifest.properties")) == manifestBefore)
    }
}
