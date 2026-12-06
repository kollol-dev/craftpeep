import Foundation

/// Politeness for page sources: robots.txt, read once a day per site, and at most one fetch of a site's
/// pages every fifteen minutes, however many page sources point at it.
public actor PageSite {
    public static let robotsLifetime: TimeInterval = 24 * 60 * 60
    public static let minimumInterval: TimeInterval = 15 * 60

    private let fetcher: PageFetching
    private var robots: [String: (rules: RobotsTxt, fetched: Date)] = [:]
    private var lastFetch: [String: Date] = [:]

    public init(fetcher: PageFetching) {
        self.fetcher = fetcher
    }

    public enum Refusal: Error, Equatable, Sendable, CustomStringConvertible {
        case robots(String)
        case tooSoon(until: Date)

        public var description: String {
            switch self {
            case .robots(let host): "\(host) asks automated readers not to fetch this page (robots.txt)."
            case .tooSoon: "This site was read in the last 15 minutes; CraftPeep waits before reading it again."
            }
        }
    }

    /// Checks robots.txt and the per-site interval, and records the fetch when both allow it.
    public func admit(_ url: URL, now: Date, ignoringInterval: Bool = false) async throws {
        let host = Self.siteKey(url)
        if !ignoringInterval, let until = Self.blockedUntil(last: lastFetch[host], now: now) {
            throw Refusal.tooSoon(until: until)
        }
        let rules = try await robotsTxt(for: url, now: now)
        let path = url.path(percentEncoded: true).isEmpty ? "/" : url.path(percentEncoded: true)
        let target = url.query(percentEncoded: true).map { path + "?" + $0 } ?? path
        guard rules.allows(target, agent: PageFetcher.userAgent) else { throw Refusal.robots(url.host() ?? host) }
        lastFetch[host] = now
    }

    /// When a site last read at `last` may be read again, or nil if it may be read now.
    public static func blockedUntil(last: Date?, now: Date) -> Date? {
        guard let last else { return nil }
        let until = last.addingTimeInterval(minimumInterval)
        return until > now ? until : nil
    }

    static func siteKey(_ url: URL) -> String {
        let host = url.host()?.lowercased() ?? ""
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    private func robotsTxt(for url: URL, now: Date) async throws -> RobotsTxt {
        let host = url.host()?.lowercased() ?? ""
        if let cached = robots[host], now.timeIntervalSince(cached.fetched) < Self.robotsLifetime { return cached.rules }
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.port = url.port
        components.path = "/robots.txt"
        guard let address = components.url else { return .disallowAll }
        let rules: RobotsTxt
        do {
            let response = try await fetcher.fetch(address, accept: "text/plain", maxBytes: RobotsTxt.maximumBytes)
            rules = Self.rules(status: response.status, body: response.text)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            rules = .disallowAll
        }
        robots[host] = (rules, now)
        return rules
    }

    /// RFC 9309: a 2xx is parsed; 4xx means there are no rules; anything else, or no answer, means stay out.
    public static func rules(status: Int, body: String) -> RobotsTxt {
        switch status {
        case 200..<300: RobotsTxt(parsing: body)
        case 400..<500: .allowAll
        default: .disallowAll
        }
    }
}
