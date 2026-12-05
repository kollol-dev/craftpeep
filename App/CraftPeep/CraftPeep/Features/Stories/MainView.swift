import Domain
import Intelligence
import SwiftUI

/// One row in the sidebar: a fixed section or a single source.
enum SidebarItem: Hashable {
    case section(SidebarSection)
    case source(Int64)
    case folder(String)
    case topic(String)
}

struct MainView: View {
    @Bindable var model: AppModel
    @AppStorage("sidebar.sourcesExpanded") private var sourcesExpanded = true
    /// Open folders, one name per line.
    @AppStorage("sidebar.expandedFolders") private var expandedFolders = ""
    @State private var columns = NavigationSplitViewVisibility.all
    /// True while the sidebar is hidden because the window is too narrow, not because the user hid it.
    @State private var sidebarHiddenForWidth = false
    @State private var renamingFolder: String?
    @State private var folderName = ""
    @State private var renamingSource: Source?
    @State private var sourceName = ""

    private func isExpanded(_ folder: String) -> Binding<Bool> {
        Binding(
            get: { expandedFolders.split(separator: "\n").contains(Substring(folder)) },
            set: { open in
                var names = Set(expandedFolders.split(separator: "\n").map(String.init))
                if open { names.insert(folder) } else { names.remove(folder) }
                expandedFolders = names.sorted().joined(separator: "\n")
            }
        )
    }

    private func sourceRow(_ source: Source) -> some View {
        Label(source.name, systemImage: source.failCount > 0 ? "exclamationmark.triangle" : "dot.radiowaves.up.forward")
            .lineLimit(1)
            .help(source.failCount > 0 ? "Failing: \(source.lastError ?? "unknown error")" : source.url)
            .tag(SidebarItem.source(source.id))
            .contextMenu {
                Button("Rename Source…") {
                    sourceName = source.name
                    renamingSource = source
                }
            }
    }

    private var enabledSources: [Source] {
        model.sources.filter(\.enabled).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    @AppStorage(UnreadBadgeStyle.storageKey) private var badgeStyle = UnreadBadgeStyle.number

    private var overviewBadge: Text? {
        guard model.unreadTopCount > 0 else { return nil }
        switch badgeStyle {
        case .number: return Text("\(model.unreadTopCount)")
        case .dot: return Text("•")
        case .hidden: return nil
        }
    }

    private var sidebarSelection: Binding<SidebarItem?> {
        Binding(
            get: {
                switch model.section {
                case .source: model.selectedSourceID.map(SidebarItem.source)
                case .folder: model.selectedFolder.map(SidebarItem.folder)
                case .topic: model.selectedTopic.map(SidebarItem.topic)
                default: .section(model.section)
                }
            },
            set: { item in
                switch item {
                case .section(let section)?: model.section = section
                case .source(let id)?:
                    model.selectedSourceID = id
                    model.section = .source
                case .folder(let name)?:
                    model.selectedFolder = name
                    model.section = .folder
                case .topic(let label)?:
                    model.selectedTopic = label
                    model.section = .topic
                case nil: break
                }
            }
        )
    }

    /// Below this width the three columns cannot all keep their minimum, so the sidebar steps aside.
    private static let threeColumnWidth: CGFloat = 900

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            List(selection: sidebarSelection) {
                ForEach(SidebarSection.main) { section in
                    Label(section.title, systemImage: section.symbol)
                        .badge(section == .overview ? overviewBadge : nil)
                        .tag(SidebarItem.section(section))
                }
                if !model.developingTopics.isEmpty {
                    Section("Developing") {
                        ForEach(model.developingTopics) { topic in
                            Label(topic.label, systemImage: "flame")
                                .lineLimit(1)
                                .badge(topic.recentCount)
                                .help("\(topic.recentCount) stories from \(topic.reporterCount) sources in two days, about \(Int(topic.surge.rounded()))× the usual")
                                .tag(SidebarItem.topic(topic.label))
                        }
                    }
                }
                Section("Sources", isExpanded: $sourcesExpanded) {
                    ForEach(model.folders, id: \.self) { folder in
                        DisclosureGroup(isExpanded: isExpanded(folder)) {
                            ForEach(enabledSources.filter { $0.folder == folder }) { sourceRow($0) }
                        } label: {
                            Label(folder, systemImage: "folder")
                                .lineLimit(1)
                                .tag(SidebarItem.folder(folder))
                                .contextMenu {
                                    Button("Rename Folder…") {
                                        folderName = folder
                                        renamingFolder = folder
                                    }
                                    Button("Remove Folder") { Task { await model.removeFolder(folder) } }
                                        .help("Takes the sources out of this folder. They are kept.")
                                }
                        }
                    }
                    ForEach(enabledSources.filter { $0.folder == nil }) { sourceRow($0) }
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 300)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                HStack {
                    SettingsLink {
                        Label("Settings", systemImage: "gearshape")
                    }
                    .buttonStyle(.borderless)
                    .help("Open Settings (Command-Comma)")
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                // Opaque, with a line above, so sidebar rows scrolling underneath never show through.
                .background(.bar)
                .overlay(alignment: .top) { Divider() }
            }
            .alert("Rename Folder", isPresented: Binding(get: { renamingFolder != nil }, set: { if !$0 { renamingFolder = nil } })) {
                TextField("Folder name", text: $folderName)
                Button("Rename") {
                    if let old = renamingFolder { Task { await model.renameFolder(old, to: folderName) } }
                    renamingFolder = nil
                }
                Button("Cancel", role: .cancel) { renamingFolder = nil }
            }
            .alert("Rename Source", isPresented: Binding(get: { renamingSource != nil }, set: { if !$0 { renamingSource = nil } })) {
                TextField("Source name", text: $sourceName)
                Button("Rename") {
                    if let source = renamingSource { Task { await model.renameSource(source, to: sourceName) } }
                    renamingSource = nil
                }
                Button("Cancel", role: .cancel) { renamingSource = nil }
            }
        } content: {
            Group {
                if model.section == .radar {
                    RadarListView(model: model)
                } else {
                    StoryListView(model: model)
                }
            }
            .navigationSplitViewColumnWidth(min: 300, ideal: 560, max: 760)
        } detail: {
            Group {
                if model.section == .radar {
                    if let repository = model.selectedRepository {
                        RepositoryDetailView(item: repository, model: model)
                    } else {
                        ContentUnavailableView("No repository selected", systemImage: "chevron.left.forwardslash.chevron.right", description: Text("Choose a repository to see how fast it is growing and follow its releases."))
                    }
                } else if model.showingBriefing, let briefing = model.briefing {
                    BriefingView(briefing: briefing, model: model)
                } else if let item = model.selectedItem {
                    StoryDetailView(item: item, model: model)
                } else {
                    ContentUnavailableView("No story selected", systemImage: "doc.text", description: Text("Choose a story to see every source reporting it."))
                }
            }
            .navigationSplitViewColumnWidth(min: 340, ideal: 520)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
            if width < Self.threeColumnWidth, columns == .all {
                sidebarHiddenForWidth = true
                withAnimation { columns = .doubleColumn }
            } else if width >= Self.threeColumnWidth + 60, sidebarHiddenForWidth {
                sidebarHiddenForWidth = false
                withAnimation { columns = .all }
            }
        }
        .onChange(of: columns) { _, visibility in
            // The user showing the sidebar themselves wins over the automatic hiding.
            if visibility == .all { sidebarHiddenForWidth = false }
        }
        .searchable(text: $model.searchText, prompt: "Search \(model.listTitle)")
        .task(id: model.searchText) {
            // Wait for a pause in typing before querying.
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            await model.reload()
        }
    }
}

struct StoryListView: View {
    @Bindable var model: AppModel
    @AppStorage("density") private var density = Density.balanced
    @State private var showingFailures = false

    var body: some View {
        content
            .navigationTitle(model.listTitle)
            .toolbar {
                if model.section == .news {
                    ToolbarItem {
                        Picker("Order", selection: $model.order) {
                            ForEach(StoryOrder.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .help("Top ranks the last three days by importance. Latest is newest first.")
                    }
                }
                ToolbarItem {
                    Picker("Layout", selection: $model.layout) {
                        ForEach(StoryLayout.allCases) { layout in
                            Label(layout.title, systemImage: layout.symbol).tag(layout)
                        }
                    }
                    .pickerStyle(.segmented)
                    .help("Show stories as a list or as cards with pictures (Option-Command-1, Option-Command-2)")
                }
                ToolbarItem {
                    Menu {
                        Button("All Kinds") { model.kindFilter = [] }
                            .disabled(model.kindFilter.isEmpty)
                        Divider()
                        ForEach(StoryKind.allCases, id: \.self) { kind in
                            Toggle(isOn: Binding(
                                get: { model.kindFilter.contains(kind) },
                                set: { isOn in
                                    if isOn { model.kindFilter.insert(kind) } else { model.kindFilter.remove(kind) }
                                }
                            )) {
                                Label(kind.label, systemImage: kind.symbol)
                            }
                        }
                    } label: {
                        Label("Filter by Kind", systemImage: model.kindFilter.isEmpty
                              ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                    }
                    .help("Show only stories of the chosen kinds. Stories with no label are hidden while a filter is on.")
                }
                ToolbarItem {
                    Button {
                        Task { await model.markAllRead() }
                    } label: {
                        Label("Mark All as Read", systemImage: "checkmark.circle")
                    }
                    .disabled(!model.hasUnreadInList)
                    .help("Mark every story in this list as read (Command-K)")
                }
                ToolbarItem {
                    Button {
                        Task { await model.refresh() }
                    } label: {
                        if model.isRefreshing {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("Refresh", systemImage: "arrow.clockwise")
                        }
                    }
                    .disabled(model.isRefreshing || model.startupError != nil)
                    .help("Fetch new stories from every source")
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { statusBar }
    }

    @ViewBuilder
    private var content: some View {
        if let error = model.startupError {
            ContentUnavailableView("Cannot start", systemImage: "exclamationmark.triangle", description: Text(error))
        } else if model.stories.isEmpty {
            emptyState
        } else if model.layout == .cards {
            StoryCardsView(model: model, rowMenu: { AnyView(rowMenu($0)) })
        } else {
            List(selection: $model.selection) {
                if model.section == .overview, model.searchText.isEmpty, let digest = model.digest {
                    DigestView(digest: digest, topics: model.developingTopics) { topic in
                        model.selectedTopic = topic.label
                        model.section = .topic
                    }
                        .listRowSeparator(.hidden)
                        .selectionDisabled()
                    if model.briefing != nil || model.isAIEnabled {
                        BriefingRow(model: model)
                            .selectionDisabled()
                    }
                }
                ForEach(model.stories) { item in
                    StoryRow(item: item, density: density)
                        .tag(item.id)
                        .contextMenu { rowMenu(item) }
                }
            }
            .listStyle(.inset)
            .modifier(StoryKeys(model: model))
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if !model.searchText.isEmpty {
            ContentUnavailableView.search(text: model.searchText)
        } else if !model.kindFilter.isEmpty {
            ContentUnavailableView {
                Label("Nothing of that kind", systemImage: "line.3.horizontal.decrease.circle")
            } description: {
                Text("No stories here carry the kinds you chose.")
            } actions: {
                Button("Show All Kinds") { model.kindFilter = [] }
            }
        } else if model.section == .saved {
            ContentUnavailableView("Nothing saved", systemImage: "bookmark", description: Text("Stories you mark Read Later or Favourite are kept here, and are never removed by clean-up."))
        } else if model.isRefreshing {
            ProgressView("Fetching stories…")
        } else {
            ContentUnavailableView {
                Label("No stories yet", systemImage: "newspaper")
            } description: {
                Text("Refresh to fetch from \(model.sources.filter(\.enabled).count) sources.")
            } actions: {
                Button("Refresh") { Task { await model.refresh() } }
            }
        }
    }

    @ViewBuilder
    private func rowMenu(_ item: StoryItem) -> some View {
        Button("Open Original") { AppModel.openWebLink(item.summary.url) }
        if let discussion = item.summary.discussionURL, discussion != item.summary.url {
            Button("Open Discussion") { AppModel.openWebLink(discussion) }
        }
        Divider()
        Button(item.summary.isSaved ? "Remove from Read Later" : "Read Later") { Task { await model.toggleSaved(item.id) } }
        Button(item.summary.isFavourite ? "Remove Favourite" : "Favourite") { Task { await model.toggleFavourite(item.id) } }
        Divider()
        Button("Copy Link") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(item.summary.url, forType: .string)
        }
    }

    private var statusBar: some View {
        HStack(spacing: Spacing.row) {
            Text(statusText)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            if !model.failingSources.isEmpty {
                Button {
                    showingFailures = true
                } label: {
                    Label("\(model.failingSources.count) failing", systemImage: "exclamationmark.triangle")
                }
                .buttonStyle(.borderless)
                .popover(isPresented: $showingFailures, arrowEdge: .top) {
                    FailingSourcesView(sources: model.failingSources)
                }
            }
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    private var statusText: String {
        if let error = model.loadError { return error }
        var parts = ["\(model.stories.count) stories"]
        if let updated = model.lastUpdated {
            parts.append("updated \(updated.relative)")
        } else {
            parts.append("never refreshed")
        }
        if let newCount = model.newInLastRefresh, newCount > 0 {
            parts.append("\(newCount) new")
        }
        return parts.joined(separator: " · ")
    }
}

/// The single-key shortcuts of the story list, shared by the list and the cards. They act only while
/// the stories have focus, so typing in the search field is unaffected.
struct StoryKeys: ViewModifier {
    let model: AppModel

    func body(content: Content) -> some View {
        content
            .onKeyPress(characters: CharacterSet(charactersIn: "jkmnsfor "), phases: .down) { press in
                guard press.modifiers.subtracting(.shift).isEmpty else { return .ignored }
                switch press.characters.lowercased() {
                case "j": model.selectNext()
                case "k": model.selectPrevious()
                case "n", " ": model.selectNextUnread()
                case "m": Task { await model.toggleReadSelected() }
                case "s": Task { await model.toggleSaved() }
                case "f": Task { await model.toggleFavourite() }
                case "o": model.openSelected()
                case "r": Task { await model.refresh() }
                default: return .ignored
                }
                return .handled
            }
            .onKeyPress(.return) {
                model.openSelected()
                return .handled
            }
    }
}

/// A plain count of the last day. Says what it is; nothing here is written by a model.
struct DigestView: View {
    let digest: DailyDigest
    var topics: [DevelopingTopic] = []
    var onTopic: (DevelopingTopic) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                .font(.title3.weight(.semibold))
            Text(line)
                .foregroundStyle(.secondary)
            if !digest.mostMentioned.isEmpty {
                Text("Most mentioned: \(digest.mostMentioned.joined(separator: ", "))")
                    .foregroundStyle(.secondary)
            }
            if !topics.isEmpty {
                FlowLayout(spacing: 6, lineSpacing: 6) {
                    Text("Developing:").foregroundStyle(.secondary)
                    ForEach(topics) { topic in
                        Button {
                            onTopic(topic)
                        } label: {
                            Label("\(topic.label) · \(topic.recentCount)", systemImage: "flame.fill")
                                .font(.callout.weight(.medium))
                                .lineLimit(1)
                                .fixedSize()
                        }
                        .buttonStyle(.borderless)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.orange.opacity(0.15)))
                        .foregroundStyle(.orange)
                        .help("\(topic.recentCount) stories from \(topic.reporterCount) sources in two days, about \(Int(topic.surge.rounded()))× the usual. Click to list them.")
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(.vertical, Spacing.row)
    }

    private var line: String {
        var parts = ["\(digest.stories) stories in the last 24 hours"]
        if digest.official > 0 { parts.append("\(digest.official) from official sources") }
        if digest.multiSource > 0 { parts.append("\(digest.multiSource) covered by more than one publication") }
        return parts.joined(separator: " · ")
    }
}

/// The way into the AI briefing from Overview: open it if written, offer to write it if not.
struct BriefingRow: View {
    let model: AppModel

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.row) {
            Image(systemName: "sparkles")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            if let briefing = model.briefing {
                Button {
                    model.selection = nil
                    model.showingBriefing = true
                } label: {
                    VStack(alignment: .leading, spacing: Spacing.tight) {
                        Text("Today’s briefing")
                            .font(.headline)
                        Text(briefing.headline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Shows the AI-written briefing")
            } else {
                VStack(alignment: .leading, spacing: Spacing.tight) {
                    Button(model.isWritingBriefing ? "Writing briefing…" : "Write Today’s Briefing") {
                        Task { await model.writeBriefing() }
                    }
                    .disabled(model.isWritingBriefing)
                    Text(model.briefingError ?? "Sends the headlines and excerpts of the top stories to your AI provider.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, Spacing.tight)
    }
}

struct StoryRow: View {
    let item: StoryItem
    let density: Density

    private var story: ClusterSummary { item.summary }

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.row) {
            // Unread marker: a shape, so it does not depend on colour or weight alone.
            Circle()
                .fill(story.isRead ? Color.clear : Color.accentColor)
                .frame(width: 7, height: 7)
                .padding(.top, 6)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Spacing.tight) {
                Text(story.headline)
                    .font(.headline)
                    .fontWeight(story.isRead ? .regular : .semibold)
                    .foregroundStyle(story.isRead ? .secondary : .primary)
                    .lineLimit(density.headlineLines)
                if density.excerptLines > 0, let excerpt = story.excerpt {
                    Text(excerpt)
                        .foregroundStyle(.secondary)
                        .lineLimit(density.excerptLines)
                }
                HStack(spacing: 6) {
                    if let kind = story.kind {
                        Label(kind.label, systemImage: kind.symbol)
                            .labelStyle(.titleAndIcon)
                    }
                    Text(metadata)
                    if story.isSaved { Image(systemName: "bookmark.fill").accessibilityLabel("Saved for later") }
                    if story.isFavourite { Image(systemName: "star.fill").accessibilityLabel("Favourite") }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                if density.showsReasons, !item.reasons.isEmpty {
                    Text(item.reasons.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // A thumbnail only when the feed has a picture: rows without one stay dense.
            if density != .compact, let address = story.imageURL {
                FeedPicture(address: address, points: 72) {
                    Color.source(story.sourceNames.first ?? "?").opacity(0.15)
                }
                .frame(width: 72, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .opacity(story.isRead ? 0.6 : 1)
            }
        }
        .padding(.vertical, density.rowPadding)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
    }

    private var sourcesText: String {
        let names = story.sourceNames
        return names.count > 2 ? "\(names[0]), \(names[1]) +\(names.count - 2)" : names.joined(separator: ", ")
    }

    private var metadata: String {
        var parts = [sourcesText, story.lastSeenAt.relative]
        if let score = story.score, score > 0 { parts.append("\(score) points") }
        return parts.joined(separator: " · ")
    }

    private var accessibilityText: String {
        var parts = [story.isRead ? "" : "Unread", story.headline]
        if let kind = story.kind { parts.append(kind.label) }
        parts.append("from \(sourcesText)")
        parts.append(story.lastSeenAt.relative)
        parts.append(contentsOf: item.reasons)
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

struct FailingSourcesView: View {
    let sources: [Source]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Sources that failed last time")
                .font(.headline)
            ForEach(sources) { source in
                VStack(alignment: .leading, spacing: 2) {
                    Text(source.name)
                    Text(source.lastError ?? "Unknown error")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let lastOK = source.lastOKAt {
                        Text("Last worked \(lastOK.relative)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(Spacing.block)
        .frame(width: 320, alignment: .leading)
    }
}
