import AI
import AppKit
import DesktopLayout
import Domain
import Foundation
import Images
import Ingestion
import Intelligence
import Observation
import SwiftUI
import Persistence
import WidgetBuilder
import WidgetExpr
import WidgetRender
import WidgetRuntime
import WidgetSpec

/// One row in a story list: a story and why it is where it is.
struct StoryItem: Identifiable, Equatable {
    var summary: ClusterSummary
    var reasons: [String]

    var id: Int64 { summary.id }
}

enum SidebarSection: String, CaseIterable, Identifiable {
    case overview, ai, news, radar, saved
    /// One source's stories; which source is `AppModel.selectedSourceID`.
    case source
    /// One folder's stories; which folder is `AppModel.selectedFolder`.
    case folder
    /// A developing topic's stories; which topic is `AppModel.selectedTopic`.
    case topic

    var id: String { rawValue }

    /// The fixed sections at the top of the sidebar, in order. Sources are listed separately below them.
    static let main: [SidebarSection] = [.overview, .ai, .news, .radar, .saved]

    var title: String {
        switch self {
        case .overview: "Overview"
        case .ai: "AI Intelligence"
        case .news: "Technology News"
        case .radar: "Developer Radar"
        case .saved: "Saved"
        case .source: "Source"
        case .folder: "Folder"
        case .topic: "Developing"
        }
    }

    var symbol: String {
        switch self {
        case .overview: "sparkles.rectangle.stack"
        case .ai: "brain"
        case .news: "newspaper"
        case .radar: "chevron.left.forwardslash.chevron.right"
        case .saved: "bookmark"
        case .source: "dot.radiowaves.up.forward"
        case .folder: "folder"
        case .topic: "flame"
        }
    }
}

enum StoryOrder: String, CaseIterable, Identifiable {
    case top = "Top"
    case latest = "Latest"

    var id: String { rawValue }
}

/// A plain count of the last day, shown above the Overview list. Not AI-generated.
struct DailyDigest: Equatable {
    var stories: Int
    var multiSource: Int
    var official: Int
    var mostMentioned: [String]
}

/// Composition root and state for the whole app. Views read the store through this;
/// they never touch adapters, the network or the database.
@Observable
final class AppModel {
    private(set) var stories: [StoryItem] = []
    private(set) var coverage: [Story] = []
    private(set) var pulse: [StoryItem] = []
    private(set) var unreadTopCount = 0
    private(set) var digest: DailyDigest?
    private(set) var sources: [Source] = []
    private(set) var interests: [Interest] = []
    private(set) var isRefreshing = false
    private(set) var newInLastRefresh: Int?
    private(set) var startupError: String?
    private(set) var loadError: String?

    // AI. Everything here stays empty until the user switches AI on in Settings.
    private(set) var summary: StorySummary?
    private(set) var summaryError: String?
    private(set) var isSummarising = false
    private(set) var briefing: Briefing?
    private(set) var briefingError: String?
    private(set) var isWritingBriefing = false
    private(set) var aiUsageToday = AIUsageTotals()
    private(set) var savedKeyKinds: Set<ProviderKind> = []
    /// True while the detail pane shows the briefing instead of a story.
    var showingBriefing = false

    // Developer Radar
    private(set) var repositories: [RisingRepository] = []
    private(set) var repositoryLanguages: [String] = []
    private(set) var radarUpdated: Date?
    private(set) var radarError: String?
    /// Nil means every language.
    var repositoryLanguage: String? { didSet { if repositoryLanguage != oldValue { scheduleReload() } } }
    var selectedRepositoryID: Int64?

    var selectedRepository: RisingRepository? {
        repositories.first { $0.id == selectedRepositoryID }
    }

    // Desktop widgets
    private(set) var widgets: [DesktopWidgetItem] = [] {
        // The menu bar and the notch shelf show some of these widgets as well; keep them in step.
        didSet {
            menuBarWidgets.sync(model: self, items: widgets)
            notchShelf.sync(model: self, items: widgets)
        }
    }
    private(set) var gallery: [WidgetDefinition] = []
    private(set) var galleryPreviews: [String: DesktopWidgetState] = [:]
    private var widgetStoryIDs: [String: Int64] = [:]
    /// Whether widgets can be dragged. Remembered between launches.
    private(set) var widgetsLocked = UserDefaults.standard.bool(forKey: "widgets.locked")
    /// Whether widgets are hidden from the desktop. Remembered between launches.
    private(set) var widgetsHidden = UserDefaults.standard.bool(forKey: "widgets.hidden")
    private(set) var canUndoArrange = false
    /// True when a replaced set of widgets was kept and Restore Previous Widgets can bring it back.
    private(set) var hasPreviousWidgetLayout = false
    /// Desktops the user has saved, by name, alphabetically.
    private(set) var savedDesktops: [String] = []

    // Widget builder (AI). A suggestion waits here until the user accepts or discards it.
    private(set) var widgetSuggestion: WidgetSuggestion?
    private(set) var widgetBuilderMessage: String?
    private(set) var isBuildingWidget = false
    /// A widget file the model wrote, waiting for the user to keep or discard it.
    private(set) var writtenWidget: WrittenWidgetSuggestion?
    /// Gallery entries that are the user's own widget files, which can be changed and deleted.
    private(set) var userWidgetIDs: Set<String> = []
    private var galleryLoaded = false
    /// Adding a page source, step by step.
    private(set) var pageSetup: PageSetupState = .idle
    /// Features from this release the user has already used, so their New badge is gone.
    private(set) var seenNewFeatures: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "newFeatures.seen") ?? [])
    private let widgetController = DesktopWidgetController()
    private let menuBarWidgets = MenuBarWidgetController()
    private let notchShelf = NotchShelfController()
    private let clearanceOutline = IconClearanceOutline()
    private let tidyNotice = TidyNotice()
    let alertNotifier = AlertNotifier()
    /// Opens the main window. Captured from a view, since only views can open SwiftUI windows.
    var openMainWindow: (() -> Void)?
    private(set) var isRunningAlert = false

    var section = SidebarSection.overview {
        didSet {
            guard section != oldValue else { return }
            selection = nil
            showingBriefing = false
            scheduleReload()
        }
    }
    var order = StoryOrder.top { didSet { if order != oldValue { scheduleReload() } } }
    /// Empty means every kind, including unclassified.
    var kindFilter: Set<StoryKind> = [] { didSet { if kindFilter != oldValue { scheduleReload() } } }
    var searchText = ""
    /// The source whose stories are listed when `section` is `.source`.
    var selectedSourceID: Int64? {
        didSet { if selectedSourceID != oldValue, section == .source { selection = nil; scheduleReload() } }
    }

    /// The folder whose stories are listed when `section` is `.folder`.
    /// Subjects suddenly in many stories, newest detection first. Recomputed after refreshes.
    private(set) var developingTopics: [DevelopingTopic] = []
    private var topicsComputedAt: Date?
    var selectedTopic: String? {
        didSet { if selectedTopic != oldValue, section == .topic { selection = nil; scheduleReload() } }
    }

    var selectedFolder: String? {
        didSet { if selectedFolder != oldValue, section == .folder { selection = nil; scheduleReload() } }
    }

    /// What the story list is titled: the section, the source's name or the folder's.
    var listTitle: String {
        switch section {
        case .source: sources.first { $0.id == selectedSourceID }?.name ?? "Source"
        case .folder: selectedFolder ?? "Folder"
        case .topic: selectedTopic.map { "Developing: \($0)" } ?? "Developing"
        default: section.title
        }
    }

    /// Every folder in use, in a stable order.
    var folders: [String] {
        Set(sources.compactMap(\.folder)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    var selection: Int64? {
        didSet {
            guard selection != oldValue else { return }
            if selection != nil { showingBriefing = false }
            Task { await selectionChanged() }
        }
    }

    private struct Services {
        let sources: any SourceRepository
        let clusters: any ClusterRepository
        let interests: any InterestRepository
        let ingestion: IngestionService
        let intelligence: IntelligenceService
        let secrets: any SecretStore
        let gateway: AIGateway
        let usage: any AIUsageRepository
        let repositories: any RepositoryStore
        let widgetInstances: any WidgetInstanceRepository
        let github: GitHubService
        let summaries: SummaryService
        let briefings: BriefingService
        let widgetBuilder: WidgetBuilder
        let alerts: any AlertRepository
        let pageRules: GRDBPageRuleRepository
        let pageFetcher: PageFetcher
        let pageSites: PageSite
        let pageRuleProposer: PageRuleProposer
        let userWidgets: GRDBUserWidgetRepository
        let widgetWriter: WidgetWriter
    }

    private let services: Services?

    /// Pictures from feeds, loaded only to draw them. Separate from the store so it works without one.
    let images: ImageStore = {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        return ImageStore(http: URLSessionHTTPClient(), directory: caches?.appendingPathComponent("CraftPeep/Images"))
    }()

    /// List or cards, remembered for each kind of view. Overview starts as cards, everything else as a list.
    private(set) var layouts: [String: StoryLayout] = {
        let stored = UserDefaults.standard.dictionary(forKey: "storyLayouts") as? [String: String] ?? [:]
        return stored.compactMapValues(StoryLayout.init(rawValue:))
    }()

    var layout: StoryLayout {
        get { layouts[section.rawValue] ?? (section == .overview ? .cards : .list) }
        set {
            layouts[section.rawValue] = newValue
            UserDefaults.standard.set(layouts.mapValues(\.rawValue), forKey: "storyLayouts")
        }
    }

    private static let topWindow: TimeInterval = 3 * 24 * 3600
    private static let latestWindow: TimeInterval = 14 * 24 * 3600
    private static let schedulerTick: Duration = .seconds(300)
    /// How many of the top-ranked stories count as "important" for the unread badge.
    private static let importantCount = 20

    init() {
        do {
            let directory = try FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
            )
            let database = try AppDatabase(url: directory.appendingPathComponent("CraftPeep/craftpeep.sqlite"))
            let sources = GRDBSourceRepository(database: database)
            let clusters = GRDBClusterRepository(database: database)
            let interests = GRDBInterestRepository(database: database)
            let secrets = KeychainSecretStore()
            let usage = GRDBAIUsageRepository(database: database)
            let gateway = AIGateway(settings: { AIPreferences.current() }, secrets: secrets, usage: usage)
            let repositories = GRDBRepositoryStore(database: database)
            let pageRules = GRDBPageRuleRepository(database: database)
            let pageFetcher = PageFetcher()
            // One per-site limiter and robots.txt cache for refreshes and for setting up new pages alike.
            let pageSites = PageSite(fetcher: pageFetcher)
            services = Services(
                sources: sources,
                clusters: clusters,
                interests: interests,
                ingestion: IngestionService(
                    sources: sources,
                    articles: GRDBArticleRepository(database: database),
                    http: URLSessionHTTPClient(),
                    pageRules: pageRules,
                    pageFetcher: pageFetcher,
                    pageSites: pageSites
                ),
                intelligence: IntelligenceService(clusters: clusters, interests: interests, rules: try RuleSet.bundled()),
                secrets: secrets,
                gateway: gateway,
                usage: usage,
                repositories: repositories,
                widgetInstances: GRDBWidgetInstanceRepository(database: database),
                github: GitHubService(http: URLSessionHTTPClient(), store: repositories),
                summaries: SummaryService(gateway: gateway, clusters: clusters, summaries: GRDBSummaryRepository(database: database)),
                briefings: BriefingService(gateway: gateway, briefings: GRDBBriefingRepository(database: database)),
                widgetBuilder: WidgetBuilder(gateway: gateway),
                alerts: GRDBAlertRepository(database: database),
                pageRules: pageRules,
                pageFetcher: pageFetcher,
                pageSites: pageSites,
                pageRuleProposer: PageRuleProposer(gateway: gateway),
                userWidgets: GRDBUserWidgetRepository(database: database),
                widgetWriter: WidgetWriter(gateway: gateway)
            )
        } catch {
            services = nil
            startupError = "CraftPeep could not start. \(error.localizedDescription)"
        }
        // Runs for the life of the app, whether or not a window is open.
        Task { await self.run() }
        alertNotifier.onOpen = { [weak self] clusterID, url in self?.openFromAlert(clusterID: clusterID, url: url) }
        Task { await self.runAlertScheduler() }
        Task { await self.runHousekeeping() }
    }

    var selectedItem: StoryItem? {
        stories.first { $0.id == selection }
    }

    var failingSources: [Source] {
        sources.filter { $0.enabled && $0.failCount > 0 }
    }

    var lastUpdated: Date? {
        sources.compactMap(\.lastOKAt).max()
    }

    // MARK: - Lifecycle

    private func run() async {
        guard let services else { return }
        do {
            try await services.sources.seed(SourceCatalogue.bundled())
            // The bundled rules may have changed since these stories were classified.
            try await services.intelligence.reclassify(since: Date().addingTimeInterval(-Self.latestWindow))
            try await services.intelligence.process()
        } catch {
            loadError = "Could not prepare stored stories."
        }
        await refreshTopics(force: true)
        await reload()
        await refreshAIStatus()
        #if DEBUG
        DebugSnapshot.scheduleIfRequested(model: self)
        #endif

        while !Task.isCancelled {
            await refresh(onlyDue: true)
            await refreshTopics(force: false)
            await refreshRadar()
            await writeBriefingIfDue()
            try? await Task.sleep(for: Self.schedulerTick, tolerance: .seconds(60))
        }
    }

    /// `onlyDue` respects each source's interval and backoff; a user-requested refresh does not.
    func refresh(onlyDue: Bool = false) async {
        guard let services, !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let report = onlyDue ? try await services.ingestion.refreshDue() : try await services.ingestion.refreshAll()
            // A scheduler tick with nothing due changes nothing; leave the lists alone.
            guard !report.outcomes.isEmpty else { return }
            newInLastRefresh = report.newArticles
            try await services.intelligence.process()
            loadError = nil
        } catch {
            loadError = "Refresh failed. \(error.localizedDescription)"
        }
        await reload()
    }

    // MARK: - Loading

    private func scheduleReload() {
        Task { await reload() }
    }

    private struct Request: Equatable {
        var section: SidebarSection
        var order: StoryOrder
        var kinds: Set<StoryKind>
        var query: String
    }

    func reload() async {
        guard let services else { return }
        let request = Request(
            section: section, order: order, kinds: kindFilter,
            query: searchText.trimmingCharacters(in: .whitespaces)
        )
        let now = Date()
        var filter = StoryFilter(kinds: request.kinds.isEmpty ? nil : request.kinds)
        var ranked = true
        var showReasons = true
        var limit = 150

        switch request.section {
        case .overview:
            filter.since = now.addingTimeInterval(-Self.topWindow)
            limit = 60
        case .ai:
            filter.since = now.addingTimeInterval(-Self.topWindow)
            filter.subject = Subjects.ai
        case .news:
            ranked = request.order == .top
            filter.since = now.addingTimeInterval(ranked ? -Self.topWindow : -Self.latestWindow)
            limit = ranked ? 150 : 500
        case .saved:
            filter.keptOnly = true
            ranked = false
            limit = 1000
        case .radar:
            await reloadRadar()
            return
        case .source:
            // Everything stored from this source, newest first, as in a feed reader.
            filter.sourceID = selectedSourceID ?? -1
            ranked = false
            limit = 500
        case .folder:
            filter.folder = selectedFolder ?? ""
            ranked = false
            limit = 500
        case .topic:
            let topic = developingTopics.first { $0.label == selectedTopic }
            filter.clusterIDs = Set(topic?.clusterIDs ?? [])
            ranked = false
            limit = 300
        }
        if !request.query.isEmpty {
            // Search covers everything stored for the section, newest first.
            filter.query = request.query
            filter.since = .distantPast
            ranked = false
            limit = 300
        }
        showReasons = ranked

        do {
            let found = ranked
                ? try await services.intelligence.rankedStories(filter, limit: limit)
                : try await services.intelligence.latestStories(filter, limit: limit)
            let top = try await services.intelligence.rankedStories(
                StoryFilter(since: now.addingTimeInterval(-Self.topWindow)), limit: Self.importantCount
            )
            let lastDay = try await services.clusters.summaries(StoryFilter(since: now.addingTimeInterval(-24 * 3600)))
            let allSources = try await services.sources.allSources()
            let allInterests = try await services.interests.allInterests()

            // A slower, older request must not overwrite a newer one.
            let current = Request(
                section: section, order: order, kinds: kindFilter,
                query: searchText.trimmingCharacters(in: .whitespaces)
            )
            guard request == current else { return }

            stories = found.map { StoryItem(summary: $0.summary, reasons: showReasons ? $0.reasons : []) }
            let unread = top.filter { !$0.summary.isRead }
            unreadTopCount = unread.count
            pulse = unread.prefix(5).map { StoryItem(summary: $0.summary, reasons: $0.reasons) }
            digest = Self.makeDigest(lastDay)
            sources = allSources
            interests = allInterests
            if let selection, !stories.contains(where: { $0.id == selection }) { self.selection = nil }
        } catch {
            loadError = "Could not read stored stories."
        }
        await refreshWidgets()
    }

    /// Looks for developing topics across the last two weeks of stories. Done at most every 15 minutes,
    /// since it reads every recent story.
    func refreshTopics(force: Bool) async {
        guard let services else { return }
        let now = Date()
        if !force, let last = topicsComputedAt, now.timeIntervalSince(last) < 15 * 60 { return }
        let detector = TopicDetector()
        guard let recent = try? await services.clusters.summaries(
            StoryFilter(since: now.addingTimeInterval(-(detector.window + detector.baseline)))
        ) else { return }
        let topics = detector.detect(recent.map(TopicDetector.Story.init), now: now)
        topicsComputedAt = now
        guard topics != developingTopics else { return }
        developingTopics = topics
        if section == .topic, let selectedTopic, !topics.contains(where: { $0.label == selectedTopic }) {
            section = .overview
        }
    }

    private static func makeDigest(_ stories: [ClusterSummary]) -> DailyDigest? {
        guard !stories.isEmpty else { return nil }
        var mentions: [String: Int] = [:]
        for story in stories {
            for entity in story.entities { mentions[entity, default: 0] += 1 }
        }
        let most = mentions.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(4).map(\.key)
        return DailyDigest(
            stories: stories.count,
            multiSource: stories.filter { $0.independentSourceCount > 1 }.count,
            official: stories.filter { $0.verification == .official }.count,
            mostMentioned: Array(most)
        )
    }

    // MARK: - Selection and story actions

    private func selectionChanged() async {
        coverage = []
        summary = nil
        summaryError = nil
        guard let services, let id = selection else { return }
        coverage = (try? await services.clusters.stories(inCluster: id)) ?? []
        guard selection == id else { return }
        // Only a summary already written is shown here. Writing one costs money and waits to be asked.
        if let item = selectedItem {
            let cached = try? await services.summaries.cachedSummary(for: item.summary)
            if selection == id { summary = cached }
        }
        if selectedItem?.summary.isRead == false {
            await update(id) { summary, now in
                try await services.clusters.setRead(true, clusterID: id, at: now)
                summary.readAt = now
            }
        }
    }

    /// Applies a change to the store and to the visible rows without reordering the list.
    private func update(_ id: Int64, _ change: (inout ClusterSummary, Date) async throws -> Void) async {
        guard var summary = (stories.first { $0.id == id } ?? pulse.first { $0.id == id })?.summary else { return }
        let wasRead = summary.isRead
        do {
            try await change(&summary, Date())
        } catch {
            loadError = "Could not save that change."
            return
        }
        if let index = stories.firstIndex(where: { $0.id == id }) { stories[index].summary = summary }
        if let index = pulse.firstIndex(where: { $0.id == id }) {
            if summary.isRead { pulse.remove(at: index) } else { pulse[index].summary = summary }
        }
        if wasRead != summary.isRead {
            // The badge counts the important stories only; recount rather than guess.
            await recountUnread()
        }
    }

    private func recountUnread() async {
        guard let services else { return }
        let top = (try? await services.intelligence.rankedStories(
            StoryFilter(since: Date().addingTimeInterval(-Self.topWindow)), limit: Self.importantCount
        )) ?? []
        let unread = top.filter { !$0.summary.isRead }
        unreadTopCount = unread.count
        pulse = unread.prefix(5).map { StoryItem(summary: $0.summary, reasons: $0.reasons) }
    }

    func toggleSaved(_ id: Int64? = nil) async {
        guard let services, let id = id ?? selection else { return }
        await update(id) { summary, now in
            let saved = !summary.isSaved
            try await services.clusters.setSaved(saved, clusterID: id, at: now)
            summary.savedAt = saved ? now : nil
        }
    }

    func toggleFavourite(_ id: Int64? = nil) async {
        guard let services, let id = id ?? selection else { return }
        await update(id) { summary, _ in
            let favourite = !summary.isFavourite
            try await services.clusters.setFavourite(favourite, clusterID: id)
            summary.isFavourite = favourite
        }
    }

    func markSelectedUnread() async {
        guard let services, let id = selection else { return }
        await update(id) { summary, now in
            try await services.clusters.setRead(false, clusterID: id, at: now)
            summary.readAt = nil
        }
    }

    /// Marks every story in the current list read: the section, source, search and filters as shown.
    func markAllRead() async {
        guard let services else { return }
        let unread = stories.filter { !$0.summary.isRead }.map(\.id)
        guard !unread.isEmpty else { return }
        let now = Date()
        do {
            try await services.clusters.markRead(clusterIDs: unread, at: now)
        } catch {
            loadError = "Could not mark the stories read."
            return
        }
        for index in stories.indices where stories[index].summary.readAt == nil {
            stories[index].summary.readAt = now
        }
        await recountUnread()
        await refreshWidgets()
    }

    // MARK: - Moving through the list from the keyboard

    func selectNext() {
        guard !stories.isEmpty else { return }
        guard let index = stories.firstIndex(where: { $0.id == selection }) else { selection = stories.first?.id; return }
        selection = stories[min(index + 1, stories.count - 1)].id
    }

    func selectPrevious() {
        guard !stories.isEmpty else { return }
        guard let index = stories.firstIndex(where: { $0.id == selection }) else { selection = stories.first?.id; return }
        selection = stories[max(index - 1, 0)].id
    }

    /// The next unread story below the current one, or the first unread one from the top.
    func selectNextUnread() {
        let start = stories.firstIndex(where: { $0.id == selection }).map { $0 + 1 } ?? 0
        let next = stories[min(start, stories.count)...].first { !$0.summary.isRead } ?? stories.first { !$0.summary.isRead && $0.id != selection }
        if let next { selection = next.id }
    }

    func toggleReadSelected() async {
        guard let item = selectedItem else { return }
        if item.summary.isRead { await markSelectedUnread() } else { await markRead(item.id) }
    }

    var hasUnreadInList: Bool {
        stories.contains { !$0.summary.isRead }
    }

    // MARK: - Folders

    func setFolder(_ folder: String?, source: Source) async {
        guard let services else { return }
        try? await services.sources.setFolder(folder, sourceID: source.id)
        await foldersChanged()
    }

    func renameFolder(_ name: String, to newName: String) async {
        guard let services else { return }
        let cleaned = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned != name else { return }
        try? await services.sources.renameFolder(name, to: cleaned)
        if selectedFolder == name { selectedFolder = cleaned }
        // Widgets showing the folder follow the new name.
        for item in widgets where item.instance.settings["view"] == .string(WidgetViews.folder(name)) {
            var instance = item.instance
            instance.settings["view"] = .string(WidgetViews.folder(cleaned))
            try? await services.widgetInstances.save(instance)
        }
        await foldersChanged()
    }

    func removeFolder(_ name: String) async {
        guard let services else { return }
        try? await services.sources.removeFolder(name)
        if section == .folder, selectedFolder == name { section = .overview }
        await foldersChanged()
    }

    private func foldersChanged() async {
        guard let services else { return }
        sources = (try? await services.sources.allSources()) ?? sources
        await reload()
    }

    /// What a story widget's header can switch to: the app's own lists, then every folder.
    var widgetViewOptions: [(id: String, label: String)] {
        WidgetViews.fixed + folders.map { (WidgetViews.folder($0), $0) }
    }

    // MARK: - Source activity

    /// When each source last published a story CraftPeep has stored. Read for the Sources settings.
    private(set) var newestStory: [Int64: Date] = [:]

    func loadSourceActivity() async {
        guard let services else { return }
        newestStory = (try? await services.sources.newestStoryDates()) ?? [:]
        sources = (try? await services.sources.allSources()) ?? sources
    }

    /// Enabled, fetching without errors, but nothing new for a month: candidates for switching off.
    static let quietAfter: TimeInterval = 30 * 86_400

    func isQuiet(_ source: Source) -> Bool {
        guard source.enabled, source.failCount == 0, source.lastOKAt != nil else { return false }
        guard let newest = newestStory[source.id] else { return true }
        return newest.timeIntervalSinceNow < -Self.quietAfter
    }

    // MARK: - OPML

    /// Adds the feeds an OPML file lists and says what happened, in a sentence or two.
    func importOPML(_ data: Data) async -> String {
        guard let services else { return "CraftPeep is not running." }
        let feeds: [OPMLFeed]
        do {
            feeds = try OPML.parse(data)
        } catch {
            return "That file is not an OPML subscription list."
        }
        let plan = OPML.plan(feeds)
        var added = 0
        var present = 0
        for definition in plan.definitions {
            if (try? await services.sources.addUserSource(definition)) == true {
                added += 1
            } else {
                present += 1
                // A feed you already had takes the file's folder if it was not in one.
                if let folder = definition.folder, let existing = sources.first(where: { $0.url == definition.url }), existing.folder == nil {
                    try? await services.sources.setFolder(folder, sourceID: existing.id)
                }
            }
        }
        sources = (try? await services.sources.allSources()) ?? sources
        // New sources are due at once; fetch them without making the caller wait.
        if added > 0 { Task { await refresh(onlyDue: true) } }

        var parts = [added == 1 ? "Added 1 feed." : "Added \(added) feeds."]
        if present > 0 { parts.append("\(present) were already in your sources.") }
        if plan.upgradedToHTTPS > 0 { parts.append("\(plan.upgradedToHTTPS) listed with plain http will be tried over https.") }
        if !plan.skipped.isEmpty { parts.append("Skipped \(plan.skipped.count) that are not web addresses.") }
        if added > 0 { parts.append("They start as Unverified; choose how far to trust each one from the menu beside it.") }
        return parts.joined(separator: " ")
    }

    func exportOPML() -> Data {
        OPML.document(for: sources)
    }

    func markRead(_ id: Int64) async {
        guard let services else { return }
        await update(id) { summary, now in
            try await services.clusters.setRead(true, clusterID: id, at: now)
            summary.readAt = now
        }
    }

    func openSelected() {
        if let url = selectedItem?.summary.url { Self.openWebLink(url) }
    }

    func openSelectedDiscussion() {
        if let url = selectedItem?.summary.discussionURL { Self.openWebLink(url) }
    }

    /// Stored links are already limited to the web; check again at the point of use.
    static func openWebLink(_ string: String) {
        guard let url = URL(string: string), let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: - Developer Radar

    /// Asks GitHub for candidates if enough time has passed since the last request. A handful of
    /// requests a few times a day; nothing is sent for stories or AI here.
    func refreshRadar() async {
        guard let services else { return }
        if let report = try? await services.github.refreshIfDue(), report.ran {
            if section == .radar { await reloadRadar() }
            await refreshWidgets()
        }
    }

    private func reloadRadar() async {
        guard let services else { return }
        let now = Date()
        let histories = (try? await services.repositories.histories(
            seenSince: now.addingTimeInterval(-3 * 86_400), baselineSince: now.addingTimeInterval(-7 * 86_400)
        )) ?? []
        let ranked = RepositoryRanker.rank(histories, now: now)
        repositoryLanguages = Array(Set(ranked.compactMap(\.repository.language))).sorted()
        if let language = repositoryLanguage, !repositoryLanguages.contains(language) { repositoryLanguage = nil }

        let query = searchText.trimmingCharacters(in: .whitespaces).lowercased()
        repositories = ranked.filter { item in
            (repositoryLanguage == nil || item.repository.language == repositoryLanguage)
                && (query.isEmpty
                    || item.repository.fullName.lowercased().contains(query)
                    || item.repository.description?.lowercased().contains(query) == true
                    || item.repository.topics.contains { $0.lowercased().contains(query) })
        }
        radarUpdated = await services.github.lastSuccess()
        radarError = await services.github.lastError()
        if let selectedRepositoryID, !repositories.contains(where: { $0.id == selectedRepositoryID }) { self.selectedRepositoryID = nil }
        sources = (try? await services.sources.allSources()) ?? sources
    }

    func releaseFeedURL(for repository: Repository) -> String {
        "https://github.com/\(repository.fullName)/releases.atom"
    }

    func isFollowingReleases(of repository: Repository) -> Bool {
        let url = releaseFeedURL(for: repository)
        return sources.contains { $0.url == url }
    }

    /// Adds the repository's own release feed as a source, so new versions arrive as stories.
    func followReleases(of repository: Repository) async -> String? {
        guard let services else { return "CraftPeep is not running." }
        let definition = SourceDefinition(
            kind: .rss, name: "\(repository.fullName) releases", url: releaseFeedURL(for: repository),
            siteURL: repository.url,
            // A project's release feed on github.com is published by the project itself.
            tier: .official, topics: ["dev"], refreshSeconds: 3600
        )
        do {
            guard try await services.sources.addUserSource(definition) else { return "You already follow these releases." }
        } catch {
            return "Could not follow the releases."
        }
        await refresh(onlyDue: true)
        sources = (try? await services.sources.allSources()) ?? sources
        return nil
    }

    // MARK: - Desktop widgets

    /// Gives a widget the same stories, ranking and mutes the main window uses.
    private struct StoreStories: WidgetStorySource {
        let intelligence: IntelligenceService

        func stories(_ filter: StoryFilter, ranked: Bool, limit: Int) async throws -> [ClusterSummary] {
            let found = ranked
                ? try await intelligence.rankedStories(filter, limit: limit)
                : try await intelligence.latestStories(filter, limit: limit)
            return found.map(\.summary)
        }
    }

    private struct StoreRepositories: WidgetRepositorySource {
        let store: any RepositoryStore

        func repositories(language: String?, limit: Int) async throws -> [RisingRepository] {
            let now = Date()
            let histories = try await store.histories(
                seenSince: now.addingTimeInterval(-3 * 86_400), baselineSince: now.addingTimeInterval(-7 * 86_400)
            )
            return Array(RepositoryRanker.rank(histories, now: now).filter { language == nil || $0.repository.language == language }.prefix(limit))
        }
    }

    /// The topics already detected, each with its best-covered story to open.
    private struct DetectedTopics: WidgetTopicSource {
        let topics: [WidgetTopic]
        func topics(limit: Int) async throws -> [WidgetTopic] { Array(topics.prefix(limit)) }
    }

    private func widgetTopics() async -> [WidgetTopic] {
        guard let services else { return [] }
        let leads = Set(developingTopics.compactMap(\.clusterIDs.first))
        let summaries = (try? await services.clusters.summaries(StoryFilter(since: .distantPast, clusterIDs: leads))) ?? []
        return developingTopics.map { topic in
            let lead = summaries.first { $0.id == topic.clusterIDs.first }
            return WidgetTopic(label: topic.label, storyCount: topic.recentCount, sourceCount: topic.reporterCount,
                               surge: topic.surge, headline: lead?.headline, url: lead?.url)
        }
    }

    private func resolve(_ definition: WidgetDefinition, settings: [String: WidgetSettingValue], size: WidgetSize) async -> (DesktopWidgetState, [String: Int64], String?) {
        guard let services else { return (.failed("CraftPeep is not running."), [:], nil) }
        let usesTopics = definition.data?.values.contains { $0.from == "topics" } == true
        let snapshot = await WidgetRuntime.resolve(
            definition,
            settings: WidgetRuntime.values(settings),
            source: StoreStories(intelligence: services.intelligence),
            repositories: StoreRepositories(store: services.repositories),
            topics: DetectedTopics(topics: usesTopics ? await widgetTopics() : []),
            usage: AppUsage(images: images, database: databaseURL, history: memoryReadings),
            subjects: ["ai": Subjects.ai]
        )
        widgetPictures.merge(snapshot.pictures) { _, new in new }
        widgetCovers.merge(snapshot.covers) { _, new in new }
        // Remember which story each link belongs to, so opening one can mark it read.
        var links: [String: Int64] = [:]
        if case .object(let data)? = snapshot.variables["data"] {
            for case .array(let rows) in data.values {
                for case .object(let row) in rows {
                    if case .string(let url)? = row["url"], case .number(let id)? = row["id"], row["headline"] != nil { links[url] = Int64(id) }
                }
            }
        }
        let glance = WidgetRuntime.glance(for: definition, scope: snapshot.scope)
        let result = RenderTree.build(definition, size: size, scope: snapshot.scope)
        let usesRepositories = definition.data?.values.contains { $0.from == "repositories" } == true
        if let issue = snapshot.issues.first ?? result.issues.first {
            return (.failed(issue), links, nil)
        } else if snapshot.hasNoResults {
            let message = usesTopics ? "Nothing is developing right now. A topic appears when many separate stories suddenly mention it."
                : usesRepositories ? "No repositories match yet." : Self.emptyStoriesMessage(view: Self.view(in: snapshot))
            return (.empty(message), links, glance)
        } else if let root = result.root {
            var asOf = lastUpdated
            if usesRepositories {
                let fetched = await services.github.lastSuccess()
                asOf = fetched
            }
            return (.ready(root, asOf: asOf, unread: Self.unreadCount(in: snapshot)), links, glance)
        }
        return (.failed("The widget has nothing to draw."), links, nil)
    }

    /// The view a widget's settings ask for, such as "saved" or "folder:Trends".
    private static func view(in snapshot: WidgetSnapshot) -> String {
        if case .object(let settings)? = snapshot.variables["settings"], case .string(let view)? = settings["view"] { return view }
        return "overview"
    }

    /// Says why a story widget is empty, in terms of the view it shows.
    nonisolated static func emptyStoriesMessage(view: String) -> String {
        switch view {
        case "saved": "Nothing saved yet. Use Read Later on a story (S) to keep it here."
        case "latest": "No stories in the last two weeks."
        case let folder where folder.hasPrefix("folder:"): "No stories from \(folder.dropFirst(7)) in the last two weeks."
        default: "No stories here in the last three days."
        }
    }

    /// Picture references widgets have been given, and the addresses they stand for.
    private(set) var widgetPictures: [String: String] = [:]
    /// Generated covers for stories widgets show without a picture.
    private(set) var widgetCovers: [String: WidgetCover] = [:]

    /// How widgets draw a picture reference: through the same loader, limits and setting as the main window.
    var widgetPictureProvider: WidgetPictureProvider {
        WidgetPictureProvider { [weak self] reference, points in
            let cover = self?.widgetCovers[reference]
            let placeholder = StoryCover(source: cover?.source ?? "", symbol: cover?.symbol)
            if let address = self?.widgetPictures[reference] {
                return AnyView(FeedPicture(address: address, points: points) { placeholder })
            }
            return AnyView(placeholder)
        }
    }

    /// Recomputes every desktop widget and makes the windows on screen match what is stored.
    func refreshWidgets() async {
        guard let services else { return }
        await loadGalleryIfNeeded()
        await migrateLegacyWidgetPreference()

        var instances = (try? await services.widgetInstances.allInstances()) ?? []
        // News widgets made before views existed had a "subject" setting; carry it over once.
        for index in instances.indices where instances[index].settings["view"] == nil && instances[index].settings["subject"] != nil {
            instances[index].settings["view"] = .string(instances[index].settings["subject"] == .string("ai") ? "ai" : "overview")
            instances[index].settings["subject"] = nil
            try? await services.widgetInstances.save(instances[index])
        }
        var items: [DesktopWidgetItem] = []
        var links: [String: Int64] = [:]
        for instance in instances {
            // A widget whose definition this version does not ship is skipped, not deleted.
            guard let definition = gallery.first(where: { $0.id == instance.widgetID }) else { continue }
            let size = WidgetSize(rawValue: instance.size) ?? .medium
            let (state, found, glance) = await resolve(definition, settings: instance.settings, size: size)
            links.merge(found) { first, _ in first }
            items.append(DesktopWidgetItem(instance: instance, definition: definition, state: state, glance: glance))
        }
        widgets = items
        widgetStoryIDs = links
        widgetController.locked = widgetsLocked
        widgetController.iconClearance = iconClearance
        widgetController.onTidyLeftover = { [weak self] count in self?.tidyNotice.show(leftover: count) }
        widgetController.hidden = widgetsHidden
        widgetController.onUndoArrangeChange = { [weak self] available in self?.canUndoArrange = available }
        hasPreviousWidgetLayout = previousLayoutURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        if savedDesktops.isEmpty { loadSavedDesktops() }
        widgetController.sync(model: self, items: items)
    }

    /// Draws each gallery widget once with its default settings, for the previews in Settings.
    func loadGalleryPreviews() async {
        await loadGalleryIfNeeded()
        var previews: [String: DesktopWidgetState] = [:]
        for definition in gallery {
            previews[definition.id] = await resolve(definition, settings: [:], size: .medium).0
        }
        galleryPreviews = previews
    }

    /// One widget drawn with chosen settings and size, without putting it on the desktop.
    func preview(_ definition: WidgetDefinition, size: WidgetSize, settings: [String: WidgetSettingValue] = [:]) async -> DesktopWidgetState {
        await resolve(definition, settings: settings, size: size).0
    }

    func addWidget(_ definition: WidgetDefinition) async {
        guard let services else { return }
        try? await services.widgetInstances.save(
            WidgetInstance(id: UUID().uuidString, widgetID: definition.id, size: WidgetSize.medium.rawValue, createdAt: Date())
        )
        await refreshWidgets()
    }

    func removeWidget(_ id: String) async {
        guard let services else { return }
        try? await services.widgetInstances.delete(instanceID: id)
        await refreshWidgets()
    }

    private func updateWidget(_ id: String, refresh: Bool = true, _ change: (inout WidgetInstance) -> Void) async {
        guard let services, var instance = widgets.first(where: { $0.id == id })?.instance else { return }
        change(&instance)
        try? await services.widgetInstances.save(instance)
        if refresh {
            await refreshWidgets()
        } else if let index = widgets.firstIndex(where: { $0.id == id }) {
            widgets[index].instance = instance
        }
    }

    func setWidgetAppearance(_ id: String, style: WidgetStyle? = nil, tint: WidgetTint? = nil) async {
        // Appearance changes nothing about the data, so the store is updated without re-resolving.
        await updateWidget(id, refresh: false) { instance in
            if let style { instance.style = style.rawValue }
            if let tint { instance.tint = tint.rawValue }
        }
    }

    func setWidgetSize(_ id: String, _ size: WidgetSize) async {
        await updateWidget(id) { $0.size = size.rawValue }
    }

    func setWidgetTextSize(_ id: String, _ textSize: WidgetTextScale) async {
        await updateWidget(id) { $0.textSize = textSize.rawValue }
    }

    func setWidgetSetting(_ id: String, key: String, value: WidgetSettingValue) async {
        await updateWidget(id) { $0.settings[key] = value }
    }

    /// Called when the user has dragged a widget, or one display's copy of it. Stored quietly; nothing
    /// needs redrawing.
    func widgetMoved(_ id: String, to origin: CGPoint, display: String? = nil) async {
        guard let current = widgets.first(where: { $0.id == id })?.instance else { return }
        let point = [Double(origin.x), Double(origin.y)]
        if let display {
            guard current.placements[display] != point else { return }
            await updateWidget(id, refresh: false) { $0.placements[display] = point }
        } else {
            guard current.x != point[0] || current.y != point[1] else { return }
            await updateWidget(id, refresh: false) {
                $0.x = point[0]
                $0.y = point[1]
            }
        }
    }

    /// Floats a widget above other windows, or returns it to the desktop. Leaving the top also ends
    /// Click Through, which only makes sense there.
    /// Whether a widget can be turned on for the menu bar (or, with `inMenuBar` false, the notch shelf):
    /// it is on already, or there is room.
    func canShowWidget(_ id: String, inMenuBar: Bool) -> Bool {
        guard let instance = widgets.first(where: { $0.id == id })?.instance else { return false }
        if inMenuBar ? instance.inMenuBar : instance.inNotch { return true }
        return WidgetSurfaces.hasRoom(inMenuBar: inMenuBar, among: widgets.map(\.instance))
    }

    func setWidgetInMenuBar(_ id: String, _ on: Bool) async {
        markSeen(.menuBarWidgets)
        guard !on || canShowWidget(id, inMenuBar: true) else { return }
        await updateWidget(id, refresh: false) { $0.inMenuBar = on }
    }

    func setWidgetInNotch(_ id: String, _ on: Bool) async {
        markSeen(.notchShelf)
        guard !on || canShowWidget(id, inMenuBar: false) else { return }
        await updateWidget(id, refresh: false) { $0.inNotch = on }
    }

    /// True when some display has a notch for the shelf to open from.
    var hasNotch: Bool { notchShelf.hasNotch }

    /// Points kept clear on the right of the main display for desktop icons, unless the user changes it:
    /// about one column of Finder's standard 64-point icons with their labels.
    static let defaultIconClearance: CGFloat = 120
    static let iconClearanceRange: ClosedRange<Double> = 0...480

    /// How wide the strip kept clear for desktop icons is. Remembered between launches.
    private(set) var iconClearance = UserDefaults.standard.object(forKey: "widgets.iconClearance") as? Double
        ?? Double(AppModel.defaultIconClearance)

    func setIconClearance(_ points: Double) {
        let value = min(max(points, Self.iconClearanceRange.lowerBound), Self.iconClearanceRange.upperBound)
        iconClearance = value
        UserDefaults.standard.set(value, forKey: "widgets.iconClearance")
        widgetController.iconClearance = value
        clearanceOutline.show(width: value)
    }

    #if DEBUG
    func debugWidgetLayout() -> String { widgetController.debugLayout() }
    #endif

    /// Shows the strip on the desktop without changing it, when the user starts adjusting it.
    func showIconClearance() { clearanceOutline.show(width: iconClearance) }

    /// Whether the notch shelf is switched on at all. Remembered between launches.
    private(set) var notchShelfEnabled = UserDefaults.standard.object(forKey: "widgets.notchShelf") as? Bool ?? true

    func setNotchShelfEnabled(_ on: Bool) {
        markSeen(.notchShelf)
        notchShelfEnabled = on
        UserDefaults.standard.set(on, forKey: "widgets.notchShelf")
        notchShelf.sync(model: self, items: widgets)
    }

    /// Opens the notch shelf as if the pointer had rested on the notch, for checking it without a pointer.
    func openNotchShelf() { notchShelf.open() }

    func setWidgetKeepsOnTop(_ id: String, _ onTop: Bool) async {
        await updateWidget(id, refresh: false) { instance in
            instance.layer = onTop ? "top" : "desktop"
            if !onTop { instance.clickThrough = false }
        }
        widgetController.sync(model: self, items: widgets)
    }

    func setWidgetClicksThrough(_ id: String, _ through: Bool) async {
        await updateWidget(id, refresh: false) { instance in
            instance.clickThrough = through && instance.layer == "top"
        }
        widgetController.sync(model: self, items: widgets)
    }

    // MARK: Widget layout files

    /// Where the widgets replaced by the last import are kept, for Restore Previous Widgets.
    private var previousLayoutURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("CraftPeep/previous-widgets.\(WidgetLayoutFile.fileExtension)")
    }

    /// The widgets on the desktop as a layout file. Secret settings are left out.
    func widgetLayoutData() throws -> Data {
        try WidgetLayoutFile.export(widgets.map(\.instance), definitions: gallery)
    }

    /// Checks a layout file without changing anything.
    func planWidgetImport(_ data: Data) throws(WidgetLayoutFile.ImportError) -> WidgetLayoutFile.ImportPlan {
        try WidgetLayoutFile.plan(importing: data, definitions: gallery)
    }

    /// Adds a checked layout's widgets, or replaces the current ones with them. Replacing first keeps the
    /// current widgets in a file; if that cannot be written, nothing is replaced.
    func applyWidgetImport(_ plan: WidgetLayoutFile.ImportPlan, replacing: Bool) async throws {
        guard let services else { return }
        if replacing {
            guard let url = previousLayoutURL else { throw CocoaError(.fileNoSuchFile) }
            let current = try widgetLayoutData()
            try await Task.detached {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try current.write(to: url, options: .atomic)
            }.value
            for item in widgets { try await services.widgetInstances.delete(instanceID: item.id) }
        }
        for instance in plan.instances { try await services.widgetInstances.save(instance) }
        // Imported widgets may take the menu bar or notch past their limits; the oldest keep their places.
        let all = (try? await services.widgetInstances.allInstances()) ?? []
        for instance in WidgetSurfaces.overLimit(all) { try await services.widgetInstances.save(instance) }
        setWidgetsHidden(false)
        await refreshWidgets()
    }

    /// Brings back the widgets the last import replaced, keeping the present ones in their place so the
    /// restore can itself be undone the same way.
    func restorePreviousWidgetLayout() async throws {
        guard let url = previousLayoutURL else { return }
        let data = try await Self.readBounded(url, limit: WidgetLayoutFile.maximumBytes)
        try await applyWidgetImport(try planWidgetImport(data), replacing: true)
    }

    /// For widgets that have got into a mess: every widget comes back onto the main display, undocked,
    /// shown, unlocked and with Click Through off, and is then arranged. The layout before is kept for
    /// Restore Previous Widgets; if it cannot be kept, nothing is reset.
    func resetWidgets() async throws {
        guard let services, let url = previousLayoutURL else { return }
        let current = try widgetLayoutData()
        try await Task.detached {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try current.write(to: url, options: .atomic)
        }.value
        for item in widgets {
            var instance = item.instance
            instance.x = nil
            instance.y = nil
            instance.placements = [:]
            instance.docked = nil
            instance.clickThrough = false
            instance.inMenuBar = false
            instance.inNotch = false
            try await services.widgetInstances.save(instance)
        }
        setWidgetsLocked(false)
        setWidgetsHidden(false)
        widgetController.removeAllWindows()
        await refreshWidgets()
        await arrangeWidgets()
    }

    // MARK: Desktops

    private var desktopsDirectory: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("CraftPeep/Desktops", isDirectory: true)
    }

    private func desktopURL(_ name: String) -> URL? {
        desktopsDirectory?.appendingPathComponent("\(name).\(WidgetLayoutFile.fileExtension)")
    }

    func loadSavedDesktops() {
        guard let directory = desktopsDirectory,
              let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
            savedDesktops = []
            return
        }
        savedDesktops = files
            .filter { $0.pathExtension == WidgetLayoutFile.fileExtension }
            .map { $0.deletingPathExtension().lastPathComponent }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Saves the widgets on the desktop under a name. Returns the name used, or nil if nothing usable was given.
    func saveDesktop(named name: String) async throws -> String? {
        guard let clean = DesktopName.sanitized(name), let url = desktopURL(clean) else { return nil }
        let data = try widgetLayoutData()
        try await Task.detached {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        }.value
        loadSavedDesktops()
        return clean
    }

    /// Replaces the widgets with a saved desktop. The current ones are kept for Restore Previous Widgets.
    func switchToDesktop(named name: String) async throws {
        guard let url = desktopURL(name) else { return }
        try await switchDesktop(to: try await Self.readBounded(url, limit: WidgetLayoutFile.maximumBytes))
    }

    func switchToStarter(_ starter: StarterDesktops.Starter) async throws {
        try await switchDesktop(to: try starter.layoutData())
    }

    private func switchDesktop(to data: Data) async throws {
        let plan = try planWidgetImport(data)
        try await applyWidgetImport(plan, replacing: true)
        // A desktop with no positions (the starters) is laid out on the main display.
        if plan.instances.allSatisfy({ $0.x == nil && $0.y == nil && $0.docked == nil }) {
            await arrangeWidgets()
        }
    }

    /// Moves a saved desktop to the Trash.
    func deleteDesktop(named name: String) async throws {
        guard let url = desktopURL(name) else { return }
        try await Task.detached { try FileManager.default.trashItem(at: url, resultingItemURL: nil) }.value
        loadSavedDesktops()
    }

    /// Reads at most `limit` + 1 bytes, off the main actor, so an oversized file is refused as too large
    /// rather than read whole.
    nonisolated static func readBounded(_ url: URL, limit: Int) async throws -> Data {
        try await Task.detached {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            return try handle.read(upToCount: limit + 1) ?? Data()
        }.value
    }

    /// Called when a widget has been flicked off an edge: remembered as docked, with where it comes back to.
    func widgetDocked(_ id: String, side: DockSide, home: CGPoint) async {
        await updateWidget(id, refresh: false) { instance in
            instance.docked = side.rawValue
            instance.x = Double(home.x)
            instance.y = Double(home.y)
        }
        widgetController.sync(model: self, items: widgets)
    }

    func dockWidget(_ id: String, side: DockSide) async {
        await widgetController.dock(id, side: side)
    }

    /// Brings a docked widget back from the edge to where it was.
    func undockWidget(_ id: String) async {
        await updateWidget(id, refresh: false) { $0.docked = nil }
        widgetController.sync(model: self, items: widgets)
    }

    /// Lays the widgets on each display out in a grid from its top-right corner.
    func arrangeWidgets() async {
        widgetController.hidden = false
        setWidgetsHidden(false)
        await widgetController.arrange()
    }

    func undoArrangeWidgets() async {
        await widgetController.undoArrange()
    }

    func setWidgetsLocked(_ locked: Bool) {
        widgetsLocked = locked
        UserDefaults.standard.set(locked, forKey: "widgets.locked")
        widgetController.locked = locked
    }

    func setWidgetsHidden(_ hidden: Bool) {
        widgetsHidden = hidden
        UserDefaults.standard.set(hidden, forKey: "widgets.hidden")
        widgetController.hidden = hidden
    }

    /// Shows a widget on every connected display, or only where the user put it.
    func setWidgetDisplays(_ id: String, all: Bool) async {
        await updateWidget(id) { $0.displays = all ? "all" : "one" }
    }

    /// The first widget build kept one widget's choices in preferences. Carry them over once.
    private func migrateLegacyWidgetPreference() async {
        let defaults = UserDefaults.standard
        guard let services, defaults.bool(forKey: "widget.newsList.enabled") else { return }
        defaults.set(false, forKey: "widget.newsList.enabled")
        let origin = (defaults.string(forKey: "widget.newsList.origin") ?? "").split(separator: ",").compactMap { Double($0) }
        try? await services.widgetInstances.save(WidgetInstance(
            id: UUID().uuidString, widgetID: "com.craftpeep.news-list",
            settings: [
                "subject": .string(defaults.string(forKey: "widget.newsList.subject") == "ai" ? "ai" : "all"),
                "showSources": .bool(defaults.object(forKey: "widget.newsList.showSources") as? Bool ?? true)
            ],
            size: WidgetSize(rawValue: defaults.string(forKey: "widget.newsList.size") ?? "")?.rawValue ?? "medium",
            x: origin.count == 2 ? origin[0] : nil, y: origin.count == 2 ? origin[1] : nil, createdAt: Date()
        ))
    }

    // MARK: - Widget builder

    /// Asks the model to choose a widget and settings for a description. `editing` is the widget being
    /// changed, if any. Nothing is installed here: the result waits in `widgetSuggestion`.
    func suggestWidget(for request: String, editing instanceID: String? = nil) async {
        guard let services, !isBuildingWidget else { return }
        isBuildingWidget = true
        widgetBuilderMessage = nil
        widgetSuggestion = nil
        defer { isBuildingWidget = false }
        let current = instanceID.flatMap { id in widgets.first { $0.id == id }?.instance }
        do {
            switch try await services.widgetBuilder.propose(request: request, catalogue: gallery, current: current) {
            case .nothingFits(let reason):
                widgetBuilderMessage = "No widget does that yet. \(reason)"
            case .proposal(let proposal):
                guard let definition = gallery.first(where: { $0.id == proposal.widgetID }) else {
                    widgetBuilderMessage = "The suggestion named a widget this version does not have."
                    return
                }
                let (preview, _, _) = await resolve(definition, settings: proposal.settings, size: proposal.size)
                widgetSuggestion = WidgetSuggestion(proposal: proposal, definition: definition, preview: preview, replacing: current?.id)
            }
        } catch {
            widgetBuilderMessage = Self.message(for: error)
        }
        await refreshAIStatus()
    }

    func acceptWidgetSuggestion() async {
        guard let services, let suggestion = widgetSuggestion else { return }
        widgetSuggestion = nil
        if let id = suggestion.replacing, let existing = widgets.first(where: { $0.id == id })?.instance {
            if existing.widgetID == suggestion.proposal.widgetID {
                var updated = existing
                updated.settings = suggestion.proposal.settings
                updated.size = suggestion.proposal.size.rawValue
                try? await services.widgetInstances.save(updated)
            } else {
                // A different kind of widget takes the old one's place on the desktop.
                try? await services.widgetInstances.delete(instanceID: id)
                try? await services.widgetInstances.save(WidgetInstance(
                    id: UUID().uuidString, widgetID: suggestion.proposal.widgetID, settings: suggestion.proposal.settings,
                    size: suggestion.proposal.size.rawValue, x: existing.x, y: existing.y, createdAt: Date()
                ))
            }
        } else {
            try? await services.widgetInstances.save(WidgetInstance(
                id: UUID().uuidString, widgetID: suggestion.proposal.widgetID, settings: suggestion.proposal.settings,
                size: suggestion.proposal.size.rawValue, createdAt: Date()
            ))
        }
        await refreshWidgets()
    }

    func discardWidgetSuggestion() {
        widgetSuggestion = nil
        widgetBuilderMessage = nil
    }

    /// Unread stories in a widget's data, for the badge in its header.
    private static func unreadCount(in snapshot: WidgetSnapshot) -> Int {
        guard case .object(let data)? = snapshot.variables["data"] else { return 0 }
        var count = 0
        for case .array(let rows) in data.values {
            for case .object(let row) in rows where row["headline"] != nil && row["isRead"] == .bool(false) { count += 1 }
        }
        return count
    }

    func perform(_ action: RenderAction) {
        switch action {
        case .openURL(let url):
            Self.openWebLink(url)
            if let id = widgetStoryIDs[url] { Task { await markRead(id); await refreshWidgets() } }
        case .copy(let text):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        case .refresh:
            Task { await refresh() }
        case .clear(.memory):
            Task {
                await images.clearMemory()
                await refreshUsageWidgets()
            }
        case .clear(.pictures):
            Task {
                await images.removeAll()
                await refreshUsageWidgets()
            }
        }
    }

    // MARK: - AI

    var isAIEnabled: Bool { AIPreferences.current().isEnabled }

    func refreshAIStatus() async {
        guard let services else { return }
        savedKeyKinds = await AIGateway.savedKeyKinds(in: services.secrets)
        aiUsageToday = (try? await services.usage.totals(since: Calendar.current.startOfDay(for: Date()))) ?? AIUsageTotals()
        briefing = try? await services.briefings.todaysBriefing()
    }

    func summariseSelected() async {
        guard let services, let item = selectedItem, !isSummarising else { return }
        isSummarising = true
        summaryError = nil
        defer { isSummarising = false }
        do {
            let written = try await services.summaries.summarise(item.summary)
            if selection == item.id { summary = written }
        } catch {
            if selection == item.id { summaryError = Self.message(for: error) }
        }
        await refreshAIStatus()
    }

    func writeBriefing() async {
        guard let services, !isWritingBriefing else { return }
        isWritingBriefing = true
        briefingError = nil
        defer { isWritingBriefing = false }
        do {
            // The app chooses the stories; the model only explains them.
            let ranked = try await services.intelligence.rankedStories(
                StoryFilter(since: Date().addingTimeInterval(-36 * 3600)), limit: 14
            )
            briefing = try await services.briefings.generate(from: ranked.map(\.summary))
        } catch {
            briefingError = Self.message(for: error)
        }
        await refreshAIStatus()
    }

    /// Writes today's briefing once, after seven in the morning, if the user asked for that.
    private func writeBriefingIfDue() async {
        guard AIPreferences.current().isEnabled, AIPreferences.automaticBriefing, briefing == nil, briefingError == nil,
              Calendar.current.component(.hour, from: Date()) >= 7 else { return }
        await writeBriefing()
    }

    func story(for clusterID: Int64) -> StoryItem? {
        stories.first { $0.id == clusterID }
    }

    /// Returns a message when the key could not be stored.
    func saveKey(_ key: String, for kind: ProviderKind) async -> String? {
        guard let services else { return "CraftPeep is not running." }
        do {
            try await AIGateway.storeKey(key.trimmingCharacters(in: .whitespacesAndNewlines), for: kind, in: services.secrets)
        } catch {
            return "The Keychain did not accept the key."
        }
        await refreshAIStatus()
        return nil
    }

    func removeKey(for kind: ProviderKind) async {
        guard let services else { return }
        try? await AIGateway.storeKey(nil, for: kind, in: services.secrets)
        await refreshAIStatus()
    }

    func testAIConnection() async -> String {
        guard let services else { return "CraftPeep is not running." }
        defer { Task { await refreshAIStatus() } }
        do {
            let response = try await services.gateway.complete(AIRequest(
                feature: .connectionTest, system: "This is a connection test.", user: "Reply with the single word OK.",
                maxOutputTokens: 2_000, effort: .low
            ))
            return "Connected. \(response.model) replied."
        } catch {
            return Self.message(for: error)
        }
    }

    private static func message(for error: any Error) -> String {
        (error as? ProviderError)?.description ?? "Something went wrong. \(error.localizedDescription)"
    }

    // MARK: - Settings actions

    /// The user's judgement of how authoritative a source is. Stored stories are re-labelled straight away,
    /// so support levels and ranking reflect it.
    func setTier(_ tier: SourceTier, source: Source) async {
        guard let services else { return }
        try? await services.sources.setTier(tier, sourceID: source.id)
        try? await services.intelligence.reclassify(since: Date().addingTimeInterval(-Self.latestWindow))
        await reload()
    }

    /// Lets one feed use plain http, for sites that offer nothing else, and fetches it again at once.
    func setAllowsInsecureHTTP(_ allowed: Bool, source: Source) async {
        guard let services else { return }
        try? await services.sources.setAllowsInsecureHTTP(allowed, sourceID: source.id)
        if allowed {
            if !source.enabled { try? await services.sources.setEnabled(true, sourceID: source.id) }
            await refresh(onlyDue: true)
        }
        sources = (try? await services.sources.allSources()) ?? sources
    }

    // MARK: - Housekeeping

    /// Where the stories database lives, for its size in the App Usage widget.
    private var databaseURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("CraftPeep/craftpeep.sqlite")
    }

    /// Pictures unused this long are removed from disk at launch.
    private static let unusedPictureAge: TimeInterval = 30 * 86_400
    private static let usageTick: Duration = .seconds(60)
    private var memoryPressure: DispatchSourceMemoryPressure?
    /// One memory reading a minute for the last hour, for the App Usage graph. Kept in memory only.
    private var memoryReadings: [Int] = []

    #if DEBUG
    func recordMemoryReadingForSnapshot() { recordMemoryReading() }
    #endif

    private func recordMemoryReading() {
        guard let reading = AppUsage.footprint() else { return }
        memoryReadings.append(reading)
        if memoryReadings.count > 60 { memoryReadings.removeFirst(memoryReadings.count - 60) }
    }

    /// Keeps CraftPeep's own caches in bounds without the user doing anything: the disk limit from
    /// Settings, pictures unused for 30 days removed at launch, and decoded pictures freed whenever
    /// macOS reports memory pressure. Also keeps an App Usage widget's figures current.
    private func runHousekeeping() async {
        await images.setDiskLimit(PictureCacheLimit.current.bytes)
        await images.removeUnused(since: Date().addingTimeInterval(-Self.unusedPictureAge))

        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                Task {
                    await self.images.clearMemory()
                    await self.refreshUsageWidgets()
                }
            }
        }
        source.activate()
        memoryPressure = source

        recordMemoryReading()
        while !Task.isCancelled {
            try? await Task.sleep(for: Self.usageTick, tolerance: .seconds(10))
            recordMemoryReading()
            await refreshUsageWidgets()
        }
    }

    /// Applies a new picture cache limit from Settings.
    func setPictureCacheLimit(_ limit: PictureCacheLimit) async {
        UserDefaults.standard.set(limit.rawValue, forKey: PictureCacheLimit.storageKey)
        await images.setDiskLimit(limit.bytes)
        await refreshUsageWidgets()
    }

    /// Re-reads only the App Usage widgets on screen; the others have not changed.
    func refreshUsageWidgets() async {
        guard widgets.contains(where: { $0.definition.data?.values.contains { $0.from == "usage" } == true }) else { return }
        var items = widgets
        for index in items.indices where items[index].definition.data?.values.contains(where: { $0.from == "usage" }) == true {
            let size = WidgetSize(rawValue: items[index].instance.size) ?? .medium
            let (state, _, glance) = await resolve(items[index].definition, settings: items[index].instance.settings, size: size)
            items[index].state = state
            items[index].glance = glance
        }
        widgets = items
        widgetController.sync(model: self, items: items)
    }

    /// CraftPeep's own memory and disk use, measured when a widget asks.
    private struct AppUsage: WidgetUsageSource {
        let images: ImageStore
        let database: URL?
        let history: [Int]

        func usage() async -> WidgetUsage {
            let now = Self.footprint()
            // The graph ends at the figure shown beside it.
            return WidgetUsage(
                memory: now,
                picturesInMemory: await images.memoryUsage(),
                pictureCache: await images.diskUsage(),
                pictureCacheLimit: await images.diskLimit,
                database: database.map(Self.databaseSize),
                memoryHistory: history + (now.map { [$0] } ?? [])
            )
        }

        /// The memory macOS charges to this app, as Activity Monitor's Memory column shows it.
        static func footprint() -> Int? {
            var info = task_vm_info_data_t()
            var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
            let result = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                    task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
                }
            }
            return result == KERN_SUCCESS ? Int(info.phys_footprint) : nil
        }

        /// The database with its write-ahead log and shared-memory file.
        static func databaseSize(_ url: URL) -> Int {
            ["", "-wal", "-shm"].reduce(0) { total, suffix in
                let path = url.path + suffix
                let size = (try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? Int
                return total + (size ?? 0)
            }
        }
    }

    // MARK: - Trending alert

    private static let alertTick: Duration = .seconds(60)
    /// How long the alert waits for a refresh before choosing from what is already stored.
    private static let alertRefreshLimit: Duration = .seconds(120)

    private func runAlertScheduler() async {
        while !Task.isCancelled {
            if AlertPreferences.isEnabled,
               AlertPreferences.schedule.isDue(now: Date(), lastRun: AlertPreferences.lastRun, calendar: .current) {
                _ = await runTrendingAlert(test: false)
            }
            if AlertPreferences.isDigestEnabled,
               AlertPreferences.digestSchedule.isDue(now: Date(), lastRun: AlertPreferences.digestLastRun, calendar: .current) {
                _ = await runDailyUpdate(test: false)
            }
            try? await Task.sleep(for: Self.alertTick, tolerance: .seconds(10))
        }
    }

    /// Refreshes, picks the most covered new stories from the chosen sources and posts one notification.
    /// A test run ignores what was sent before, records nothing, and says so when nothing qualifies.
    /// Returns a line for Settings.
    func runTrendingAlert(test: Bool) async -> String {
        guard let services else { return "CraftPeep is not running." }
        guard !isRunningAlert else { return "The alert is already running." }
        isRunningAlert = true
        defer { isRunningAlert = false }
        let started = Date()
        // Marked first, so a slow refresh cannot let the next tick run the alert twice.
        if !test { AlertPreferences.lastRun = started }

        let chosen = Set(sources.filter { $0.enabled && $0.alertsEnabled }.map(\.id))
        guard !chosen.isEmpty else { return "Choose at least one source below." }
        guard await alertNotifier.requestPermission() else {
            return "macOS is not allowing CraftPeep's notifications. Turn them on in System Settings → Notifications."
        }

        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.refresh() }
            group.addTask { try? await Task.sleep(for: Self.alertRefreshLimit) }
            await group.next()
            group.cancelAll()
        }

        let now = Date()
        let selector = TrendingAlertSelector(strictness: AlertPreferences.strictness)
        do {
            let candidates = try await services.clusters.summaries(
                StoryFilter(since: now.addingTimeInterval(-selector.window), sourceIDs: chosen)
            )
            let sent = test ? [] : try await services.alerts.sentClusterIDs(since: now.addingTimeInterval(-7 * 86_400))
            let picked = selector.select(candidates, alreadySent: sent, now: now)
            // A developing topic counts when one of its stories comes from a chosen source.
            await refreshTopics(force: true)
            let candidateIDs = Set(candidates.map(\.id))
            let topics = developingTopics.filter { topic in
                topic.clusterIDs.contains(where: candidateIDs.contains)
                    && (test || !AlertPreferences.topicWasSent(topic.label, now: now))
            }
            guard let message = AlertMessage(stories: picked, topics: Array(topics.prefix(2))) else {
                guard test else { return "Nothing was trending enough at \(started.formatted(date: .omitted, time: .shortened))." }
                try await alertNotifier.post(
                    title: "Test alert from CraftPeep",
                    body: "Notifications work. No story from your chosen sources is trending enough right now.",
                    clusterID: nil, url: nil
                )
                return "Sent a test notification. Nothing qualifies right now."
            }
            try await alertNotifier.post(
                title: test ? "Test: \(message.title)" : message.title,
                body: message.body, clusterID: message.clusterID, url: picked.first?.url
            )
            if !test {
                try await services.alerts.recordSent(message.clusterIDs, at: now)
                for topic in topics.prefix(2) { AlertPreferences.recordTopic(topic.label, at: now) }
            }
            let count = picked.count + min(2, topics.count)
            return "Sent \(count == 1 ? "1 item" : "\(count) items") at \(now.formatted(date: .omitted, time: .shortened))."
        } catch {
            return "The alert could not be sent. \(error.localizedDescription)"
        }
    }

    /// The daily update: the five top unread stories of the last day and any developing topic, whatever
    /// their coverage. Returns a line for Settings.
    func runDailyUpdate(test: Bool) async -> String {
        guard let services else { return "CraftPeep is not running." }
        guard !isRunningAlert else { return "An alert is already running." }
        isRunningAlert = true
        defer { isRunningAlert = false }
        let started = Date()
        if !test { AlertPreferences.digestLastRun = started }
        guard await alertNotifier.requestPermission() else {
            return "macOS is not allowing CraftPeep's notifications. Turn them on in System Settings → Notifications."
        }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.refresh() }
            group.addTask { try? await Task.sleep(for: Self.alertRefreshLimit) }
            await group.next()
            group.cancelAll()
        }
        await refreshTopics(force: true)
        let now = Date()
        do {
            let ranked = try await services.intelligence.rankedStories(
                StoryFilter(since: now.addingTimeInterval(-24 * 3600)), limit: 30
            ).map(\.summary)
            let unread = ranked.filter { !$0.isRead }
            let top = Array((unread.isEmpty ? ranked : unread).prefix(5))
            guard let message = AlertMessage.dailyUpdate(stories: top, topics: Array(developingTopics.prefix(1)), now: now) else {
                return "Nothing new in the last day."
            }
            try await alertNotifier.post(title: message.title, body: message.body, clusterID: message.clusterID, url: top.first?.url)
            return "Sent the update at \(now.formatted(date: .omitted, time: .shortened))."
        } catch {
            return "The update could not be sent. \(error.localizedDescription)"
        }
    }

    /// A click on an alert: show the story in the main window, or open the original if it is not listed.
    func openFromAlert(clusterID: Int64, url: String?) {
        Task {
            if section != .overview { section = .overview }
            await reload()
            if stories.contains(where: { $0.id == clusterID }), let openMainWindow {
                openMainWindow()
                NSApp.activate()
                selection = clusterID
            } else if let url {
                Self.openWebLink(url)
            }
        }
    }

    func renameSource(_ source: Source, to name: String) async {
        guard let services else { return }
        try? await services.sources.setName(name, sourceID: source.id)
        sources = (try? await services.sources.allSources()) ?? sources
        await reload()
    }

    func setAlertsEnabled(_ enabled: Bool, source: Source) async {
        guard let services else { return }
        try? await services.sources.setAlertsEnabled(enabled, sourceID: source.id)
        sources = (try? await services.sources.allSources()) ?? sources
    }

    func setAlertsEnabled(_ enabled: Bool, folder: String) async {
        guard let services else { return }
        try? await services.sources.setAlertsEnabled(enabled, folder: folder)
        sources = (try? await services.sources.allSources()) ?? sources
    }

    func setEnabled(_ enabled: Bool, source: Source) async {
        guard let services else { return }
        try? await services.sources.setEnabled(enabled, sourceID: source.id)
        sources = (try? await services.sources.allSources()) ?? sources
    }

    /// Returns a message for the user when the feed cannot be added.
    func addFeed(name: String, url: String) async -> String? {
        guard let services else { return "CraftPeep is not running." }
        let trimmedURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parsed = URL(string: trimmedURL), parsed.scheme?.lowercased() == "https",
              let host = parsed.host(), !host.isEmpty else {
            return "Enter a full feed address starting with https://"
        }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let definition = SourceDefinition(
            kind: .rss,
            name: trimmedName.isEmpty ? host : String(trimmedName.prefix(80)),
            url: parsed.absoluteString,
            siteURL: "https://\(host)",
            // Nothing the user adds is trusted until they say so.
            tier: .unverified
        )
        do {
            guard try await services.sources.addUserSource(definition) else { return "That feed is already in your sources." }
        } catch {
            return "Could not add the feed."
        }
        await refresh(onlyDue: true)
        await reload()
        if let added = sources.first(where: { $0.url == definition.url }), let error = added.lastError {
            return "Added, but the first fetch failed: \(error)"
        }
        return nil
    }

    func removeSource(_ source: Source) async {
        guard let services, source.isUserAdded else { return }
        try? await services.sources.delete(sourceID: source.id)
        _ = try? await services.intelligence.process()
        await reload()
    }

    func setInterest(_ keyword: String, level: Interest.Level) async {
        guard let services else { return }
        try? await services.interests.set(Interest(keyword: keyword, level: level))
        await reload()
    }

    func removeInterest(_ interest: Interest) async {
        guard let services else { return }
        try? await services.interests.remove(keyword: interest.keyword)
        await reload()
    }
}

// MARK: - Page sources (ADR-015)

/// Where adding a page source has got to.
enum PageSetupState: Equatable {
    case idle
    case checking
    /// The page advertises feeds, which are offered instead; no page source is made.
    case foundFeeds(page: URL, feeds: [URL])
    case preview(PageSetupPreview)
    case failed(String)
}

struct PageSetupPreview: Equatable {
    let url: URL
    let name: String
    let rule: PageRule
    let sample: [RawItem]
    let shapeHash: String
    let bytes: Int
}

/// What reading a page found, made off the main actor and handed back as plain values.
private enum PageSetupResult: Sendable {
    case feeds([URL])
    case preview(PageRuleProposal, bytes: Int)
    case failed(String)
}

extension AppModel {
    /// Reads the page once (after robots.txt), offers any feed it advertises, and otherwise asks the model
    /// once how to read its list, then shows what that finds. Nothing is saved here.
    func checkPage(_ address: String) async {
        markSeen(.pageSources)
        guard let services, pageSetup != .checking else { return }
        let url: URL
        do {
            url = try PageAddress.check(address)
        } catch {
            pageSetup = .failed(error.description)
            return
        }
        pageSetup = .checking
        let aiReady = isAIEnabled
        let site = services.pageSites, fetcher = services.pageFetcher, proposer = services.pageRuleProposer
        // Fetching, resolving the host and parsing up to 2 MB of HTML all stay off the main actor.
        let task = Task.detached { () throws -> PageSetupResult in
            do {
                try await site.admit(url, now: Date(), ignoringInterval: true)
                let response = try await fetcher.fetch(url, accept: "text/html,application/xhtml+xml", maxBytes: PageFetcher.maximumBytes)
                guard (200..<300).contains(response.status) else { return .failed(IngestionError.httpStatus(response.status).description) }
                let document = try PageDocument(html: response.text, url: response.url)
                let feeds = document.feeds()
                if !feeds.isEmpty { return .feeds(feeds) }
                guard aiReady else {
                    return .failed("This page has no feed. Reading it needs AI once, to work out where its list is: switch on AI in the AI tab, then try again.")
                }
                return .preview(try await proposer.propose(for: document), bytes: response.data.count)
            } catch let refusal as PageSite.Refusal {
                return .failed(refusal.description)
            } catch let error as IngestionError {
                return .failed(error.description)
            } catch let failure as PageRuleProposer.Failure {
                return .failed(failure.description)
            }
        }
        let result: PageSetupResult
        do {
            result = try await task.value
        } catch {
            // AI errors (no key, budget reached, provider down) read as they do everywhere else.
            result = .failed(Self.message(for: error))
        }
        switch result {
        case .feeds(let feeds): pageSetup = .foundFeeds(page: url, feeds: feeds)
        case .preview(let proposal, let bytes):
            pageSetup = .preview(PageSetupPreview(url: url, name: proposal.name, rule: proposal.rule, sample: proposal.sample,
                                                  shapeHash: proposal.shapeHash, bytes: bytes))
        case .failed(let message): pageSetup = .failed(message)
        }
        await refreshAIStatus()
    }

    /// Saves the previewed page as a source, with its preview as the first stories.
    func savePageSource(name: String) async {
        guard let services, case .preview(let preview) = pageSetup else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let host = preview.url.host() ?? preview.url.absoluteString
        let definition = SourceDefinition(
            kind: .page, name: String((trimmed.isEmpty ? preview.name : trimmed).prefix(80)), url: preview.url.absoluteString,
            siteURL: "https://\(host)", tier: .unverified, refreshSeconds: 3600
        )
        do {
            guard let id = try await services.pageRules.addPageSource(definition, rule: preview.rule, shapeHash: preview.shapeHash, at: Date()) else {
                pageSetup = .failed("That page is already one of your sources.")
                return
            }
            if let source = try await services.sources.allSources().first(where: { $0.id == id }) {
                _ = try await services.ingestion.store(preview.sample, for: source, bytes: preview.bytes)
            }
        } catch {
            pageSetup = .failed("Could not add the page.")
            return
        }
        pageSetup = .idle
        _ = try? await services.intelligence.process()
        await reload()
    }

    /// Adds a feed the page advertised, through the ordinary feed path.
    func addDiscoveredFeed(_ feed: URL, name: String) async -> String? {
        let message = await addFeed(name: name, url: feed.absoluteString)
        if message == nil { pageSetup = .idle }
        return message
    }

    func cancelPageSetup() {
        pageSetup = .idle
    }
}

// MARK: - User widgets (ADR-015)

/// A widget file the model wrote, with a preview drawn from real data.
struct WrittenWidgetSuggestion: Equatable {
    let written: WrittenWidget
    let preview: DesktopWidgetState
    /// True when this changes an existing user widget rather than adding a new one.
    let isEdit: Bool
}

extension AppModel {
    /// The bundled widgets, then the user's own files that still pass the spec and the user widget policy.
    /// A file that no longer passes is left in the store and skipped, never deleted.
    func loadGalleryIfNeeded(force: Bool = false) async {
        guard force || !galleryLoaded else { return }
        let bundled = (try? BundledWidgets.all()) ?? []
        var own: [WidgetDefinition] = []
        if let services {
            for widget in (try? await services.userWidgets.allUserWidgets()) ?? [] {
                if let definition = try? UserWidgetPolicy.decode(Data(widget.definition.utf8)), definition.id == widget.id {
                    own.append(definition)
                }
            }
        }
        gallery = bundled + own
        userWidgetIDs = Set(own.map(\.id))
        galleryLoaded = true
    }

    /// Asks the model to write a new widget file, or to change one of the user's own. Nothing is saved
    /// until `keepWrittenWidget`.
    func writeWidget(for request: String, editing definitionID: String? = nil) async {
        markSeen(.writeWidget)
        guard let services, !isBuildingWidget else { return }
        isBuildingWidget = true
        widgetBuilderMessage = nil
        widgetSuggestion = nil
        writtenWidget = nil
        defer { isBuildingWidget = false }
        await loadGalleryIfNeeded()
        let current = definitionID.flatMap { id in userWidgetIDs.contains(id) ? gallery.first { $0.id == id } : nil }
        let examples = ["com.craftpeep.news-list", "com.craftpeep.repository-list", "com.craftpeep.developing-topics"]
            .compactMap { id in gallery.first { $0.id == id } }
        do {
            let written = try await services.widgetWriter.write(request: request, examples: examples, current: current)
            let size: WidgetSize = (written.definition.sizes ?? [.medium]).contains(.medium) ? .medium : written.definition.sizes?.first ?? .medium
            let preview = await resolve(written.definition, settings: [:], size: size).0
            writtenWidget = WrittenWidgetSuggestion(written: written, preview: preview, isEdit: current != nil)
        } catch {
            widgetBuilderMessage = Self.message(for: error)
        }
        await refreshAIStatus()
    }

    /// Saves the written file as a user widget; a new one is also put on the desktop.
    func keepWrittenWidget() async {
        guard let services, let suggestion = writtenWidget else { return }
        writtenWidget = nil
        let now = Date()
        let id = suggestion.written.definition.id
        let existing = try? await services.userWidgets.allUserWidgets().first { $0.id == id }
        try? await services.userWidgets.save(UserWidget(id: id, definition: suggestion.written.file,
                                                        createdAt: existing?.createdAt ?? now, updatedAt: now))
        await loadGalleryIfNeeded(force: true)
        if !suggestion.isEdit, let definition = gallery.first(where: { $0.id == id }) {
            await addWidget(definition)
        } else {
            await refreshWidgets()
        }
        await loadGalleryPreviews()
    }

    func discardWrittenWidget() {
        writtenWidget = nil
        widgetBuilderMessage = nil
    }

    /// Deletes one of the user's own widget files and every copy of it on the desktop.
    func deleteUserWidget(_ id: String) async {
        guard let services, userWidgetIDs.contains(id) else { return }
        try? await services.userWidgets.delete(userWidgetID: id)
        await loadGalleryIfNeeded(force: true)
        await refreshWidgets()
        await loadGalleryPreviews()
    }
}

// MARK: - New badges

extension AppModel {
    static let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""

    /// Whether a feature from this release still deserves its New badge.
    func isNew(_ feature: NewFeature) -> Bool {
        feature.isNew(appVersion: Self.appVersion, seen: seenNewFeatures)
    }

    /// The feature has been used once; its badge goes away for good.
    func markSeen(_ feature: NewFeature) {
        guard !seenNewFeatures.contains(feature.rawValue) else { return }
        seenNewFeatures.insert(feature.rawValue)
        UserDefaults.standard.set(seenNewFeatures.sorted(), forKey: "newFeatures.seen")
    }
}
