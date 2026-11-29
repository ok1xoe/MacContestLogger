import Foundation
import MCLCore
import Testing
@testable import MCLAppModel

/// MCL-146: the CAT connection explained in the CAT log, and another rig on an external rigctld warned about.
/// Fake daemons on 127.0.0.1 only.
@MainActor @Suite struct CatDiagnosticsTests {

    static func log(_ app: RigApp) -> [String] {
        app.model.catLog.open()
        defer { app.model.catLog.close() }
        return app.model.catLog.lines
    }

    @Test(.mainActorSafetyNet) func theConnectionIsExplainedInTheCatLog() async throws {
        let fake = try FakeRigctld(freqHz: 7_158_000, mode: "USB")
        defer { fake.stop() }
        let app = try await RigApp.make { config, _ in
            config.rig = fakeRigConfig(fake.port, label: "3073 — Icom IC-7300")
        }
        await app.connect()
        await app.settle()
        #expect(Self.log(app).contains { $0.contains("Připojeno k Icom IC-7300, 7158.0 kHz") })
    }

    @Test(.mainActorSafetyNet) func anotherRigOnARunningDaemonIsWarned() async throws {
        let fake = try FakeRigctld()
        defer { fake.stop() }
        let app = try await RigApp.make(configure: { config, _ in
            config.rig = fakeRigConfig(fake.port, label: "1040 — Yaesu FTDX-101D")
            config.rig.model = 1040
        }, adjust: { environment in
            environment.hardware.catTest = .rigctld(portExists: { _ in false })
        })
        await app.connect()
        await untilObserved { app.model.status.message.hasPrefix("Pozor") }
        #expect(app.model.status.message
                == "Pozor: rigctld je nastavený na Icom IC-7300, v MCL je Yaesu FTDX-101D — sjednoť model (Nastavení → Hardware → Set).")
        await app.settle()
    }

    @Test(.mainActorSafetyNet) func theSameRigIsNotWarned() async throws {
        let fake = try FakeRigctld()
        defer { fake.stop() }
        let app = try await RigApp.make(configure: { config, _ in
            config.rig = fakeRigConfig(fake.port, label: "3073 — Icom IC-7300")
            config.rig.model = 3073
        }, adjust: { environment in
            environment.hardware.catTest = .rigctld(portExists: { _ in false })
        })
        await app.connect()
        await app.settle()
        // The model check's own connection has come and gone.
        await eventually("model checked") { fake.commands.contains("+\\dump_caps") }
        await app.settle()
        #expect(!app.model.status.message.hasPrefix("Pozor"))
    }

    @Test(.mainActorSafetyNet) func aFailedConnectGetsAdvice() async throws {
        let closed = try FakeRigctld()
        let port: Int = closed.port
        closed.stop()
        let app = try await RigApp.make { config, _ in
            config.rig = fakeRigConfig(port)
        }
        app.rig.toggle(vfo: 0)
        await eventually("connect failed") { !app.rig.snapshot(vfo: 0).connecting && app.rig.snapshot(vfo: 0).statusMessage != nil }
        await app.settle()
        #expect(Self.log(app).contains { $0.contains("CAT se nepřipojil") })
    }
}
