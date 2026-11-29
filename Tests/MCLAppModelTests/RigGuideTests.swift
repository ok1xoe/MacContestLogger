import Foundation
import MCLCore
import Testing
@testable import MCLAppModel

/// The first-run radio guide (MCL-149): when it is due, that it opens once, and what its choice writes.
@MainActor @Suite struct RigGuideTests {

    @Test func itIsDueOnlyWhileNoRigIsSetUp() async throws {
        let fresh = try await TestApp.make()
        #expect(fresh.model.rigGuideDueAtStart)
        let configured = try await TestApp.make { config, _ in
            config.rig.model = 3073
            config.rig.device = "/dev/cu.usbserial-1"
        }
        #expect(!configured.model.rigGuideDueAtStart)
        let shown = try await TestApp.make { config, _ in
            config.rigGuideShown = true
        }
        #expect(!shown.model.rigGuideDueAtStart)
    }

    @Test func openingItOnceRemembersIt() async throws {
        let app = try await TestApp.make()
        app.model.openRigGuide()
        #expect(app.model.windows.openIds.contains(AppModel.rigGuideWindowId))
        #expect(app.model.config.config.rigGuideShown)
        #expect(!app.model.rigGuideDueAtStart)
        #expect(WindowsModel.notPersisted.contains(AppModel.rigGuideWindowId))
    }

    @Test func theChoiceSetsRigOne() async throws {
        let app = try await TestApp.make()
        let ft991 = HamlibRigModel(number: 1035, mfg: "Yaesu", model: "FT-991")
        let line = HamlibRigCaps.SerialLine(minBaud: 4_800, maxBaud: 38_400, dataBits: 8, parity: .none, stopBits: 2,
                                            flow: .hardware)
        app.model.applyRigGuide(model: ft991, device: "/dev/cu.SLAB_USBtoUART", line: line)
        let rig: RigConfig = app.model.config.config.rig
        #expect(rig.model == 1035)
        #expect(rig.modelLabel == ft991.description)
        #expect(rig.mode == .launchDaemon)
        #expect(rig.device == "/dev/cu.SLAB_USBtoUART")
        #expect(rig.baud == 38_400 && rig.stopBits == 2 && rig.flowControl == .hardware)

        app.model.applyRigGuide(model: ft991, device: "", line: nil, runningAt: ("192.168.1.30", 4534))
        let running: RigConfig = app.model.config.config.rig
        #expect(running.mode == .connectRunning)
        #expect(running.host == "192.168.1.30" && running.port == 4534)
        await app.model.rig.settle()
    }
}
