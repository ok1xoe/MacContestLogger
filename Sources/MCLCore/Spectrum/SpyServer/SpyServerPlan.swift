import Foundation

/// What a session asks of the server for a wanted centre and span: the FFT window (decimation and centre) and the
/// IQ stream the FFT mode needs but the display does not use. A pure function of the device information, the
/// synchronisation and the wish, so it is tested without a server.
public struct SpyServerPlan: Equatable, Sendable {
    /// The FFT decimation index: the window spans `maximumBandwidth / 2^fftDecimation`.
    public let fftDecimation: UInt32
    public let centerHz: UInt32
    /// The span of the FFT window in Hz.
    public let spanHz: Double
    public let iqFormat: UInt32
    public let iqDecimation: UInt32
    public let iqCenterHz: UInt32

    /// Servers older than build 1920 send no FFT while the IQ rate is below about 20 kS/s.
    static let minimumIqRate = 20_000.0
    static let newBuild = 1_920

    public init(fftDecimation: UInt32, centerHz: UInt32, spanHz: Double, iqFormat: UInt32, iqDecimation: UInt32,
                iqCenterHz: UInt32) {
        self.fftDecimation = fftDecimation
        self.centerHz = centerHz
        self.spanHz = spanHz
        self.iqFormat = iqFormat
        self.iqDecimation = iqDecimation
        self.iqCenterHz = iqCenterHz
    }

    /// `nil` when the device information cannot carry a spectrum (no bandwidth).
    public static func make(info: SpyServerProtocol.DeviceInfo, sync: SpyServerProtocol.ClientSync, serverBuild: Int,
                            wantedCenterHz: Double, wantedSpanHz: Double) -> SpyServerPlan? {
        let bandwidth = Double(info.maximumBandwidth)
        guard bandwidth > 0 else { return nil }
        // The narrowest FFT window that still covers the wanted span (the spans are the bandwidth halved).
        let stages: UInt32 = Swift.min(info.decimationStageCount, 24)
        var decimation: UInt32 = 0
        while decimation < stages, bandwidth / Double(UInt64(1) << UInt64(decimation + 1)) >= wantedSpanHz {
            decimation += 1
        }
        let span: Double = bandwidth / Double(UInt64(1) << UInt64(decimation))
        let center: UInt32 = fftCenter(wantedCenterHz, info: info, sync: sync, spanHz: span)
        let format: UInt32 = info.forcedIqFormat != 0 ? info.forcedIqFormat : SpyServerProtocol.formatUint8
        let iqDecimation: UInt32 = iqDecimation(info: info, serverBuild: serverBuild)
        let iqCenter: UInt32 = clamped(Double(center), low: sync.minimumIqCenterFrequency,
                                       high: sync.maximumIqCenterFrequency)
        return SpyServerPlan(fftDecimation: decimation, centerHz: center, spanHz: span, iqFormat: format,
                             iqDecimation: iqDecimation, iqCenterHz: iqCenter)
    }

    /// The FFT centre inside what the server honours: its bounds from the synchronisation (or the device's range
    /// less half the window when it sends none), and for a client that cannot control the device the part of the
    /// passband the window can slide in.
    static func fftCenter(_ wanted: Double, info: SpyServerProtocol.DeviceInfo, sync: SpyServerProtocol.ClientSync,
                          spanHz: Double) -> UInt32 {
        var low: Double
        var high: Double
        if sync.maximumFftCenterFrequency > 0, sync.minimumFftCenterFrequency <= sync.maximumFftCenterFrequency {
            low = Double(sync.minimumFftCenterFrequency)
            high = Double(sync.maximumFftCenterFrequency)
        } else {
            low = Double(info.minimumFrequency) + spanHz / 2
            high = info.maximumFrequency > 0 ? Double(info.maximumFrequency) - spanHz / 2 : Double(UInt32.max)
        }
        if !sync.canControl, sync.deviceCenterFrequency > 0 {
            let slide: Double = Swift.max(0, (Double(info.maximumBandwidth) - spanHz) / 2)
            low = Swift.max(low, Double(sync.deviceCenterFrequency) - slide)
            high = Swift.min(high, Double(sync.deviceCenterFrequency) + slide)
        }
        if low > high {
            // An empty range: the server's own centre is the only honest answer.
            return sync.fftCenterFrequency > 0 ? sync.fftCenterFrequency : sync.deviceCenterFrequency
        }
        return UInt32(Swift.max(low, Swift.min(high, wanted)).rounded())
    }

    /// The narrowest IQ the server allows (one stage under the last, as the last may be refused), but not below
    /// 20 kS/s on a server older than build 1920.
    static func iqDecimation(info: SpyServerProtocol.DeviceInfo, serverBuild: Int) -> UInt32 {
        var decimation: UInt32 = info.decimationStageCount > 0 ? info.decimationStageCount - 1 : 0
        if serverBuild < newBuild {
            while decimation > 0, Double(info.maximumSampleRate) / Double(UInt64(1) << UInt64(decimation))
                < minimumIqRate {
                decimation -= 1
            }
        }
        return Swift.max(decimation, info.minimumIqDecimation)
    }

    static func clamped(_ hz: Double, low: UInt32, high: UInt32) -> UInt32 {
        guard high > 0, low <= high else { return UInt32(Swift.max(0, hz.rounded())) }
        return UInt32(Swift.max(Double(low), Swift.min(Double(high), hz)).rounded())
    }

    /// The settings that start a stream, in the order a client sets them: the IQ it must carry, the FFT window, the
    /// dB window of the bytes, the mode, and streaming on. The device's gain is never touched.
    public func startCommands(pixels: Int) -> [[UInt8]] {
        typealias P = SpyServerProtocol
        return [
            P.setting(.iqFormat, iqFormat),
            P.setting(.iqDecimation, iqDecimation),
            P.setting(.fftFormat, P.formatUint8),
            P.setting(.fftDecimation, fftDecimation),
            P.setting(.fftFrequency, centerHz),
            P.setting(.fftDisplayPixels, UInt32(pixels)),
            P.setting(.fftDbOffset, UInt32(P.fftDbOffset)),
            P.setting(.fftDbRange, UInt32(P.fftDbRange)),
            P.setting(.iqFrequency, iqCenterHz),
            P.setting(.streamingMode, P.streamingModeFftIq),
            P.setting(.streamingEnabled, 1)
        ]
    }

    /// The settings that move a running stream to `next`: the window width when it changed, then the FFT centre
    /// and the IQ centre (in that order, as the device follows the FFT window).
    public func retuneCommands(to next: SpyServerPlan) -> [[UInt8]] {
        typealias P = SpyServerProtocol
        var commands: [[UInt8]] = []
        if next.fftDecimation != fftDecimation {
            commands.append(P.setting(.fftDecimation, next.fftDecimation))
        }
        commands.append(P.setting(.fftFrequency, next.centerHz))
        commands.append(P.setting(.iqFrequency, next.iqCenterHz))
        return commands
    }
}
