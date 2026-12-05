import Domain
import Foundation
import Testing
@testable import Ingestion

/// Aggregator feeds such as Google News search name the real publisher in `<source>` and repeat it at the
/// end of every headline. Synthetic feed below; no real publisher's feed is copied.
@Suite struct AggregatorTests {
    private let feed = Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0"><channel><title>Search: orion</title>
          <item>
            <title>Northwind launches Orion 3 for developers - Daily Wire Service</title>
            <link>https://aggregator.example/articles/abc?oc=5</link>
            <pubDate>Tue, 10 Nov 2026 08:00:00 GMT</pubDate>
            <source url="https://dailywire.example">Daily Wire Service</source>
          </item>
          <item>
            <title>Q&amp;A - the hard parts of Orion 3</title>
            <link>https://aggregator.example/articles/def?oc=5</link>
            <source url="https://other.example">Other Times</source>
          </item>
          <item>
            <title>A plain feed item - with a dash</title>
            <link>https://example.com/plain</link>
          </item>
        </channel></rss>
        """.utf8)

    @Test func readsThePublisherAndTakesItOffTheHeadline() throws {
        let raw = try FeedParser.parse(feed)
        #expect(raw.map(\.publisher) == ["Daily Wire Service", "Other Times", nil])

        let articles = Normaliser.normalise(raw, source: makeSource(), now: testNow)
        #expect(articles.map(\.title) == [
            "Northwind launches Orion 3 for developers",
            "Q&A - the hard parts of Orion 3",        // the dash is not the publisher's, so it stays
            "A plain feed item - with a dash"
        ])
        #expect(articles.map(\.publisher) == ["Daily Wire Service", "Other Times", nil])
    }

    @Test func onlyAMatchingSuffixIsRemoved() {
        #expect(Normaliser.withoutPublisherSuffix("Orion ships | Wire", publisher: "wire") == "Orion ships")
        #expect(Normaliser.withoutPublisherSuffix("Orion ships – Wire", publisher: "Wire") == "Orion ships")
        #expect(Normaliser.withoutPublisherSuffix("Wire", publisher: "Wire") == "Wire")
        #expect(Normaliser.withoutPublisherSuffix("Orion ships - Wire", publisher: nil) == "Orion ships - Wire")
        #expect(Normaliser.withoutPublisherSuffix("Orion ships - Wired", publisher: "Wire") == "Orion ships - Wired")
    }
}
