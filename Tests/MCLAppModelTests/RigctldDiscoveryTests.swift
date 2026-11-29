import Foundation
@testable import MCLCore
import Testing
@testable import MCLAppModel

/// The search for running rigctld daemons (Settings → Hardware): the network's targets, the model line, the probe
/// against a fake daemon on 127.0.0.1 (never the shared one on 4532/4533) and the Settings model with a fake port.
@MainActor @Suite struct RigctldDiscoveryTests {

    @Test func theNetworkIsAtMostTheSlash24AroundEachAddressWithoutTheMacItself() {
        let targets = RigctldDiscovery.networkTargets(
            addresses: [("192.168.1.20", "255.255.255.0"), ("10.1.2.3", "255.255.0.0"), ("169.254.3.4", "255.255.0.0"),
                        ("127.0.0.1", "255.0.0.0"), ("192.168.5.9", "255.255.255.252")],
            ports: [4532])
        let hosts: [String] = targets.map(\.host)
        #expect(hosts.count == 253 + 253 + 1)
        #expect(hosts.contains("192.168.1.1") && hosts.contains("192.168.1.254"))
        #expect(!hosts.contains("192.168.1.20") && !hosts.contains("192.168.1.0") && !hosts.contains("192.168.1.255"))
        // A /16 is cut to the /24 the Mac is in; link-local and loopback are skipped.
        #expect(hosts.contains("10.1.2.1") && !hosts.contains("10.1.3.1"))
        #expect(!hosts.contains { $0.hasPrefix("169.254.") || $0.hasPrefix("127.") })
        // A /30 keeps its own hosts: .9 is the Mac, .10 the other one.
        #expect(hosts.contains("192.168.5.10") && !hosts.contains("192.168.5.11"))
        #expect(RigctldDiscovery.networkTargets(addresses: [("192.168.1.20", "255.255.255.0")]).count == 253 * 2)
        #expect(RigctldDiscovery.localTargets().map(\.port) == Array(4532...4540))
    }

    @Test func theModelLineJoinsTheMakerAndTheModel() {
        #expect(RigctldDiscovery.modelName(["Model name:\tIC-7300", "Mfg name:\tIcom"]) == "Icom IC-7300")
        #expect(RigctldDiscovery.modelName(["Model name:\tHamlib NET rigctl", "Mfg name:\tHamlib"]) == "Hamlib NET rigctl")
        #expect(RigctldDiscovery.modelName(["Mfg name:\tIcom"]) == nil)
        #expect(RigctldDiscovery.modelName(["Model name:\t", "Mfg name:\tIcom"]) == nil)
    }

    /// The probe reads the rig and its model and sends nothing that changes the rig.
    @Test func aProbeReadsTheRigAndOnlyReads() throws {
        let fake = try FakeRigctld(freqHz: 7_158_000, mode: "USB")
        defer { fake.stop() }
        let found = try #require(RigctldDiscovery.probe(.init(host: "127.0.0.1", port: fake.port), timeoutMs: 2_000))
        #expect(found == RigctldInstance(host: "127.0.0.1", port: fake.port, model: "Icom IC-7300", freqHz: 7_158_000,
                                         mode: "USB"))
        #expect(fake.commands.allSatisfy { ["f", "m", "s", "+\\dump_caps"].contains($0) }, "\(fake.commands)")
    }

    /// A port nobody listens on and a server that drops the connection instead of answering are no rigctld.
    @Test func aClosedPortOrASilentServerIsNoRigctld() throws {
        let closed = try FakeRigctld()
        let closedPort: Int = closed.port
        closed.stop()
        #expect(RigctldDiscovery.probe(.init(host: "127.0.0.1", port: closedPort), timeoutMs: 2_000) == nil)

        let silent = try FakeRigctld()
        defer { silent.stop() }
        silent.dropNextRead()
        #expect(RigctldDiscovery.probe(.init(host: "127.0.0.1", port: silent.port), timeoutMs: 2_000) == nil)
    }

    @Test func aScanKeepsTheTargetsOrder() throws {
        let first = try FakeRigctld(freqHz: 14_025_000)
        let second = try FakeRigctld(freqHz: 3_525_000)
        defer {
            first.stop()
            second.stop()
        }
        let targets: [RigctldDiscovery.Target] = [second.port, first.port].map { .init(host: "127.0.0.1", port: $0) }
        let found = RigctldDiscovery.scan(targets, parallelism: 2) { RigctldDiscovery.probe($0, timeoutMs: 2_000) }
        #expect(found.map(\.freqHz) == [3_525_000, 14_025_000])
    }

    struct FakeDiscovery: RigctldDiscoveryPort {
        let localFound: [RigctldInstance]
        let networkFound: [RigctldInstance]
        func local() -> [RigctldInstance] { localFound }
        func network() -> [RigctldInstance] { networkFound }
    }

    /// The Settings model lists this Mac's daemons, and the network's too only when asked.
    @Test(.mainActorSafetyNet) func settingsListTheFoundDaemons() async throws {
        let here = RigctldInstance(host: "127.0.0.1", port: 4532, model: "Icom IC-7300", freqHz: 7_158_000, mode: "USB")
        let there = RigctldInstance(host: "192.168.1.30", port: 4532, model: nil, freqHz: 14_025_000, mode: "CW")
        let app = try await TestApp.make(adjust: { environment in
            environment.settingsToolPorts = SettingsToolPorts(
                rigctld: FakeDiscovery(localFound: [here], networkFound: [there]))
        })
        let tools: SettingsToolsModel = app.model.settingsTools
        tools.searchRigctld(network: false)
        #expect(tools.rigctldSearch == .local)
        await untilObserved { tools.rigctldSearch == .idle }
        #expect(tools.rigctldInstances == [here])
        #expect(tools.rigctldMessage == "Nalezeno instancí rigctld: 1")

        tools.searchRigctld(network: true)
        #expect(tools.rigctldSearch == .network)
        await untilObserved { tools.rigctldSearch == .idle }
        #expect(tools.rigctldInstances == [here, there])
    }

    @Test(.mainActorSafetyNet) func nothingFoundSaysSo() async throws {
        let app = try await TestApp.make(adjust: { environment in
            environment.settingsToolPorts = SettingsToolPorts(rigctld: FakeDiscovery(localFound: [], networkFound: []))
        })
        let tools: SettingsToolsModel = app.model.settingsTools
        tools.searchRigctld(network: false)
        await untilObserved { tools.rigctldSearch == .idle }
        #expect(tools.rigctldInstances.isEmpty)
        #expect(tools.rigctldMessage == "Žádná instance rigctld nenalezena")
    }
}
