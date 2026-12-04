import Foundation
import MCLContestCalendar
import MCLCore
import Testing
@testable import MCLAppModel

/// MCL-262: after a definition update the calendar detail is redrawn at once, and a repeated update downloads again.
@MainActor @Suite struct DefinitionUpdateFreshnessTests {

    @Test func theCalendarDetailIsInvalidatedWhenTheUpdateBringsTheDefinition() async throws {
        let fetcher = ScopedFetcher(files: try DefinitionUpdateScopeModelTests.files())
        let app = try await DefinitionUpdateScopeModelTests.make(fetcher)
        let model: ContestCalendarModel = app.model.contestCalendar
        var event: ContestEvent = CalendarSamples.base().events[1]
        event.definitionId = "test-a"
        #expect(!model.canCreateContest(event))

        let fired = FiredFlag()
        // The detail reads these while it is drawn; the tracking is what SwiftUI installs.
        withObservationTracking {
            _ = model.canCreateContest(event)
            _ = model.offersDefinitionUpdate(event)
        } onChange: {
            fired.set()
        }

        model.updateDefinition(for: event)
        await app.model.dataTools.settle()

        #expect(fired.value)
        #expect(model.canCreateContest(event))
        #expect(!model.offersDefinitionUpdate(event))
    }

    @Test func aRepeatedUpdateDownloadsAgainWhateverTheServerAllowsToCache() async throws {
        let cacheable: [String: String] = ["Cache-Control": "max-age=3600", "ETag": "\"v1\""]
        let server = try LocalHttpServer(routes: [
            "/data/contests/a.yaml": .init(body: "x", headers: cacheable),
        ])
        defer { server.stop() }
        let fetcher = URLSessionDataFetcher()
        let url: URL = try #require(URL(string: server.url("/data/contests/a.yaml")))

        for _ in 0..<2 {
            let reply = try await fetcher.fetch(url)
            #expect(reply.status == 200)
        }

        #expect(server.requestedPaths == ["/data/contests/a.yaml", "/data/contests/a.yaml"])
    }
}

/// Set from `withObservationTracking`'s `onChange` (any thread).
private final class FiredFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var fired = false

    func set() { lock.withLock { fired = true } }
    var value: Bool { lock.withLock { fired } }
}
