import Foundation
import MCLCore
import Testing
@testable import MCLAppModel

/// A trim of the overloaded spot buffer goes to the message window, at most once a minute with the spots removed
/// since the last report (MCL-29).
@MainActor @Suite struct SpotOverloadReportTests {

    @Test func trimsAreReportedAtMostOnceAMinute() async throws {
        let app = try await TestApp.make()
        let cluster: DxClusterModel = app.model.dxCluster
        let before: Int = app.model.messages.lines.count
        cluster.noteOverload(SpotBuffer.Overload(removed: 1_000, kept: 9_000, limit: 10_000))
        #expect(app.model.messages.lines.count == before + 1)
        #expect(app.model.messages.lines.last?.text
                == "Příliš mnoho spotů najednou: 1000 nejstarších odstraněno, ponecháno 9000 (limit 10000)")
        // Within the minute: counted, not reported.
        cluster.noteOverload(SpotBuffer.Overload(removed: 500, kept: 9_000, limit: 10_000))
        #expect(app.model.messages.lines.count == before + 1)
        // A minute later the next trim reports both.
        cluster.overloadReportedAt = cluster.overloadReportedAt.map { $0.addingTimeInterval(-61) }
        cluster.noteOverload(SpotBuffer.Overload(removed: 250, kept: 9_000, limit: 10_000))
        #expect(app.model.messages.lines.count == before + 2)
        #expect(app.model.messages.lines.last?.text.hasPrefix("Příliš mnoho spotů najednou: 750 nejstarších") == true)
    }

    /// The model's buffer has the guard: an overload of a real buffer reaches the message window.
    @Test(.mainActorSafetyNet) func theClusterBufferIsGuarded() async throws {
        let app = try await TestApp.make()
        let cluster: DxClusterModel = app.model.dxCluster
        let before: Int = app.model.messages.lines.count
        cluster.spots.setOverloadGuard(limit: 10) { [weak cluster] overload in
            MainHop.post { cluster?.noteOverload(overload) }
        }
        for index in 0..<11 {
            cluster.spots.add(DxSpot(spotter: "OK1ABC", freqHz: 14_000_000 + index * 100, dxCall: "W\(index)AA",
                                     comment: ""))
        }
        await untilObserved { app.model.messages.lines.count > before }
        #expect(app.model.messages.lines.last?.text.contains("limit 10") == true)
    }
}
