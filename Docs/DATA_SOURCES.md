# Data Sources and API Governance

Researched 10 November 2026. Each claim is marked:

- **Confirmed**: read from the provider's own page during this research.
- **Reported**: from third-party pages found by search; consistent but not checked against the provider.
- **Recalled**: from my prior knowledge, not re-checked. Verify against official documentation before implementing the adapter.

Rule for every adapter: its pull request includes a link to the provider's current terms and a note of what was checked.

## Summary

| Source | Route | Auth | Use in | Risk |
|---|---|---|---|---|
| Publication and company blogs | RSS/Atom | None | MVP | Low. Per-feed availability must be checked. |
| Hacker News | Official Firebase API, Algolia search API | None | MVP | Low |
| GitHub | REST API, per-repo Atom feeds | Optional token | v0.2 | Low. No trending endpoint. |
| arXiv | Official API | None | v0.3 | Low |
| SEC EDGAR | Official JSON APIs | None, User-Agent required | v0.3 | Low |
| Market prices | Commercial provider, user's own key | API key | v0.2 | **High.** Licence and coverage. |
| Macro (FRED, ONS, BoE) | Official APIs and downloads | Mixed | v0.3 | Medium. Three different shapes. |
| FX | ECB reference rates or the market provider | None / key | v0.2 | Low for daily rates |
| Security publications | RSS/Atom | None | v0.2 | Low |
| Hugging Face trending models | Hub API `/api/models?sort=trendingScore` | None | v0.2 | Low. Anonymous rate limits apply. |
| Google Trends "Trending now" | Public RSS export | None | v0.2 | Medium. No documented terms for the feed. |
| Techmeme, Lobsters | RSS | None | v0.2 | Low |
| OpenRouter model list | Public API | None | Not used | **Terms forbid automated copying.** |
| LMArena | No feed or API | | Not used | No official route |
| Reddit | Data API | OAuth | Not planned | **High.** Commercial terms. |
| X/Twitter | | | Not planned | No viable free route |

## Pictures

Pictures are only those a feed itself names for an item (media elements, image enclosures, JSON Feed images, or an image inside the item's own HTML). Article pages are never fetched to find one. They are shown at small sizes beside the source and link, as a feed reader does. Measured on 5 December 2026: 634 of 1,178 items across the 44 catalogue sources had one; Google News search feeds, Product Hunt, Hacker News and some publishers offer none, so their stories show the source's tile instead.

## RSS and Atom (MVP)

- **Route:** each publisher's own feed.
- **Confirmed on 10 November 2026** (HTTP 200, parsed, items stored by a live run): TechCrunch, The Verge, Ars Technica, Wired, MIT Technology Review, The Register, BBC Technology, The Guardian Technology, Engadget, 404 Media, LWN.net, OpenAI News, Google DeepMind, Google AI Blog, Google Research, Microsoft Research, Apple Machine Learning Research, Hugging Face Blog, Mistral AI, NVIDIA Blog, NVIDIA Developer Blog, Meta Newsroom, Engineering at Meta, GitHub Blog, AWS News Blog, Cloudflare Blog, Apple Developer News, Swift.org, Rust Blog, Go Blog, WebKit, Simon Willison, Stratechery. URLs and tiers are in `Packages/CraftPeepKit/Sources/Ingestion/Resources/sources.catalog.json`.
- **Confirmed absent:** `anthropic.com/rss.xml`, `ai.meta.com/blog/rss/` and `x.ai/news/rss.xml` return 404; `blogs.microsoft.com/ai/feed/` returns 410. Anthropic, Meta AI and xAI are therefore covered only through Hacker News and other publishers. VentureBeat's AI feed answered 429 to a single request and was left out.
- **Terms not yet reviewed** for any of these feeds beyond their being public. The Guardian and BBC in particular publish feed terms that should be read before a public release.
- Re-check the catalogue with `CRAFTPEEP_LIVE=1 swift test --filter LiveSmokeTests`.
- **Where no feed exists:** do not scrape the page as a foundation. Options, in order: an official alternative (GitHub releases feed, a changelog feed, a sitemap), HN coverage of that domain via Algolia, or leave the source out and say so.
- **Usage limits:** none published. Be a good client: conditional GET, minimum interval of 15 minutes per feed, honour `Retry-After` and `Cache-Control`, one identifying User-Agent (generic product name, no personal contact details unless the user opts in).
- **Rights:** a feed licenses reading, not republication. Store and show title, publisher, timestamp, link and the feed's own excerpt. Do not fetch and store full article bodies. AI summaries are generated from title and excerpt and always link out. If CraftPeep is ever sold, keep excerpts short and review publisher terms for the default catalogue.
- **Fallback:** a dead feed is marked unhealthy in Settings after repeated failures; nothing else breaks.

## Hacker News (MVP)

- **Official API (Firebase):** `hacker-news.firebaseio.com/v0`. Lists (`topstories`, `beststories`, `newstories`) and items. No key. Recalled: no documented rate limit. Reported: heavy sustained polling is throttled.
- **Algolia HN Search:** `hn.algolia.com/api`. Search by query, tags, date and points. Confirmed that the API page documents the endpoints. Reported, not confirmed: 10,000 requests per hour per IP and a 1,000-hit cap per query.
- **Plan:** use Algolia for "stories above N points in the last 24 hours" (one request returns titles, URLs, points and comment counts) and Firebase only for the live front-page order. This avoids one request per item.
- **Implemented:** the Algolia `search?tags=front_page` endpoint, polled at most every 15 minutes. Confirmed on 10 November 2026 that it returns 30 front-page stories with points and comment counts. The points-threshold query and the Firebase lists are not implemented.
- **Value beyond stories:** an HN item's URL is a strong clustering key (it is the article the discussion is about), and points/comments are the community-interest signal.
- **Attribution:** link to the HN discussion alongside the original article.

## GitHub (v0.2)

- **Implemented (12 November 2026).** Confirmed live: the search endpoint answers without a token; response headers report a limit of 10 search requests per minute unauthenticated; items carry `id`, `full_name`, `html_url`, `description`, `language`, `topics`, `stargazers_count`, `forks_count`, `created_at`, `pushed_at`, `fork`, `archived`. CraftPeep sends three searches at most every six hours with a generic User-Agent.
- **Trending:** Recalled: there is no official trending API; the trending page is HTML only. Scraping it is fragile and against the "prefer official APIs" rule. Search during this research found nothing contradicting that, but it did not positively confirm it.
- **Substitute, using the official search API:** repositories created in the last N days sorted by stars, and repositories pushed recently above a star threshold, filtered by language or topic. Store star counts on each fetch so CraftPeep computes its own star velocity over time. This is a better signal than the trending page once a week of history exists, and it is honest to label it "rising" rather than "trending".
- **Limits:** Confirmed from GitHub docs: search is limited to 30 requests per minute when authenticated; unauthenticated core REST is 60 requests per hour. Reported: unauthenticated search is 10 per minute. A fine-grained personal token with no scopes raises the limits and is optional.
- **Releases:** Recalled: every repository exposes `releases.atom`, so release tracking for a watchlist reuses the RSS adapter with no API quota.
- **Security advisories:** Recalled: the global advisories endpoint is public. Verify.

## Market prices (v0.2) — decision required

### Update, 12 November 2026: read from the providers' own pages

**Twelve Data** (pricing, docs and terms pages, terms dated 1 January 2026) — Confirmed:

- Free "Basic" plan: 8 requests per minute, 800 per day. `/quote` and `/time_series` cost one credit per symbol.
- Basic lists real-time US equities and ETFs, real-time forex and real-time crypto.
- London and other non-US exchanges are not listed for Basic. The $79 "Grow" plan lists end-of-day global equities; the $229 "Pro" plan lists real-time EU data.
- Index values: not stated on any page read.
- `/time_series` accepts a daily interval with no plan restriction stated; history depth on Basic is not stated.
- Terms: access is for "Internal Use"; using free-tier data for commercial purposes is prohibited; display to third parties or redistribution needs an add-on or written agreement.
- Auth: `apikey` query parameter or an `Authorization: apikey …` header. Base URL `https://api.twelvedata.com`. Quote fields include `close`, `previous_close`, `change`, `percent_change`, `timestamp`, `is_market_open`, `currency`, `exchange`.

**Finnhub** — the pricing and API documentation pages returned no readable content. From its terms page, Confirmed: every listed plan is "strictly for personal use"; no sharing of data or derived results with third parties without written approval; data must be deleted when a subscription ends.

**Neither provider's terms say how they treat an open-source app that ships no key and has each user supply their own.** That model keeps each user inside their own personal, non-commercial agreement, which is the most defensible reading, but it is a reading, not something either provider has stated.

The older notes below are from third-party comparisons and are kept for context.

No provider was verified against its own terms in this research; the table is from third-party comparisons and needs checking.

| Provider | Free tier (reported) | Notes |
|---|---|---|
| Twelve Data | About 8 requests/minute, 800/day, delayed | Non-commercial on free tier. Actual capacity depends on credit weights and exchange entitlements. |
| Finnhub | About 60 calls/minute; free WebSocket | Commercial use restricted on free tier. Real-time limited. |
| Alpha Vantage | About 25 requests/day | Too low for a watchlist with charts. |
| Unofficial Yahoo endpoints | No terms that permit it | Rejected. Unlicensed and breaks without notice. |

Unknowns that decide the choice:

1. **LSE and FTSE 100 coverage on each tier.** Not found. UK equities and index values are frequently paid add-ons.
2. **Index values.** Index levels (S&P 500, NASDAQ, Dow, FTSE 100) are licensed by the index owners and are often absent from free tiers. Fallback: show a tracking ETF, labelled as a proxy with its real name, never presented as the index.
3. **Display and redistribution rights** if CraftPeep is distributed to others.

**Recommended approach:** a `MarketDataProvider` protocol with the user supplying their own key, the same model as AI. Each user holds their own agreement with the provider, the app ships no shared key, and quotas are per user. This is the only arrangement that plausibly survives distribution, and it still needs confirming in the chosen provider's terms. Build one adapter first, chosen after a one-hour spike that checks the seven watchlist tickers, two UK tickers, the four indices, GBP/USD and EUR/GBP against Twelve Data and Finnhub with real keys.

Every quote stored carries provider, timestamp, delay class and currency. A 24-hour-old price is shown as 24 hours old.

## Macro and FX (v0.3)

| Series | Source | Status |
|---|---|---|
| US CPI, Fed funds rate, US GDP, US unemployment | FRED API (St. Louis Fed) | Recalled: free key, JSON, a required attribution notice stating the product uses the FRED API and is not endorsed by the bank. Terms not re-read. |
| UK CPI, UK GDP, UK unemployment | ONS | Recalled: a public API and CSV time-series downloads exist; the API has been labelled beta. Not checked. |
| Bank Rate | Bank of England statistical database | Recalled: CSV download by series code, no formal API. Not checked. |
| GBP/USD, EUR/GBP daily | ECB euro reference rates | Recalled: free daily XML, around 16:00 CET, reference only, not tradable rates. Cross rates are derived. Label as "ECB reference". |
| Central bank announcements, economic calendar | No free official calendar API known | Open. Options: Fed and BoE press-release RSS for announcements; a hand-maintained yearly schedule file for meeting and release dates. |

Macro series change monthly or less. Fetch daily at most, store observations with their release date, and never interpolate.

## SEC EDGAR (v0.3)

- **Confirmed** from sec.gov: fair-access limit of 10 requests per second in total per user; the SEC may block excessive use. Reported: a declared User-Agent is required and missing ones receive 403.
- **Recalled:** `data.sec.gov` serves submissions and XBRL company facts as JSON with no key. This gives revenue, operating income, net income and EPS per reporting period, straight from filings, for all seven watchlist companies.
- **Limits of this source:** US filers only. No consensus estimates, so "earnings surprise" needs a second, probably paid, source; defer and do not approximate. No earnings calendar; future dates need company IR feeds or a provider.
- **UK and EU companies:** no equivalent free structured source identified. Open.

## arXiv (v0.3)

Recalled: official Atom-based API, no key, a courtesy limit of roughly one request every three seconds, metadata under a permissive licence, and an acknowledgement requested. Verify before building. Daily category listings (cs.AI, cs.LG, cs.CL) are a firehose; filter by the user's interests and by whether a paper is also being discussed on HN or linked from a tracked blog.

## Added in 0.2.0 (checked 5 December 2026)

- **Security feeds** (HTTP 200, parsed, stored by `LiveSmokeTests`): BleepingComputer, Krebs on Security, Schneier on Security, The Hacker News (FeedBurner), SecurityWeek, Dark Reading, The Record. Wired's security feed returned a single item and was left out. Terms: public feeds for readers, same position as the other RSS sources above.
- **Hugging Face trending models:** `https://huggingface.co/api/models?sort=trendingScore&direction=-1&limit=40`, the Hub API Hugging Face's own client library uses. Its terms of service (effective 15 September 2022) contain nothing against automated or anonymous API use; its proprietary materials (site, design, logo) are not shown. Anonymous calls share a per-IP limit (500 API requests per five minutes at the time of writing); CraftPeep makes one call every three hours. The specific endpoint is not listed in the Hub's public OpenAPI document, so treat it as stable-by-practice. Quantised copies, repositories without a task and repositories under 100 likes are dropped in the adapter.
- **Google Trends:** `https://trends.google.com/trending/rss?geo=GB`, the RSS export offered in the Trends interface. No API key; robots.txt disallows only the explore pages. Google publishes no terms specific to the feed and no official API for trending searches, so this is the weakest source in the catalogue: if Google withdraws the feed, the source fails and nothing else breaks. About ten searches per country, mostly sport; the adapter keeps only searches about technology and links each to its first news article.
- **Techmeme** (`/feed.xml`) and **Lobsters** (`/rss`): public RSS, community tier, so they add signal without counting as independent reporting.
- **OpenRouter, not used.** Its model list is reachable without a key, but its terms (updated 31 August 2026, section 7) prohibit using "automated technology" to "scrape or copy any information on the Site or the Services", and section 12 reserves its materials except as expressly authorised. An official route would need its permission or an opt-in with the user's own key.
- **LMArena, not used.** It offers no feed or API (every feed URL tried returns the web page); its leaderboard changelog is a web page only. New models from the large labs arrive through their own feeds, Hugging Face and news coverage instead.

## Reddit (not planned)

Observed 21 November 2026 with a user's imported OPML: Reddit's per-subreddit RSS answers CraftPeep with 404 or 429, also with a descriptive user agent. NetNewsWire reportedly reads the same feeds. CraftPeep does not imitate another app's identity, so these feeds fail and the message says the site is blocking feed readers. VentureBeat's AI feed answers 429 with a bot-check page; CraftPeep does not try to get past bot protection.

- **Reported**, consistently across sources: free tier requires OAuth, allows about 100 queries per minute per client, and is non-commercial only; commercial use needs a contract with Reddit; unauthenticated traffic is blocked; terms last revised July 2026.
- Whether per-subreddit RSS feeds fall under the same terms was not established.
- **Recommendation:** leave Reddit out. If wanted later for personal use, let the user register their own Reddit app and enter their own credentials, and keep it off by default. HN already supplies the community-interest signal.

## Page sources (ADR-015, from 0.6.0)

A page source is one public page the user adds that lists items, for a site with no feed or API. No page source ships in the catalogue; each is added by the user, for their own use, and the setup screen says the site's terms are the user's responsibility. Enforced in code:

- A feed the page advertises (`<link rel="alternate">` RSS, Atom or JSON Feed) is offered instead, and no page source is made.
- `robots.txt` per RFC 9309, for the user agent `CraftPeep` and `*`: a 4xx answer means no rules, a 5xx or no answer means everything is disallowed, cached for at most 24 hours.
- One page request per site every 15 minutes across all its page sources; failures back off as for feeds.
- https only, no credentials in the address, no private, loopback or link-local hosts (checked on the resolved addresses too), at most 3 redirects within the same site, 2 MB and 20 seconds per response, 100 items per fetch.
- The page is parsed by app code with selectors from a restricted CSS subset, proposed once by the AI at setup from a bounded outline and checked against that subset. Nothing on the page is rendered, followed or obeyed.
- Items keep the page as source, their own link, and the date found on the page, or no date when there is none (the retrieved time is always kept).

## Governance rules

1. Official API or feed first. Page sources only for sites without one, under the rules above (ADR-015). No scraping of sites that have a feed.
2. No shared API keys shipped in the app.
3. Per-source rate limiter and backoff in the ingestion layer, not in each adapter.
4. Every stored record keeps source ID, original URL and retrieval time.
5. A provider's attribution text, where required, lives next to the data it covers and in an Acknowledgements screen.
6. Before any public or paid release, re-read the terms of every default source and record the result here.
