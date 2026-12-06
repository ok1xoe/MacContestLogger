import Foundation
import os
import Testing
@testable import MCLCore

/// The Flex source over its live links against a stand-in radio on 127.0.0.1 (temporary ports): the TCP command
/// channel, the UDP data socket and the whole session through real sockets. No real radio is involved; the tests wait
/// on signals, not on time.
@Suite struct FlexSpectrumLiveLinkTests {

    /// A stand-in radio: greets with the version and a handle, answers every command, gives the panadapter its stream
    /// id, and sends FFT datagrams to the UDP port the client registered once the panadapter is set up.
    final class StandInRadio: @unchecked Sendable {
        private let lock = NSLock()
        private var listenFd: Int32 = -1
        private var clientFd: Int32 = -1
        private var received: [String] = []
        private var udpPort = 0
        private var resetOnHangUp = false
        let port: Int
        let commandSeen = DispatchSemaphore(value: 0)
        let removed = DispatchSemaphore(value: 0)
        /// What to send as the data after the panadapter's setup (datagrams, in order).
        var datagrams: [[UInt8]] = []

        init() throws {
            let fd: Int32 = socket(AF_INET, SOCK_STREAM, 0)
            var yes: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
            var address = sockaddr_in()
            address.sin_family = sa_family_t(AF_INET)
            address.sin_addr.s_addr = inet_addr("127.0.0.1")
            address.sin_port = 0
            let bound: Int32 = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
            }
            guard bound == 0, listen(fd, 1) == 0 else { throw POSIXError(.EADDRINUSE) }
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            _ = withUnsafeMutablePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &length) }
            }
            port = Int(UInt16(bigEndian: address.sin_port))
            listenFd = fd
        }

        var commands: [String] {
            lock.lock()
            defer { lock.unlock() }
            return received
        }

        func serve() {
            let thread = Thread { [self] in
                let client: Int32 = accept(listenFd, nil, nil)
                guard client >= 0 else { return }
                lock.lock()
                clientFd = client
                lock.unlock()
                write("V1.0.0.0\nH6F4EC23D\n")
                var pending = ""
                var buffer = [UInt8](repeating: 0, count: 4_096)
                while true {
                    let count: Int = read(client, &buffer, buffer.count)
                    if count <= 0 {
                        lock.lock()
                        let reset = resetOnHangUp
                        lock.unlock()
                        if reset {
                            // Closing with a zero linger time sends an RST instead of a FIN.
                            var linger = linger(l_onoff: 1, l_linger: 0)
                            setsockopt(client, SOL_SOCKET, SO_LINGER, &linger, socklen_t(MemoryLayout<linger>.size))
                            Foundation.close(client)
                        }
                        return
                    }
                    pending += String(decoding: buffer[0..<count], as: UTF8.self)
                    while let end = pending.firstIndex(of: "\n") {
                        let line = String(pending[..<end])
                        pending = String(pending[pending.index(after: end)...])
                        handle(line)
                    }
                }
            }
            thread.start()
        }

        private func handle(_ line: String) {
            lock.lock()
            received.append(line)
            lock.unlock()
            let parts = line.dropFirst().split(separator: "|", maxSplits: 1)
            guard parts.count == 2, let seq = Int(parts[0]) else { return }
            let command = String(parts[1])
            if command.hasPrefix("client udpport ") {
                udpPort = Int(command.dropFirst("client udpport ".count)) ?? 0
            }
            if command.hasPrefix("display panafall create") {
                write("R\(seq)|0|0x40000000\n")
            } else {
                write("R\(seq)|0|\n")
            }
            if command.hasPrefix("display panafall set") {
                write("S6F4EC23D|display pan 0x40000000 center=14.100000 bandwidth=0.200000 min_dbm=-130 max_dbm=-50"
                    + " y_pixels=700\n")
                for datagram in datagrams {
                    try? UdpSender.send(datagram, host: "127.0.0.1", port: udpPort)
                }
            }
            if command.hasPrefix("display panafall remove") {
                removed.signal()
            }
            commandSeen.signal()
        }

        func write(_ text: String) {
            lock.lock()
            let fd = clientFd
            lock.unlock()
            let bytes = Array(text.utf8)
            _ = bytes.withUnsafeBufferPointer { Foundation.write(fd, $0.baseAddress, $0.count) }
        }

        func hangUp() {
            lock.lock()
            let fd = clientFd
            lock.unlock()
            if fd >= 0 { shutdown(fd, SHUT_RDWR) }
        }

        /// Ends the connection with a reset (RST) instead of a clean end of stream (FIN).
        func hangUpWithReset() {
            lock.lock()
            resetOnHangUp = true
            let fd = clientFd
            lock.unlock()
            if fd >= 0 { shutdown(fd, SHUT_RD) }
        }

        func close() {
            hangUp()
            Foundation.close(listenFd)
        }
    }

    static func wait(_ semaphore: DispatchSemaphore) -> Bool {
        // A safety net far above any real run, not a pause the test depends on.
        semaphore.wait(timeout: .now() + 120) == .success
    }

    @Test func aWholeSessionOverRealSocketsOnTheLoopback() throws {
        let radio = try StandInRadio()
        defer { radio.close() }
        radio.datagrams = [
            FlexFftPacket(streamId: 0x4000_0000, startBin: 2, totalBins: 4, frameIndex: 5, bins: [700, 350]).encoded(),
            FlexFftPacket(streamId: 0x4000_0000, startBin: 0, totalBins: 4, frameIndex: 5, bins: [0, 175]).encoded()
        ]
        radio.serve()
        let source = FlexSpectrumSource(transport: .live(bindHost: "127.0.0.1"))
        source.host = "127.0.0.1:\(radio.port)"
        let frames = DispatchSemaphore(value: 0)
        source.onFrame = { frames.signal() }
        try source.start()
        #expect(Self.wait(frames))
        let (frame, serial) = try #require(source.latestFrame(
            tuning: SpectrumTuning(dialHz: 14_100_000, rawMode: "CW", cwPitch: 600)))
        #expect(serial == 1)
        #expect(frame.levelsDb == [-50, -70, -130, -90])
        #expect(frame.startHz == 14_000_000)
        #expect(frame.stepHz == 50_000)
        let commands = radio.commands
        #expect(commands.count == 5)
        #expect(commands[0] == "C1|client gui")
        #expect(commands[1].hasPrefix("C2|client udpport "))
        #expect(commands[2] == "C3|sub pan all")
        #expect(commands[3].hasPrefix("C4|display panafall create "))
        #expect(commands[4].hasPrefix("C5|display panafall set 0x40000000 center=14.100000"))
        #expect(source.lastError == nil)
        source.stop()
        #expect(Self.wait(radio.removed))
        #expect(radio.commands.last == "C6|display panafall remove 0x40000000")
    }

    @Test func aRadioThatHangsUpIsALostConnection() throws {
        let radio = try StandInRadio()
        defer { radio.close() }
        radio.serve()
        let source = FlexSpectrumSource(transport: .live(bindHost: "127.0.0.1"))
        source.host = "127.0.0.1:\(radio.port)"
        let appeared = DispatchSemaphore(value: 0)
        source.onProblem = { appeared.signal() }
        try source.start()
        // The four set-up commands have been answered once the create is seen.
        for _ in 0..<4 { #expect(Self.wait(radio.commandSeen)) }
        radio.hangUp()
        #expect(Self.wait(appeared))
        #expect(source.problem == .lost(nil))
        source.stop()
    }

    @Test func aRadioThatResetsTheConnectionIsTheSameLostConnection() throws {
        let radio = try StandInRadio()
        defer { radio.close() }
        radio.serve()
        let source = FlexSpectrumSource(transport: .live(bindHost: "127.0.0.1"))
        source.host = "127.0.0.1:\(radio.port)"
        let appeared = DispatchSemaphore(value: 0)
        source.onProblem = { appeared.signal() }
        try source.start()
        for _ in 0..<4 { #expect(Self.wait(radio.commandSeen)) }
        radio.hangUpWithReset()
        #expect(Self.wait(appeared))
        #expect(source.problem == .lost(nil))
        source.stop()
    }

    @Test func aResetOrABrokenPipeCarriesNoLostDetail() {
        #expect(FlexProblem.lostDetail(for: JavaSocketError.readFailure(ECONNRESET)) == nil)
        #expect(FlexProblem.lostDetail(for: JavaSocketError.writeFailure(EPIPE)) == nil)
        #expect(FlexProblem.lostDetail(for: JavaSocketError.writeFailure(ECONNRESET)) == nil)
        #expect(FlexProblem.lostDetail(for: JavaSocketError.readFailure(EIO)) != nil)
    }

    @Test func aPortWithNobodyListeningIsAConnectError() throws {
        // Take a free port, close it again: nothing listens there.
        let probe = try StandInRadio()
        let port = probe.port
        probe.close()
        let source = FlexSpectrumSource(transport: .live(bindHost: "127.0.0.1"))
        source.host = "127.0.0.1:\(port)"
        let appeared = DispatchSemaphore(value: 0)
        source.onProblem = { appeared.signal() }
        try source.start()
        #expect(Self.wait(appeared))
        if case .connect = source.problem {} else { Issue.record("expected a connect error, got \(String(describing: source.problem))") }
        source.stop()
    }

    @Test func theDataLinkBindsAFreePortAndDeliversDatagrams() throws {
        let link = LiveFlexDataLink(bindHost: "127.0.0.1")
        let got = OSAllocatedUnfairLock<[UInt8]?>(initialState: nil)
        let arrived = DispatchSemaphore(value: 0)
        let port = try link.open(port: 0, onDatagram: { bytes in
            got.withLock { $0 = bytes }
            arrived.signal()
        })
        #expect(port > 0)
        try UdpSender.send([1, 2, 3], host: "127.0.0.1", port: port)
        #expect(Self.wait(arrived))
        #expect(got.withLock { $0 } == [1, 2, 3])
        link.close()
        link.close()
    }
}
