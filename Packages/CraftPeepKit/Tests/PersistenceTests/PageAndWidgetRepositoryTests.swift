import Domain
import Foundation
import Testing
@testable import Persistence

@Suite struct PageAndWidgetRepositoryTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func pageSourceAndRuleAreAddedTogether() async throws {
        let database = try AppDatabase()
        let pages = GRDBPageRuleRepository(database: database)
        let rule = PageRule(item: "article.post", title: "h2", link: nil, date: "time", excerpt: nil)
        let definition = SourceDefinition(kind: .rss, name: "Example News", url: "https://example.com/news", tier: .reporting, refreshSeconds: 60)
        let id = try #require(try await pages.addPageSource(definition, rule: rule, shapeHash: "abc", at: now))
        let source = try #require(try await GRDBSourceRepository(database: database).allSources().first { $0.id == id })
        #expect(source.kind == .page)
        #expect(source.refreshSeconds == GRDBPageRuleRepository.minimumRefreshSeconds)
        #expect(try await pages.rule(sourceID: id) == StoredPageRule(sourceID: id, rule: rule, shapeHash: "abc", createdAt: now))
        // The same address twice is refused, and leaves no stray rule.
        #expect(try await pages.addPageSource(definition, rule: rule, shapeHash: "x", at: now) == nil)

        let updated = PageRule(item: "li.story")
        try await pages.saveRule(updated, shapeHash: "def", sourceID: id, at: now.addingTimeInterval(10))
        #expect(try await pages.rule(sourceID: id)?.rule == updated)

        // Deleting the source deletes its rule.
        try await GRDBSourceRepository(database: database).delete(sourceID: id)
        #expect(try await pages.rule(sourceID: id) == nil)
    }

    @Test func userWidgetsRoundTripAndDeleteTheirPlacedCopies() async throws {
        let database = try AppDatabase()
        let widgets = GRDBUserWidgetRepository(database: database)
        let widget = UserWidget(id: "user.example", definition: "{\"id\":\"user.example\"}", createdAt: now, updatedAt: now)
        try await widgets.save(widget)
        var edited = widget
        edited.definition = "{\"id\":\"user.example\",\"v\":2}"
        edited.updatedAt = now.addingTimeInterval(60)
        try await widgets.save(edited)
        #expect(try await widgets.allUserWidgets() == [edited])

        let instances = GRDBWidgetInstanceRepository(database: database)
        try await instances.save(WidgetInstance(id: "i1", widgetID: "user.example", settings: [:], size: "small", x: 0, y: 0, createdAt: now))
        try await widgets.delete(userWidgetID: "user.example")
        #expect(try await widgets.allUserWidgets().isEmpty)
        #expect(try await instances.allInstances().isEmpty)
    }
}
