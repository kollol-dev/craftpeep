#if DEBUG
import Domain
import SwiftUI

/// Every shared token and component on one page, light and dark, for checking the design system at a
/// glance. Shown by snapshot mode with `CRAFTPEEP_SNAPSHOT=components`. Not compiled into Release.
struct ComponentGallery: View {
    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            // Fixed backgrounds: AppKit's window colour follows the window, not SwiftUI's colour scheme.
            page(.light).background(Color.white).environment(\.colorScheme, .light)
            page(.dark).background(Color(white: 0.12)).environment(\.colorScheme, .dark)
        }
    }

    private func page(_ scheme: ColorScheme) -> some View {
        VStack(alignment: .leading, spacing: Spacing.block) {
            section("Badges") {
                FlowLayout(spacing: Spacing.s, lineSpacing: Spacing.s) {
                    KindBadge(kind: .shipping)
                    Badge("Yours")
                    Badge("OpenAI", style: .outline)
                    Badge("swift", style: .outline)
                    Badge("NEW", style: .accent)
                    Label("Agents · 12", systemImage: "flame.fill").badgeStyle(.warning)
                    Badge("3 new", style: .count(fill: AnyShapeStyle(Color.blue.gradient), text: .white))
                }
            }
            section("Icon buttons") {
                HStack(spacing: Spacing.l) {
                    IconButton(symbol: "bookmark", help: "Save") {}
                    IconButton(symbol: "arrow.up.right", help: "Open", fill: .subtle) {}
                    IconButton(symbol: "arrow.clockwise", help: "Refresh", size: .compact, fill: .subtle) {}
                    IconButton(symbol: "xmark", help: "Remove", size: .compact, fill: .floating) {}
                }
            }
            section("Spacing") {
                HStack(alignment: .bottom, spacing: Spacing.m) {
                    ForEach([("xxs", Spacing.xxs), ("xs", Spacing.xs), ("s", Spacing.s), ("m", Spacing.m),
                             ("l", Spacing.l), ("xl", Spacing.xl), ("xxl", Spacing.xxl)], id: \.0) { name, value in
                        VStack(spacing: Spacing.xxs) {
                            Rectangle().fill(Color.accentColor).frame(width: value, height: value)
                            Text(name).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            section("Radius") {
                HStack(spacing: Spacing.m) {
                    ForEach([("tile", Radius.tile), ("small", Radius.small), ("control", Radius.control), ("picture", Radius.picture),
                             ("card", Radius.card), ("large", Radius.largeCard), ("widget", Radius.widget)], id: \.0) { name, value in
                        VStack(spacing: Spacing.xxs) {
                            RoundedRectangle(cornerRadius: value, style: .continuous).fill(.quaternary).frame(width: 44, height: 44)
                            Text(name).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            section("Cards") {
                HStack(spacing: Spacing.l) {
                    ForEach([("Resting", false, false), ("Hover", false, true), ("Selected", true, false)], id: \.0) { name, selected, hover in
                        Text(name).font(.caption)
                            .frame(width: 96, height: 44)
                            .cardSurface(isSelected: selected, isHovering: hover)
                    }
                }
            }
            section("Widget styles") {
                HStack(spacing: Spacing.s) {
                    ForEach(WidgetStyle.allCases) { style in
                        let appearance = WidgetAppearance(style: style, tint: .indigo)
                        appearance.background()
                            .frame(width: 52, height: 40)
                            .overlay(Text(style.label).font(.caption2).foregroundStyle(.secondary))
                            .environment(\.colorScheme, appearance.colorScheme ?? scheme)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(Spacing.page)
        .frame(width: 460, height: 560, alignment: .topLeading)
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Spacing.row) {
            Text(title).font(.headline)
            content()
        }
    }
}
#endif
