import Domain
import Foundation
import Persistence
import Testing
@testable import Ingestion

@Suite struct PageIngestionTests {
    static let pageURL = "https://example.com/news"
    static let html = """
    <html><body><ul class="news">
    <li class="story"><a href="/a">Alpha launches a thing</a><time datetime="2026-11-29T10:00:00Z"></time></li>
    <li class="story"><a href="/b">Beta ships an update</a></li>
    </ul></body></html>
    """

    private func setUp(robots: (Int, String) = (404, ""), page: (Int, String) = (200, html)) async throws
        -> (IngestionService, GRDBArticleRepository, StubPageFetcher, Int64) {
        let database = try AppDatabase()
        let sources = GRDBSourceRepository(database: database)
        let articles = GRDBArticleRepository(database: database)
        let rules = GRDBPageRuleRepository(database: database)
        let fetcher = StubPageFetcher(["https://example.com/robots.txt": robots, Self.pageURL: page])
        let shape = try PageDocument(html: Self.html, url: URL(string: Self.pageURL)!).shapeHash()
        let id = try #require(try await rules.addPageSource(
            SourceDefinition(kind: .page, name: "Example", url: Self.pageURL, tier: .reporting),
            rule: PageRule(item: "li.story"), shapeHash: shape, at: testNow))
        let service = IngestionService(sources: sources, articles: articles, http: FakeHTTPClient(), pageRules: rules,
                                       pageFetcher: fetcher, now: { testNow })
        return (service, articles, fetcher, id)
    }

    @Test func storesItemsReadByTheRule() async throws {
        let (service, articles, _, _) = try await setUp()
        let report = try await service.refreshAll()
        #expect(report.failures == 0)
        #expect(report.newArticles == 2)
        let titles = try await articles.latestStories(limit: 10, matching: nil).map(\.title)
        #expect(Set(titles) == ["Alpha launches a thing", "Beta ships an update"])
    }

    @Test func robotsRefusalIsAFailureNotAFetch() async throws {
        let (service, _, fetcher, _) = try await setUp(robots: (200, "User-agent: CraftPeep\nDisallow: /news"))
        let report = try await service.refreshAll()
        #expect(report.failures == 1)
        #expect(!fetcher.requests.contains(Self.pageURL))
    }

    @Test func aSecondRefreshWithinFifteenMinutesDoesNotFetch() async throws {
        let (service, _, fetcher, _) = try await setUp()
        _ = try await service.refreshAll()
        let second = try await service.refreshAll()
        #expect(second.failures == 1)
        #expect(fetcher.requests.filter { $0 == Self.pageURL }.count == 1)
    }

    @Test func aChangedLayoutSaysSo() async throws {
        let (service, _, _, _) = try await setUp(page: (200, "<html><body><div class=\"new\"><p>Redesigned</p></div></body></html>"))
        let outcome = try #require(try await service.refreshAll().outcomes.first)
        guard case .failed(let message) = outcome.status else { Issue.record("expected a failure"); return }
        #expect(message.contains("layout has changed"))
    }

    @Test func pageErrorsAreReported() async throws {
        let (service, _, _, _) = try await setUp(page: (503, ""))
        let outcome = try #require(try await service.refreshAll().outcomes.first)
        #expect(outcome.httpStatus == 503)
    }

    @Test func setupItemsAreStoredWithoutAnotherRequest() async throws {
        let database = try AppDatabase()
        let sources = GRDBSourceRepository(database: database)
        let articles = GRDBArticleRepository(database: database)
        let rules = GRDBPageRuleRepository(database: database)
        let fetcher = StubPageFetcher([:])
        let id = try #require(try await rules.addPageSource(
            SourceDefinition(kind: .page, name: "Example", url: Self.pageURL, tier: .unverified), rule: PageRule(item: "li"), shapeHash: "h", at: testNow))
        let source = try #require(try await sources.allSources().first { $0.id == id })
        let service = IngestionService(sources: sources, articles: articles, http: FakeHTTPClient(), pageRules: rules, pageFetcher: fetcher, now: { testNow })
        let items = try PageDocument(html: Self.html, url: URL(string: Self.pageURL)!).items(using: PageRule(item: "li.story"))
        let outcome = try await service.store(items, for: source, bytes: 100)
        #expect(outcome.itemsNew == 2)
        #expect(fetcher.requests.isEmpty)
        #expect(try await sources.allSources().first { $0.id == id }?.lastFetchAt != nil)
    }
}
