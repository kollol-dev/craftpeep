import Foundation

/// A site's robots.txt, read as RFC 9309 describes: the group for the most specific matching user agent
/// (or `*`), and the longest matching rule wins, with allow winning a tie. `*` and a trailing `$` work in
/// paths.
public struct RobotsTxt: Sendable, Equatable {
    struct Rule: Sendable, Equatable {
        let allow: Bool
        let pattern: String
    }

    private let groups: [(agents: [String], rules: [Rule])]

    public static func == (lhs: RobotsTxt, rhs: RobotsTxt) -> Bool {
        lhs.groups.map(\.agents) == rhs.groups.map(\.agents) && lhs.groups.map(\.rules) == rhs.groups.map(\.rules)
    }

    /// Nothing is disallowed: what a 4xx answer means.
    public static let allowAll = RobotsTxt(groups: [])
    /// Everything is disallowed: what a 5xx or no answer means.
    public static let disallowAll = RobotsTxt(groups: [(agents: ["*"], rules: [Rule(allow: false, pattern: "/")])])

    private init(groups: [(agents: [String], rules: [Rule])]) {
        self.groups = groups
    }

    /// RFC 9309 asks parsers to read at least 500 KiB; anything past that is ignored.
    public static let maximumBytes = 500 * 1024

    public init(parsing text: String) {
        var groups: [(agents: [String], rules: [Rule])] = []
        var agents: [String] = []
        var rules: [Rule] = []
        var lastWasAgent = false
        for rawLine in text.prefix(Self.maximumBytes).split(whereSeparator: \.isNewline) {
            let line = rawLine.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            switch key {
            case "user-agent":
                if !lastWasAgent, !agents.isEmpty {
                    groups.append((agents, rules))
                    agents = []
                    rules = []
                }
                agents.append(value.lowercased())
                lastWasAgent = true
            case "allow", "disallow":
                lastWasAgent = false
                guard !agents.isEmpty else { continue }
                // An empty Disallow allows everything; an empty Allow says nothing.
                guard !value.isEmpty else { continue }
                rules.append(Rule(allow: key == "allow", pattern: value))
            default:
                lastWasAgent = false
            }
        }
        if !agents.isEmpty { groups.append((agents, rules)) }
        self.groups = groups
    }

    /// Whether `agent` may fetch `path` (the path and query of the address).
    public func allows(_ path: String, agent: String) -> Bool {
        let agent = agent.lowercased()
        let named = groups.filter { $0.agents.contains { $0 != "*" && agent.hasPrefix($0) } }
        let chosen = named.isEmpty ? groups.filter { $0.agents.contains("*") } : named
        let rules = chosen.flatMap(\.rules)
        let path = path.isEmpty ? "/" : path
        var best: Rule?
        for rule in rules where Self.matches(rule.pattern, path) {
            guard let current = best else { best = rule; continue }
            if rule.pattern.count > current.pattern.count || (rule.pattern.count == current.pattern.count && rule.allow) {
                best = rule
            }
        }
        return best?.allow ?? true
    }

    /// Path matching with `*` for any run of characters and `$` for the end.
    static func matches(_ pattern: String, _ path: String) -> Bool {
        var pattern = Substring(pattern)
        let anchored = pattern.hasSuffix("$")
        if anchored { pattern = pattern.dropLast() }
        let pieces = pattern.split(separator: "*", omittingEmptySubsequences: false)
        var rest = Substring(path)
        for (index, piece) in pieces.enumerated() {
            if index == 0 {
                guard rest.hasPrefix(piece) else { return false }
                rest = rest.dropFirst(piece.count)
            } else if let range = rest.range(of: piece) {
                rest = rest[range.upperBound...]
            } else {
                return false
            }
        }
        if anchored {
            // With a trailing "*" before "$", anything may follow; otherwise nothing may.
            return pieces.last?.isEmpty == true || rest.isEmpty
        }
        return true
    }
}
