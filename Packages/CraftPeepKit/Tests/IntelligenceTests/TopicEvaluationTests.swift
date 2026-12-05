import Domain
import Foundation
@testable import Intelligence
@testable import Persistence
import Testing

/// Prints the developing topics a real store would have shown on recent days. Runs only when
/// CRAFTPEEP_STORE names a copy of a database (never the live one: migrations run on it).
@Suite(.enabled(if: ProcessInfo.processInfo.environment["CRAFTPEEP_STORE"] != nil))
struct TopicEvaluationTests {
    @Test func printTopicsForRecentDays() async throws {
        let path = try #require(ProcessInfo.processInfo.environment["CRAFTPEEP_STORE"])
        let database = try AppDatabase(url: URL(fileURLWithPath: path))
        let clusters = GRDBClusterRepository(database: database)
        let latest = try await clusters.summaries(StoryFilter(since: Date().addingTimeInterval(-3 * 86_400)))
            .map(\.firstSeenAt).max() ?? Date()
        for daysBack in [0, 1, 2, 5, 10] {
            let at = latest.addingTimeInterval(-Double(daysBack) * 86_400)
            let stories = try await clusters.summaries(StoryFilter(since: at.addingTimeInterval(-15 * 86_400)))
                .map(TopicDetector.Story.init)
            let topics = TopicDetector().detect(stories, now: at)
            let line = topics.map { "\($0.label) [\($0.recentCount) stories, \($0.reporterCount) sources, x\(String(format: "%.1f", $0.surge))]" }
            print("TOPICS \(at.formatted(.iso8601.year().month().day())): \(line.isEmpty ? "none" : line.joined(separator: "; "))")
        }
    }
}
