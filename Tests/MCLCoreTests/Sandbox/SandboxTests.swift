import Foundation
import os
import Testing
@testable import MCLCore

/// The App Store (sandboxed) build's rules: detection, what is offered, bookmarks, script starting and the contest
/// data of a fresh installation.
@Suite struct SandboxTests {

    @Test func theSandboxIsDetectedFromItsContainerVariable() {
        #expect(PlatformFeatures(environment: ["APP_SANDBOX_CONTAINER_ID": "cz.ok1xoe.maccontestlogger"]).isSandboxed)
        #expect(!PlatformFeatures(environment: ["APP_SANDBOX_CONTAINER_ID": ""]).isSandboxed)
        #expect(!PlatformFeatures(environment: [:]).isSandboxed)
    }

    @Test func theDeveloperIdBuildKeepsEverything() {
        let direct = PlatformFeatures.direct
        #expect(direct.launchesRigctld && direct.discoversTailscale && direct.passesProgramArguments)
        #expect(direct.checksForUpdates && direct.relaunchesWithDataFolder)
        #expect(direct.hiddenMenuActions.isEmpty)
        var rig = RigConfig()
        rig.host = "somewhere"
        #expect(direct.effective(rig) == rig)
    }

    @Test func theAppStoreBuildConnectsToARunningRigctld() {
        var rig = RigConfig()
        rig.host = "ignored-when-launching"
        rig.port = 4540
        let effective = PlatformFeatures.appStore.effective(rig)
        #expect(effective.mode == .connectRunning)
        #expect(effective.host == "localhost")
        #expect(effective.port == 4540)
        rig.mode = .connectRunning
        rig.host = "shack.local"
        #expect(PlatformFeatures.appStore.effective(rig) == rig)
        #expect(PlatformFeatures.appStore.hiddenMenuActions
            == ["help.checkUpdates", "tools.checkVersion", "tools.checkVersionAtStart"])
    }

    @Test(arguments: [(["cs-CZ", "en-CZ"], "cs"), (["sk-SK"], "cs"), (["de-AT"], "de"), (["en-GB"], "en"),
                      (["fr-FR", "de-DE"], "de"), (["ja-JP"], "en"), ([], "en")])
    func theLanguageOfAFreshInstallationFollowsTheSystem(preferred: [String], expected: String) {
        #expect(PlatformFeatures.freshInstallLanguage(preferred: preferred) == expected)
    }

    /// A temporary folder removed with the test's last reference.
    private final class TempDir {
        let url: URL

        init() throws {
            url = FileManager.default.temporaryDirectory
                .appendingPathComponent("mcl-sandbox-tests-" + UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }

        deinit {
            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: - bookmarks

    private final class MemoryStorage: BookmarkStorage {
        private let state = OSAllocatedUnfairLock(initialState: (marks: [String: Data](), dir: String?.none))
        func bookmarks() -> [String: Data] { state.withLock { $0.marks } }
        func setBookmarks(_ value: [String: Data]) { state.withLock { $0.marks = value } }
        func dataDirectory() -> String? { state.withLock { $0.dir } }
        func setDataDirectory(_ path: String?) { state.withLock { $0.dir = path } }
    }

    private final class FakeCoder: BookmarkCoder {
        let opened = OSAllocatedUnfairLock(initialState: [String]())
        let stale: Set<String>
        let broken: Set<String>

        init(stale: Set<String> = [], broken: Set<String> = []) {
            self.stale = stale
            self.broken = broken
        }

        func bookmark(for url: URL) throws -> Data {
            if url.path.hasSuffix("/not-yet") {
                throw CocoaError(.fileNoSuchFile)
            }
            return Data(("fresh:" + url.path).utf8)
        }

        func resolve(_ data: Data) throws -> (url: URL, isStale: Bool) {
            let text = String(decoding: data, as: UTF8.self)
            let path = String(text.drop { $0 != ":" }.dropFirst())
            if broken.contains(path) {
                throw CocoaError(.fileNoSuchFile)
            }
            return (URL(fileURLWithPath: path), stale.contains(path) && text.hasPrefix("old:"))
        }

        func startAccessing(_ url: URL) -> Bool {
            opened.withLock { $0.append(url.path) }
            return true
        }
    }

    @Test func pickedFilesAreOpenedAgainAtTheNextStart() {
        let storage = MemoryStorage()
        storage.setBookmarks(["/moved": Data("old:/moved".utf8), "/unplugged": Data("old:/unplugged".utf8)])
        let coder = FakeCoder(stale: ["/moved"], broken: ["/unplugged"])
        let store = FileAccessStore(features: .appStore, coder: coder, storage: storage)
        store.remember(URL(fileURLWithPath: "/logs"))
        store.remember(URL(fileURLWithPath: "/logs/not-yet"))
        #expect(store.restore() == 2)
        #expect(Set(coder.opened.withLock { $0 }) == ["/logs", "/moved"])
        // The stale one is renewed, the one that does not resolve now is kept for later.
        #expect(storage.bookmarks()["/moved"] == Data("fresh:/moved".utf8))
        #expect(storage.bookmarks()["/unplugged"] == Data("old:/unplugged".utf8))
        #expect(storage.bookmarks()["/logs/not-yet"] == nil)
    }

    @Test func outsideTheSandboxNothingIsKept() {
        let storage = MemoryStorage()
        let store = FileAccessStore(features: .direct, coder: FakeCoder(), storage: storage)
        store.remember(URL(fileURLWithPath: "/logs"))
        store.chooseDataDirectory(URL(fileURLWithPath: "/data"))
        #expect(storage.bookmarks().isEmpty)
        #expect(storage.dataDirectory() == nil)
        #expect(store.restore() == 0)
    }

    @Test func aChosenDataFolderIsUsedOnlyWhileItIsThere() throws {
        let storage = MemoryStorage()
        let store = FileAccessStore(features: .appStore, coder: FakeCoder(), storage: storage)
        #expect(store.usableDataDirectory().use == nil)
        #expect(store.usableDataDirectory().unavailable == nil)
        let dir = try TempDir()
        store.chooseDataDirectory(dir.url)
        #expect(store.usableDataDirectory().use?.path == dir.url.path)
        #expect(storage.bookmarks()[dir.url.path] != nil)
        let gone = dir.url.appendingPathComponent("gone")
        store.chooseDataDirectory(gone)
        #expect(store.usableDataDirectory().use == nil)
        #expect(store.usableDataDirectory().unavailable == gone.path)
        store.chooseDataDirectory(nil)
        #expect(store.chosenDataDirectory == nil)
    }

    // MARK: - scripts

    @Test func scriptsStartThroughTheirInterpreterInTheSandbox() throws {
        let dir = try TempDir()
        func script(_ name: String, _ bytes: [UInt8]) throws -> String {
            let file = dir.url.appendingPathComponent(name)
            try Data(bytes).write(to: file)
            return file.path
        }
        let sh = try script("a", Array("#!/bin/sh\necho\n".utf8))
        let perl = try script("b", Array("#! /usr/bin/perl -w\n".utf8))
        let env = try script("c", Array("#!/usr/bin/env zsh\n".utf8))
        let plain = try script("d", Array("echo\n".utf8))
        let binary = try script("e", [0xCF, 0xFA, 0xED, 0xFE, 0, 0])
        func command(_ path: String, _ features: PlatformFeatures = .appStore) -> [String] {
            let result = SandboxScript.command(executable: path, arguments: ["x"], features: features)
            return [result.executable] + result.arguments
        }
        #expect(command(sh) == ["/bin/sh", sh, "x"])
        #expect(command(perl) == ["/usr/bin/perl", "-w", perl, "x"])
        #expect(command(env) == ["/bin/zsh", env, "x"])
        #expect(command(plain) == ["/bin/sh", plain, "x"])
        #expect(command(binary) == [binary, "x"])
        #expect(command("/usr/bin/say") == ["/usr/bin/say", "x"])
        #expect(command("say") == ["say", "x"])
        #expect(command(sh, .direct) == [sh, "x"])
    }

    @Test func inTheSandboxTheExecuteBitsSayWhetherAScriptMayStart() throws {
        let dir = try TempDir()
        let file = dir.url.appendingPathComponent("plugin")
        try Data("#!/bin/sh\n".utf8).write(to: file)
        for features in [PlatformFeatures.appStore, .direct] {
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
            #expect(!SandboxScript.isExecutable(file.path, features: features))
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
            #expect(SandboxScript.isExecutable(file.path, features: features))
        }
    }

    // MARK: - contest data of a fresh installation

    @Test func theBundledContestDataIsInstalledOnceAndCanBeUpdated() throws {
        let dir = try TempDir()
        let source = dir.url.appendingPathComponent("bundle")
        try FileManager.default.createDirectory(at: source.appendingPathComponent("contests"),
                                                withIntermediateDirectories: true)
        try Data("# c\nbandplan.yaml\ncontests/a.yaml\n../evil\ncontests/missing.yaml\n".utf8)
            .write(to: source.appendingPathComponent("index-v2.txt"))
        try Data("bands".utf8).write(to: source.appendingPathComponent("bandplan.yaml"))
        try Data("contest".utf8).write(to: source.appendingPathComponent("contests/a.yaml"))
        let target = dir.url.appendingPathComponent("data/contest-data")
        #expect(try ContestDataSeed.install(from: source, to: target) == 2)
        #expect(try String(contentsOf: target.appendingPathComponent("contests/a.yaml"), encoding: .utf8) == "contest")
        let manifest = try DefinitionUpdater.loadManifest(dataDir: target)
        #expect(manifest["bandplan.yaml"] == DefinitionUpdater.sha256(Data("bands".utf8)))
        #expect(manifest["contests/a.yaml"] == DefinitionUpdater.sha256(Data("contest".utf8)))
        // An existing folder is the user's: nothing is touched.
        try Data("edited".utf8).write(to: target.appendingPathComponent("bandplan.yaml"))
        #expect(try ContestDataSeed.install(from: source, to: target) == 0)
        #expect(try String(contentsOf: target.appendingPathComponent("bandplan.yaml"), encoding: .utf8) == "edited")
    }
}
