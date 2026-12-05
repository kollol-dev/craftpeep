import Domain
import Intelligence
import SwiftUI

/// Stories as cards with their feeds' pictures. On Overview the top story leads, large, with the
/// developing topics under it. Selection, shortcuts and the detail pane work as in the list.
struct StoryCardsView: View {
    @Bindable var model: AppModel
    let rowMenu: (StoryItem) -> AnyView
    @FocusState private var focused: Bool
    @State private var selectedByClick = false

    private var showsFrontPage: Bool {
        model.section == .overview && model.searchText.isEmpty
    }

    private var hero: StoryItem? { showsFrontPage ? model.stories.first : nil }

    private var gridStories: ArraySlice<StoryItem> {
        hero == nil ? model.stories[...] : model.stories.dropFirst()
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Spacing.block) {
                    if showsFrontPage {
                        if let digest = model.digest {
                            DigestView(digest: digest, topics: model.developingTopics) { topic in
                                model.selectedTopic = topic.label
                                model.section = .topic
                            }
                        }
                        if model.briefing != nil || model.isAIEnabled {
                            BriefingRow(model: model)
                        }
                        if let hero {
                            HeroCard(item: hero, isSelected: model.selection == hero.id)
                                .id(hero.id)
                                .onTapGesture { select(hero) }
                                .simultaneousGesture(TapGesture(count: 2).onEnded { AppModel.openWebLink(hero.summary.url) })
                                .contextMenu { rowMenu(hero) }
                        }
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 250, maximum: 380), spacing: Spacing.block)],
                              alignment: .leading, spacing: Spacing.block) {
                        ForEach(gridStories) { item in
                            StoryCard(
                                item: item,
                                isSelected: model.selection == item.id,
                                onSave: { Task { await model.toggleSaved(item.id) } },
                                onRead: { Task { await model.markRead(item.id) } }
                            )
                            .id(item.id)
                            .onTapGesture { select(item) }
                            .simultaneousGesture(TapGesture(count: 2).onEnded { AppModel.openWebLink(item.summary.url) })
                            .contextMenu { rowMenu(item) }
                        }
                    }
                }
                .padding(Spacing.page)
            }
            .focusable()
            .focused($focused)
            .focusEffectDisabled()
            .modifier(StoryKeys(model: model))
            .onChange(of: model.selection) { _, id in
                guard let id else { return }
                // Only follow keyboard moves; a click selects something already in view.
                guard !selectedByClick else { selectedByClick = false; return }
                withAnimation(.easeInOut(duration: 0.2)) { proxy.scrollTo(id, anchor: nil) }
            }
            .onAppear { focused = true }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func select(_ item: StoryItem) {
        selectedByClick = true
        model.selection = item.id
        focused = true
    }
}

/// Source tile, names and age: the line every card starts with.
private struct SourceLine: View {
    let story: ClusterSummary

    var body: some View {
        HStack(spacing: 6) {
            SourceTile(name: story.sourceNames.first ?? "?", cornerRadius: 4)
                .frame(width: 16, height: 16)
            Text(sources)
                .lineLimit(1)
            Text("·")
            Text(story.lastSeenAt.relative)
                .lineLimit(1)
                .layoutPriority(1)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private var sources: String {
        let names = story.sourceNames
        return names.count > 2 ? "\(names[0]), \(names[1]) +\(names.count - 2)" : names.joined(separator: ", ")
    }
}

/// The picture area of a card: wide pictures fill it; small ones (such as 240-pixel thumbnails) sit at
/// their own size on the source's colour rather than being stretched until blurry; none shows the tile.
private struct CardPicture: View {
    let story: ClusterSummary
    let width: CGFloat

    private var isSmall: Bool { (story.imageWidth ?? 600) < 400 }
    private var source: String { story.sourceNames.first ?? "?" }

    var body: some View {
        ZStack {
            Color.source(source).opacity(0.16)
            if let address = story.imageURL, isSmall {
                FeedPicture(address: address, points: 120) {
                    SourceTile(name: source, cornerRadius: 10)
                }
                .frame(width: 120, height: 80)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else if story.imageURL == nil {
                // No picture: the space shows the story's own words rather than an empty box.
                VStack(alignment: .leading, spacing: 8) {
                    SourceTile(name: source, cornerRadius: 6)
                        .frame(width: 28, height: 28)
                    if let excerpt = story.excerpt {
                        Text(excerpt)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(4)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                }
                .padding(12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                FeedPicture(address: story.imageURL, points: width) {
                    SourceTile(name: source, cornerRadius: 0).opacity(0.25)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipped()
    }
}

private struct StoryFooter: View {
    let story: ClusterSummary

    var body: some View {
        HStack(spacing: 8) {
            if let kind = story.kind {
                Label(kind.label, systemImage: kind.symbol)
            }
            if story.independentSourceCount > 1 {
                Label("\(story.independentSourceCount)", systemImage: "newspaper")
                    .help("\(story.independentSourceCount) independent sources")
            }
            if let score = story.score, score > 0 {
                Label("\(score)", systemImage: "arrow.up")
                    .help("\(score) points")
            }
            if let comments = story.commentCount, comments > 0 {
                Label("\(comments)", systemImage: "bubble.left")
                    .help("\(comments) comments")
            }
        }
        .labelStyle(.titleAndIcon)
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }
}

struct StoryCard: View {
    let item: StoryItem
    let isSelected: Bool
    let onSave: () -> Void
    let onRead: () -> Void
    @State private var hovering = false

    private var story: ClusterSummary { item.summary }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CardPicture(story: story, width: 380)
                .overlay(alignment: .topTrailing) { actions }
            VStack(alignment: .leading, spacing: 6) {
                SourceLine(story: story)
                Text(story.headline)
                    .font(.system(.body, weight: story.isRead ? .regular : .semibold))
                    .foregroundStyle(story.isRead ? .secondary : .primary)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .topLeading)
                HStack {
                    StoryFooter(story: story)
                    Spacer(minLength: 4)
                    if story.isSaved { Image(systemName: "bookmark.fill").foregroundStyle(.secondary).accessibilityLabel("Saved for later") }
                    if story.isFavourite { Image(systemName: "star.fill").foregroundStyle(.secondary).accessibilityLabel("Favourite") }
                    if !story.isRead {
                        Circle().fill(Color.accentColor).frame(width: 7, height: 7).accessibilityHidden(true)
                    }
                }
            }
            .padding(10)
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(hovering ? 0.18 : 0.08),
                              lineWidth: isSelected ? 2 : 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onHover { hovering = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(story.isRead ? "" : "Unread, ")\(story.headline), from \(story.sourceNames.joined(separator: ", ")), \(story.lastSeenAt.relative)")
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
    }

    @ViewBuilder
    private var actions: some View {
        if hovering {
            HStack(spacing: 4) {
                CardButton(symbol: story.isSaved ? "bookmark.fill" : "bookmark",
                           help: story.isSaved ? "Remove from Read Later (S)" : "Read Later (S)", action: onSave)
                if !story.isRead {
                    CardButton(symbol: "checkmark", help: "Mark as Read (M)", action: onRead)
                }
                CardButton(symbol: "arrow.up.right", help: "Open Original (O)") { AppModel.openWebLink(story.url) }
            }
            .padding(6)
            .transition(.opacity)
        }
    }
}

private struct CardButton: View {
    let symbol: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 24, height: 24)
                .background(.regularMaterial, in: Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Overview's lead: the top-ranked story, large, with why it ranks first.
private struct HeroCard: View {
    let item: StoryItem
    let isSelected: Bool

    private var story: ClusterSummary { item.summary }

    /// Only a wide picture leads; otherwise the story's words do.
    private var hasWidePicture: Bool { story.imageURL != nil && (story.imageWidth ?? 600) >= 400 }

    var body: some View {
        Group {
            if hasWidePicture {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: Spacing.block) {
                        CardPicture(story: story, width: 520)
                            .frame(width: 420)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        text
                    }
                    .frame(minWidth: 700)
                    VStack(alignment: .leading, spacing: Spacing.row) {
                        CardPicture(story: story, width: 520)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        text
                    }
                }
            } else {
                text
            }
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: isSelected ? 2 : 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Top story: \(story.headline), from \(story.sourceNames.joined(separator: ", "))")
        .accessibilityAddTraits(.isButton)
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: Spacing.row) {
            Label(story.independentSourceCount > 1 ? "Top story · \(story.independentSourceCount) sources" : "Top story",
                  systemImage: "flame")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.orange)
            Text(story.headline)
                .font(.title2.weight(story.isRead ? .regular : .semibold))
                .foregroundStyle(story.isRead ? .secondary : .primary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            if let excerpt = story.excerpt {
                Text(excerpt)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
            SourceLine(story: story)
            if !item.reasons.isEmpty {
                Text(item.reasons.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
            }
            StoryFooter(story: story)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
