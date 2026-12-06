import Foundation

/// Features worth pointing out after an update. Each carries the release it shipped in; it is marked New
/// only while the app is on that release series (0.6.0 and 0.6.x for a 0.6 feature) and only until the
/// user has used it once. Add a case here when a release ships something people should find.
public enum NewFeature: String, CaseIterable, Sendable {
    case menuBarWidgets = "menu-bar-widgets"
    case notchShelf = "notch-shelf"
    case pageSources = "page-sources"
    case writeWidget = "write-widget"
    case widgetSearch = "widget-search"

    public var introducedIn: String {
        switch self {
        case .menuBarWidgets, .notchShelf, .pageSources, .writeWidget, .widgetSearch: "0.6.0"
        }
    }

    /// Whether to show the New badge, given the running version and the features already used.
    public func isNew(appVersion: String, seen: Set<String>) -> Bool {
        guard !seen.contains(rawValue), let current = Self.series(appVersion), let shipped = Self.series(introducedIn) else { return false }
        return current == shipped
    }

    /// The major and minor parts of a version such as "0.6.2"; nil when it is not a version.
    static func series(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".").map { Int($0) }
        guard parts.count >= 2, let major = parts[0], let minor = parts[1] else { return nil }
        return [major, minor]
    }
}
