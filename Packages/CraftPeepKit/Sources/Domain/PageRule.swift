import Foundation

/// How to read a list of items off a page: a selector for each item, and selectors inside it for the
/// title, link, date and summary. Proposed once at setup (by a model, or
/// written by hand), checked against the allowed selector subset, stored, and applied without a model.
public struct PageRule: Codable, Sendable, Equatable, Hashable {
    /// Each item on the page.
    public var item: String
    /// The title inside an item; the item's own text when absent.
    public var title: String?
    /// The link inside an item; the first `a[href]` in it (or the item itself) when absent.
    public var link: String?
    /// The date inside an item; items have no date when absent.
    public var date: String?
    /// A short summary inside an item.
    public var excerpt: String?

    public init(item: String, title: String? = nil, link: String? = nil, date: String? = nil, excerpt: String? = nil) {
        self.item = item
        self.title = title
        self.link = link
        self.date = date
        self.excerpt = excerpt
    }
}

/// A page source's stored rule, with the page's shape when it was set up.
public struct StoredPageRule: Sendable, Equatable {
    public var sourceID: Int64
    public var rule: PageRule
    public var shapeHash: String
    public var createdAt: Date

    public init(sourceID: Int64, rule: PageRule, shapeHash: String, createdAt: Date) {
        self.sourceID = sourceID
        self.rule = rule
        self.shapeHash = shapeHash
        self.createdAt = createdAt
    }
}

public protocol PageRuleRepository: Sendable {
    func rule(sourceID: Int64) async throws -> StoredPageRule?
    /// Adds a page source and its rule together. Returns the new source's id, or nil when that address is
    /// already a source.
    func addPageSource(_ definition: SourceDefinition, rule: PageRule, shapeHash: String, at: Date) async throws -> Int64?
    /// Replaces the rule of an existing page source.
    func saveRule(_ rule: PageRule, shapeHash: String, sourceID: Int64, at: Date) async throws
}

/// A widget file the user made (written by a model from their description, or imported), kept as the JSON
/// the widget loader validates every time it is read.
public struct UserWidget: Sendable, Equatable, Identifiable {
    public var id: String
    public var definition: String
    public var createdAt: Date
    public var updatedAt: Date

    public init(id: String, definition: String, createdAt: Date, updatedAt: Date) {
        self.id = id
        self.definition = definition
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public protocol UserWidgetRepository: Sendable {
    func allUserWidgets() async throws -> [UserWidget]
    func save(_ widget: UserWidget) async throws
    func delete(userWidgetID: String) async throws
}
