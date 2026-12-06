import Domain
import Foundation
import Testing
@testable import Ingestion

@Suite struct PageAddressTests {
    @Test func acceptsPlainHTTPSAndBareHosts() throws {
        #expect(try PageAddress.check("https://example.com/news").absoluteString == "https://example.com/news")
        #expect(try PageAddress.check("  example.com/blog ").absoluteString == "https://example.com/blog")
    }

    @Test func refusesUnsafeAddresses() {
        #expect(throws: PageAddress.Problem.notHTTPS) { try PageAddress.check("http://example.com") }
        #expect(throws: PageAddress.Problem.notHTTPS) { try PageAddress.check("file:///etc/hosts") }
        #expect(throws: PageAddress.Problem.hasCredentials) { try PageAddress.check("https://me:pw@example.com") }
        for host in ["localhost", "printer.local", "router", "nas.home.arpa", "127.0.0.1", "10.1.2.3", "192.168.0.1",
                     "172.20.0.5", "169.254.169.254", "100.64.0.1", "0.0.0.0", "[::1]", "[fe80::1]", "[fd00::1]", "[::ffff:10.0.0.1]"] {
            #expect(throws: PageAddress.Problem.self) { try PageAddress.check("https://\(host)/") }
        }
    }

    @Test func publicLiteralsAreNotPrivate() {
        #expect(!PageAddress.isPrivateLiteral("93.184.216.34"))
        #expect(!PageAddress.isPrivateLiteral("2606:4700::1"))
        #expect(!PageAddress.isPrivateLiteral("172.32.0.1"))
        #expect(PageAddress.isPrivateLiteral("172.31.255.255"))
    }

    @Test func sameSiteIgnoresWWW() {
        #expect(PageAddress.sameSite("www.example.com", "example.com"))
        #expect(PageAddress.sameSite("Example.com", "example.com"))
        #expect(!PageAddress.sameSite("example.com", "evil-example.com"))
        #expect(!PageAddress.sameSite("blog.example.com", "example.com"))
    }

    @Test func redirectRules() throws {
        let origin = try #require(URL(string: "https://example.com/news"))
        #expect(PageRedirectGuard.problem(from: origin, to: URL(string: "https://www.example.com/news")!, hops: 1) == nil)
        #expect(PageRedirectGuard.problem(from: origin, to: URL(string: "http://example.com/news")!, hops: 1) != nil)
        #expect(PageRedirectGuard.problem(from: origin, to: URL(string: "https://other.com/")!, hops: 1) != nil)
        #expect(PageRedirectGuard.problem(from: origin, to: URL(string: "https://example.com/a")!, hops: 4) != nil)
    }
}

@Suite struct RobotsTxtTests {
    let text = """
    # Synthetic
    User-agent: *
    Disallow: /private/
    Allow: /private/open$
    Disallow: /*.pdf$

    User-agent: CraftPeep
    User-agent: OtherBot
    Disallow: /drafts
    Allow: /drafts/public

    User-agent: Blocked
    Disallow: /
    """

    @Test func namedGroupReplacesStarGroup() {
        let robots = RobotsTxt(parsing: text)
        #expect(!robots.allows("/drafts/today", agent: "CraftPeep"))
        #expect(robots.allows("/drafts/public/1", agent: "CraftPeep"))
        // The named group applies, so the * group's rules do not.
        #expect(robots.allows("/private/x", agent: "CraftPeep"))
        #expect(!robots.allows("/anything", agent: "Blocked"))
    }

    @Test func longestMatchAndWildcards() {
        let robots = RobotsTxt(parsing: text)
        #expect(!robots.allows("/private/x", agent: "SomeBot"))
        #expect(robots.allows("/private/open", agent: "SomeBot"))
        #expect(!robots.allows("/private/open/more", agent: "SomeBot"))
        #expect(!robots.allows("/files/report.pdf", agent: "SomeBot"))
        #expect(robots.allows("/files/report.pdf?x=1", agent: "SomeBot"))
        #expect(robots.allows("/", agent: "SomeBot"))
    }

    @Test func emptyDisallowAllowsEverything() {
        let robots = RobotsTxt(parsing: "User-agent: *\nDisallow:\n")
        #expect(robots.allows("/anything", agent: "CraftPeep"))
    }

    @Test func statusesFollowRFC9309() {
        #expect(PageSite.rules(status: 404, body: "") == .allowAll)
        #expect(PageSite.rules(status: 503, body: "") == .disallowAll)
        #expect(!PageSite.rules(status: 200, body: "User-agent: *\nDisallow: /").allows("/a", agent: "CraftPeep"))
    }

    @Test func tieGoesToAllow() {
        let robots = RobotsTxt(parsing: "User-agent: *\nDisallow: /page\nAllow: /page\n")
        #expect(robots.allows("/page", agent: "CraftPeep"))
    }
}

@Suite struct PageSelectorTests {
    @Test func acceptsTheSubsetAndCanonicalises() throws {
        #expect(try PageSelector("article.post > h2 a").description == "article.post > h2 a")
        #expect(try PageSelector("  ul#news   li.item ").description == "ul#news li.item")
        #expect(try PageSelector("div>a[href]").description == "div > a[href]")
        #expect(try PageSelector("[data-kind=\"story\"]").description == "[data-kind=\"story\"]")
        #expect(try PageSelector("*").description == "*")
        #expect(try PageSelector("LI.Item").description == "li.Item")
    }

    @Test func refusesEverythingElse() {
        for bad in ["a:hover", "li:nth-child(2)", "h2 + p", "h2 ~ p", "a, b", "[href^=\"x\"]", "a[href=x]",
                    "div >", "> div", "a >> b", ".", "#", "[x", "a\\b", "div::before", "a[title=\"q\\\"\"]"] {
            #expect(throws: PageSelector.Problem.self, "\(bad)") { try PageSelector(bad) }
        }
        #expect(throws: PageSelector.Problem.empty) { try PageSelector("  ") }
        #expect(throws: PageSelector.Problem.tooDeep) { try PageSelector("a b c d e f g") }
        #expect(throws: PageSelector.Problem.tooLong) { try PageSelector(String(repeating: "a", count: 201)) }
    }

    @Test func ruleValidationNamesTheField() {
        #expect(throws: PageRule.Problem.selector(field: "date", .unexpected(":"))) {
            try PageRule(item: "li", date: "time:first").validated()
        }
        #expect(throws: PageRule.Problem.selector(field: "item", .empty)) { try PageRule(item: " ").validated() }
    }
}

@Suite struct PageDocumentTests {
    let page = """
    <!doctype html><html><head><title> Example News </title>
    <link rel="alternate" type="application/rss+xml" href="/feed.xml">
    <link rel="alternate" type="application/atom+xml" href="http://example.com/atom">
    <link rel="stylesheet" href="/s.css"><script>var secret = 1</script></head>
    <body><header><nav><a href="/">Home</a></nav></header>
    <main><section class="list">
      <article class="post"><h2><a href="/2026/one">First   story</a></h2><time datetime="2026-11-30T09:00:00Z">30 Nov</time><p class="dek">Summary one</p></article>
      <article class="post"><h2><a href="https://example.com/2026/two">Second story</a></h2><span class="date">December 1, 2026</span></article>
      <article class="post"><h2><a href="/2026/one">Duplicate</a></h2></article>
      <article class="post"><h2><a href="javascript:alert(1)">Bad link</a></h2></article>
      <article class="post"><h2><a href="http://example.com/plain">Plain http</a></h2></article>
      <article class="post"><h2></h2><a href="/no-title">x</a></article>
      <article class="post"><h2><a href="/three">Third</a></h2><span class="date">sometime soon</span></article>
    </section></main><style>.x{}</style></body></html>
    """
    let url = URL(string: "https://www.example.com/news")!

    @Test func extractsTitledHTTPSItemsWithDates() throws {
        let document = try PageDocument(html: page, url: url)
        let rule = try PageRule(item: "article.post", title: "h2", date: "time, .date".split(separator: ",").first.map(String.init), excerpt: ".dek").validated()
        let items = document.items(using: rule)
        #expect(items.map(\.title) == ["First story", "Second story", "Third"])
        #expect(items.map(\.url) == ["https://www.example.com/2026/one", "https://example.com/2026/two", "https://www.example.com/three"])
        #expect(items[0].publishedAt == ISO8601DateFormatter().date(from: "2026-11-30T09:00:00Z"))
        #expect(items[0].excerpt == "Summary one")
        #expect(items[1].publishedAt == nil)
    }

    @Test func readsDatesFromText() throws {
        let document = try PageDocument(html: page, url: url)
        let items = document.items(using: try PageRule(item: "article.post", title: "h2", date: ".date").validated())
        let calendar = Calendar(identifier: .gregorian)
        let second = try #require(items.first { $0.title == "Second story" }?.publishedAt)
        #expect(calendar.dateComponents(in: TimeZone(identifier: "UTC")!, from: second).day == 1)
        // Unrecognised text is missing, never guessed.
        #expect(items.first { $0.title == "Third" }?.publishedAt == nil)
    }

    @Test func discoversHTTPSFeedsOnly() throws {
        let document = try PageDocument(html: page, url: url)
        #expect(document.feeds() == [URL(string: "https://www.example.com/feed.xml")!])
        #expect(document.title == "Example News")
    }

    @Test func outlineSkipsScriptsAndIsCapped() throws {
        let document = try PageDocument(html: page, url: url)
        let outline = document.outline()
        #expect(outline.contains("article.post"))
        #expect(outline.contains("\"First story\""))
        #expect(!outline.contains("secret"))
        #expect(!outline.contains(".x{}"))
        let huge = "<body>" + String(repeating: "<div class=\"row\">Some text here</div>", count: 5000) + "</body>"
        #expect(try PageDocument(html: huge, url: url).outline().utf8.count <= PageDocument.outlineLimit)
    }

    @Test func shapeHashIgnoresTextButNotStructure() throws {
        let a = try PageDocument(html: "<body><ul class=\"n\"><li>One</li></ul></body>", url: url).shapeHash()
        let b = try PageDocument(html: "<body><ul class=\"n\"><li>Two</li></ul></body>", url: url).shapeHash()
        let c = try PageDocument(html: "<body><ol class=\"n\"><li>One</li></ol></body>", url: url).shapeHash()
        #expect(a == b)
        #expect(a != c)
    }

    @Test func itemsAreCapped() throws {
        let many = "<body>" + (0..<250).map { "<li><a href=\"/p/\($0)\">Item \($0)</a></li>" }.joined() + "</body>"
        let items = try PageDocument(html: many, url: url).items(using: PageRule(item: "li"))
        #expect(items.count == PageDocument.maximumItems)
    }

    @Test func pageDates() {
        #expect(PageDates.parse("2026-12-01") != nil)
        #expect(PageDates.parse("1 December 2026") != nil)
        #expect(PageDates.parse("Dec 1, 2026") != nil)
        #expect(PageDates.parse("2 hours ago") == nil)
        #expect(PageDates.parse("") == nil)
    }
}

/// A fetcher that answers from a table, counting requests.
final class StubPageFetcher: PageFetching, @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [String: PageResponse]
    private(set) var requests: [String] = []
    var failRobots = false

    init(_ answers: [String: (Int, String)]) {
        self.answers = answers.reduce(into: [:]) { $0[$1.key] = PageResponse(status: $1.value.0, data: Data($1.value.1.utf8), url: URL(string: $1.key)!) }
    }

    func fetch(_ url: URL, accept: String, maxBytes: Int) async throws -> PageResponse {
        let key = url.absoluteString
        lock.withLock { requests.append(key) }
        if failRobots, url.path() == "/robots.txt" { throw IngestionError.network("offline") }
        return lock.withLock { answers[key] } ?? PageResponse(status: 404, data: Data(), url: url)
    }
}

@Suite struct PageSiteTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func intervalIsPerSite() async throws {
        let site = PageSite(fetcher: StubPageFetcher([:]))
        try await site.admit(URL(string: "https://example.com/a")!, now: now)
        await #expect(throws: PageSite.Refusal.self) { try await site.admit(URL(string: "https://www.example.com/b")!, now: now.addingTimeInterval(60)) }
        try await site.admit(URL(string: "https://other.com/a")!, now: now.addingTimeInterval(60))
        try await site.admit(URL(string: "https://example.com/a")!, now: now.addingTimeInterval(15 * 60))
        // Setting up a source checks without waiting.
        try await site.admit(URL(string: "https://example.com/a")!, now: now.addingTimeInterval(15 * 60 + 1), ignoringInterval: true)
    }

    @Test func robotsAreCachedForADay() async throws {
        let fetcher = StubPageFetcher(["https://example.com/robots.txt": (200, "User-agent: *\nDisallow: /private")])
        let site = PageSite(fetcher: fetcher)
        await #expect(throws: PageSite.Refusal.robots("example.com")) { try await site.admit(URL(string: "https://example.com/private/x")!, now: now) }
        try await site.admit(URL(string: "https://example.com/news")!, now: now)
        #expect(fetcher.requests.filter { $0.hasSuffix("robots.txt") }.count == 1)
        try await site.admit(URL(string: "https://example.com/news")!, now: now.addingTimeInterval(25 * 3600))
        #expect(fetcher.requests.filter { $0.hasSuffix("robots.txt") }.count == 2)
    }

    @Test func unreachableRobotsMeansStayOut() async {
        let fetcher = StubPageFetcher([:])
        fetcher.failRobots = true
        let site = PageSite(fetcher: fetcher)
        await #expect(throws: PageSite.Refusal.self) { try await site.admit(URL(string: "https://example.com/news")!, now: now) }
    }

    @Test func blockedUntil() {
        #expect(PageSite.blockedUntil(last: nil, now: now) == nil)
        #expect(PageSite.blockedUntil(last: now.addingTimeInterval(-60), now: now) == now.addingTimeInterval(840))
        #expect(PageSite.blockedUntil(last: now.addingTimeInterval(-900), now: now) == nil)
    }
}
