import Foundation

/// What the radio's command channel tells the session (called on the link's own thread).
public struct FlexLinkEvents: Sendable {
    /// The TCP connection is up.
    public let opened: @Sendable () -> Void
    /// One line of text arrived (without its terminator).
    public let line: @Sendable (String) -> Void
    /// The connection ended or could not be made: the reason, `nil` for a plain end of stream.
    public let closed: @Sendable (String?) -> Void

    public init(opened: @escaping @Sendable () -> Void, line: @escaping @Sendable (String) -> Void,
                closed: @escaping @Sendable (String?) -> Void) {
        self.opened = opened
        self.line = line
        self.closed = closed
    }
}

/// The TCP command channel to the radio, as a port: the source never opens a socket itself. `open` returns at once
/// and reports through `events` (a connection that takes long must not stop the window); `send` is safe from any
/// thread.
public protocol FlexCommandLink: AnyObject, Sendable {
    func open(host: String, port: Int, events: FlexLinkEvents)
    func send(_ text: String) throws
    func close()
}

/// The UDP side: the socket the radio's streams are sent to.
public protocol FlexDataLink: AnyObject, Sendable {
    /// Binds a socket (`port` 0 = any free one) and starts delivering datagrams; returns the bound port.
    func open(port: Int, onDatagram: @escaping @Sendable ([UInt8]) -> Void) throws -> Int
    func close()
}

/// The two links of a radio session. The app passes the live sockets (or the inert ones under
/// `MCL_INERT_NETWORK`); tests pass a stand-in, or live sockets on `127.0.0.1` against a stand-in server.
public struct FlexTransport: Sendable {
    public var makeCommandLink: @Sendable () -> any FlexCommandLink
    public var makeDataLink: @Sendable () -> any FlexDataLink

    public init(makeCommandLink: @escaping @Sendable () -> any FlexCommandLink,
                makeDataLink: @escaping @Sendable () -> any FlexDataLink) {
        self.makeCommandLink = makeCommandLink
        self.makeDataLink = makeDataLink
    }

    /// Nothing opens: the data link refuses, so the source reports that the network is off.
    public static let inert = FlexTransport(makeCommandLink: { InertFlexCommandLink() },
                                            makeDataLink: { InertFlexDataLink() })

    /// Real sockets. `bindHost` is where the UDP socket listens (the radio must reach it: all addresses).
    public static func live(bindHost: String = "0.0.0.0") -> FlexTransport {
        FlexTransport(makeCommandLink: { LiveFlexCommandLink() }, makeDataLink: { LiveFlexDataLink(bindHost: bindHost) })
    }
}

final class InertFlexCommandLink: FlexCommandLink {
    func open(host: String, port: Int, events: FlexLinkEvents) {}
    func send(_ text: String) throws {}
    func close() {}
}

final class InertFlexDataLink: FlexDataLink {
    func open(port: Int, onDatagram: @escaping @Sendable ([UInt8]) -> Void) throws -> Int {
        throw FlexProblem.networkDisabled
    }
    func close() {}
}

/// The command channel over a TCP socket: connects and reads lines on a thread of its own.
public final class LiveFlexCommandLink: FlexCommandLink, @unchecked Sendable {

    public static let connectTimeoutMs = 5_000

    private let lock = NSLock()
    private var socket: LineSocket?
    private var closed = false

    public init() {}

    public func open(host: String, port: Int, events: FlexLinkEvents) {
        let thread = Thread { [self] in
            let made: LineSocket
            do {
                made = try LineSocket.connect(host: host, port: port, connectTimeoutMs: Self.connectTimeoutMs,
                                              readTimeoutMs: 0)
            } catch {
                events.closed(ErrorText.message(error))
                return
            }
            lock.lock()
            if closed {
                lock.unlock()
                made.close()
                return
            }
            socket = made
            lock.unlock()
            events.opened()
            while true {
                do {
                    guard let line = try made.readLine() else {
                        events.closed(nil)
                        return
                    }
                    events.line(line)
                } catch {
                    lock.lock()
                    let wasClosed: Bool = closed
                    lock.unlock()
                    if !wasClosed {
                        events.closed(FlexProblem.lostDetail(for: error))
                    }
                    return
                }
            }
        }
        thread.name = "flex-command"
        thread.start()
    }

    public func send(_ text: String) throws {
        lock.lock()
        let current: LineSocket? = socket
        lock.unlock()
        guard let current else { throw FlexProblem.lost(nil) }
        try current.writeAscii(text)
    }

    public func close() {
        lock.lock()
        closed = true
        let current: LineSocket? = socket
        socket = nil
        lock.unlock()
        current?.close()
    }
}

/// The UDP socket of the radio's streams, read on a thread of its own.
public final class LiveFlexDataLink: FlexDataLink, @unchecked Sendable {

    private let bindHost: String
    private let lock = NSLock()
    private var receiver: UdpReceiver?

    public init(bindHost: String = "0.0.0.0") {
        self.bindHost = bindHost
    }

    public func open(port: Int, onDatagram: @escaping @Sendable ([UInt8]) -> Void) throws -> Int {
        let made: UdpReceiver = try UdpReceiver.unicast(host: bindHost, port: port)
        lock.lock()
        receiver = made
        lock.unlock()
        made.start(name: "flex-data", onDatagram: { bytes, _ in onDatagram(bytes) }, onError: { _ in })
        return made.boundPort
    }

    public func close() {
        lock.lock()
        let current: UdpReceiver? = receiver
        receiver = nil
        lock.unlock()
        current?.close()
    }
}
