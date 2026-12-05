import Domain
import Foundation

/// A subject suddenly appearing in many separate stories: "encryption" during an encryption scare.
///
/// Clustering joins reports of one event. A developing topic is the level above: many different events
/// and opinion pieces about one thing, none of them big alone. Without this, thirty two-source stories
/// about encryption never rank and never alert.
public struct DevelopingTopic: Sendable, Equatable, Identifiable {
    public var id: String { label }
    /// Display name in the capitalisation headlines use most: "Encryption", "Jensen Huang".
    public var label: String
    /// The stems that define the topic, for matching later headlines.
    public var terms: [String]
    /// Recent stories mentioning the topic, most covered first.
    public var clusterIDs: [Int64]
    /// Distinct sources or publishers across those stories.
    public var reporterCount: Int
    /// Stories in the recent window, and the usual number for a window that long.
    public var recentCount: Int
    public var usualCount: Double

    public init(label: String, terms: [String], clusterIDs: [Int64], reporterCount: Int, recentCount: Int, usualCount: Double) {
        self.label = label
        self.terms = terms
        self.clusterIDs = clusterIDs
        self.reporterCount = reporterCount
        self.recentCount = recentCount
        self.usualCount = usualCount
    }

    /// How many times its usual rate, plus one so a topic never seen before is not infinite.
    public var surge: Double { Double(recentCount) / (usualCount + 1) }
}

/// Finds developing topics by comparing how many stories mention each headline word recently against
/// the weeks before. Rules only. Tuned against the owner's store in December 2026, where it surfaced the
/// encryption scare on 4 December with 7 stories from 6 sources at five times the usual rate.
public struct TopicDetector: Sendable {
    public struct Story: Sendable {
        public var id: Int64
        public var headline: String
        public var firstSeenAt: Date
        /// Who reported it: source or publisher names.
        public var reporters: Set<String>
        /// For ordering a topic's stories.
        public var weight: Int

        public init(id: Int64, headline: String, firstSeenAt: Date, reporters: Set<String>, weight: Int = 1) {
            self.id = id
            self.headline = headline
            self.firstSeenAt = firstSeenAt
            self.reporters = reporters
            self.weight = weight
        }

        public init(_ summary: ClusterSummary) {
            self.init(
                id: summary.id, headline: summary.headline, firstSeenAt: summary.firstSeenAt,
                reporters: Set(summary.sourceNames), weight: summary.independentSourceCount
            )
        }
    }

    public var window: TimeInterval = 48 * 3600
    public var baseline: TimeInterval = 12 * 86_400
    public var minimumStories = 6
    public var minimumReporters = 6
    public var minimumSurge = 4.0
    /// Two terms are one topic when this share of the smaller term's stories mention both.
    public var mergeOverlap = 0.6
    public var limit = 5

    public init() {}

    /// Words that surge for reasons unrelated to any subject: dates, amounts, filler. Stemmed.
    static let ignoredStems: Set<String> = [
        "ai", "year", "day", "month", "first", "last", "next", "one", "two", "three", "million", "billion",
        "trillion", "percent", "people", "world", "big", "top", "best", "time", "way", "thing", "need",
        "want", "go", "come", "take", "know", "look", "see", "work", "help", "plan", "program", "programm",
        "deal", "news", "latest", "update", "live", "watch", "read", "january", "february", "march", "april",
        "june", "july", "august", "september", "october", "november", "december", "monday", "tuesday",
        "wednesday", "thursday", "friday", "saturday", "sunday", "tech", "technology", "company", "compan",
        "bring", "hit", "set", "add", "back", "open", "keep", "move", "find", "give", "call", "start", "end",
        "run", "turn", "let", "put", "face", "hand", "eye", "side", "part", "kind", "case",
        "request", "lead", "push", "join", "seek", "issue", "pay", "big", "next", "still", "again", "only", "even", "like", "many", "much"
    ]

    /// `stories` should cover the recent window and the baseline before it; anything older is ignored.
    public func detect(_ stories: [Story], now: Date) -> [DevelopingTopic] {
        let recentStart = now.addingTimeInterval(-window)
        let baselineStart = recentStart.addingTimeInterval(-baseline)

        var recent: [String: [Int]] = [:]         // stem -> indexes into stories
        var earlier: [String: Int] = [:]
        var surface: [String: [String: Int]] = [:]  // stem -> spelling -> count, recent headlines only
        var position: [String: [Int]] = [:]

        for (index, story) in stories.enumerated() where story.firstSeenAt >= baselineStart && story.firstSeenAt <= now {
            let isRecent = story.firstSeenAt >= recentStart
            var seen = Set<String>()
            for (offset, word) in TitleTokeniser.words(story.headline).enumerated() {
                guard let stem = Self.subjectStem(word), seen.insert(stem).inserted else { continue }
                if isRecent {
                    recent[stem, default: []].append(index)
                    surface[stem, default: [:]][word, default: 0] += 1
                    position[stem, default: []].append(offset)
                } else {
                    earlier[stem, default: 0] += 1
                }
            }
        }

        let windows = max(1, baseline / window)
        struct Candidate { let stem: String; let stories: Set<Int>; let reporters: Set<String>; let usual: Double }
        var candidates: [Candidate] = []
        for (stem, indexes) in recent where indexes.count >= minimumStories {
            let reporters = indexes.reduce(into: Set<String>()) { $0.formUnion(stories[$1].reporters) }
            let usual = Double(earlier[stem] ?? 0) / windows
            guard reporters.count >= minimumReporters,
                  Double(indexes.count) / (usual + 1) >= minimumSurge else { continue }
            candidates.append(Candidate(stem: stem, stories: Set(indexes), reporters: reporters, usual: usual))
        }
        candidates.sort {
            let a = Double($0.stories.count) / ($0.usual + 1), b = Double($1.stories.count) / ($1.usual + 1)
            return a != b ? a > b : $0.stem < $1.stem
        }

        // Terms that keep appearing together ("jensen", "huang") are one topic.
        var groups: [[Candidate]] = []
        for candidate in candidates {
            if let index = groups.firstIndex(where: { group in
                let lead = group[0]
                let shared = lead.stories.intersection(candidate.stories).count
                return Double(shared) >= mergeOverlap * Double(min(lead.stories.count, candidate.stories.count))
            }) {
                groups[index].append(candidate)
            } else {
                groups.append([candidate])
            }
        }

        return groups.prefix(limit).map { group in
            let lead = group[0]
            let members = group.reduce(into: Set<Int>()) { $0.formUnion($1.stories) }
            let reporters = group.reduce(into: Set<String>()) { $0.formUnion($1.reporters) }
            // Words in headline order, each in its most common spelling.
            let ordered = group.sorted { Self.mean(position[$0.stem]) < Self.mean(position[$1.stem]) }
            // At most the two strongest words, in headline order: "Jensen Huang", not "Jensen Huang Trump".
            let named = Set(group.prefix(2).map(\.stem))
            let label = ordered.filter { named.contains($0.stem) }
                .map { Self.display(surface[$0.stem] ?? [:], fallback: $0.stem) }.joined(separator: " ")
            let sortedStories = members.sorted {
                (stories[$0].weight, stories[$0].firstSeenAt) > (stories[$1].weight, stories[$1].firstSeenAt)
            }
            return DevelopingTopic(
                label: label,
                terms: ordered.map(\.stem),
                clusterIDs: sortedStories.map { stories[$0].id },
                reporterCount: reporters.count,
                recentCount: lead.stories.count,
                usualCount: lead.usual
            )
        }
    }

    /// The stem a headline word contributes, or nil for words that say nothing about the subject.
    static func subjectStem(_ word: String) -> String? {
        guard word.count >= 3, !word.allSatisfy(\.isNumber) else { return nil }
        let lower = word.lowercased()
        let stem = TitleTokeniser.stem(lower)
        if TitleTokeniser.stopStems.contains(stem) || TitleTokeniser.stopStems.contains(lower)
            || ignoredStems.contains(stem) || ignoredStems.contains(lower) {
            return nil
        }
        return stem
    }

    /// The commonest spelling, capitalised if every headline wrote it lower case.
    static func display(_ spellings: [String: Int], fallback: String) -> String {
        guard let best = spellings.max(by: { ($0.value, $1.key) < ($1.value, $0.key) })?.key else { return fallback }
        return best == best.lowercased() ? best.prefix(1).uppercased() + best.dropFirst() : best
    }

    private static func mean(_ values: [Int]?) -> Double {
        guard let values, !values.isEmpty else { return 0 }
        return Double(values.reduce(0, +)) / Double(values.count)
    }
}
