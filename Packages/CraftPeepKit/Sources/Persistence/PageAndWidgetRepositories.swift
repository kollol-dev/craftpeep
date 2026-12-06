import Domain
import Foundation
import GRDB

public struct GRDBPageRuleRepository: PageRuleRepository {
    /// Page sources are never refreshed more often than this.
    public static let minimumRefreshSeconds = 900

    private let database: AppDatabase

    public init(database: AppDatabase) {
        self.database = database
    }

    public func rule(sourceID: Int64) async throws -> StoredPageRule? {
        try await database.writer.read { db in
            guard let row = try Row.fetchOne(db, sql: "SELECT * FROM page_rule WHERE source_id = ?", arguments: [sourceID]) else { return nil }
            let json: String = row["rule"]
            // A rule that cannot be read is treated as missing; the source then reports it needs setting up.
            guard let rule = try? JSONDecoder().decode(PageRule.self, from: Data(json.utf8)) else { return nil }
            let created: Int64 = row["created_at"]
            return StoredPageRule(sourceID: sourceID, rule: rule, shapeHash: row["shape_hash"], createdAt: Date(unixSeconds: created))
        }
    }

    public func addPageSource(_ definition: SourceDefinition, rule: PageRule, shapeHash: String, at: Date) async throws -> Int64? {
        let json = try Self.encode(rule)
        return try await database.writer.write { db in
            let topics = String(decoding: try JSONEncoder().encode(definition.topics), as: UTF8.self)
            try db.execute(
                sql: """
                    INSERT OR IGNORE INTO source (kind, name, url, site_url, tier, tier_origin, topics, refresh_secs, folder)
                    VALUES (?, ?, ?, ?, ?, 'user', ?, ?, ?)
                    """,
                arguments: [
                    SourceKind.page.rawValue, definition.name, definition.url, definition.siteURL, definition.tier.rawValue,
                    topics, max(definition.refreshSeconds, Self.minimumRefreshSeconds), GRDBSourceRepository.folderName(definition.folder)
                ]
            )
            guard db.changesCount == 1 else { return nil }
            let id = db.lastInsertedRowID
            try db.execute(
                sql: "INSERT INTO page_rule (source_id, rule, shape_hash, created_at) VALUES (?, ?, ?, ?)",
                arguments: [id, json, shapeHash, at.unixSeconds]
            )
            return id
        }
    }

    public func saveRule(_ rule: PageRule, shapeHash: String, sourceID: Int64, at: Date) async throws {
        let json = try Self.encode(rule)
        try await database.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO page_rule (source_id, rule, shape_hash, created_at) VALUES (?, ?, ?, ?)
                    ON CONFLICT(source_id) DO UPDATE SET rule = excluded.rule, shape_hash = excluded.shape_hash, created_at = excluded.created_at
                    """,
                arguments: [sourceID, json, shapeHash, at.unixSeconds]
            )
            // A new rule deserves a fresh try.
            try db.execute(sql: "UPDATE source SET fail_count = 0, last_error = NULL WHERE id = ?", arguments: [sourceID])
        }
    }

    private static func encode(_ rule: PageRule) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return String(decoding: try encoder.encode(rule), as: UTF8.self)
    }
}

public struct GRDBUserWidgetRepository: UserWidgetRepository {
    private let database: AppDatabase

    public init(database: AppDatabase) {
        self.database = database
    }

    public func allUserWidgets() async throws -> [UserWidget] {
        try await database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM user_widget ORDER BY created_at, id").map { row in
                let created: Int64 = row["created_at"]
                let updated: Int64 = row["updated_at"]
                return UserWidget(id: row["id"], definition: row["definition"], createdAt: Date(unixSeconds: created), updatedAt: Date(unixSeconds: updated))
            }
        }
    }

    public func save(_ widget: UserWidget) async throws {
        try await database.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO user_widget (id, definition, created_at, updated_at) VALUES (?, ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET definition = excluded.definition, updated_at = excluded.updated_at
                    """,
                arguments: [widget.id, widget.definition, widget.createdAt.unixSeconds, widget.updatedAt.unixSeconds]
            )
        }
    }

    /// Removes the widget file and every placed copy of it.
    public func delete(userWidgetID: String) async throws {
        try await database.writer.write { db in
            try db.execute(sql: "DELETE FROM widget_instance WHERE widget_id = ?", arguments: [userWidgetID])
            try db.execute(sql: "DELETE FROM user_widget WHERE id = ?", arguments: [userWidgetID])
        }
    }
}
