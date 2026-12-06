import Foundation

/// What one wait for bytes ended with.
public enum SpyServerRead: Equatable, Sendable {
    case data([UInt8])
    /// Nothing arrived within the read timeout; the connection is still open.
    case timeout
    /// The server closed the connection (or this side did).
    case closed
}

/// The TCP connection to a SpyServer as the source uses it. The calls block: they run on the source's own thread,
/// never on the main thread or in the shared Swift thread pool. `close` may be called from any thread and ends a
/// read in progress.
public protocol SpyServerConnection: AnyObject, Sendable {
    /// Waits for bytes (at most the connection's read timeout).
    func read() throws -> SpyServerRead
    /// Sends the bytes whole.
    func write(_ bytes: [UInt8]) throws
    func close()
}

/// Opens a connection to `host:port`; blocks while connecting.
public typealias SpyServerConnector = @Sendable (_ host: String, _ port: Int) throws -> any SpyServerConnection

/// The real TCP connection: a blocking socket with a read timeout of a second (the source counts the timeouts for
/// its silence limit).
public final class SpyServerTcpConnection: SpyServerConnection {

    public static let connectTimeoutMs = 5_000
    public static let readTimeoutMs = 1_000

    private let socket: LineSocket

    private init(socket: LineSocket) {
        self.socket = socket
    }

    public static let connector: SpyServerConnector = { host, port in
        try SpyServerTcpConnection(socket: LineSocket.connect(host: host, port: port,
                                                              connectTimeoutMs: connectTimeoutMs,
                                                              readTimeoutMs: readTimeoutMs))
    }

    public func read() throws -> SpyServerRead {
        do {
            guard let bytes = try socket.readBytes(max: 65_536) else { return .closed }
            return .data(bytes)
        } catch where error.kind == .readTimeout {
            return .timeout
        } catch where error.kind == .closed {
            return .closed
        }
    }

    public func write(_ bytes: [UInt8]) throws {
        try socket.write(bytes)
    }

    public func close() {
        socket.close()
    }
}
