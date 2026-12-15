import Foundation
import Testing
@testable import MCLCore

/// The files of `packaging/appstore` (read from the repository): what the store build declares, asks for and carries.
@Suite struct AppStorePackagingTests {

    private static let repository = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
    private static let appStore = repository.appendingPathComponent("packaging/appstore")

    private static func plist(_ url: URL) throws -> [String: Any] {
        let value = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
        return try #require(value as? [String: Any])
    }

    @Test func theSandboxAsksOnlyForWhatTheAppUses() throws {
        let entitlements = try Self.plist(Self.appStore.appendingPathComponent("MacContestLogger.entitlements"))
        #expect(Set(entitlements.keys) == [
            "com.apple.security.app-sandbox", "com.apple.security.network.client",
            "com.apple.security.network.server", "com.apple.security.device.serial",
            "com.apple.security.device.audio-input", "com.apple.security.device.usb",
            "com.apple.security.files.user-selected.read-write", "com.apple.security.files.bookmarks.app-scope",
            "com.apple.security.print",
        ])
        #expect(entitlements.values.allSatisfy { ($0 as? Bool) == true })
    }

    /// The two Info.plists must not drift apart in what both builds need.
    @Test func theNetworkDeclarationsMatchTheDeveloperIdBuild() throws {
        let template = try String(contentsOf: Self.repository.appendingPathComponent("packaging/Info.plist.in"),
                                  encoding: .utf8).replacingOccurrences(of: "@VERSION@", with: "1.0.0")
        let direct = try #require(try PropertyListSerialization.propertyList(
            from: Data(template.utf8), format: nil) as? [String: Any])
        let store = try Self.plist(Self.appStore.appendingPathComponent("Info.plist"))
        for key in ["NSAppTransportSecurity", "NSBonjourServices"] {
            let a = try #require(direct[key] as? NSObject)
            #expect(a.isEqual(store[key]), "\(key)")
        }
        #expect(store["CFBundleDevelopmentRegion"] as? String == "en")
        #expect(store["ITSAppUsesNonExemptEncryption"] as? Bool == false)
        #expect(store["LSApplicationCategoryType"] as? String == "public.app-category.utilities")
        #expect(store["NSMicrophoneUsageDescription"] != nil)
        #expect(store["NSLocalNetworkUsageDescription"] != nil)
    }

    @Test func thePrivacyManifestDeclaresNoCollection() throws {
        let manifest = try Self.plist(Self.appStore.appendingPathComponent("PrivacyInfo.xcprivacy"))
        #expect(manifest["NSPrivacyTracking"] as? Bool == false)
        #expect((manifest["NSPrivacyCollectedDataTypes"] as? [Any])?.isEmpty == true)
    }

    @Test func theBundledCountryDataAndMapLoad() throws {
        let reference = Self.appStore.appendingPathComponent("ReferenceData")
        let dxcc = reference.appendingPathComponent("dxcc-json")
        let cty = CtyDxccResolver.fromData(try Data(contentsOf: dxcc.appendingPathComponent("cty.dat")))
        #expect(cty.entities().count > 300)
        #expect(cty.resolve("OK1XOE")?.name == "Czech Republic")
        #expect(FileManager.default.fileExists(atPath: dxcc.appendingPathComponent("dxcc.json").path))
        for notice in ["COPYRIGHT.txt", "LICENSE", "NOTICE.txt"] {
            #expect(FileManager.default.fileExists(atPath: dxcc.appendingPathComponent(notice).path), "\(notice)")
        }
        let map = WorldMapGeo.loadDefault(home: reference)
        #expect(map.rings.count > 1_000)
        #expect((map.ringGroups.max() ?? 0) > 200)
    }
}
