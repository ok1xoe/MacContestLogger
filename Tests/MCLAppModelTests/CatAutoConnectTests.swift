import Foundation
import MCLCore
import Testing
@testable import MCLAppModel

/// CAT connects at start when it was connected at the last quit and the option is on (MCL-148). Only fake daemons on
/// 127.0.0.1 are used, never the shared rigctld.
@MainActor @Suite struct CatAutoConnectTests {

    @Test(.mainActorSafetyNet) func connectedAtQuitConnectsAtStart() async throws {
        let fake = try FakeRigctld(freqHz: 7_158_000, mode: "USB")
        defer { fake.stop() }
        let app = try await RigApp.make { config, _ in
            config.rig = fakeRigConfig(fake.port)
            config.catConnectedAtQuit = true
        }
        await eventually("connected at start") { app.rig.snapshot(vfo: 0).state != nil }
        #expect(app.rig.connected(vfo: 0))
        await app.settle()
    }

    @Test(.mainActorSafetyNet) func notConnectedAtQuitOrSwitchedOffStaysOff() async throws {
        let fake = try FakeRigctld()
        defer { fake.stop() }
        for (connectedAtQuit, enabled) in [(false, true), (true, false)] {
            let app = try await RigApp.make { config, _ in
                config.rig = fakeRigConfig(fake.port)
                config.catConnectedAtQuit = connectedAtQuit
                config.catAutoConnect = enabled
            }
            await app.settle()
            #expect(!app.rig.connected(vfo: 0), "connectedAtQuit \(connectedAtQuit), enabled \(enabled)")
            #expect(fake.connectionCount == 0)
        }
    }

    /// The quit records whether CAT was connected, and that reaches the saved config.
    @Test(.mainActorSafetyNet) func theQuitRecordsTheConnection() async throws {
        let fake = try FakeRigctld()
        defer { fake.stop() }
        let app = try await RigApp.make { config, _ in
            config.rig = fakeRigConfig(fake.port)
        }
        await app.connect()
        await app.model.shutdown()
        #expect(app.model.config.config.catConnectedAtQuit)
        #expect(try ConfigStore(file: app.app.dataDir.appendingPathComponent("config.json")).load().catConnectedAtQuit)

        let idle = try await RigApp.make { config, _ in
            config.rig = fakeRigConfig(fake.port)
            config.catConnectedAtQuit = true
            config.catAutoConnect = false
        }
        await idle.model.shutdown()
        #expect(!idle.model.config.config.catConnectedAtQuit)
    }

    @Test func theOptionRoundTripsThroughSettings() {
        var config = AppConfig()
        config.catAutoConnect = false
        let draft = ConfigurerDraft(config: config, bandSegments: [], digi: DigiFreqFile.Table(channels: []),
                                    defaultContestDataDir: "")
        #expect(!draft.catAutoConnect)
        #expect(AppConfig().catAutoConnect)
        #expect(!AppConfig().catConnectedAtQuit)
    }
}
