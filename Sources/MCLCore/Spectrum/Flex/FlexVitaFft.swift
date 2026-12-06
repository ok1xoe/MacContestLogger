import Foundation

/// One panadapter FFT datagram of the radio's VITA-49 stream (UDP, big-endian): the header word (packet type,
/// class-id, trailer and timestamp flags, size in words), the stream id, the class id (OUI, information class,
/// packet class `0x8003` for panadapter FFT data), the integer and fractional timestamps when the header says so, a
/// 12-byte FFT header (`start_bin` u16, `num_bins` u16, `bin_size` u16 in bytes, `total_bins_in_frame` u16,
/// `frame_index` u32), the bins (u16 each) and a trailer word when the header says so. A line of the display is
/// often split over several datagrams (`start_bin` and `num_bins` place each part in the `total_bins_in_frame`).
public struct FlexFftPacket: Equatable, Sendable {

    /// The packet class code of panadapter FFT data.
    public static let fftClassCode: UInt16 = 0x8003

    public let streamId: UInt32
    public let startBin: Int
    public let totalBins: Int
    public let frameIndex: UInt32
    public let bins: [UInt16]

    public init(streamId: UInt32, startBin: Int, totalBins: Int, frameIndex: UInt32, bins: [UInt16]) {
        self.streamId = streamId
        self.startBin = startBin
        self.totalBins = totalBins
        self.frameIndex = frameIndex
        self.bins = bins
    }

    /// The packet in a datagram, `nil` for anything that is not a well-formed panadapter FFT packet (another stream,
    /// a short or inconsistent datagram, a bin size other than two bytes).
    public static func decode(_ data: [UInt8]) -> FlexFftPacket? {
        guard data.count >= 8 else { return nil }
        func u16(_ at: Int) -> Int { Int(data[at]) << 8 | Int(data[at + 1]) }
        func u32(_ at: Int) -> UInt32 {
            UInt32(data[at]) << 24 | UInt32(data[at + 1]) << 16 | UInt32(data[at + 2]) << 8 | UInt32(data[at + 3])
        }
        let packetType: Int = Int(data[0] >> 4)
        let hasClassId: Bool = data[0] & 0x08 != 0
        let hasTrailer: Bool = data[0] & 0x04 != 0
        let integerTimestamp: Bool = (data[1] >> 6) & 0x3 != 0
        let fractionalTimestamp: Bool = (data[1] >> 4) & 0x3 != 0
        let words: Int = u16(2)
        // Only the types with a stream id carry streams (1 IF data, 3 extension data).
        guard packetType == 1 || packetType == 3, hasClassId, words * 4 <= data.count else { return nil }
        let streamId: UInt32 = u32(4)
        var index = 8
        guard data.count >= index + 8 else { return nil }
        let classCode: UInt16 = UInt16(truncatingIfNeeded: u16(index + 6))
        guard classCode == fftClassCode else { return nil }
        index += 8
        if integerTimestamp { index += 4 }
        if fractionalTimestamp { index += 8 }
        guard data.count >= index + 12 else { return nil }
        let startBin: Int = u16(index)
        let numBins: Int = u16(index + 2)
        let binSize: Int = u16(index + 4)
        let totalBins: Int = u16(index + 6)
        let frameIndex: UInt32 = u32(index + 8)
        index += 12
        let trailerBytes: Int = hasTrailer ? 4 : 0
        guard binSize == 2, totalBins > 0, numBins > 0, startBin + numBins <= totalBins,
              data.count >= index + numBins * 2 + trailerBytes else { return nil }
        var bins: [UInt16] = []
        bins.reserveCapacity(numBins)
        for i in 0..<numBins {
            bins.append(UInt16(truncatingIfNeeded: u16(index + i * 2)))
        }
        return FlexFftPacket(streamId: streamId, startBin: startBin, totalBins: totalBins, frameIndex: frameIndex,
                             bins: bins)
    }

    /// A datagram for tests and the stand-in radio: the inverse of `decode` (no timestamps, no trailer).
    public func encoded() -> [UInt8] {
        let words: Int = 7 + (bins.count * 2 + 3) / 4
        var out: [UInt8] = []
        func put16(_ value: Int) {
            out.append(UInt8((value >> 8) & 0xFF))
            out.append(UInt8(value & 0xFF))
        }
        func put32(_ value: UInt32) {
            out.append(UInt8(value >> 24))
            out.append(UInt8((value >> 16) & 0xFF))
            out.append(UInt8((value >> 8) & 0xFF))
            out.append(UInt8(value & 0xFF))
        }
        out.append(0x38)  // extension data with a stream id, class id present
        out.append(0x00)
        put16(words)
        put32(streamId)
        put32(0x0000_1C2D)
        put16(0x534C)
        put16(Int(Self.fftClassCode))
        put16(startBin)
        put16(bins.count)
        put16(2)
        put16(totalBins)
        put32(frameIndex)
        for bin in bins {
            put16(Int(bin))
        }
        while out.count % 4 != 0 {
            out.append(0)
        }
        return out
    }
}

/// Puts the parts of one line back together. A line is complete when every one of its `total_bins_in_frame` bins has
/// arrived; a part of a newer line while the previous one is incomplete drops the old one (a lost datagram), and a
/// part of an older line is ignored.
public struct FlexFrameAssembler: Sendable {

    private var current: UInt32?
    private var finished = false
    private var levels: [UInt16] = []
    private var filled: [Bool] = []
    private var filledCount = 0

    /// Lines lost so far: skipped by the radio's counter or abandoned half-way.
    public private(set) var lostFrames = 0
    /// Lines completed so far.
    public private(set) var completedFrames = 0

    public init() {}

    /// Takes a part; returns the whole line when it was the last missing one.
    public mutating func add(_ packet: FlexFftPacket) -> [UInt16]? {
        if let current {
            let distance: Int32 = Int32(bitPattern: packet.frameIndex &- current)
            if distance < 0 { return nil }
            if distance > 0 {
                if !finished { lostFrames += 1 }
                lostFrames += Int(distance) - 1
                begin(packet)
            } else if finished {
                return nil
            } else if packet.totalBins != levels.count {
                // The line changed size under the same counter: start over with this part.
                begin(packet)
            }
        } else {
            begin(packet)
        }
        for (offset, bin) in packet.bins.enumerated() {
            let at: Int = packet.startBin + offset
            guard at < levels.count, !filled[at] else { continue }
            levels[at] = bin
            filled[at] = true
            filledCount += 1
        }
        guard filledCount == levels.count else { return nil }
        finished = true
        completedFrames += 1
        return levels
    }

    private mutating func begin(_ packet: FlexFftPacket) {
        current = packet.frameIndex
        finished = false
        levels = [UInt16](repeating: 0, count: packet.totalBins)
        filled = [Bool](repeating: false, count: packet.totalBins)
        filledCount = 0
    }
}
