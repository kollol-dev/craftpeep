import Domain
import Foundation

/// The words the interface uses for domain values, in one place so every screen says the same thing.
extension SourceTier {
    var label: String {
        switch self {
        case .official: "Official"
        case .documentation: "Documentation"
        case .reporting: "Reporting"
        case .analysis: "Analysis"
        case .community: "Community"
        case .unverified: "Unverified"
        }
    }
}

extension StoryKind {
    var label: String {
        switch self {
        case .shipping: "Shipping"
        case .announcement: "Announcement"
        case .research: "Research"
        case .benchmark: "Benchmark"
        case .funding: "Funding / M&A"
        case .partnership: "Partnership"
        case .speculation: "Speculation"
        case .unverifiedClaim: "Unverified claim"
        }
    }

    /// Kinds differ by symbol and label, never by colour alone.
    var symbol: String {
        switch self {
        case .shipping: "shippingbox"
        case .announcement: "megaphone"
        case .research: "text.book.closed"
        case .benchmark: "chart.bar"
        case .funding: "banknote"
        case .partnership: "person.2"
        case .speculation: "questionmark.bubble"
        case .unverifiedClaim: "exclamationmark.bubble"
        }
    }
}

extension Verification {
    var label: String {
        switch self {
        case .official: "Official"
        case .corroborated: "Corroborated"
        case .singleSource: "Single source"
        case .unverified: "Community only"
        }
    }

    var explanation: String {
        switch self {
        case .official: "At least one source is the organisation itself."
        case .corroborated: "Two or more independent publications report this."
        case .singleSource: "One publication reports this."
        case .unverified: "Only community discussion or unassessed sources so far."
        }
    }
}

extension Interest.Level {
    var label: String {
        switch self {
        case .muted: "Mute"
        case .followed: "Follow"
        case .priority: "Priority"
        }
    }
}

extension Date {
    /// "2 hours ago", in the user's locale.
    var relative: String {
        formatted(.relative(presentation: .named))
    }
}
