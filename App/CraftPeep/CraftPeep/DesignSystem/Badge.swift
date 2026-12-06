import Domain
import SwiftUI

/// The one pill used across the app. Every style carries text (and often a symbol), so meaning never
/// depends on colour alone. Text follows the system text styles, never a fixed point size.
enum BadgeStyle {
    /// Quiet facts: a story's kind, Yours.
    case neutral
    /// Tags that can be many in a row: entities, repository topics.
    case outline
    /// Something to notice once: NEW.
    case accent
    /// Something unusual happening: a developing topic.
    case warning
    /// A count over a coloured surface, such as unread stories in a widget header.
    case count(fill: AnyShapeStyle, text: Color)
}

private struct BadgeModifier: ViewModifier {
    let style: BadgeStyle

    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    /// System orange on its pale wash is about 2.5:1 in light mode. This deep orange is about 5.3:1 there;
    /// in dark mode system orange already clears 4.5:1.
    private var warningText: Color {
        scheme == .light ? Color(red: 0.62, green: 0.29, blue: 0) : .orange
    }

    /// Quaternary edges almost vanish with Increase Contrast on; secondary keeps them visible.
    private var edge: HierarchicalShapeStyle {
        contrast == .increased ? .secondary : .quaternary
    }

    func body(content: Content) -> some View {
        switch style {
        case .neutral:
            content
                .font(.caption.weight(.medium))
                .padding(.horizontal, Spacing.s)
                .padding(.vertical, Spacing.xxs)
                .background(.quaternary, in: Capsule())
                .overlay { if contrast == .increased { Capsule().strokeBorder(.secondary) } }
        case .outline:
            content
                .font(.caption)
                .padding(.horizontal, Spacing.s)
                .padding(.vertical, Spacing.xxs)
                .overlay(Capsule().strokeBorder(edge))
        case .accent:
            content
                .font(.system(.caption2, design: .rounded, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, Spacing.s)
                .padding(.vertical, Spacing.xxs)
                .background(Color.accentColor, in: Capsule())
        case .warning:
            content
                .font(.callout.weight(.medium))
                .foregroundStyle(warningText)
                .padding(.horizontal, Spacing.m)
                .padding(.vertical, Spacing.xxs)
                .background(Capsule().fill(Color.orange.opacity(0.15)))
        case .count(let fill, let text):
            content
                .font(.system(.caption2, design: .rounded, weight: .bold))
                .foregroundStyle(text)
                .padding(.horizontal, Spacing.s)
                .padding(.vertical, Spacing.xxs)
                .background(fill, in: Capsule())
        }
    }
}

extension View {
    /// Draws the view as a pill in one of the shared styles.
    func badgeStyle(_ style: BadgeStyle) -> some View {
        modifier(BadgeModifier(style: style))
    }
}

/// A text pill. Use `.badgeStyle(_:)` directly when the pill is a button or holds a Label.
struct Badge: View {
    let text: String
    var style: BadgeStyle = .neutral

    init(_ text: String, style: BadgeStyle = .neutral) {
        self.text = text
        self.style = style
    }

    var body: some View {
        Text(text)
            .lineLimit(1)
            .fixedSize()
            .badgeStyle(style)
    }
}

/// A story's kind, with its symbol.
struct KindBadge: View {
    let kind: StoryKind

    var body: some View {
        Label(kind.label, systemImage: kind.symbol)
            .badgeStyle(.neutral)
    }
}

/// NEW beside a feature that shipped in this release. It goes once the feature has been used, and with
/// the next release series.
struct NewBadge: View {
    let feature: NewFeature
    let model: AppModel

    var body: some View {
        if model.isNew(feature) {
            Badge("NEW", style: .accent)
                .accessibilityLabel("New in this version")
        }
    }
}

/// A label with a NEW badge after it, for toggles, buttons and section headers.
struct NewLabel: View {
    let title: String
    let feature: NewFeature
    let model: AppModel

    var body: some View {
        HStack(spacing: Spacing.s) {
            Text(title)
            NewBadge(feature: feature, model: model)
        }
    }
}
