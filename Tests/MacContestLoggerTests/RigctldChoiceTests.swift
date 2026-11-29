@testable import MacContestLogger
import MCLCore
import Testing

/// „Připojit" in Settings → Hardware: row 1 connects to the chosen running rigctld.
@Suite struct RigctldChoiceTests {

    @Test func connectSetsRowOneToTheRunningDaemon() {
        var draft = ConfigurerDraft(config: AppConfig(), bandSegments: [], digi: DigiFreqFile.Table(channels: []),
                                    defaultContestDataDir: "")
        draft.rigMode = .launchDaemon
        let local = RigctldInstance(host: "127.0.0.1", port: 4534, model: nil, freqHz: 7_158_000, mode: "USB")
        RigctldChoice.apply(local, to: &draft)
        #expect(draft.rigMode == .connectRunning)
        #expect(draft.host == "localhost")
        #expect(draft.rigPort == "4534")
        #expect(RigctldChoice.matches(local, host: draft.host, port: draft.rigPort))

        let remote = RigctldInstance(host: "192.168.1.30", port: 4532, model: nil, freqHz: 14_025_000, mode: "CW")
        #expect(!RigctldChoice.matches(remote, host: draft.host, port: draft.rigPort))
        RigctldChoice.apply(remote, to: &draft)
        #expect(draft.host == "192.168.1.30")
        #expect(draft.rigPort == "4532")
        #expect(RigctldChoice.kHz(7_158_000) == "7158.00 kHz")
    }
}
