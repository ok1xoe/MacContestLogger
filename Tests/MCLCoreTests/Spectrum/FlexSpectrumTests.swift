import Foundation
import os
import Testing
@testable import MCLCore

/// The Flex SmartSDR panadapter source: the command channel's lines, the exact commands, the VITA-49 FFT datagrams
/// (also split over several datagrams, lost and late parts), the source's session against a scripted stand-in radio
/// (no sockets), and the live links against a stand-in radio on 127.0.0.1 with temporary ports. Never a real radio;
/// no sleeps — the tests wait on signals.
@Suite struct FlexSpectrumTests {

    // MARK: - stand-ins

    /// The command channel as a recorder the test answers by hand.
    final class FakeCommandLink: FlexCommandLink {
        private struct Inner {
            var opened: (host: String, port: Int)?
            var events: FlexLinkEvents?
            var sent: [String] = []
            var closed = false
            var failSends = false
        }
        private let inner = OSAllocatedUnfairLock(initialState: Inner())
        var opened: (host: String, port: Int)? { inner.withLock { $0.opened } }
        var sent: [String] { inner.withLock { $0.sent } }
        var isClosed: Bool { inner.withLock { $0.closed } }
        func failSends() { inner.withLock { $0.failSends = true } }
        func open(host: String, port: Int, events: FlexLinkEvents) {
            inner.withLock { $0.opened = (host, port); $0.events = events }
        }
        func send(_ text: String) throws {
            try inner.withLock { s in
                if s.failSends { throw BrokenPipe() }
                s.sent.append(text)
            }
        }
        func close() { inner.withLock { $0.closed = true } }
        /// The radio says a line.
        func say(_ line: String) {
            let events = inner.withLock { $0.events }
            events?.line(line)
        }
        func hangUp(_ reason: String? = nil) {
            let events = inner.withLock { $0.events }
            events?.closed(reason)
        }
    }

    struct BrokenPipe: Error, CustomStringConvertible {
        var description: String { "broken pipe" }
    }

    final class FakeDataLink: FlexDataLink {
        private struct Inner {
            var handler: (@Sendable ([UInt8]) -> Void)?
            var closed = false
        }
        private let inner = OSAllocatedUnfairLock(initialState: Inner())
        let port: Int
        let failure: (any Error)?
        init(port: Int = 40_001, failure: (any Error)? = nil) {
            self.port = port
            self.failure = failure
        }
        var isClosed: Bool { inner.withLock { $0.closed } }
        func open(port: Int, onDatagram: @escaping @Sendable ([UInt8]) -> Void) throws -> Int {
            if let failure { throw failure }
            inner.withLock { $0.handler = onDatagram }
            return self.port
        }
        func close() { inner.withLock { $0.closed = true } }
        func deliver(_ bytes: [UInt8]) {
            let handler = inner.withLock { $0.handler }
            handler?(bytes)
        }
    }

    struct Rig {
        let source: FlexSpectrumSource
        let command: FakeCommandLink
        let data: FakeDataLink
    }

    static func rig(host: String = "192.168.1.50", dataFailure: (any Error)? = nil) -> Rig {
        let command = FakeCommandLink()
        let data = FakeDataLink(failure: dataFailure)
        let source = FlexSpectrumSource(transport: FlexTransport(makeCommandLink: { command }, makeDataLink: { data }))
        source.host = host
        return Rig(source: source, command: command, data: data)
    }

    static let tuning = SpectrumTuning(dialHz: 14_100_000, rawMode: "CW", cwPitch: 600)
    static let pan: UInt32 = 0x4000_0000

    /// A started source, greeted by the radio and answered up to the panadapter's stream id.
    static func running(dial: Int64 = 0) throws -> Rig {
        let rig = Self.rig()
        if dial > 0 {
            _ = rig.source.latestFrame(tuning: SpectrumTuning(dialHz: dial, rawMode: "CW", cwPitch: 600))
        }
        try rig.source.start()
        rig.command.say("V1.0.0.0")
        rig.command.say("H6F4EC23D")
        return rig
    }

    static func answered() throws -> Rig {
        let rig = try running()
        rig.command.say("R1|0|")
        rig.command.say("R2|0|")
        rig.command.say("R3|0|")
        rig.command.say("R4|0|0x40000000")
        return rig
    }

    static func packet(frame: UInt32, start: Int, bins: [UInt16], total: Int, stream: UInt32 = pan) -> [UInt8] {
        FlexFftPacket(streamId: stream, startBin: start, totalBins: total, frameIndex: frame, bins: bins).encoded()
    }

    // MARK: - the command channel's lines

    @Test func theRadiosLinesAreParsed() {
        #expect(FlexMessage.parse("V1.0.0.0") == .version("1.0.0.0"))
        #expect(FlexMessage.parse("H6F4EC23D") == .handle("6F4EC23D"))
        #expect(FlexMessage.parse("R43|0||OK") == .response(seq: 43, code: 0, text: "|OK"))
        #expect(FlexMessage.parse("R7|50000016|Invalid command\r") == .response(seq: 7, code: 0x5000_0016, text: "Invalid command"))
        #expect(FlexMessage.parse("R9|0|0x40000000\n") == .response(seq: 9, code: 0, text: "0x40000000"))
        #expect(FlexMessage.parse("S6F4EC23D|display pan 0x40000000 center=14.1")
            == .status(handle: "6F4EC23D", body: "display pan 0x40000000 center=14.1"))
        #expect(FlexMessage.parse("M10000001|Hello") == .message(code: 0x1000_0001, text: "Hello"))
        #expect(FlexMessage.severity(ofMessage: 0x0000_0001) == 0)
        #expect(FlexMessage.severity(ofMessage: 0x0100_0001) == 1)
        #expect(FlexMessage.severity(ofMessage: 0x0200_0001) == 2)
        #expect(FlexMessage.severity(ofMessage: 0x0300_0001) == 3)
        #expect(FlexMessage.parse("") == nil)
        #expect(FlexMessage.parse("Xnonsense") == nil)
        #expect(FlexMessage.parse("Rabc|0|x") == nil)
        #expect(FlexMessage.parse("R12") == nil)
        #expect(FlexMessage.parse("Sno-separator") == nil)
        #expect(FlexMessage.parse("M|text") == nil)
    }

    @Test func aPanadapterStatusIsReadFieldByField() throws {
        let status = try #require(FlexPanStatus.parse(
            "display pan 0x40000000 client_handle=0x6F4EC23D center=14.100000 bandwidth=0.200000 min_dbm=-130.0"
                + " max_dbm=-50.0 x_pixels=1024 y_pixels=700 fps=10 wnb=0"))
        #expect(status.id == "0x40000000")
        #expect(status.streamId == 0x4000_0000)
        #expect(status.clientHandle == "0x6F4EC23D")
        #expect(status.centerMHz == 14.1)
        #expect(status.bandwidthMHz == 0.2)
        #expect(status.minDbm == -130)
        #expect(status.maxDbm == -50)
        #expect(status.xPixels == 1_024)
        #expect(status.yPixels == 700)
        #expect(status.fps == 10)
        #expect(!status.removed)
        #expect(FlexPanStatus.parse("pan 0x40000001 removed")?.removed == true)
        #expect(FlexPanStatus.parse("slice 0 RF_frequency=14.1") == nil)
        #expect(FlexPanStatus.parse("display pan nothex center=1") == nil)
        #expect(FlexPanStatus.parse("display pan") == nil)
    }

    @Test func theCommandsAreExactlyThese() {
        #expect(FlexCommands.mhz(14_100_000) == "14.100000")
        #expect(FlexCommands.mhz(200_000) == "0.200000")
        #expect(FlexCommands.mhz(7_000_001) == "7.000001")
        #expect(FlexCommands.mhz(144_300_000) == "144.300000")
        #expect(FlexCommands.line(seq: 12, "client gui") == "C12|client gui\n")
        #expect(FlexCommands.clientUdpPort(4_993) == "client udpport 4993")
        #expect(FlexCommands.subscribePanadapters == "sub pan all")
        #expect(FlexCommands.createPanafall(centerHz: 14_100_000, bandwidthHz: 200_000, xPixels: 1_024, yPixels: 700,
                                            fps: 10, minDbm: -130, maxDbm: -50)
            == "display panafall create x=1024 y=700 fps=10 center=14.100000 bandwidth=0.200000 min_dbm=-130 max_dbm=-50")
        #expect(FlexCommands.setPanafall(id: "0x40000000", centerHz: 14_100_000, bandwidthHz: 200_000, xPixels: 1_024,
                                         yPixels: 700, fps: 10, minDbm: -130, maxDbm: -50)
            == "display panafall set 0x40000000 center=14.100000 bandwidth=0.200000 xpixels=1024 ypixels=700 fps=10"
                + " min_dbm=-130 max_dbm=-50")
        #expect(FlexCommands.moveAndWiden(id: "0x40000000", centerHz: 7_050_000, bandwidthHz: 50_000)
            == "display panafall set 0x40000000 center=7.050000 bandwidth=0.050000")
        #expect(FlexCommands.removePanafall(id: "0x40000000") == "display panafall remove 0x40000000")
    }

    @Test func theAddressIsHostOrHostAndPort() {
        #expect(FlexSpectrumSource.split("192.168.1.50").host == "192.168.1.50")
        #expect(FlexSpectrumSource.split("192.168.1.50").port == 4_992)
        #expect(FlexSpectrumSource.split("flex.local:5000").host == "flex.local")
        #expect(FlexSpectrumSource.split("flex.local:5000").port == 5_000)
        #expect(FlexSpectrumSource.split("host:notaport").port == 4_992)
        #expect(FlexSpectrumSource.split("host:0").port == 4_992)
        #expect(FlexSpectrumSource.split("fe80::1").port == 4_992)
    }

    // MARK: - VITA-49 FFT datagrams

    @Test func aDatagramIsDecodedFieldByField() throws {
        let sent = FlexFftPacket(streamId: 0x4000_0000, startBin: 512, totalBins: 1_024, frameIndex: 0x0102_0304,
                                 bins: [0, 1, 700, 65_535, 0x1234])
        let bytes = sent.encoded()
        #expect(bytes.count % 4 == 0)
        #expect(bytes[0] == 0x38)
        // The size in words, the stream id and the packet class are where the wire format puts them.
        #expect(Int(bytes[2]) << 8 | Int(bytes[3]) == bytes.count / 4)
        #expect(Array(bytes[4..<8]) == [0x40, 0, 0, 0])
        #expect(Array(bytes[14..<16]) == [0x80, 0x03])
        #expect(Array(bytes[16..<18]) == [0x02, 0x00])  // start_bin 512
        #expect(Array(bytes[18..<20]) == [0x00, 0x05])  // num_bins 5
        #expect(Array(bytes[20..<22]) == [0x00, 0x02])  // bin_size 2
        #expect(Array(bytes[22..<24]) == [0x04, 0x00])  // total_bins_in_frame 1024
        #expect(Array(bytes[24..<28]) == [0x01, 0x02, 0x03, 0x04])  // frame_index
        #expect(Array(bytes[28..<30]) == [0x00, 0x00])
        #expect(Array(bytes[32..<34]) == [0x02, 0xBC])  // 700
        #expect(Array(bytes[34..<36]) == [0xFF, 0xFF])
        #expect(try #require(FlexFftPacket.decode(bytes)) == sent)
    }

    @Test func timestampsAndATrailerShiftTheFieldsButNotTheBins() throws {
        // Header: type 3, class id, trailer; integer and fractional timestamps present.
        var bytes: [UInt8] = [0x3C, 0x50, 0x00, 0x0B]
        bytes += [0x40, 0x00, 0x00, 0x00]  // stream id
        bytes += [0x00, 0x00, 0x1C, 0x2D, 0xAB, 0xCD, 0x80, 0x03]  // class id
        bytes += [0, 0, 0, 5]  // integer timestamp
        bytes += [0, 0, 0, 0, 0, 0, 0, 9]  // fractional timestamp
        bytes += [0x00, 0x02, 0x00, 0x02, 0x00, 0x02, 0x00, 0x04, 0x00, 0x00, 0x00, 0x07]
        bytes += [0x00, 0x0A, 0x00, 0x14]
        bytes += [0, 0, 0, 0]  // trailer
        let packet = try #require(FlexFftPacket.decode(bytes))
        #expect(packet.startBin == 2)
        #expect(packet.totalBins == 4)
        #expect(packet.frameIndex == 7)
        #expect(packet.bins == [10, 20])
    }

    @Test func anythingElseIsNotAnFftDatagram() throws {
        let good = Self.packet(frame: 1, start: 0, bins: [1, 2, 3, 4], total: 4)
        #expect(FlexFftPacket.decode(good) != nil)
        #expect(FlexFftPacket.decode([]) == nil)
        #expect(FlexFftPacket.decode(Array(good[0..<7])) == nil)
        #expect(FlexFftPacket.decode(Array(good.dropLast(4))) == nil)
        // The waterfall's packet class.
        var waterfall = good
        waterfall[15] = 0x04
        #expect(FlexFftPacket.decode(waterfall) == nil)
        // A packet type without a stream id.
        var noStream = good
        noStream[0] = 0x28
        #expect(FlexFftPacket.decode(noStream) == nil)
        // A header without a class id.
        var noClass = good
        noClass[0] = 0x30
        #expect(FlexFftPacket.decode(noClass) == nil)
        // A bin of four bytes.
        var wideBins = good
        wideBins[21] = 0x04
        #expect(FlexFftPacket.decode(wideBins) == nil)
        // A part that runs over the line's end, and a line of no bins.
        #expect(FlexFftPacket.decode(Self.packet(frame: 1, start: 3, bins: [1, 2], total: 4)) == nil)
        var empty = good
        empty[23] = 0
        #expect(FlexFftPacket.decode(empty) == nil)
        // The size in the header is larger than the datagram.
        var long = good
        long[3] = 0xFF
        #expect(FlexFftPacket.decode(long) == nil)
    }

    // MARK: - putting a line together

    @Test func aLineSplitOverSeveralDatagramsIsCompleteWhenTheLastPartArrivesInAnyOrder() throws {
        var assembler = FlexFrameAssembler()
        func part(_ start: Int, _ bins: [UInt16]) -> FlexFftPacket {
            FlexFftPacket(streamId: 1, startBin: start, totalBins: 6, frameIndex: 10, bins: bins)
        }
        #expect(assembler.add(part(4, [5, 6])) == nil)
        #expect(assembler.add(part(0, [1, 2])) == nil)
        // A repeated part does not complete the line.
        #expect(assembler.add(part(0, [1, 2])) == nil)
        #expect(assembler.add(part(2, [3, 4])) == [1, 2, 3, 4, 5, 6])
        #expect(assembler.completedFrames == 1)
        #expect(assembler.lostFrames == 0)
        // A part of the finished line again is ignored.
        #expect(assembler.add(part(2, [3, 4])) == nil)
        #expect(assembler.completedFrames == 1)
    }

    @Test func aLostPartDropsTheLineAndASkippedCounterIsCounted() {
        var assembler = FlexFrameAssembler()
        func part(_ frame: UInt32, _ start: Int, _ bins: [UInt16]) -> FlexFftPacket {
            FlexFftPacket(streamId: 1, startBin: start, totalBins: 4, frameIndex: frame, bins: bins)
        }
        #expect(assembler.add(part(1, 0, [1, 1, 1, 1])) == [1, 1, 1, 1])
        // Line 2 loses its second half.
        #expect(assembler.add(part(2, 0, [2, 2])) == nil)
        // Line 3 arrives whole: line 2 is lost.
        #expect(assembler.add(part(3, 0, [3, 3, 3, 3])) == [3, 3, 3, 3])
        #expect(assembler.lostFrames == 1)
        // The radio skips counters 4 and 5.
        #expect(assembler.add(part(6, 0, [6, 6, 6, 6])) == [6, 6, 6, 6])
        #expect(assembler.lostFrames == 3)
        // A late part of an older line is dropped and does not disturb the next one.
        #expect(assembler.add(part(4, 2, [4, 4])) == nil)
        #expect(assembler.add(part(7, 2, [7, 7])) == nil)
        #expect(assembler.add(part(7, 0, [7, 7])) == [7, 7, 7, 7])
        #expect(assembler.completedFrames == 4)
    }

    @Test func theCounterWrapsAround() {
        var assembler = FlexFrameAssembler()
        func whole(_ frame: UInt32) -> FlexFftPacket {
            FlexFftPacket(streamId: 1, startBin: 0, totalBins: 2, frameIndex: frame, bins: [1, 2])
        }
        #expect(assembler.add(whole(UInt32.max)) == [1, 2])
        #expect(assembler.add(whole(0)) == [1, 2])
        #expect(assembler.lostFrames == 0)
        #expect(assembler.add(whole(UInt32.max)) == nil)
    }

    @Test func aLineThatChangesSizeUnderTheSameCounterStartsOver() {
        var assembler = FlexFrameAssembler()
        #expect(assembler.add(FlexFftPacket(streamId: 1, startBin: 0, totalBins: 4, frameIndex: 1, bins: [9, 9])) == nil)
        #expect(assembler.add(FlexFftPacket(streamId: 1, startBin: 0, totalBins: 2, frameIndex: 1, bins: [5, 6]))
            == [5, 6])
    }

    // MARK: - the source's session

    @Test func theSessionSendsExactlyTheseCommandsAndTakesTheStreamIdFromTheAnswer() throws {
        let rig = try Self.running()
        #expect(rig.command.opened?.host == "192.168.1.50")
        #expect(rig.command.opened?.port == 4_992)
        #expect(rig.command.sent == [
            "C1|client gui\n",
            "C2|client udpport 40001\n",
            "C3|sub pan all\n",
            "C4|display panafall create x=1024 y=700 fps=10 center=14.100000 bandwidth=0.200000 min_dbm=-130 max_dbm=-50\n"
        ])
        #expect(rig.source.panadapterId == nil)
        rig.command.say("R1|0|")
        rig.command.say("R2|0|")
        rig.command.say("R3|0|")
        rig.command.say("R4|0|0x40000000")
        #expect(rig.source.panadapterId == "0x40000000")
        #expect(rig.command.sent.count == 5)
        #expect(rig.command.sent[4] == "C5|display panafall set 0x40000000 center=14.100000 bandwidth=0.200000"
            + " xpixels=1024 ypixels=700 fps=10 min_dbm=-130 max_dbm=-50\n")
        #expect(rig.source.lastError == nil)
        // A second handle line (or a repeated answer) does not repeat the setup.
        rig.command.say("H11111111")
        rig.command.say("R4|0|0x40000000")
        #expect(rig.command.sent.count == 5)
    }

    @Test func aPanadapterOfOtherClientsIsNotOursButOneWeCreatedIsTakenFromItsStatus() throws {
        let rig = try Self.running()
        rig.command.say("S0AAAAAAA|display pan 0x40000009 center=7.1 bandwidth=0.1")
        #expect(rig.source.panadapterId == nil)
        rig.command.say("S6F4EC23D|display pan 0x40000001 center=14.1 bandwidth=0.2")
        #expect(rig.source.panadapterId == "0x40000001")
        #expect(rig.command.sent.last?.hasPrefix("C5|display panafall set 0x40000001 center=14.100000") == true)
    }

    @Test func linesFromTheFrameStreamBecomeSpectrumFramesInDbmAtTheRadiosFrequencies() throws {
        let rig = try Self.answered()
        rig.command.say("S6F4EC23D|display pan 0x40000000 center=14.100000 bandwidth=0.200000 min_dbm=-130.000000"
            + " max_dbm=-50.000000 y_pixels=700")
        let seen = OSAllocatedUnfairLock(initialState: 0)
        rig.source.onFrame = { seen.withLock { $0 += 1 } }
        #expect(rig.source.latestFrame(tuning: Self.tuning) == nil)
        // A line of 8 bins in two datagrams; the pixel row 0 is the top of the range, 700 the bottom.
        rig.data.deliver(Self.packet(frame: 1, start: 4, bins: [700, 0, 350, 175], total: 8))
        #expect(seen.withLock { $0 } == 0)
        rig.data.deliver(Self.packet(frame: 1, start: 0, bins: [0, 700, 350, 525], total: 8))
        #expect(seen.withLock { $0 } == 1)
        let (frame, serial) = try #require(rig.source.latestFrame(tuning: Self.tuning))
        #expect(serial == 1)
        #expect(frame.levelsDb == [-50, -130, -90, -110, -130, -50, -90, -70])
        #expect(frame.startHz == 14_000_000)
        #expect(frame.stepHz == 25_000)
        #expect(frame.hz(atBin: 4) == 14_100_000)
        // The next line is the next serial; levels past the range are clamped.
        rig.data.deliver(Self.packet(frame: 2, start: 0, bins: [65_535, 0, 0, 0, 0, 0, 0, 0], total: 8))
        let second = try #require(rig.source.latestFrame(tuning: Self.tuning))
        #expect(second.serial == 2)
        #expect(second.frame.levelsDb[0] == -130)
        #expect(rig.source.waterfallRows().count == 2)
        #expect(rig.source.waterfallRows()[0].count == 8)
        #expect(rig.source.secondsPerFrame == 0.1)
        #expect(rig.source.refreshHz == 10)
    }

    @Test func theRadiosOwnCentreAndWidthDecideWhereTheBinsAre() throws {
        let rig = try Self.answered()
        rig.command.say("S6F4EC23D|display pan 0x40000000 center=7.050000 bandwidth=0.040000 min_dbm=-120 max_dbm=-20"
            + " y_pixels=1000")
        rig.data.deliver(Self.packet(frame: 1, start: 0, bins: [0, 1_000], total: 2))
        let frame = try #require(rig.source.latestFrame(tuning: Self.tuning)?.frame)
        #expect(frame.startHz == 7_030_000)
        #expect(frame.stepHz == 20_000)
        #expect(frame.levelsDb == [-20, -120])
    }

    @Test func otherStreamsAndBrokenDatagramsAreIgnored() throws {
        let rig = try Self.answered()
        rig.data.deliver(Self.packet(frame: 1, start: 0, bins: [1, 2], total: 2, stream: 0x4200_0000))
        rig.data.deliver([1, 2, 3])
        rig.data.deliver(Array(Self.packet(frame: 1, start: 0, bins: [1, 2], total: 2).dropLast(4)))
        #expect(rig.source.latestFrame(tuning: Self.tuning) == nil)
        // A datagram before the radio told the stream id is ignored too.
        let early = try Self.running()
        early.data.deliver(Self.packet(frame: 1, start: 0, bins: [1, 2], total: 2))
        #expect(early.source.latestFrame(tuning: Self.tuning) == nil)
    }

    @Test func aLostDatagramLosesThatLineOnlyAndIsCounted() throws {
        let rig = try Self.answered()
        rig.data.deliver(Self.packet(frame: 1, start: 0, bins: [1, 1, 1, 1], total: 4))
        rig.data.deliver(Self.packet(frame: 2, start: 0, bins: [2, 2], total: 4))
        rig.data.deliver(Self.packet(frame: 3, start: 0, bins: [3, 3, 3, 3], total: 4))
        #expect(rig.source.lostFrames == 1)
        #expect(rig.source.latestFrame(tuning: Self.tuning)?.serial == 2)
        #expect(rig.source.lastError == nil)
    }

    @Test func theCentreFollowsTheDialAndTheSpanIsAsked() throws {
        let rig = try Self.answered()
        let before = rig.command.sent.count
        // The dial stays in the middle half of the span: nothing is sent.
        _ = rig.source.latestFrame(tuning: SpectrumTuning(dialHz: 14_120_000, rawMode: "CW", cwPitch: 600))
        _ = rig.source.latestFrame(tuning: SpectrumTuning(dialHz: 14_051_000, rawMode: "CW", cwPitch: 600))
        #expect(rig.command.sent.count == before)
        // Out of it: the panadapter is moved to the dial, once.
        _ = rig.source.latestFrame(tuning: SpectrumTuning(dialHz: 14_200_000, rawMode: "CW", cwPitch: 600))
        _ = rig.source.latestFrame(tuning: SpectrumTuning(dialHz: 14_200_000, rawMode: "CW", cwPitch: 600))
        #expect(rig.command.sent.count == before + 1)
        #expect(rig.command.sent.last == "C\(before + 1)|display panafall set 0x40000000 center=14.200000"
            + " bandwidth=0.200000\n")
        // A span asked of the source; the same span again is not sent again.
        rig.source.configure(spanHz: 500_000)
        rig.source.configure(spanHz: 500_000)
        #expect(rig.command.sent.count == before + 2)
        #expect(rig.command.sent.last == "C\(before + 2)|display panafall set 0x40000000 center=14.200000"
            + " bandwidth=0.500000\n")
        rig.source.configure(spanHz: -1)
        rig.source.configure(spanHz: .nan)
        #expect(rig.command.sent.count == before + 2)
        #expect(rig.source.supportsSpan)
    }

    @Test func aDialKnownBeforeTheSessionCentresThePanadapterOnIt() throws {
        let rig = try Self.running(dial: 7_050_000)
        #expect(rig.command.sent[3] == "C4|display panafall create x=1024 y=700 fps=10 center=7.050000"
            + " bandwidth=0.200000 min_dbm=-130 max_dbm=-50\n")
    }

    @Test func aRefusedCommandIsTheSourcesError() throws {
        let rig = try Self.running()
        rig.command.say("R1|50000016|Invalid command")
        // The gui registration may be refused by a radio that does not know it.
        #expect(rig.source.lastError == nil)
        rig.command.say("R3|50000001|Not allowed")
        #expect(rig.source.problem == .command("sub pan all", "50000001", "Not allowed"))
        #expect(rig.source.lastError == "Rádio Flex odmítlo příkaz „sub pan all“ (kód 50000001): Not allowed")
        // The first problem stays.
        rig.command.say("R4|50000002|Other")
        #expect(rig.source.problem == .command("sub pan all", "50000001", "Not allowed"))
    }

    @Test func aMessageOfErrorSeverityIsReportedButAnInformationIsNot() throws {
        let rig = try Self.running()
        rig.command.say("M00000001|Fine")
        rig.command.say("M01000001|Careful")
        #expect(rig.source.lastError == nil)
        rig.command.say("M02000001|Too many clients")
        #expect(rig.source.problem == .radio("Too many clients"))
    }

    @Test func theRadioRemovingThePanadapterIsReported() throws {
        let rig = try Self.answered()
        rig.command.say("S0|display pan 0x40000000 removed")
        #expect(rig.source.problem == .panadapterRemoved)
        #expect(rig.source.panadapterId == nil)
        // Datagrams of the removed stream no longer make lines.
        rig.data.deliver(Self.packet(frame: 1, start: 0, bins: [1, 2], total: 2))
        #expect(rig.source.latestFrame(tuning: Self.tuning) == nil)
    }

    @Test func aConnectionThatEndsIsAConnectErrorBeforeTheHandleAndALostConnectionAfterIt() throws {
        let early = Self.rig()
        try early.source.start()
        early.command.hangUp("Connection refused")
        #expect(early.source.problem == .connect("Connection refused"))
        #expect(early.source.lastError == "Nelze se spojit s rádiem Flex: Connection refused")

        let late = try Self.answered()
        late.command.hangUp(nil)
        #expect(late.source.problem == .lost(nil))
        #expect(late.source.lastError == "Spojení s rádiem Flex bylo ztraceno")
        let reset = try Self.answered()
        reset.command.hangUp("Connection reset")
        #expect(reset.source.lastError == "Spojení s rádiem Flex bylo ztraceno: Connection reset")
    }

    @Test func aSendThatFailsIsAConnectionLoss() throws {
        let rig = try Self.answered()
        rig.command.failSends()
        _ = rig.source.latestFrame(tuning: SpectrumTuning(dialHz: 14_300_000, rawMode: "CW", cwPitch: 600))
        #expect(rig.source.problem == .lost("broken pipe"))
    }

    @Test func startNeedsAnAddressAndTheDataPort() throws {
        let blank = Self.rig(host: "  ")
        #expect(throws: FlexProblem.noHost) { try blank.source.start() }
        #expect(blank.source.lastError == "Zadej adresu rádia Flex (Volby spektra → Zdroj a síť)")
        #expect(blank.command.opened == nil)

        let refused = Self.rig(dataFailure: FlexProblem.dataPort("Address already in use"))
        #expect(throws: FlexProblem.dataPort("Address already in use")) { try refused.source.start() }
        #expect(refused.command.opened == nil)

        let inert = FlexSpectrumSource(transport: .inert)
        inert.host = "10.0.0.5"
        #expect(throws: FlexProblem.networkDisabled) { try inert.start() }
        #expect(inert.lastError == "Síť je vypnutá (MCL_INERT_NETWORK)")
    }

    @Test func stoppingRemovesThePanadapterClosesTheLinksAndLeavesLateTrafficOut() throws {
        let rig = try Self.answered()
        let count = rig.command.sent.count
        rig.source.stop()
        #expect(rig.command.sent.count == count + 1)
        #expect(rig.command.sent.last == "C\(count + 1)|display panafall remove 0x40000000\n")
        #expect(rig.command.isClosed)
        #expect(rig.data.isClosed)
        rig.source.stop()
        #expect(rig.command.sent.count == count + 1)
        // What the old link still delivers is ignored: no frames, no errors.
        rig.data.deliver(Self.packet(frame: 1, start: 0, bins: [1, 2], total: 2))
        rig.command.hangUp("late")
        #expect(rig.source.latestFrame(tuning: Self.tuning) == nil)
        #expect(rig.source.lastError == nil)
    }

    @Test func aRestartStartsAFreshSession() throws {
        let rig = try Self.answered()
        rig.data.deliver(Self.packet(frame: 1, start: 0, bins: [1, 2], total: 2))
        #expect(rig.source.latestFrame(tuning: Self.tuning) != nil)
        try rig.source.start()
        #expect(rig.source.latestFrame(tuning: Self.tuning) == nil)
        #expect(rig.source.panadapterId == nil)
        #expect(rig.source.waterfallRows().isEmpty)
    }

    @Test func theRegistryOffersTheFlexSourceAndTheSetupKeepsItsAddress() {
        let registry = SpectrumSourceRegistry.standard
        let descriptor = registry.descriptor(for: .flex)
        #expect(descriptor?.title == "Flex SmartSDR (panadapter)")
        #expect(descriptor?.carriesBand == true)
        #expect(registry.resolve(.flex) == .flex)
        var setup = SpectrumSetup()
        #expect(setup.text(.flexHost) == "")
        setup.set(.flexHost, "192.168.1.50")
        #expect(SpectrumSetup(setup.values).text(.flexHost) == "192.168.1.50")
        setup.source = .flex
        #expect(SpectrumSetup(setup.values).source == .flex)
    }

    @Test func everyProblemHasATextTheTranslatorCanFind() throws {
        let problems: [FlexProblem] = [.noHost, .networkDisabled, .dataPort("x"), .connect("x"), .lost("x"), .lost(nil),
                                       .command("c", "1", "t"), .panadapterRemoved, .radio("x")]
        let bytes: [UInt8] = try #require(LanguageCatalog.bundledBytes("en"))
        let english = Translator(language: "en",
                                 translations: LanguageCatalog.Translations(try #require(LanguageJsonReader.read(bytes))))
        for problem in problems {
            let text = problem.status.text(english)
            #expect(text != problem.description, "\(problem) is not translated")
        }
    }
}
