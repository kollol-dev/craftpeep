import Foundation

/// What a page fetch came back with. Statuses are returned, not thrown, because robots.txt reads them.
public struct PageResponse: Sendable, Equatable {
    public var status: Int
    public var data: Data
    /// Where the body actually came from, after any redirects.
    public var url: URL

    public init(status: Int, data: Data, url: URL) {
        self.status = status
        self.data = data
        self.url = url
    }

    /// The body as text: UTF-8, or Latin-1 when it is not valid UTF-8 (Latin-1 always decodes).
    public var text: String {
        String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
    }
}

/// The one way page sources touch the network, so tests can replace it.
public protocol PageFetching: Sendable {
    func fetch(_ url: URL, accept: String, maxBytes: Int) async throws -> PageResponse
}

/// Page fetches go through their own session: https only, no cookies or cache, at most three redirects and
/// only within the same site, and every host (including each redirect's) checked so it never resolves to
/// this Mac or its local network.
public struct PageFetcher: PageFetching {
    public static let userAgent = "CraftPeep"
    public static let maximumBytes = 2 * 1024 * 1024
    public static let maximumRedirects = 3

    private let session: URLSession

    public init(timeout: TimeInterval = 20) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpAdditionalHeaders = ["User-Agent": Self.userAgent]
        session = URLSession(configuration: configuration)
    }

    public func fetch(_ url: URL, accept: String, maxBytes: Int) async throws -> PageResponse {
        let limit = min(maxBytes, Self.maximumBytes)
        guard url.scheme?.lowercased() == "https" else { throw IngestionError.insecureURL(url.absoluteString) }
        do {
            try PageAddress.checkResolved(url)
        } catch {
            throw IngestionError.network(error.description)
        }
        let redirects = PageRedirectGuard(origin: url)
        var request = URLRequest(url: url)
        request.setValue(accept, forHTTPHeaderField: "Accept")
        do {
            let (bytes, response) = try await session.bytes(for: request, delegate: redirects)
            if let refusal = redirects.refusal { throw IngestionError.network(refusal) }
            guard let http = response as? HTTPURLResponse else { throw IngestionError.network("Not an HTTP response") }
            if http.expectedContentLength > Int64(limit) { throw IngestionError.tooLarge(limitBytes: limit) }
            var data = Data()
            for try await byte in bytes {
                data.append(byte)
                if data.count > limit { throw IngestionError.tooLarge(limitBytes: limit) }
            }
            return PageResponse(status: http.statusCode, data: data, url: http.url ?? url)
        } catch let error as IngestionError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if let refusal = redirects.refusal { throw IngestionError.network(refusal) }
            throw IngestionError.network(error.localizedDescription)
        }
    }
}

/// Follows a redirect only when it stays on https, on the same site, within the count, and off local hosts.
final class PageRedirectGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let origin: URL
    private let lock = NSLock()
    private var count = 0
    private var reason: String?

    init(origin: URL) {
        self.origin = origin
    }

    var refusal: String? { lock.withLock { reason } }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? {
        guard let target = request.url else { return refuse("The page redirected to an invalid address.") }
        let hops = lock.withLock { count += 1; return count }
        if let problem = Self.problem(from: origin, to: target, hops: hops) { return refuse(problem) }
        do {
            try PageAddress.checkResolved(target)
        } catch {
            return refuse(error.description)
        }
        return request
    }

    /// Why a redirect would be refused, or nil when it may be followed (before resolving the host).
    static func problem(from origin: URL, to target: URL, hops: Int) -> String? {
        if hops > PageFetcher.maximumRedirects { return "The page redirected too many times." }
        guard target.scheme?.lowercased() == "https" else { return "The page redirected to an insecure address." }
        guard let from = origin.host(), let to = target.host(), PageAddress.sameSite(from, to) else {
            return "The page redirected to another site (\(target.host() ?? "unknown"))."
        }
        return nil
    }

    private func refuse(_ message: String) -> URLRequest? {
        lock.withLock { if reason == nil { reason = message } }
        return nil
    }
}
