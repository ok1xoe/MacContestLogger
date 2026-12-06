import Foundation
import os
import Testing
@testable import MCLCore

/// Test frames of an Icom scope, built byte by byte (`27 00 <scope> <seq> <seqMax> …`, BCD numbers, little-endian BCD
/// frequencies) so the decoder is checked against the wire format and not against its own encoder.
enum IcomScopeFrames {
    static let rig: UInt8 = 0x94
    static let controller: UInt8 = 0xE0

    /// Frame 1 of a line: the description. Frequencies are given as digits (`hz`) and written 5 BCD bytes low first.
    static func describe(seqMax: UInt8, mode: UInt8, first: Int64, second: Int64, outOfRange: Bool = false,
                         scope: UInt8 = 0, from: UInt8 = rig, to: UInt8 = controller) -> [UInt8] {
        [0xFE, 0xFE, to, from, 0x27, 0x00, scope, 0x01, seqMax, mode] + CivBcd.encodeFrequency(first)
            + CivBcd.encodeFrequency(second) + [outOfRange ? 1 : 0, 0xFD]
    }

    /// A data frame of a line.
    static func data(seq: UInt8, seqMax: UInt8, _ bytes: [UInt8], scope: UInt8 = 0, from: UInt8 = rig,
                     to: UInt8 = controller) -> [UInt8] {
        [0xFE, 0xFE, to, from, 0x27, 0x00, scope, seq, seqMax] + bytes + [0xFD]
    }

    /// A whole line of `count` points in `frames` frames (one description, the rest data, the last one shorter).
    static func line(center: Int64, halfSpan: Int64, amplitudes: [UInt8], frames: Int) -> [[UInt8]] {
        var out: [[UInt8]] = [describe(seqMax: UInt8(bcdValue(frames)), mode: 0, first: center, second: halfSpan)]
        let per: Int = (amplitudes.count + frames - 2) / (frames - 1)
        for index in 0..<(frames - 1) {
            let slice: [UInt8] = Array(amplitudes[Swift.min(amplitudes.count, index * per)..<Swift.min(amplitudes.count, (index + 1) * per)])
            out.append(data(seq: UInt8(bcdValue(index + 2)), seqMax: UInt8(bcdValue(frames)), slice))
        }
        return out
    }

    static func bcdValue(_ value: Int) -> Int {
        Int(CivBcd.encodeByte(value))
    }

    static func decode(_ frames: [[UInt8]], _ decoder: inout IcomScopeDecoder) -> [IcomScopeDecoder.Event] {
        var parser = CivFrameParser()
        var out: [IcomScopeDecoder.Event] = []
        for bytes in frames {
            for frame in parser.feed(bytes) {
                out.append(contentsOf: decoder.accept(frame))
            }
        }
        return out
    }
}

/// CI-V framing, BCD numbers and the scope line decoder on recorded-style byte sequences.
@Suite struct IcomScopeDecoderTests {

    // MARK: - frames and BCD

    @Test func aFrameIsCutOutOfTheBytesWithTheAddressesAndTheCommand() {
        var parser = CivFrameParser()
        let frames = parser.feed([0xFE, 0xFE, 0xE0, 0x94, 0x27, 0x00, 0x00, 0x01, 0x0B, 0xFD])
        #expect(frames == [CivFrame(to: 0xE0, from: 0x94, command: 0x27, payload: [0x00, 0x00, 0x01, 0x0B])])
        #expect(parser.droppedFrames == 0)
    }

    @Test func noiseBeforeAFrameAndAFrameSplitAcrossReadsAreHandled() {
        var parser = CivFrameParser()
        #expect(parser.feed([0x00, 0x12, 0xFD, 0xFE, 0xFE, 0xE0, 0x94]).isEmpty)
        let frames = parser.feed([0xFB, 0xFD])
        #expect(frames == [CivFrame(to: 0xE0, from: 0x94, command: 0xFB)])
        #expect(parser.droppedFrames == 0)
    }

    @Test func aFrameBrokenOffByANewPreambleIsDroppedAndTheNextOneStillArrives() {
        var parser = CivFrameParser()
        let frames = parser.feed([0xFE, 0xFE, 0xE0, 0x94, 0x27, 0x00, 0xFE, 0xFE, 0xE0, 0x94, 0xFB, 0xFD])
        #expect(frames == [CivFrame(to: 0xE0, from: 0x94, command: 0xFB)])
        #expect(parser.droppedFrames == 1)
    }

    @Test func aTooShortAndAnOversizedFrameAreDropped() {
        var parser = CivFrameParser()
        #expect(parser.feed([0xFE, 0xFE, 0xE0, 0x94, 0xFD]).isEmpty)
        #expect(parser.droppedFrames == 1)
        var huge: [UInt8] = [0xFE, 0xFE, 0xE0, 0x94, 0x27]
        huge += [UInt8](repeating: 0x11, count: CivFrameParser.maxFrameBytes + 10)
        #expect(parser.feed(huge + [0xFD]).isEmpty)
        #expect(parser.droppedFrames == 2)
        // The parser is back in step.
        #expect(parser.feed([0xFE, 0xFE, 0xE0, 0x94, 0xFA, 0xFD]).count == 1)
    }

    @Test func frequenciesAreFiveBcdBytesLowDigitsFirst() {
        #expect(CivBcd.encodeFrequency(14_100_000) == [0x00, 0x00, 0x10, 0x14, 0x00])
        #expect(CivBcd.encodeFrequency(25_000) == [0x00, 0x50, 0x02, 0x00, 0x00])
        #expect(CivBcd.frequency([0x00, 0x00, 0x10, 0x14, 0x00][...]) == 14_100_000)
        #expect(CivBcd.frequency([0x70, 0x15, 0x03, 0x07, 0x01][...]) == 107_031_570)
        // A nibble that is not a digit is no number.
        #expect(CivBcd.frequency([0x0A, 0x00, 0x00, 0x00, 0x00][...]) == nil)
        #expect(CivBcd.byte(0x1B) == nil)
        #expect(CivBcd.byte(0x42) == 42)
    }

    @Test func theScopeCommandsAreTheExactFrames() {
        #expect(IcomScopeCommands.scope(on: true, rig: 0x94, controller: 0xE0)
                == [0xFE, 0xFE, 0x94, 0xE0, 0x27, 0x10, 0x01, 0xFD])
        #expect(IcomScopeCommands.waveOutput(on: true, rig: 0x98, controller: 0xE0)
                == [0xFE, 0xFE, 0x98, 0xE0, 0x27, 0x11, 0x01, 0xFD])
        #expect(IcomScopeCommands.waveOutput(on: false, rig: 0x8E, controller: 0xE0)
                == [0xFE, 0xFE, 0x8E, 0xE0, 0x27, 0x11, 0x00, 0xFD])
    }

    // MARK: - lines

    @Test func aCenterModeLineIsBuiltFromItsDescriptionAndDataFramesInOrder() throws {
        // Recorded layout: 27 00 00 <seq> <max> then, in frame 1, 00 (centre) + 14.100000 MHz + ±25 kHz + in range.
        let first: [UInt8] = [0xFE, 0xFE, 0xE0, 0x94, 0x27, 0x00, 0x00, 0x01, 0x03,
                              0x00, 0x00, 0x00, 0x10, 0x14, 0x00, 0x00, 0x50, 0x02, 0x00, 0x00, 0x00, 0xFD]
        #expect(IcomScopeFrames.describe(seqMax: 3, mode: 0, first: 14_100_000, second: 25_000) == first)
        var decoder = IcomScopeDecoder(rigAddress: 0x94)
        let afterFirst = IcomScopeFrames.decode([first], &decoder)
        #expect(afterFirst.isEmpty)
        let second = IcomScopeFrames.data(seq: 0x02, seqMax: 0x03, [0, 10, 20, 30])
        #expect(IcomScopeFrames.decode([second], &decoder).isEmpty)
        let events = IcomScopeFrames.decode([IcomScopeFrames.data(seq: 0x03, seqMax: 0x03, [160, 80, 0])], &decoder)
        let line = IcomScopeLine(mode: .center, lowHz: 14_075_000, highHz: 14_125_000,
                                 amplitudes: [0, 10, 20, 30, 160, 80, 0])
        #expect(events == [.line(line)])
        #expect(line.centerHz == 14_100_000)
        #expect(decoder.deliveredLines == 1)
        #expect(decoder.droppedLines == 0)
    }

    @Test func aFixedModeLineCarriesItsEdges() {
        var decoder = IcomScopeDecoder(rigAddress: 0x94)
        let events = IcomScopeFrames.decode([
            IcomScopeFrames.describe(seqMax: 2, mode: 1, first: 14_000_000, second: 14_350_000),
            IcomScopeFrames.data(seq: 2, seqMax: 2, [5, 6, 7, 8])
        ], &decoder)
        #expect(events == [.line(IcomScopeLine(mode: .fixed, lowHz: 14_000_000, highHz: 14_350_000,
                                               amplitudes: [5, 6, 7, 8]))])
    }

    @Test func aFullSizeLineOf475PointsInElevenFramesIsAssembled() {
        let amplitudes: [UInt8] = (0..<475).map { UInt8(($0 * 7) % 161) }
        let frames = IcomScopeFrames.line(center: 7_050_000, halfSpan: 50_000, amplitudes: amplitudes, frames: 11)
        #expect(frames.count == 11)
        var decoder = IcomScopeDecoder(rigAddress: 0x94)
        let events = IcomScopeFrames.decode(frames, &decoder)
        guard case .line(let line)? = events.first, events.count == 1 else {
            Issue.record("expected one line, got \(events)")
            return
        }
        #expect(line.amplitudes == amplitudes)
        #expect(line.lowHz == 7_000_000)
        #expect(line.highHz == 7_100_000)
        // Two lines in a row come out as two lines.
        #expect(IcomScopeFrames.decode(frames, &decoder).count == 1)
        #expect(decoder.deliveredLines == 2)
    }

    @Test func aWaveformByteAbove160IsLimitedAndCounted() {
        var decoder = IcomScopeDecoder(rigAddress: 0x94)
        let events = IcomScopeFrames.decode([
            IcomScopeFrames.describe(seqMax: 2, mode: 0, first: 14_100_000, second: 5_000),
            IcomScopeFrames.data(seq: 2, seqMax: 2, [161, 200, 160, 3])
        ], &decoder)
        guard case .line(let line)? = events.first else {
            Issue.record("no line")
            return
        }
        #expect(line.amplitudes == [160, 160, 160, 3])
        #expect(decoder.clampedBytes == 2)
    }

    @Test func aLostFrameDropsTheLineAndTheNextLineIsClean() {
        var decoder = IcomScopeDecoder(rigAddress: 0x94)
        // Frame 3 of 4 never comes: frame 4 arrives after frame 2.
        let broken = IcomScopeFrames.decode([
            IcomScopeFrames.describe(seqMax: 4, mode: 0, first: 14_100_000, second: 5_000),
            IcomScopeFrames.data(seq: 2, seqMax: 4, [1, 2]),
            IcomScopeFrames.data(seq: 4, seqMax: 4, [5, 6])
        ], &decoder)
        #expect(broken.isEmpty)
        #expect(decoder.droppedLines == 1)
        // A late frame of the dead line is no line either.
        #expect(IcomScopeFrames.decode([IcomScopeFrames.data(seq: 3, seqMax: 4, [3, 4])], &decoder).isEmpty)
        let good = IcomScopeFrames.decode([
            IcomScopeFrames.describe(seqMax: 2, mode: 0, first: 14_100_000, second: 5_000),
            IcomScopeFrames.data(seq: 2, seqMax: 2, [9, 8, 7])
        ], &decoder)
        #expect(good == [.line(IcomScopeLine(mode: .center, lowHz: 14_095_000, highHz: 14_105_000,
                                             amplitudes: [9, 8, 7]))])
    }

    @Test func aRepeatedFrameAndANewLineStartedTooEarlyDropTheUnfinishedLine() {
        var decoder = IcomScopeDecoder(rigAddress: 0x94)
        let repeated = IcomScopeFrames.decode([
            IcomScopeFrames.describe(seqMax: 3, mode: 0, first: 14_100_000, second: 5_000),
            IcomScopeFrames.data(seq: 2, seqMax: 3, [1, 2]),
            IcomScopeFrames.data(seq: 2, seqMax: 3, [1, 2]),
            IcomScopeFrames.data(seq: 3, seqMax: 3, [3, 4])
        ], &decoder)
        #expect(repeated.isEmpty)
        #expect(decoder.droppedLines == 1)
        // A description while a line is open: the open line is lost, the new one is kept.
        let events = IcomScopeFrames.decode([
            IcomScopeFrames.describe(seqMax: 3, mode: 0, first: 14_100_000, second: 5_000),
            IcomScopeFrames.data(seq: 2, seqMax: 3, [1, 2]),
            IcomScopeFrames.describe(seqMax: 2, mode: 0, first: 14_200_000, second: 5_000),
            IcomScopeFrames.data(seq: 2, seqMax: 2, [7, 7, 7])
        ], &decoder)
        #expect(decoder.droppedLines == 2)
        #expect(events == [.line(IcomScopeLine(mode: .center, lowHz: 14_195_000, highHz: 14_205_000,
                                               amplitudes: [7, 7, 7]))])
    }

    @Test func aLineOutOfRangeIsReportedWithoutAWaveformAndItsDataFramesAreSkipped() {
        var decoder = IcomScopeDecoder(rigAddress: 0x94)
        let events = IcomScopeFrames.decode([
            IcomScopeFrames.describe(seqMax: 3, mode: 1, first: 14_000_000, second: 14_350_000, outOfRange: true),
            IcomScopeFrames.data(seq: 2, seqMax: 3, []),
            IcomScopeFrames.data(seq: 3, seqMax: 3, [])
        ], &decoder)
        #expect(events == [.line(IcomScopeLine(mode: .fixed, lowHz: 14_000_000, highHz: 14_350_000, amplitudes: [],
                                               outOfRange: true))])
        #expect(decoder.droppedLines == 0)
    }

    @Test func malformedDescriptionsAndSequenceNumbersAreDropped() {
        var decoder = IcomScopeDecoder(rigAddress: 0x94)
        // Mode 02, a BCD digit that is none, a span of zero, a truncated description, a sequence 00.
        let bad: [[UInt8]] = [
            [0xFE, 0xFE, 0xE0, 0x94, 0x27, 0x00, 0x00, 0x01, 0x02, 0x02] + CivBcd.encodeFrequency(14_100_000)
                + CivBcd.encodeFrequency(5_000) + [0x00, 0xFD],
            [0xFE, 0xFE, 0xE0, 0x94, 0x27, 0x00, 0x00, 0x01, 0x02, 0x00, 0x0A, 0x00, 0x10, 0x14, 0x00]
                + CivBcd.encodeFrequency(5_000) + [0x00, 0xFD],
            IcomScopeFrames.describe(seqMax: 2, mode: 1, first: 14_100_000, second: 14_100_000),
            [0xFE, 0xFE, 0xE0, 0x94, 0x27, 0x00, 0x00, 0x01, 0x02, 0x00, 0x00, 0xFD],
            [0xFE, 0xFE, 0xE0, 0x94, 0x27, 0x00, 0x00, 0x00, 0x02, 0x01, 0x02, 0xFD],
            [0xFE, 0xFE, 0xE0, 0x94, 0x27, 0x00, 0x00, 0x0F, 0x02, 0x01, 0x02, 0xFD]
        ]
        #expect(IcomScopeFrames.decode(bad, &decoder).isEmpty)
        #expect(decoder.deliveredLines == 0)
        // Four malformed descriptions; a bad sequence number with no line open drops nothing (there is no line).
        #expect(decoder.droppedLines == 4)
        // With a line open, a bad sequence number drops it.
        _ = IcomScopeFrames.decode([IcomScopeFrames.describe(seqMax: 3, mode: 0, first: 14_100_000, second: 5_000),
                                    [0xFE, 0xFE, 0xE0, 0x94, 0x27, 0x00, 0x00, 0x0F, 0x03, 0x01, 0xFD]], &decoder)
        #expect(decoder.droppedLines == 5)
    }

    @Test func framesOfOtherRadiosOtherScopesAndOurOwnEchoAreIgnored() {
        var decoder = IcomScopeDecoder(rigAddress: 0x94)
        let describe: [UInt8] = IcomScopeFrames.describe(seqMax: 2, mode: 0, first: 14_100_000, second: 5_000)
        let data: [UInt8] = IcomScopeFrames.data(seq: 2, seqMax: 2, [1, 2, 3])
        // The sub scope, another radio's address, and the echo of a command of ours (from the controller to the rig).
        #expect(IcomScopeFrames.decode([
            IcomScopeFrames.describe(seqMax: 2, mode: 0, first: 14_100_000, second: 5_000, scope: 1),
            IcomScopeFrames.data(seq: 2, seqMax: 2, [1, 2, 3], scope: 1),
            IcomScopeFrames.describe(seqMax: 2, mode: 0, first: 14_100_000, second: 5_000, from: 0x98),
            IcomScopeFrames.describe(seqMax: 2, mode: 0, first: 14_100_000, second: 5_000, from: 0xE0, to: 0x94),
            [0xFE, 0xFE, 0x94, 0xE0, 0x27, 0x11, 0x01, 0xFD]
        ], &decoder).isEmpty)
        #expect(decoder.droppedLines == 0)
        // A frame addressed to everyone (00) is the radio's.
        let broadcast = IcomScopeFrames.decode([
            IcomScopeFrames.describe(seqMax: 2, mode: 0, first: 14_100_000, second: 5_000, to: 0x00),
            IcomScopeFrames.data(seq: 2, seqMax: 2, [1, 2, 3], to: 0x00)
        ], &decoder)
        #expect(broadcast.count == 1)
        // The same bytes to the controller are a line too (the frames were not consumed by the ignored ones).
        #expect(IcomScopeFrames.decode([describe, data], &decoder).count == 1)
    }

    @Test func theSubScopeIsReadWhenItIsAskedFor() {
        var decoder = IcomScopeDecoder(rigAddress: 0x98, scopeId: 1)
        let events = IcomScopeFrames.decode([
            IcomScopeFrames.describe(seqMax: 2, mode: 0, first: 14_100_000, second: 5_000, scope: 1, from: 0x98),
            IcomScopeFrames.data(seq: 2, seqMax: 2, [4, 5], scope: 1, from: 0x98)
        ], &decoder)
        #expect(events.count == 1)
    }

    @Test func theRadiosAcceptAndRefuseRepliesAreEvents() {
        var decoder = IcomScopeDecoder(rigAddress: 0x94)
        let events = IcomScopeFrames.decode([
            [0xFE, 0xFE, 0xE0, 0x94, 0xFB, 0xFD],
            [0xFE, 0xFE, 0xE0, 0x94, 0xFA, 0xFD],
            // Not for us (another controller's reply).
            [0xFE, 0xFE, 0xE1, 0x94, 0xFA, 0xFD]
        ], &decoder)
        #expect(events == [.accepted, .refused])
    }
}

/// The Icom scope as a spectrum source: lines from fed bytes, the axis and levels, the waterfall, and the connection
/// with a transport stand-in (open, the commands written, reading, a lost link, stop). No serial port is opened.
@Suite struct IcomScopeSourceTests {

    final class Clock: @unchecked Sendable {
        private let lock = OSAllocatedUnfairLock(initialState: 50.0)
        func now() -> Double { lock.withLock { $0 } }
        func advance(_ seconds: Double) { lock.withLock { $0 += seconds } }
    }

    /// Counts the opens and hands out the transport.
    final class Opener: @unchecked Sendable {
        private let lock = OSAllocatedUnfairLock(initialState: (opens: [(String, Int)](), transports: [PipeTransport]()))
        var failure: ByteTransportError?

        func open(_ path: String, _ baud: Int) throws -> any ByteTransport {
            if let failure {
                throw failure
            }
            let transport = PipeTransport()
            lock.withLock {
                $0.opens.append((path, baud))
                $0.transports.append(transport)
            }
            return transport
        }

        var opens: [(String, Int)] { lock.withLock { $0.opens } }
        var transports: [PipeTransport] { lock.withLock { $0.transports } }
    }

    static let enable: [UInt8] = [0xFE, 0xFE, 0x94, 0xE0, 0x27, 0x10, 0x01, 0xFD,
                                  0xFE, 0xFE, 0x94, 0xE0, 0x27, 0x11, 0x01, 0xFD]
    static let tuning = SpectrumTuning(dialHz: 14_100_000, rawMode: "CW", cwPitch: 600)

    static func source(_ opener: Opener, _ clock: Clock = Clock(), port: String = "/dev/cu.fake-civ")
        -> IcomScopeSource {
        IcomScopeSource(open: { try opener.open($0, $1) },
                        config: { IcomScopeConfig(portPath: port, baud: 19_200, rigAddress: 0x94) },
                        now: { clock.now() })
    }

    static func flatten(_ frames: [[UInt8]]) -> [UInt8] {
        frames.flatMap { $0 }
    }

    static let wave: [UInt8] = [0, 40, 160, 40, 0, 0, 80, 0]

    @Test func aSourceThatIsNotStartedShowsNothing() throws {
        let source = Self.source(Opener())
        source.ingest(Self.flatten(IcomScopeFrames.line(center: 14_100_000, halfSpan: 7_000, amplitudes: Self.wave,
                                                         frames: 3)))
        #expect(source.latestFrame(tuning: Self.tuning) == nil)
        #expect(!source.supportsSpan)
        #expect(source.lastError == nil)
    }

    @Test func theLineIsMappedOntoTheBandAndTheLevels() throws {
        let opener = Opener()
        let clock = Clock()
        let source = Self.source(opener, clock)
        try source.start()
        source.ingest(Self.flatten(IcomScopeFrames.line(center: 14_100_000, halfSpan: 7_000, amplitudes: Self.wave,
                                                         frames: 3)))
        let (frame, serial) = try #require(source.latestFrame(tuning: Self.tuning))
        #expect(serial == 1)
        #expect(frame.count == 8)
        #expect(frame.startHz == 14_093_000)
        // 8 points from the lower to the upper edge: 14 kHz over 7 steps.
        #expect(frame.stepHz == 2_000)
        #expect(frame.highHz == 14_107_000)
        #expect(frame.levelsDb == [-80, -60, 0, -60, -80, -80, -40, -80])
        #expect(frame.binInside(14_100_000) == 4)
        let rows = source.waterfallRows()
        #expect(rows.count == 1)
        #expect(rows[0].count == 8)
        // The row is relative to the median (40 here): the peak is the full colour range, silence is 0.
        #expect(rows[0][2] == 1)
        #expect(rows[0][0] == 0)
        source.stop()
        source.waitForClose()
        source.waitForReader()
    }

    @Test func theLineRateFollowsTheTimeBetweenLinesAndRowsStartOverWhenTheSizeChanges() throws {
        let clock = Clock()
        let source = Self.source(Opener(), clock)
        try source.start()
        #expect(source.secondsPerFrame == 0.1)
        let line = Self.flatten(IcomScopeFrames.line(center: 14_100_000, halfSpan: 7_000, amplitudes: Self.wave,
                                                      frames: 3))
        for _ in 0..<12 {
            clock.advance(0.25)
            source.ingest(line)
        }
        // Moves from 0.1 towards 0.25 with every line.
        #expect(source.secondsPerFrame > 0.2)
        #expect(source.secondsPerFrame < 0.25)
        #expect(source.waterfallRows().count == 12)
        source.ingest(Self.flatten(IcomScopeFrames.line(center: 14_100_000, halfSpan: 7_000,
                                                         amplitudes: [1, 2, 3, 4], frames: 3)))
        #expect(source.waterfallRows().count == 1)
        #expect(source.waterfallRows()[0].count == 4)
        source.stop()
        source.waitForClose()
        source.waitForReader()
    }

    @Test func aLostFrameLeavesTheLastGoodLineAndIsCounted() throws {
        let source = Self.source(Opener())
        try source.start()
        let good = Self.flatten(IcomScopeFrames.line(center: 14_100_000, halfSpan: 7_000, amplitudes: Self.wave,
                                                      frames: 3))
        source.ingest(good)
        // The last frame of the next line is lost on the way.
        let broken = IcomScopeFrames.line(center: 14_100_000, halfSpan: 7_000, amplitudes: Self.wave, frames: 3)
        source.ingest(Self.flatten([broken[0], broken[1]]))
        source.ingest(good)
        let counters = source.counters
        #expect(counters.delivered == 2)
        #expect(counters.dropped == 1)
        #expect(source.latestFrame(tuning: Self.tuning)?.serial == 2)
        source.stop()
        source.waitForClose()
        source.waitForReader()
    }

    @Test func anOutOfRangeLineKeepsTheLastLineAndSaysWhy() throws {
        let source = Self.source(Opener())
        try source.start()
        source.ingest(Self.flatten(IcomScopeFrames.line(center: 14_100_000, halfSpan: 7_000, amplitudes: Self.wave,
                                                         frames: 3)))
        source.ingest(IcomScopeFrames.describe(seqMax: 2, mode: 1, first: 14_000_000, second: 14_350_000,
                                               outOfRange: true))
        #expect(source.latestFrame(tuning: Self.tuning)?.serial == 1)
        #expect(source.lastError?.contains("outside the scope's fixed edges") == true)
        // The next real line clears the message.
        source.ingest(Self.flatten(IcomScopeFrames.line(center: 14_100_000, halfSpan: 7_000, amplitudes: Self.wave,
                                                         frames: 3)))
        #expect(source.lastError == nil)
        source.stop()
        source.waitForClose()
        source.waitForReader()
    }

    @Test func aRefusedCommandIsShown() throws {
        let source = Self.source(Opener())
        try source.start()
        source.ingest([0xFE, 0xFE, 0xE0, 0x94, 0xFB, 0xFD])
        #expect(source.lastError == nil)
        source.ingest([0xFE, 0xFE, 0xE0, 0x94, 0xFA, 0xFD])
        #expect(source.lastError?.contains("refused") == true)
        source.stop()
        source.waitForClose()
        source.waitForReader()
    }

    // MARK: - the connection

    @Test func startOpensThePortWithItsSpeedWritesTheEnableCommandsAndReadsLines() throws {
        let opener = Opener()
        let source = Self.source(opener)
        try source.start()
        #expect(opener.opens.count == 1)
        #expect(opener.opens[0].0 == "/dev/cu.fake-civ")
        #expect(opener.opens[0].1 == 19_200)
        let transport = try #require(opener.transports.first)
        #expect(transport.sent == Self.enable)
        // The echo of our commands and a reply, then a line over the "wire".
        transport.feed(Self.enable)
        transport.feed([0xFE, 0xFE, 0xE0, 0x94, 0xFB, 0xFD])
        transport.feed(Self.flatten(IcomScopeFrames.line(center: 14_100_000, halfSpan: 7_000,
                                                          amplitudes: Self.wave, frames: 3)))
        #expect(transport.waitUntilDrained())
        let (frame, serial) = try #require(source.latestFrame(tuning: Self.tuning))
        #expect(serial == 1)
        #expect(frame.count == 8)
        #expect(source.lastError == nil)
        // Stop: the output goes off, the port closes, the reader leaves.
        source.stop()
        source.waitForClose()
        source.waitForReader()
        #expect(transport.sent == Self.enable + [0xFE, 0xFE, 0x94, 0xE0, 0x27, 0x11, 0x00, 0xFD])
        #expect(transport.closeCount == 1)
        #expect(source.latestFrame(tuning: Self.tuning) == nil)
        // A second stop does nothing.
        source.stop()
        #expect(transport.closeCount == 1)
    }

    @Test func aLineSplitIntoSmallReadsIsStillOneLine() throws {
        let opener = Opener()
        let source = Self.source(opener)
        try source.start()
        let transport = try #require(opener.transports.first)
        for byte in Self.flatten(IcomScopeFrames.line(center: 14_100_000, halfSpan: 7_000, amplitudes: Self.wave,
                                                       frames: 3)) {
            transport.feed([byte])
        }
        #expect(transport.waitUntilDrained())
        #expect(source.latestFrame(tuning: Self.tuning)?.serial == 1)
        source.stop()
        source.waitForClose()
        source.waitForReader()
    }

    @Test func aLostLinkEndsTheSourceWithAMessage() throws {
        let opener = Opener()
        let source = Self.source(opener)
        try source.start()
        let transport = try #require(opener.transports.first)
        transport.finish()
        source.waitForReader()
        source.waitForClose()
        #expect(source.lastError == "Scope port closed")
        #expect(!source.isRunning)
        #expect(transport.closeCount == 1)
        #expect(source.latestFrame(tuning: Self.tuning) == nil)
    }

    @Test func aPortThatCannotBeOpenedOrWrittenToThrowsAndLeavesNothingOpen() throws {
        let opener = Opener()
        opener.failure = ByteTransportError("Resource busy")
        let source = Self.source(opener)
        #expect(throws: IcomScopeError("Cannot open /dev/cu.fake-civ: Resource busy")) {
            try source.start()
        }
        #expect(!source.isRunning)

        // No port chosen: nothing is opened at all.
        let none = Opener()
        let unset = Self.source(none, port: "  ")
        #expect(throws: IcomScopeError("No CI-V port chosen for the scope (spectrum options)")) {
            try unset.start()
        }
        #expect(none.opens.isEmpty)
    }

    @Test func theSourceCanBeStartedAgainAfterItStopped() throws {
        let opener = Opener()
        let source = Self.source(opener)
        try source.start()
        source.stop()
        try source.start()
        #expect(opener.opens.count == 2)
        let second = try #require(opener.transports.last)
        second.feed(Self.flatten(IcomScopeFrames.line(center: 14_100_000, halfSpan: 7_000, amplitudes: Self.wave,
                                                       frames: 3)))
        #expect(second.waitUntilDrained())
        // The serial restarts with the new connection.
        #expect(source.latestFrame(tuning: Self.tuning)?.serial == 1)
        #expect(opener.transports[0].closeCount == 1)
        source.stop()
        source.waitForClose()
        source.waitForReader()
    }

    @Test func theRegistryOffersTheScopeAndLeavesItsBuildingToTheModel() throws {
        let descriptor = try #require(SpectrumSourceRegistry.standard.descriptor(for: .icomScope))
        #expect(descriptor.carriesBand)
        #expect(descriptor.make == nil)
        #expect(SpectrumSourceRegistry.standard.resolve(.icomScope) == .icomScope)
    }

    // MARK: - the options

    @Test func theLinkOptionsReadWithDefaultsAndGuards() {
        var setup = SpectrumSetup()
        #expect(setup.civConfig == IcomScopeConfig(portPath: "", baud: 115_200, rigAddress: 0x94))
        setup.set(.civPort, " /dev/cu.usbserial-1 ")
        setup.set(.civBaud, "19200")
        setup.set(.civAddress, "0x98")
        #expect(setup.civConfig == IcomScopeConfig(portPath: "/dev/cu.usbserial-1", baud: 19_200, rigAddress: 0x98))
        // Defaults are not stored; nonsense falls back or is limited.
        setup.set(.civBaud, "115200")
        #expect(setup.values["civBaud"] == nil)
        setup.set(.civBaud, "5")
        #expect(setup.civConfig.baud == 1_200)
        setup.set(.civAddress, "zz")
        #expect(setup.civConfig.rigAddress == 0x94)
        #expect(SpectrumSetup.parseCivAddress("8E") == 0x8E)
        #expect(SpectrumSetup.parseCivAddress("8eh") == 0x8E)
        #expect(SpectrumSetup.parseCivAddress("00") == nil)
        #expect(SpectrumSetup.parseCivAddress("E0") == nil)
        #expect(SpectrumSetup.parseCivAddress("123") == nil)
        #expect(SpectrumSetup.parseCivAddress("") == nil)
    }
}
