import Foundation
import MCLCore
import Testing
@testable import MCLAppModel

/// The app models as the App Store (sandboxed) build sets them up, over temporary directories and fakes.
@MainActor @Suite struct AppStoreBuildTests {

    @Test func aFreshInstallationStartsInTheSystemLanguageWithContestsAndCountryData() async throws {
        let dir = try TempDir()
        let dataDir: URL = dir.child("data")
        try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        // A resources folder like the bundle's: the reference data of the repository, a small contest data set.
        let resources: URL = dir.child("Resources")
        let repository: URL = Fixtures.coreFixtures.deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: repository.appendingPathComponent("packaging/appstore/ReferenceData"),
                                         to: resources.appendingPathComponent("ReferenceData"))
        try FileManager.default.copyItem(at: repository.appendingPathComponent("contest-data"),
                                         to: resources.appendingPathComponent("contest-data"))
        var environment = AppModel.Environment(
            dataDir: dataDir, dxccDir: nil, rescoreClock: ManualClock(), geometryClock: ManualClock(),
            backupClock: ManualClock(),
            definitionSource: DataToolsModel.DefinitionSource(fetcher: UnreachableFetcher()))
        environment.features = .appStore
        environment.freshInstallLanguage = "en"
        environment.useBundledReferenceData(resources)
        let model: AppModel = try await AppModel.bootstrap(environment)
        #expect(model.language.code == "en")
        #expect(model.contest.engineAvailable)
        #expect(model.contest.runtime.available.contains { $0.id == "cq-ww-cw" })
        #expect(model.contest.runtime.dxccLookup?.resolve("OK1XOE")?.name == "Czech Republic")
        #expect(FileManager.default.fileExists(
            atPath: dataDir.appendingPathComponent("contest-data/.update-manifest.properties").path))
        #expect(environment.mapData.loadGeo().rings.count > 1_000)
        await model.shutdown()
    }

    @Test func anExistingConfigurationKeepsItsLanguage() async throws {
        let app = try await TestApp.make(adjust: { environment in
            environment.features = .appStore
            environment.freshInstallLanguage = "en"
        })
        #expect(app.model.language.code == "cs")
    }

    @Test func theStoreBuildHidesTheUpdateCheckAndNeverStartsRigctld() async throws {
        let app = try await TestApp.make(configure: { config, _ in
            config.rig.host = "ignored"
            config.checkUpdatesAtStart = true
        }, adjust: { environment in
            environment.features = .appStore
        })
        let model: AppModel = app.model
        #expect(model.config.config.rig.mode == .launchDaemon, "the stored setting is not rewritten")
        #expect(model.rig.rigConfig(vfo: 0).mode == .connectRunning)
        #expect(model.rig.rigConfig(vfo: 0).host == "localhost")
        let shown: [String] = model.menu.tree.flatMap { Self.ids($0, menu: model.menu) }
        #expect(!shown.contains("help.checkUpdates"))
        #expect(shown.contains("help.dataFolder"))
        model.updates.checkNow()
        #expect(!model.updates.isChecking)
        model.applyRunningRigctld(host: "shack.local", port: 4540)
        #expect(model.config.config.rig.mode == .connectRunning)
        #expect(model.config.config.rig.host == "shack.local")
        #expect(model.config.config.rig.port == 4540)
        #expect(model.config.config.rig.modelLabel == "2 — Hamlib NET rigctl")
    }

    @Test func theDeveloperIdBuildKeepsTheUpdateItem() async throws {
        let app = try await TestApp.make()
        let shown: [String] = app.model.menu.tree.flatMap { Self.ids($0, menu: app.model.menu) }
        #expect(shown.contains("help.checkUpdates"))
        #expect(app.model.rig.rigConfig(vfo: 0).mode == .launchDaemon)
    }

    private static func ids(_ node: MenuNode, menu: MenuModel) -> [String] {
        [node.id] + menu.menuChildren(node).flatMap { ids($0, menu: menu) }
    }
}
