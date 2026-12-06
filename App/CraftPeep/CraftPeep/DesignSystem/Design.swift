import SwiftUI

/// How much each story row shows. One scale, three stops; not three layouts.
enum Density: String, CaseIterable, Identifiable {
    case compact, balanced, detailed

    var id: String { rawValue }

    var title: String {
        switch self {
        case .compact: "Compact"
        case .balanced: "Balanced"
        case .detailed: "Detailed"
        }
    }

    var headlineLines: Int { self == .compact ? 1 : 2 }
    var excerptLines: Int {
        switch self {
        case .compact: 0
        case .balanced: 1
        case .detailed: 2
        }
    }
    var showsReasons: Bool { self != .compact }
    var rowPadding: CGFloat { self == .compact ? Spacing.xxs : Spacing.xs }
}

/// How unread counts are shown. NetNewsWire added the same choice to take away the pressure to catch up.
enum UnreadBadgeStyle: String, CaseIterable, Identifiable {
    case number, dot, hidden

    var id: String { rawValue }

    var title: String {
        switch self {
        case .number: "Number"
        case .dot: "Dot"
        case .hidden: "Hidden"
        }
    }

    static let storageKey = "unreadBadge"
}
