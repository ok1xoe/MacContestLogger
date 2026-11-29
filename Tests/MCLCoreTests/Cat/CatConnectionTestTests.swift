import Foundation
import Testing
@testable import MCLCore

/// The CAT connection test's steps (MCL-147) and the rig model check (MCL-146), over an in-memory link.
@Suite struct CatConnectionTestTests {

    final class FakeLink: CatConnectionTest.Link, @unchecked Sendable {
        let freq: Result<Int64, CatException>
        let model: String?
        init(freq: Result<Int64, CatException>, model: String?) {
            self.freq = freq
            self.model = model
        }
        func readFrequency() throws -> Int64 { try freq.get() }
        func reportedModel() -> String? { model }
        func close() {}
    }

    static func environment(ports: Set<String> = ["/dev/cu.usbserial-1"], link: FakeLink?) -> CatConnectionTest.Environment {
        CatConnectionTest.Environment(portExists: { ports.contains($0) }, open: { _, _ in
            guard let link else { throw CatException("Nelze se připojit k rigctld na localhost:4532") }
            return link
        })
    }

    static func rig(_ mode: ConnectionMode = .launchDaemon, device: String = "/dev/cu.usbserial-1",
                    label: String = "3073 — Icom IC-7300") -> RigConfig {
        var rc = RigConfig()
        rc.mode = mode
        rc.device = device
        rc.modelLabel = label
        rc.port = 4532
        return rc
    }

    static func outcomes(_ steps: [CatConnectionTest.Step]) -> [CatConnectionTest.Outcome] { steps.map(\.outcome) }

    @Test func everyStepPasses() {
        let steps = CatConnectionTest.run(Self.rig(), catConnected: true,
                                          environment: Self.environment(link: FakeLink(freq: .success(7_158_000),
                                                                                       model: "Icom IC-7300")))
        #expect(steps.map(\.kind) == [.port, .daemon, .rig, .frequency, .model])
        #expect(Self.outcomes(steps) == [.passed, .passed, .passed, .passed, .passed])
        #expect(steps[0].detail == "/dev/cu.usbserial-1")
        #expect(steps[1].detail == "localhost:4532")
        #expect(steps[3].detail == "7158.00 kHz")
    }

    @Test func aMissingPortStopsTheTest() {
        let none = CatConnectionTest.run(Self.rig(device: ""), catConnected: true, environment: Self.environment(link: nil))
        #expect(none.first?.reason == .noPortChosen)
        #expect(Self.outcomes(none) == [.failed, .skipped, .skipped, .skipped, .skipped])
        let gone = CatConnectionTest.run(Self.rig(device: "/dev/cu.gone"), catConnected: true,
                                         environment: Self.environment(link: nil))
        #expect(gone.first?.reason == .portMissing("/dev/cu.gone"))
    }

    /// The app's own rigctld runs only while CAT is connected: the test does not start one.
    @Test func theAppsDaemonNeedsCatConnected() {
        let steps = CatConnectionTest.run(Self.rig(), catConnected: false,
                                          environment: Self.environment(link: FakeLink(freq: .success(1), model: nil)))
        #expect(steps[1].reason == .daemonNotStarted)
        #expect(Self.outcomes(steps) == [.passed, .failed, .skipped, .skipped, .skipped])
    }

    @Test func aRunningDaemonSkipsThePortAndMayBeUnreachable() {
        var rc = Self.rig(.connectRunning)
        rc.host = "192.168.1.30"
        let steps = CatConnectionTest.run(rc, catConnected: false, environment: Self.environment(link: nil))
        #expect(Self.outcomes(steps) == [.skipped, .failed, .skipped, .skipped, .skipped])
        #expect(steps[1].reason == .daemonUnreachable(host: "192.168.1.30", port: 4532))
    }

    @Test func aSilentRigAndANonsenseFrequency() {
        let silent = CatConnectionTest.run(Self.rig(), catConnected: true, environment: Self.environment(
            link: FakeLink(freq: .failure(CatException("rigctld vrátil chybu při čtení frekvence: RPRT -5")), model: nil)))
        #expect(silent[2].reason == .rigSilent("rigctld vrátil chybu při čtení frekvence: RPRT -5"))
        #expect(Self.outcomes(silent) == [.passed, .passed, .failed, .skipped, .skipped])
        let zero = CatConnectionTest.run(Self.rig(), catConnected: true,
                                         environment: Self.environment(link: FakeLink(freq: .success(0), model: nil)))
        #expect(zero[3].reason == .implausibleFrequency(0))
    }

    /// MCL-146's case of 2026-10-24: the daemon set to a TS-590SG, MCL to an FTDX-101D.
    @Test func aDifferentModelWarns() {
        let steps = CatConnectionTest.run(Self.rig(label: "1040 — Yaesu FTDX-101D"), catConnected: true,
                                          environment: Self.environment(link: FakeLink(freq: .success(14_025_000),
                                                                                       model: "Kenwood TS-590SG")))
        #expect(steps[4].outcome == .warning)
        #expect(steps[4].reason == .modelMismatch(reported: "Kenwood TS-590SG", configured: "Yaesu FTDX-101D"))
        let unknown = CatConnectionTest.run(Self.rig(), catConnected: true,
                                            environment: Self.environment(link: FakeLink(freq: .success(14_025_000),
                                                                                         model: nil)))
        #expect(unknown[4].outcome == .skipped)
    }

    @Test func modelNamesCompareWithoutNumberMakerAndPunctuation() {
        #expect(RigModelMatch.name(ofLabel: "2014 — Kenwood TS-590SG") == "Kenwood TS-590SG")
        #expect(RigModelMatch.same(reported: "Kenwood TS-590SG", configured: "Kenwood TS-590SG"))
        #expect(RigModelMatch.same(reported: "Kenwood TS-590SG", configured: "ts590sg"))
        #expect(!RigModelMatch.same(reported: "Kenwood TS-590SG", configured: "Yaesu FTDX-101D"))
        #expect(!RigModelMatch.same(reported: "Kenwood TS-590S", configured: "Kenwood TS-590SG"))
    }
}
