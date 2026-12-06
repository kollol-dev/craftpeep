import Foundation

/// Checks on the address of a page source: https only, no credentials, and never a host on this Mac or its
/// local network, including by a name that resolves there.
public enum PageAddress {
    public enum Problem: Error, Equatable, Sendable, CustomStringConvertible {
        case notAnAddress
        case notHTTPS
        case hasCredentials
        case localHost(String)
        case unresolvable(String)

        public var description: String {
            switch self {
            case .notAnAddress: "That is not a web address."
            case .notHTTPS: "Only https pages can be added."
            case .hasCredentials: "Addresses with a user name or password cannot be added."
            case .localHost(let host): "\(host) is on this Mac or its local network, which page sources cannot reach."
            case .unresolvable(let host): "\(host) could not be found."
            }
        }
    }

    /// Parses and checks an address the user typed, without touching the network.
    public static func check(_ text: String) throws(Problem) -> URL {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed.contains(":/") ? trimmed : "https://" + trimmed) else { throw .notAnAddress }
        guard url.scheme?.lowercased() == "https" else { throw .notHTTPS }
        guard let host = url.host(percentEncoded: false)?.lowercased(), !host.isEmpty else { throw .notAnAddress }
        guard url.user == nil, url.password == nil else { throw .hasCredentials }
        if isLocalName(host) || isPrivateLiteral(host) { throw .localHost(host) }
        return url
    }

    /// Names that only mean something on this Mac or its network.
    static func isLocalName(_ host: String) -> Bool {
        let host = host.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return host == "localhost" || host.hasSuffix(".localhost") || host.hasSuffix(".local")
            || host.hasSuffix(".internal") || host.hasSuffix(".home.arpa") || host.hasSuffix(".lan")
            || !host.contains(".") && !host.contains(":")
    }

    /// An IP address written out that is loopback, private, link-local, shared or unspecified.
    public static func isPrivateLiteral(_ host: String) -> Bool {
        let host = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        var v4 = in_addr()
        if inet_pton(AF_INET, host, &v4) == 1 {
            return isPrivate(v4: UInt32(bigEndian: v4.s_addr))
        }
        var v6 = in6_addr()
        if inet_pton(AF_INET6, host, &v6) == 1 {
            return isPrivate(v6: withUnsafeBytes(of: v6) { Array($0) })
        }
        return false
    }

    static func isPrivate(v4 address: UInt32) -> Bool {
        let a = address >> 24, b = (address >> 16) & 0xFF
        return a == 0 || a == 10 || a == 127 || a >= 224
            || (a == 169 && b == 254) || (a == 172 && (16...31).contains(b)) || (a == 192 && b == 168)
            || (a == 100 && (64...127).contains(b))
    }

    static func isPrivate(v6 bytes: [UInt8]) -> Bool {
        if bytes.allSatisfy({ $0 == 0 }) { return true }                                   // ::
        if bytes[0..<15].allSatisfy({ $0 == 0 }) && bytes[15] == 1 { return true }        // ::1
        if bytes[0] == 0xFE && (bytes[1] & 0xC0) == 0x80 { return true }                  // fe80::/10
        if (bytes[0] & 0xFE) == 0xFC { return true }                                      // fc00::/7
        if bytes[0] == 0xFF { return true }                                               // multicast
        if bytes[0..<10].allSatisfy({ $0 == 0 }) && bytes[10] == 0xFF && bytes[11] == 0xFF { // ::ffff:a.b.c.d
            let v4 = UInt32(bytes[12]) << 24 | UInt32(bytes[13]) << 16 | UInt32(bytes[14]) << 8 | UInt32(bytes[15])
            return isPrivate(v4: v4)
        }
        return false
    }

    /// Resolves the host and refuses it if any address it resolves to is local. Blocking; call off the main
    /// actor (ingestion always is).
    public static func checkResolved(_ url: URL) throws(Problem) {
        guard let host = url.host(percentEncoded: false)?.lowercased() else { throw .notAnAddress }
        if isPrivateLiteral(host) { throw .localHost(host) }
        var hints = addrinfo(ai_flags: 0, ai_family: AF_UNSPEC, ai_socktype: SOCK_STREAM, ai_protocol: 0,
                             ai_addrlen: 0, ai_canonname: nil, ai_addr: nil, ai_next: nil)
        var result: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &result) == 0, let first = result else { throw .unresolvable(host) }
        defer { freeaddrinfo(first) }
        var cursor: UnsafeMutablePointer<addrinfo>? = first
        while let entry = cursor {
            if let address = entry.pointee.ai_addr {
                switch Int32(address.pointee.sa_family) {
                case AF_INET:
                    let v4 = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
                    if isPrivate(v4: v4) { throw .localHost(host) }
                case AF_INET6:
                    let bytes = address.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { withUnsafeBytes(of: $0.pointee.sin6_addr) { Array($0) } }
                    if isPrivate(v6: bytes) { throw .localHost(host) }
                default: break
                }
            }
            cursor = entry.pointee.ai_next
        }
    }

    /// Whether two hosts are the same site for redirects: equal once a leading "www." is set aside.
    public static func sameSite(_ a: String, _ b: String) -> Bool {
        func base(_ host: String) -> String {
            let host = host.lowercased()
            return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        }
        return base(a) == base(b)
    }
}
