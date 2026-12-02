import Foundation

/// The answer of one conditional GET of the published calendar: the status, the body (empty for `304`) and the
/// `ETag` the server sent.
public struct CalendarResponse: Equatable, Sendable {
    public var status: Int
    public var data: Data
    public var etag: String?

    public init(status: Int, data: Data = Data(), etag: String? = nil) {
        self.status = status
        self.data = data
        self.etag = etag
    }
}

/// The network port of the contest calendar (`ContestCalendarModel`): one conditional GET. A transfer error is
/// thrown; the status is judged by the model. Tests pass a fake; `NetworkPorts.inert` has none.
public protocol CalendarTransport: Sendable {
    /// Downloads `url`, sending `If-None-Match: etag` when an ETag is given.
    func fetch(_ url: URL, ifNoneMatch etag: String?) async throws -> CalendarResponse
}

/// The calendar download over `URLSession`: an ephemeral session (no shared cookies or cache), 10 s of inactivity and
/// 30 s for the whole request (as the definition update), no redirect from https to http, and a body of at most
/// `maxBytes` (the calendar is a few hundred kilobytes).
public struct URLSessionCalendarTransport: CalendarTransport {
    /// The largest body accepted.
    public static let maxBytes = 4 * 1024 * 1024

    private let session: URLSession

    public init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 30
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration)
    }

    public func fetch(_ url: URL, ifNoneMatch etag: String?) async throws -> CalendarResponse {
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        if let etag, !etag.isEmpty {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }
        let (data, response) = try await session.data(for: request, delegate: SecureRedirects())
        let http: HTTPURLResponse? = response as? HTTPURLResponse
        guard data.count <= Self.maxBytes else {
            throw URLError(.dataLengthExceedsMaximum)
        }
        return CalendarResponse(status: http?.statusCode ?? 0, data: data,
                                etag: http?.value(forHTTPHeaderField: "ETag"))
    }

    /// Redirects are followed, never from https to http.
    private final class SecureRedirects: NSObject, URLSessionTaskDelegate, Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? {
            let from: String? = task.currentRequest?.url?.scheme?.lowercased()
            let to: String? = request.url?.scheme?.lowercased()
            return from == "https" && to == "http" ? nil : request
        }
    }
}
