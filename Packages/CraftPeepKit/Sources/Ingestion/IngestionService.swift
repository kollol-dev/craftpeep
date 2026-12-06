import Domain
import Foundation

public struct RefreshReport: Sendable, Equatable {
    public var startedAt: Date
    public var outcomes: [FetchOutcome]

    public var newArticles: Int { outcomes.reduce(0) { $0 + $1.itemsNew } }
    public var failures: Int { outcomes.filter(\.isFailure).count }
    public var notModified: Int { outcomes.filter { $0.status == .notModified }.count }
}

/// Runs the fetch, parse, normalise, store pipeline for every enabled source.
/// Makes no AI calls. One source failing never stops the others.
public actor IngestionService {
    public static let maxResponseBytes = 5 * 1024 * 1024
    /// Articles published longer ago than this are not stored. Matches the retention period.
    public static let maxArticleAge: TimeInterval = 90 * 24 * 3600

    private let sources: any SourceRepository
    private let articles: any ArticleRepository
    private let http: any HTTPClient
    private let adapters: [SourceKind: any SourceAdapter]
    private let now: @Sendable () -> Date
    private let maxConcurrent: Int
    private let pageRules: (any PageRuleRepository)?
    private let pageFetcher: any PageFetching
    private let pageSites: PageSite
    private var running: Task<RefreshReport, Error>?

    public init(
        sources: any SourceRepository,
        articles: any ArticleRepository,
        http: any HTTPClient,
        adapters: [SourceKind: any SourceAdapter] = [.rss: RSSAdapter(), .hackerNews: HackerNewsAdapter(), .huggingFace: HuggingFaceModelsAdapter(), .googleTrends: GoogleTrendsAdapter()],
        maxConcurrent: Int = 6,
        pageRules: (any PageRuleRepository)? = nil,
        pageFetcher: any PageFetching = PageFetcher(),
        pageSites: PageSite? = nil,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.pageRules = pageRules
        self.pageFetcher = pageFetcher
        self.pageSites = pageSites ?? PageSite(fetcher: pageFetcher)
        self.sources = sources
        self.articles = articles
        self.http = http
        self.adapters = adapters
        self.maxConcurrent = max(1, maxConcurrent)
        self.now = now
    }

    /// Refreshes every enabled source now, whatever its schedule. For an explicit user request.
    /// A call made while a refresh is in flight joins that refresh.
    public func refreshAll() async throws -> RefreshReport {
        try await run(onlyDue: false)
    }

    /// Refreshes the enabled sources whose interval has elapsed. Failing sources back off.
    /// Cheap to call often: when nothing is due it does no network work.
    public func refreshDue() async throws -> RefreshReport {
        try await run(onlyDue: true)
    }

    private func run(onlyDue: Bool) async throws -> RefreshReport {
        if let running { return try await running.value }

        let task = Task { try await self.performRefresh(onlyDue: onlyDue) }
        running = task
        defer { running = nil }
        return try await task.value
    }

    private func performRefresh(onlyDue: Bool) async throws -> RefreshReport {
        let startedAt = now()
        var pending = try await sources.enabledSources()
        if onlyDue { pending = pending.filter { $0.isDue(at: startedAt) } }

        let outcomes = await withTaskGroup(of: FetchOutcome.self) { group in
            var collected: [FetchOutcome] = []
            var iterator = pending.makeIterator()

            for _ in 0..<maxConcurrent {
                guard let source = iterator.next() else { break }
                group.addTask { await self.refresh(source) }
            }
            while let outcome = await group.next() {
                collected.append(outcome)
                if let source = iterator.next() {
                    group.addTask { await self.refresh(source) }
                }
            }
            return collected
        }

        for outcome in outcomes {
            try await sources.record(outcome)
        }
        return RefreshReport(startedAt: startedAt, outcomes: outcomes.sorted { $0.sourceID < $1.sourceID })
    }

    /// Stores items already read from a page source (the preview at setup) as that source's first fetch,
    /// so adding a page costs no second request.
    public func store(_ raw: [RawItem], for source: Source, bytes: Int) async throws -> FetchOutcome {
        let started = now()
        let cleaned = Normaliser.normalise(raw, source: source, now: started, maxAge: Self.maxArticleAge)
        var outcome = FetchOutcome(sourceID: source.id, at: started, status: .fetched)
        outcome.itemsNew = try await articles.upsert(cleaned)
        outcome.itemsSeen = cleaned.count
        outcome.httpStatus = 200
        outcome.bytes = bytes
        try await sources.record(outcome)
        return outcome
    }

    private nonisolated func refresh(_ source: Source) async -> FetchOutcome {
        let started = now()
        let clock = ContinuousClock()
        let begin = clock.now
        var outcome = FetchOutcome(sourceID: source.id, at: started, status: .notModified)

        do {
            if source.kind == .page {
                try await refreshPage(source, started: started, outcome: &outcome)
                return finish(outcome, since: begin, clock: clock)
            }
            guard let adapter = adapters[source.kind] else { throw IngestionError.noAdapter(source.kind) }
            guard let url = URL(string: source.url) else { throw IngestionError.invalidURL(source.url) }

            let result = try await http.get(
                url,
                validators: source.validators.isEmpty ? nil : source.validators,
                accept: adapter.accept,
                maxBytes: Self.maxResponseBytes,
                allowInsecure: source.allowsInsecureHTTP
            )

            switch result {
            case .notModified:
                outcome.httpStatus = 304
            case .ok(let data, let validators):
                let raw = try adapter.parse(data, source: source)
                let cleaned = Normaliser.normalise(raw, source: source, now: started, maxAge: Self.maxArticleAge)
                outcome.itemsNew = try await articles.upsert(cleaned)
                outcome.status = .fetched
                outcome.httpStatus = 200
                outcome.itemsSeen = cleaned.count
                outcome.bytes = data.count
                outcome.validators = validators
            }
        } catch let error as IngestionError {
            outcome.status = .failed(message: error.description)
            if case .httpStatus(let code) = error { outcome.httpStatus = code }
        } catch let refusal as PageSite.Refusal {
            outcome.status = .failed(message: refusal.description)
        } catch is CancellationError {
            outcome.status = .failed(message: "Cancelled")
        } catch {
            outcome.status = .failed(message: "Could not store articles")
        }

        return finish(outcome, since: begin, clock: clock)
    }

    private nonisolated func finish(_ outcome: FetchOutcome, since begin: ContinuousClock.Instant, clock: ContinuousClock) -> FetchOutcome {
        var outcome = outcome
        let elapsed = clock.now - begin
        outcome.durationMillis = Int(elapsed.components.seconds * 1000)
            + Int(elapsed.components.attoseconds / 1_000_000_000_000_000)
        return outcome
    }

    /// A page source: robots.txt and the per-site interval first, then the page, read by its stored rule.
    /// No model is involved.
    private nonisolated func refreshPage(_ source: Source, started: Date, outcome: inout FetchOutcome) async throws {
        guard let pageRules, let stored = try await pageRules.rule(sourceID: source.id) else {
            throw IngestionError.malformed("This page has no reading rule. Set it up again in Settings.")
        }
        guard let url = URL(string: source.url), url.scheme?.lowercased() == "https" else {
            throw IngestionError.insecureURL(source.url)
        }
        try await pageSites.admit(url, now: started)
        let response = try await pageFetcher.fetch(url, accept: "text/html,application/xhtml+xml", maxBytes: PageFetcher.maximumBytes)
        guard (200..<300).contains(response.status) else { throw IngestionError.httpStatus(response.status) }
        let rule: PageRule
        let document: PageDocument
        do {
            rule = try stored.rule.validated()
        } catch {
            throw IngestionError.malformed(error.description)
        }
        do {
            document = try PageDocument(html: response.text, url: response.url)
        } catch {
            throw IngestionError.malformed("The page could not be read as HTML.")
        }
        let raw = document.items(using: rule)
        guard !raw.isEmpty else {
            throw IngestionError.malformed(document.shapeHash() == stored.shapeHash
                ? "The page had no items matching its rule."
                : "The page's layout has changed, so its rule found nothing. Set it up again in Settings.")
        }
        let cleaned = Normaliser.normalise(raw, source: source, now: started, maxAge: Self.maxArticleAge)
        outcome.itemsNew = try await articles.upsert(cleaned)
        outcome.status = .fetched
        outcome.httpStatus = response.status
        outcome.itemsSeen = cleaned.count
        outcome.bytes = response.data.count
    }
}
