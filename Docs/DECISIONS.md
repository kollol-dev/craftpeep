# Architectural Decision Records

Status values: **Proposed** (awaiting approval), **Accepted**, **Superseded**.

ADR-001 to ADR-011 were **Accepted** by the owner on 10 November 2026. ADR-012 onward carry their own status.

## ADR-001 Product direction: intelligence platform, with the existing widget engine kept as a surface

**Context.** The repository was started as a general declarative widget app (spec v0.1, loader, validator, expression interpreter, 59 passing tests). The project brief defines an intelligence platform in which widgets are one display surface.

**Decision.** Keep `WidgetSpec` and `WidgetExpr`. Build the intelligence engine next. Widgets bind to the local store through a `query` data source rather than fetching for themselves.

**Consequences.** README and SPEC need rewriting to match. The widget renderer and builder move later in the order of work. The existing tests remain valid.

**Alternative rejected.** Continue the general widget app and add news widgets: this reproduces Kakuchi with fewer features and cannot cluster, rank or brief because there is no shared store.

## ADR-002 Persistence: SQLite through GRDB

**Decision.** Use GRDB, pinned to an exact version, behind repository protocols defined in `Domain`.

**Why.** The workload is SQL-shaped (bulk upserts, ranking joins, FTS5). GRDB provides migrations, FTS5, WAL concurrency and observation. SwiftData has no FTS and weaker migration control; the raw C API means writing those facilities ourselves.

**Cost.** The project's first third-party dependency. Reversible at the `Persistence` target boundary.

## ADR-003 Rename the package to `CraftPeepKit` and widen it

**Decision.** One package, renamed, holding `Domain`, `Persistence`, `Ingestion`, `Intelligence`, `AI`, `WidgetSpec`, `WidgetExpr`, `WidgetRuntime`, `WidgetRender`, `DesignSystem` as targets.

**Why.** Targets give enforced dependency direction and fast `swift test` without the overhead of several packages. "WidgetProCore" no longer describes the contents.

## ADR-004 Minimum OS: macOS 15 (package also declares iOS 18)

**Context.** The manifest says macOS 14 and iOS 17, marked as placeholders.

**Decision.** macOS 15.

**Why.** The first user is on a current system; the current release is two versions newer. Supporting 14 buys reach the product does not need yet and costs availability checks. Raising a minimum later is easy; lowering it is not, so this is the conservative end of "recent". Going to macOS 26 would simplify Liquid Glass adoption but drops more machines than is justified today.

## ADR-005 App Sandbox on from the first build; direct distribution first

**Decision.** Sandboxed, entitlements limited to network client and Keychain, plus user-selected files for import and export. Ship as a notarised Developer ID build; keep App Store eligibility.

**Why.** Nothing planned needs to leave the sandbox, and retrofitting it later is painful. It also limits the damage of any parser bug.

**Consequence.** No subscription-CLI AI route, no command or file capabilities for widgets.

## ADR-006 Widget spec 0.2: `query` source and templates; remove `commands` and `files`; disable `http`, `rss`, `system`, `ai` sources

**Decision.** As described in WIDGET_SYSTEM.md.

**Why.** Store-bound widgets need no network permission, refresh for free and inherit clustering and ranking. Removing command and file capabilities closes a class of risk the product has no use for. Templates make AI generation reliable.

**Cost.** Changes to tested models and schema; example widgets rewritten.

## ADR-007 AI: optional, user-supplied, no tools; Anthropic and OpenAI-compatible clients

**Decision.** As described in AI_STRATEGY.md. Two provider implementations cover the listed providers. Models never receive tools and never see retrieved content in the widget builder.

## ADR-008 Rules before models for credibility and classification

**Decision.** Source tier is set only by catalogue or user. Hype Filter kind comes from ordered rules; an optional model pass handles only what rules leave unclassified, and is stored and shown as a model judgement.

**Why.** Deterministic, explainable, free, testable, and works with AI off.

## ADR-009 No embeddings or vector store in the MVP

**Decision.** FTS5 for search; URL and title-similarity clustering. Revisit with measurements.

## ADR-010 Market data through the user's own provider key

**Decision.** `MarketDataProvider` protocol; no bundled key; provider chosen after a spike. Unofficial endpoints are not used.

**Open, with findings from 12 November 2026** (see DATA_SOURCES.md): a free Twelve Data key covers US shares and forex in real time but not London-listed shares, and index values are not documented on any plan. Choices for the owner:

1. **US watchlist and FX only, on Twelve Data's free plan.** Works today at no cost. No FTSE 100, no index levels; the Markets view would say so plainly.
2. **The same, plus US index proxies:** show SPY, QQQ and DIA, labelled as tracking funds, never as the index. Still nothing for the UK.
3. **Defer markets** until a source for UK shares and index levels is found, and go to the widget platform (M6) next.
4. **Accept a paid plan** as the requirement for UK data. Conflicts with "useful without a subscription" for that part of the app.

**Decided by the owner on 12 November 2026: option 3, defer markets.** No market data code is written until a source for UK shares and index levels is found. The widget platform (M6) goes next. The earlier recommendation, kept for the record, was option 2. It delivers most of the value for the seven named companies at no cost, is honest about what it shows, and leaves the provider protocol ready for a UK source.

## ADR-011 Not building: Reddit API ingestion, system-data widgets, notch and lock-screen surfaces, full-article scraping

**Why.** Terms risk (Reddit), off-mission and already well served by Kakuchi (system and placement features), copyright and fragility (scraping).

**Amended by ADR-014 (6 December 2026):** the notch is no longer excluded. Lock-screen widgets remain excluded.

**Clarified (owner, 5 December 2026).** "System-data widgets" means the Mac's own figures (CPU, RAM, battery, network). The App Usage widget shows only CraftPeep's own memory, caches and database, with buttons to clear its caches, and is allowed.

## ADR-012 Distribution: free and open source, macOS first

**Status.** Accepted (owner's answer, 10 November 2026).

**Decision.** CraftPeep is released free and open source. The macOS version ships first. A paid version is possible later but is not being designed for now.

**Consequences.**

- The repository is public, so nothing secret is ever committed: no API keys, no personal contact details in a User-Agent, no private feed URLs in the default catalogue.
- Data licensing: user-supplied keys remain the model for market data and AI. A free app where each user holds their own provider agreement fits "personal, non-commercial" free tiers far better than a paid app would. Any default source whose terms forbid commercial use is recorded as such in DATA_SOURCES.md so that a future paid version knows what must be re-licensed or made opt-in.
- Dependencies must have licences compatible with the project licence. GRDB and Sparkle are MIT.
- Licence: **MIT** (owner's choice, 5 December 2026). Anyone may fork, including closed forks. The owner can still sell a build of their own code; outside contributions arrive under MIT too, so a later paid version would include them on those terms.
- Releases are unsigned (no paid Apple Developer Program). Testers confirm the first install once in System Settings → Privacy & Security; Sparkle updates, signed with the project's EdDSA key, need no further step.

## ADR-013 Pictures only from feeds, referenced indirectly in widgets

**Status.** Accepted (owner approved the 0.3.0 design, 5 December 2026).

**Decision.** Show only the pictures feeds themselves name. Never fetch an article page for its `og:image`. Load pictures in the interface, never in the refresh path, through one `ImageStore` with fixed limits. Widget files see a `picture:<clusterID>` reference, never an address.

**Why.** Fetching article pages is scraping by another name (invariant 9), doubles requests to publishers and is fragile. Feed pictures cover about half of all items, enough for cards to work. Indirect references keep the widget format unable to make the app contact a host of its choosing.

**Consequences.** Sources without feed pictures (Google News search feeds, Product Hunt, Hacker News) show the source's tile; cards without a picture show the excerpt instead of an empty box.

## ADR-014 Widgets in the menu bar and a notch shelf

**Status.** Accepted (owner approved the Phase B design, 6 December 2026).

**Decision.** Any widget can also appear as a menu bar item (at most four), showing its symbol and an optional short glance, with the full widget in a popover. On displays with a notch, a shelf of up to three chosen widgets opens from the notch on hover or click. Both read the store like every other widget surface. Displays without a notch get no shelf. Lock-screen widgets stay excluded (ADR-011).

**Why.** The owner asked for widgets in the menu bar and notch (widget manager, item 2). macOS reports where the notch is (`NSScreen.auxiliaryTopLeftArea` and `auxiliaryTopRightArea`), the notch itself is dead space in the menu bar, and tracking the pointer over CraftPeep's own window needs no Accessibility, Input Monitoring or screen-recording permission, so the sandbox and invariant 10 are unaffected.

**Consequences.** Schema v18 adds `widget_instance.in_menu_bar` and `in_notch`. The widget spec gains an optional `glance` text template, evaluated by the existing expression engine; it is text only. Status items that do not fit are hidden by macOS behind the notch, which is why the menu bar is capped at four widgets.

## ADR-015 Page sources, AI-written widget files and widget search (Phase C)

**Status.** Accepted (owner, 6 December 2026). Amends invariant 9 and governance rule 1 in DATA_SOURCES.md.

**Decision, in three parts.**

1. **Page sources.** A site with no feed or API can be added as a *page source*: one public page that lists items (a changelog, a blog index, a releases page). Rules, all enforced in code:
   - Feeds first. Before anything else the page is checked for a feed it advertises (`<link rel="alternate">` RSS, Atom or JSON Feed); if there is one, the feed is offered instead and no page source is made.
   - `robots.txt` is fetched and honoured for CraftPeep's user agent and `*`, following RFC 9309: a 4xx answer means no rules; a 5xx answer or no answer means everything is disallowed. A disallowed path is refused, with the reason shown. It is kept for at most 24 hours.
   - At most one request per site every 15 minutes, across all page sources on that site, enforced in the ingestion layer's limiter. Backoff on errors as for feeds.
   - https only, no credentials in the address, no private, loopback or link-local hosts, at most 3 redirects and only within the same site. Responses capped at 2 MB and 20 s; at most 100 items kept per fetch.
   - The model never sees the page as instructions and never fetches anything. It is sent a bounded outline of the page (tags, classes, ids and the first characters of text, at most 30 KB, as JSON string values in the user message) and returns schema-validated JSON naming selectors for the item, title, link and optional date and excerpt, from a restricted CSS subset (tag, `.class`, `#id`, `[attr]`, `[attr="v"]`, descendant and child combinators; nothing else). App code parses the page and applies the selectors. AI is used once, when the source is set up, never on refresh.
   - Preview first: the extracted items are shown before the source is saved. A source whose selectors stop matching shows as failing in source health; it is never "repaired" automatically.
   - Stored items carry the page URL as source, each item's own link, the date found on the page or, failing that, the retrieved time, marked as such (invariant 5).
   - A plain notice at setup: page sources are for personal use, and the user is responsible for the site's terms. Sites whose `robots.txt` forbids automated access cannot be added.

2. **AI-written widget files.** Describe a widget, and the model may write a new widget file instead of only choosing among bundled ones. The file is schema-validated JSON in the existing spec: `query` sources over the store only, the existing components, no network, no actions beyond the host's existing ones. It is checked by `WidgetSpecLoader` and the same limits as bundled files (size, depth, node count), previewed with real data, and saved only when the user accepts. Saved files are user widgets in the gallery, editable by words and removable.

3. **Widget search.** One search field over bundled and user widgets: names, descriptions, settings labels and data sources, matched locally. There is no online catalogue; none is implied.

**Why.** The owner asked for widgets for sites without feeds, built in production grade, and for describing and finding widgets (widget manager, item 1), and chose constrained page sources over general scraping. The constraints keep this to one polite request per site, never rendering or obeying page content, and never running model output.

**Dependency.** HTML parsing needs a real HTML5 parser: Foundation's `XMLDocument` with `documentTidyHTML` was tried and drops HTML5 elements (`main`, `article`, `section`, `header`, `time`, `figure`), losing the structure and dates of modern pages. Chosen: **SwiftSoup** (MIT; release 2.14.5 on 27 November 2026, active, no open issues when checked on 6 December 2026), pinned exactly. It is the third dependency after GRDB and Sparkle, used only inside the `Ingestion` target.

**Consequences.**

- Schema v19 adds `user_widget` (id, definition JSON, created and updated times) and a `page_rule` table keyed by source (selectors JSON, outline hash, set-up time). `SourceKind` gains `page`.
- New tests: robots.txt parsing, the selector grammar and its refusal of anything outside the subset, extraction from synthetic pages, the per-site limiter, address checks, feed discovery, widget-file validation and limits, and search ranking. Fixtures are synthetic.
- DATA_SOURCES.md gains a Page sources section with these rules; governance rule 1 becomes "Official API or feed first; page sources only under ADR-015".

## ADR-016 Keeping widgets off desktop icons with a clear strip, not by asking Finder

**Status.** Accepted (owner, 6 December 2026).

**Context.** Widgets sit just above Finder's icon layer, so they can cover files and folders on the desktop, and Tidy Up started in the top-right corner, where Finder puts icons.

**Considered and rejected: asking Finder through Apple Events.** A sandboxed test build with a temporary Apple Events exception for `com.apple.finder` could ask for `desktop position` and `bounds` of every desktop item. On a desktop sorted by any key, Finder answers (-1, -1) for every automatically placed item, and `bounds` is a 64-point box around that position, not a place on screen. With Stacks on, Finder reports the individual files, never the stacks it actually draws. Real positions come back only for icons placed by hand on an unsorted desktop. The Accessibility API would see the real icons but needs the sandbox off (invariant 8). An ad-hoc signed app would also be asked for the Automation permission again after every update.

**Decision.** Keep a strip on the right of the main display clear, 120 pt by default (about one column of 64-point icons), adjustable from 0 to 480 pt in Settings → Widgets with an outline drawn on the desktop while it changes. Sorted and stacked desktops fill columns from the top-right corner, so the strip matches them exactly. Tidy Up, dropped widgets and new widgets stay out of it; widgets already in it stay until moved or tidied. Tidy Up moves widgets that do not fit on a display to the free space of the other displays, and reports any that fit nowhere. No new entitlement or permission.

**Consequences.** Icons placed by hand outside the strip are not noticed. macOS's own desktop widgets are not seen either.

## Resolved questions

1. Sold, distributed or personal? Free and open source; paid version possibly later (ADR-012).
2. ADR-001 to ADR-006: approved.
3. Reddit thread: the original post was supplied and is analysed in REFERENCE_ANALYSIS.md. The comments were not supplied.
