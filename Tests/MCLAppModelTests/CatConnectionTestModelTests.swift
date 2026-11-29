import Foundation
import MCLCore
import Testing
@testable import MCLAppModel

/// „Test spojení" of the CAT window over a fake rigctld on 127.0.0.1 (MCL-147), never the shared daemon.
@MainActor @Suite struct CatConnectionTestModelTests {

    @Test(.mainActorSafetyNet) func theTestReachesTheFakeDaemonAndReadsOnly() async throws {
        let fake = try FakeRigctld(freqHz: 7_158_000, mode: "USB")
        defer { fake.stop() }
        let app = try await RigApp.make(configure: { config, _ in
            config.rig = fakeRigConfig(fake.port, label: "3073 — Icom IC-7300")
        }, adjust: { environment in
            environment.hardware.catTest = .rigctld(portExists: { _ in false })
        })
        app.rig.runConnectionTest()
        #expect(app.rig.connectionTestRunning)
        await untilObserved { !app.rig.connectionTestRunning }
        let steps = try #require(app.rig.connectionTestSteps)
        #expect(steps.map(\.outcome) == [.skipped, .passed, .passed, .passed, .passed])
        #expect(steps[3].detail == "7158.00 kHz")
        #expect(steps[4].detail == "Icom IC-7300")
        #expect(fake.commands.allSatisfy { ["f", "m", "s", "+\\dump_caps"].contains($0) }, "\(fake.commands)")
    }

    @Test(.mainActorSafetyNet) func anotherModelOnTheDaemonWarns() async throws {
        let fake = try FakeRigctld()
        defer { fake.stop() }
        let app = try await RigApp.make(configure: { config, _ in
            config.rig = fakeRigConfig(fake.port, label: "1040 — Yaesu FTDX-101D")
        }, adjust: { environment in
            environment.hardware.catTest = .rigctld(portExists: { _ in false })
        })
        app.rig.runConnectionTest()
        await untilObserved { !app.rig.connectionTestRunning }
        let model = try #require(app.rig.connectionTestSteps?.last)
        #expect(model.outcome == .warning)
        #expect(model.reason == .modelMismatch(reported: "Icom IC-7300", configured: "Yaesu FTDX-101D"))
    }

    /// The inert hardware (agents, tests) reaches nothing.
    @Test(.mainActorSafetyNet) func inertHardwareReachesNothing() async throws {
        let app = try await TestApp.make { config, _ in
            config.rig.mode = .connectRunning
        }
        app.model.rig.runConnectionTest()
        await untilObserved { !app.model.rig.connectionTestRunning }
        #expect(app.model.rig.connectionTestSteps?[1].outcome == .failed)
    }
}
