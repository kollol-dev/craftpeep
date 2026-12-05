import Domain
import Foundation
import Testing
@testable import Ingestion

@Suite struct GoogleTrendsTests {
    @Test func keepsOnlyTechnologySearchesAndLinksEachToItsArticle() throws {
        let items = try GoogleTrendsAdapter().parse(fixture("google-trends.xml"), source: makeSource(kind: .googleTrends))
        #expect(items.map(\.title) == [
            "Search trend: rsa encryption (50K+ searches)",
            "Search trend: northwind outage (20K+ searches)"
        ])
        #expect(items.map(\.url) == ["https://wire.example/encryption", "https://wire.example/outage"])
        #expect(items[0].excerpt == "What the encryption rumours mean (Wire)")
        #expect(items[0].publishedAt != nil)
        #expect(items[0].externalID != items[1].externalID)
    }

    @Test func oneStrayWordIsNotEnough() {
        #expect(!GoogleTrendsAdapter.isTechnology(term: "rovers vs united", headlines: ["Rovers win", "Club app crashed"]))
        #expect(GoogleTrendsAdapter.isTechnology(term: "new iphone", headlines: []))
        #expect(!GoogleTrendsAdapter.matches("applesauce recipe"))       // whole words only
    }

    @Test func notAFeed() {
        #expect(throws: IngestionError.self) {
            try GoogleTrendsAdapter().parse(Data("<html></html>".utf8), source: makeSource(kind: .googleTrends))
        }
    }
}
