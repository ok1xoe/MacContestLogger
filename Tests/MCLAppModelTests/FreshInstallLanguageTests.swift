import Foundation
import MCLCore
import Testing
@testable import MCLAppModel

/// A new installation starts in the language the app passes in (English in the product); a settings file that
/// already exists keeps its own language.
@MainActor @Suite struct FreshInstallLanguageTests {

    private static func environment(_ dataDir: URL) -> AppModel.Environment {
        var environment = AppModel.Environment(
            dataDir: dataDir, dxccDir: nil, rescoreClock: ManualClock(), geometryClock: ManualClock(),
            backupClock: ManualClock(),
            definitionSource: DataToolsModel.DefinitionSource(fetcher: UnreachableFetcher()))
        environment.freshInstallLanguage = "en"
        return environment
    }

    @Test func aNewInstallationStartsInEnglish() async throws {
        let dir = try TempDir()
        let dataDir: URL = dir.child("data")
        try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        let model: AppModel = try await AppModel.bootstrap(Self.environment(dataDir))
        #expect(model.language.code == "en")
        await model.shutdown()
    }

    @Test func anExistingSettingsFileKeepsItsLanguage() async throws {
        let dir = try TempDir()
        let dataDir: URL = dir.child("data")
        try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        var config = AppConfig()
        config.language = "cs"
        try ConfigWriter.writeFile(config, to: dataDir.appendingPathComponent("config.json"))
        let model: AppModel = try await AppModel.bootstrap(Self.environment(dataDir))
        #expect(model.language.code == "cs")
        await model.shutdown()
    }
}
