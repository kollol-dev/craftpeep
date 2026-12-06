import Domain
import Foundation
import GRDB
import Testing
@testable import Persistence

/// Upgrades from databases written by older builds. Each test stops the migrator at an old
/// version, writes rows the way that build did, then opens the file as the current app does.
@Suite struct MigrationTests {
    private let retrieved: Int64 = 1_794_310_000

    private func oldDatabase(upTo version: String, _ write: (Database) throws -> Void) throws -> (URL, URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("craftpeep-migration-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("craftpeep.sqlite")
        var configuration = Configuration()
        configuration.foreignKeysEnabled = true
        let pool = try DatabasePool(path: file.path, configuration: configuration)
        try AppDatabase.migrator.migrate(pool, upTo: version)
        try pool.write(write)
        try pool.close()
        return (directory, file)
    }

    @Test func aVersionOneDatabaseKeepsItsSourcesAndStories() async throws {
        let (directory, file) = try oldDatabase(upTo: "v1") { db in
            try db.execute(sql: """
                INSERT INTO source (id, kind, name, url, tier, refresh_secs, etag)
                VALUES (1, 'rss', 'Example', 'https://example.com/feed', 'reporting', 1800, '"abc"');
                """)
            try db.execute(sql: """
                INSERT INTO article (source_id, url, canonical_url, title, excerpt, published_at, retrieved_at, content_hash)
                VALUES (1, 'https://example.com/a', 'https://example.com/a', 'Persisted headline', 'Kept excerpt', ?, ?, 'a'),
                       (1, 'https://example.com/b', 'https://example.com/b', 'Scheduled post', NULL, ?, ?, 'b');
                """, arguments: [retrieved - 60, retrieved, retrieved + 86_400, retrieved])
        }
        defer { try? FileManager.default.removeItem(at: directory) }

        let database = try AppDatabase(url: file)
        let applied = try await database.writer.read { try AppDatabase.migrator.appliedIdentifiers($0) }
        #expect(applied == Set(AppDatabase.migrator.migrations))

        let sources = try await GRDBSourceRepository(database: database).allSources()
        #expect(sources.map(\.name) == ["Example"])
        #expect(sources.first?.folder == nil)

        let articles = GRDBArticleRepository(database: database)
        #expect(try await articles.articleCount() == 2)
        // The search index built by v1 still finds stories after every later migration.
        #expect(try await articles.latestStories(limit: 10, matching: "persisted").map(\.title) == ["Persisted headline"])

        let scheduled = try await database.writer.read { db -> (Int64?, String?, String?)? in
            guard let row = try Row.fetchOne(db, sql: "SELECT published_at, publisher, image_url FROM article WHERE canonical_url = 'https://example.com/b'") else { return nil }
            return (row["published_at"], row["publisher"], row["image_url"])
        }
        let (published, publisher, image) = try #require(scheduled)
        // v4 treats a publication date a day ahead as missing; later columns start empty.
        #expect(published == nil)
        #expect(publisher == nil)
        #expect(image == nil)
        // v13 drops validators once, so the next refresh reads each feed in full.
        let etag = try await database.writer.read { try String.fetchOne($0, sql: "SELECT etag FROM source") }
        #expect(etag == nil)
    }

    @Test func aVersionSevenWidgetKeepsItsSettingsAndPosition() async throws {
        let (directory, file) = try oldDatabase(upTo: "v7-widget-instances") { db in
            try db.execute(sql: """
                INSERT INTO widget_instance (id, widget_id, settings, size, x, y, created_at)
                VALUES ('w1', 'com.craftpeep.news-list', '{"subject":"ai"}', 'large', 120, 340.5, ?);
                """, arguments: [retrieved])
        }
        defer { try? FileManager.default.removeItem(at: directory) }

        let instances = try await GRDBWidgetInstanceRepository(database: AppDatabase(url: file)).allInstances()
        let widget = try #require(instances.first)
        #expect(instances.count == 1)
        #expect(widget.widgetID == "com.craftpeep.news-list")
        #expect(widget.settings["subject"] == .string("ai"))
        #expect(widget.size == "large")
        #expect(widget.x == 120 && widget.y == 340.5)
        #expect(widget.style == "automatic" && widget.tint == "blue")
        #expect(widget.displays == "one" && widget.placements.isEmpty)
        #expect(widget.layer == "desktop" && !widget.clickThrough)
    }

    @Test func aVersionFourteenWidgetKeepsEverythingAndStaysOnTheDesktop() async throws {
        let (directory, file) = try oldDatabase(upTo: "v14-widget-displays") { db in
            try db.execute(sql: """
                INSERT INTO widget_instance (id, widget_id, settings, size, x, y, created_at, style, tint, displays, placements)
                VALUES ('w1', 'com.craftpeep.app-usage', '{}', 'small', 40, 60, ?, 'tinted', 'orange', 'all', '{"A":[1,2]}');
                """, arguments: [retrieved])
        }
        defer { try? FileManager.default.removeItem(at: directory) }

        let widget = try #require(try await GRDBWidgetInstanceRepository(database: AppDatabase(url: file)).allInstances().first)
        #expect(widget.size == "small" && widget.x == 40 && widget.y == 60)
        #expect(widget.style == "tinted" && widget.tint == "orange")
        #expect(widget.displays == "all" && widget.placements == ["A": [1, 2]])
        #expect(widget.layer == "desktop" && !widget.clickThrough)
        #expect(widget.docked == nil)
    }

    @Test func aVersionFifteenWidgetKeepsItsLayerAndStartsUndocked() async throws {
        let (directory, file) = try oldDatabase(upTo: "v15-widget-layer") { db in
            try db.execute(sql: """
                INSERT INTO widget_instance (id, widget_id, settings, size, x, y, created_at, style, tint, displays, placements, layer, click_through)
                VALUES ('w1', 'com.craftpeep.news-list', '{"view":"ai"}', 'large', 10, 20, ?, 'glass', 'teal', 'one', '{}', 'top', 1);
                """, arguments: [retrieved])
        }
        defer { try? FileManager.default.removeItem(at: directory) }

        let widget = try #require(try await GRDBWidgetInstanceRepository(database: AppDatabase(url: file)).allInstances().first)
        #expect(widget.settings["view"] == .string("ai") && widget.size == "large")
        #expect(widget.x == 10 && widget.y == 20 && widget.style == "glass")
        #expect(widget.layer == "top" && widget.clickThrough)
        #expect(widget.docked == nil)
    }

    @Test func aVersionSixteenWidgetKeepsItsDockAndGetsTheUsualTextSize() async throws {
        let (directory, file) = try oldDatabase(upTo: "v16-widget-docked") { db in
            try db.execute(sql: """
                INSERT INTO widget_instance (id, widget_id, settings, size, x, y, created_at, style, tint, displays, placements, layer, click_through, docked)
                VALUES ('w1', 'com.craftpeep.top-story', '{}', 'small', 5, 6, ?, 'dark', 'pink', 'one', '{}', 'desktop', 0, 'left');
                """, arguments: [retrieved])
        }
        defer { try? FileManager.default.removeItem(at: directory) }

        let widget = try #require(try await GRDBWidgetInstanceRepository(database: AppDatabase(url: file)).allInstances().first)
        #expect(widget.size == "small" && widget.x == 5 && widget.y == 6 && widget.style == "dark")
        #expect(widget.docked == "left")
        #expect(widget.textSize == "default")
    }

    @Test func aVersionSeventeenWidgetKeepsItsTextSizeAndStaysOffTheMenuBarAndNotch() async throws {
        let (directory, file) = try oldDatabase(upTo: "v17-widget-text-size") { db in
            try db.execute(sql: """
                INSERT INTO widget_instance (id, widget_id, settings, size, x, y, created_at, style, tint, displays, placements, layer, click_through, docked, text_size)
                VALUES ('w1', 'com.craftpeep.app-usage', '{}', 'medium', 7, 8, ?, 'automatic', 'green', 'one', '{}', 'top', 0, NULL, 'large');
                """, arguments: [retrieved])
        }
        defer { try? FileManager.default.removeItem(at: directory) }

        let widget = try #require(try await GRDBWidgetInstanceRepository(database: AppDatabase(url: file)).allInstances().first)
        #expect(widget.x == 7 && widget.y == 8 && widget.tint == "green" && widget.layer == "top")
        #expect(widget.textSize == "large")
        #expect(!widget.inMenuBar && !widget.inNotch)
    }

    @Test func aVersionEighteenDatabaseGainsEmptyPageRuleAndUserWidgetTables() async throws {
        let (directory, file) = try oldDatabase(upTo: "v18-widget-menu-bar-notch") { db in
            try db.execute(sql: """
                INSERT INTO source (id, kind, name, url, tier, refresh_secs) VALUES (1, 'rss', 'Example', 'https://example.com/feed', 'reporting', 1800);
                INSERT INTO widget_instance (id, widget_id, settings, size, x, y, created_at, style, tint, displays, placements, layer, click_through, docked, text_size, in_menu_bar, in_notch)
                VALUES ('w1', 'com.craftpeep.app-usage', '{}', 'medium', 1, 2, ?, 'automatic', 'green', 'one', '{}', 'top', 0, NULL, 'default', 1, 0);
                """, arguments: [retrieved])
        }
        defer { try? FileManager.default.removeItem(at: directory) }

        let database = try AppDatabase(url: file)
        #expect(try await GRDBSourceRepository(database: database).allSources().map(\.name) == ["Example"])
        #expect(try await GRDBWidgetInstanceRepository(database: database).allInstances().first?.inMenuBar == true)
        #expect(try await GRDBPageRuleRepository(database: database).rule(sourceID: 1) == nil)
        #expect(try await GRDBUserWidgetRepository(database: database).allUserWidgets().isEmpty)
    }
}
