import os
import Testing
@testable import MCLCore

/// The microHAM SO2R command set over a stand-in port: exact commands, validation before anything is sent, the
/// reply lines of the box.
@Suite struct MicroHamSo2rTests {

    final class Sink: Sendable {
        private let list = OSAllocatedUnfairLock<[String]>(initialState: [])
        func add(_ command: String) { list.withLock { $0.append(command) } }
        var sent: [String] { list.withLock { $0 } }
    }

    @Test func focusSendsTransmitThenReceive() throws {
        let sink = Sink()
        let box = MicroHamSo2r(sink: sink.add)
        try box.focus(2, stereo: false)
        try box.focus(1, stereo: false)
        try box.focus(1, stereo: true)
        #expect(sink.sent == ["FT2", "FR2", "FT1", "FR1", "FT1", "FRS"])
    }

    @Test func transmitAndReceiveAlone() throws {
        let sink = Sink()
        let box = MicroHamSo2r(sink: sink.add)
        try box.tx(1)
        try box.tx(2)
        try box.rx(1, stereo: false)
        try box.rx(2, stereo: false)
        try box.rx(2, stereo: true)
        #expect(sink.sent == ["FT1", "FT2", "FR1", "FR2", "FRS"])
    }

    @Test func accessoryOutputIsWrittenWithTwoDigits() throws {
        let sink = Sink()
        let box = MicroHamSo2r(sink: sink.add)
        try box.aux(1, value: 0)
        try box.aux(1, value: 9)
        try box.aux(2, value: 10)
        try box.aux(2, value: 15)
        #expect(sink.sent == ["AS100", "AS109", "AS210", "AS215"])
    }

    @Test func headphonesAndFunctions() throws {
        let sink = Sink()
        let box = MicroHamSo2r(sink: sink.add)
        try box.headphones("100000000010")
        try box.function(1)
        try box.function(8)
        box.raw("MA")
        #expect(sink.sent == ["FRD100000000010", "SA1", "SA8", "MA"])
    }

    @Test func invalidArgumentsSendNothing() {
        let sink = Sink()
        let box = MicroHamSo2r(sink: sink.add)
        #expect(throws: JavaIllegalArgumentError.self) { try box.tx(0) }
        #expect(throws: JavaIllegalArgumentError.self) { try box.tx(3) }
        #expect(throws: JavaIllegalArgumentError.self) { try box.rx(-1, stereo: true) }
        #expect(throws: JavaIllegalArgumentError.self) { try box.focus(3, stereo: false) }
        #expect(throws: JavaIllegalArgumentError.self) { try box.aux(3, value: 1) }
        #expect(throws: JavaIllegalArgumentError.self) { try box.aux(1, value: 16) }
        #expect(throws: JavaIllegalArgumentError.self) { try box.aux(1, value: -1) }
        #expect(throws: JavaIllegalArgumentError.self) { try box.function(0) }
        #expect(throws: JavaIllegalArgumentError.self) { try box.function(9) }
        #expect(throws: JavaIllegalArgumentError.self) { try box.headphones("10000000001") }
        #expect(throws: JavaIllegalArgumentError.self) { try box.headphones("1000000000102") }
        #expect(throws: JavaIllegalArgumentError.self) { try box.headphones("10000000001x") }
        #expect(sink.sent.isEmpty)
    }

    @Test func aFocusWithABadRigSendsNeitherHalf() {
        let sink = Sink()
        let box = MicroHamSo2r(sink: sink.add)
        #expect(throws: JavaIllegalArgumentError.self) { try box.focus(0, stereo: true) }
        #expect(sink.sent.isEmpty)
    }

    @Test func errorMessagesNameTheValue() {
        let box = MicroHamSo2r(sink: { _ in })
        do {
            try box.aux(1, value: 16)
            Issue.record("expected an error")
        } catch {
            #expect(error.message == "AUX value 0-15: 16")
        }
        do {
            try box.tx(3)
            Issue.record("expected an error")
        } catch {
            #expect(error.message == "Rig 1 or 2: 3")
        }
    }

    @Test func repliesAreCutIntoLinesAcrossReads() {
        var decoder = MicroHamSo2r.ReplyDecoder()
        #expect(decoder.feed(Array("EFT".utf8)).isEmpty)
        #expect(decoder.feed(Array("9\r".utf8)) == [.rejected("FT9")])
        #expect(decoder.feed(Array("\r\nOK\rEAS1\r".utf8)) == [.other("OK"), .rejected("AS1")])
    }

    @Test func theBoxRemembersWhatItRejected() {
        let box = MicroHamSo2r(sink: { _ in })
        #expect(box.rejectedCommands.isEmpty)
        box.receive(Array("EFR7\rsomething\rEA".utf8))
        #expect(box.rejectedCommands == ["FR7"])
        box.receive(Array("S1\r".utf8))
        #expect(box.rejectedCommands == ["FR7", "AS1"])
    }

    @Test func aRejectedCommandIsReportedOnceWhenItsLineIsComplete() {
        let seen = OSAllocatedUnfairLock<[String]>(initialState: [])
        let box = MicroHamSo2r(sink: { _ in }, closer: {}, onRejected: { command in seen.withLock { $0.append(command) } })
        box.receive(Array("EFR".utf8))
        #expect(seen.withLock { $0 }.isEmpty)
        box.receive(Array("7\r".utf8))
        #expect(seen.withLock { $0 } == ["FR7"])
        box.receive(Array("FT1\r".utf8))
        #expect(seen.withLock { $0 } == ["FR7"])
    }

    @Test func theControlPortIsEightNoneOne() {
        let settings = MicroHamSo2r.serialSettings
        #expect(settings.dataBits == 8)
        #expect(settings.stopBits == 1)
        #expect(settings.parity == .none)
    }

    @Test func bothControllersAreInterchangeable() throws {
        let otrsp = Sink()
        let microham = Sink()
        let boxes: [any So2rController] = [Otrsp(sink: otrsp.add), MicroHamSo2r(sink: microham.add)]
        for box in boxes {
            try box.focus(2, stereo: true)
        }
        #expect(otrsp.sent == ["TX2", "RX2S"])
        #expect(microham.sent == ["FT2", "FRS"])
    }

    @Test func theSettingsDraftLoadsAndAppliesTheControllerChoice() {
        var config = AppConfig()
        var draft = ConfigurerDraftRoundTripTests.draft(config)
        #expect(draft.so2rController == "otrsp")
        draft.so2rController = "microham"
        config = draft.applied(to: config, now: ConfigurerDraftRoundTripTests.now)
        #expect(config.so2r.controller == .microham)
        #expect(ConfigurerDraftRoundTripTests.draft(config).so2rController == "microham")
        draft.so2rController = "garbage"
        config = draft.applied(to: config, now: ConfigurerDraftRoundTripTests.now)
        #expect(config.so2r.controller == .otrsp)
        #expect(config.so2rSetup["controller"] == nil)
    }

    @Test func theControllerChoiceDefaultsToOtrspAndSurvivesTheSetupMap() {
        var setup = So2rSetup()
        #expect(setup.controller == .otrsp)
        setup.set(.controller, So2rSetup.Controller.microham.rawValue)
        #expect(setup.values == ["controller": "microham"])
        #expect(So2rSetup(setup.values).controller == .microham)
        #expect(So2rSetup(["controller": "unknown"]).controller == .otrsp)
        setup.set(.controller, So2rSetup.Controller.otrsp.rawValue)
        #expect(setup.values.isEmpty)
    }
}
