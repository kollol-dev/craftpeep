# Changelog

Significant changes, newest first.

## 0.6.4 — 6 December 2026

### Fixed

- Release builds no longer allow a debugger to attach to CraftPeep. Earlier releases carried the developer entitlement that permits it.

## 0.6.3 — 6 December 2026

### Changed

- Widgets keep out of the space on the right of the main display where Finder puts desktop icons. Tidy Up, new widgets and widgets you drop stay out of it; widgets already there stay until you move them or tidy up. Choose how much space to keep clear in Settings → Widgets → Desktop icons; it is outlined on your desktop while you change it.
- Tidy Up moves widgets that don't fit on a display to free space on your other displays, and says how many fitted nowhere instead of piling them on top of each other.

## 0.6.2 — 6 December 2026

### Changed

- Round buttons on cards, widgets and in Settings now light up under the pointer and darken when clicked, like other Mac buttons.
- CraftPeep follows more of the Mac's accessibility settings. With Increase Contrast on, tags, buttons and story cards have clearer edges. With Reduce Transparency on, widgets in the Clear style get a solid background so text never sits over the wallpaper.
- A selected story card turns grey when the window is in the background, as selections do elsewhere on the Mac.
- The orange developing-topic label is easier to read in light mode.
- Spacing, corners and animation timings are now consistent across the app, so some screens shift by a few points.

## 0.6.1 — 6 December 2026

### Added

- A NEW badge marks what arrived in this release: Add a Page, Write New, gallery search, Show in Menu Bar and the notch shelf. Each badge goes once you have used the feature, and all of them with the next release.

## 0.6.0 — 6 December 2026

### Added

- Any widget can also sit in the menu bar (Show in Menu Bar, in its right-click menu or Settings → Widgets). The item shows the widget's symbol and a short figure, such as App Usage's memory or the News list's unread count; click it to see the whole widget. Up to four.
- On a Mac with a notch, rest the pointer on the notch or click it to open a shelf with up to three widgets you chose with Show in Notch. It closes when you move away. It can be switched off in Settings → Widgets.
- Add a Page (Settings → Sources) follows a site that has no feed. CraftPeep looks for a feed first and offers that instead; otherwise, with AI on, it works out once where the page's list of articles is and shows what it found before you add it. It follows the site's robots.txt and reads each site at most once every 15 minutes. Refreshes use no AI.
- Write New (Settings → Widgets, with AI on) has AI write a new widget from your description. CraftPeep checks the file before showing it: it can only read what CraftPeep has stored and makes no network requests. Your widgets are marked Yours in the gallery and can be changed with words or deleted.
- Search the widget gallery.

## 0.5.1 — 6 December 2026

### Fixed

- With an API key saved, CraftPeep could freeze at launch until you answered a Keychain permission prompt, for example after an update. Checking which keys are saved no longer reads them, and Keychain work no longer holds up the app. macOS may still ask the first time a key is actually used.

### Added

- Text size for each widget: Small, Default, Large or Extra Large, from the widget's right-click menu or Settings → Widgets. Larger text shows fewer rows.

### Changed

- Arrange Widgets is now Tidy Up Widgets, and the widgets glide into place together instead of one after another.
- Settings → Widgets: widgets already on your desktop leave the gallery and appear only under On your desktop, where a cross at the top-left of each one removes it. Widgets with settings, like the News list, have Add Another for a second copy.

## 0.5.0 — 6 December 2026

### Added

- Desktops: switch to a whole new set of widgets in one click (Widgets → Desktops). Three come with CraftPeep (Morning Brief, Developer and Minimal), and you can save your own. Restore Previous Widgets undoes a switch.
- Flick a widget off the left or right edge, or drag it more than halfway off, and it tucks away behind a small tab. Click the tab to bring it back. Also in the widget's right-click menu.
- Widgets pop in one after another when they appear. With Reduce Motion on they only fade in.
- Reset Widgets, for when widgets get into a mess: everything comes back onto the main display, lined up, shown and unlocked. Restore Previous Widgets undoes it.

## 0.4.0 — 6 December 2026

### Added

- Widgets snap into place when you let go: onto the screen's edges and their neighbours', a small gap apart, and not on top of one another when there is room.
- Arrange Widgets lines your widgets up from the top-right corner of each display; Undo Arrange puts them back.
- Lock Widget Positions, and Hide All Widgets, remembered between launches. These are in a new Widgets menu, the menu bar item and each widget's right-click menu.
- Keep on Top keeps a widget above other windows. With Click Through, clicks pass to the window behind and the widget fades as the pointer comes near.
- A Glass style, using Liquid Glass on macOS 26.
- Export Widget Layout and Import Widget Layout save and restore your widgets, their settings and positions as a file. API keys are never included. Importing over your widgets keeps them, and Restore Previous Widgets brings them back.

## 0.3.4 — 5 December 2026

### Changed

- No visible changes. Every change is now checked before release: the tests, a clean build, upgrading from databases made by older versions, and the contents of the download (including that the app stays sandboxed).

## 0.3.3 — 5 December 2026

### Added

- The App Usage widget graphs CraftPeep's memory over the last hour, with the lowest and highest readings. Widgets can now draw charts (line, area, sparkline or columns).

### Fixed

- The main window works at any size from 680 × 480. Below about 900 points wide the sidebar steps aside on its own and comes back when there is room; each column keeps a usable minimum, so the story pane is no longer squeezed to a sliver.
- Repository tags in Developer Radar wrapped their own text into tall capsules in a narrow pane; tags, buttons and the Developing topics on Overview now flow onto new lines instead.
- The Settings button at the bottom of the sidebar is drawn on an opaque bar, so sidebar rows no longer show through it.
- Cards fill the width of their column.

## 0.3.2 — 5 December 2026

### Changed

- A new app icon, the CraftPeep "C" with an eye, and a matching menu bar icon.
- Stories without a picture show CraftPeep's own artwork, with the source and kind of story in a corner, instead of a coloured pattern.

## 0.3.1 — 5 December 2026

### Added

- An app icon: a lens over headlines, with a matching menu bar icon.
- Covers for stories without a picture, made from the source's colour, a pattern and the kind of story. Never a stock image. Top Story widget uses one when its story has no wide picture.
- App Usage widget: CraftPeep's memory, pictures held in memory, picture cache and database size, updated every minute, with Free Memory and Clear Pictures buttons.
- Automatic clearing: pictures held in memory are freed when macOS reports memory pressure; the picture cache stays under a limit you choose (100, 200 or 500 MB, Settings → General); pictures not shown for 30 days are removed at launch.

### Fixed

- Cards with wide pictures could spill past their column into the story pane.
- The last row of a widget was cut off mid-line; it now fades out to show there is more.
- A widget row's label and value were each cut to half the row; values now keep their width and labels take the rest.
- An empty Read Later widget said there were no stories "in the last three days"; saved stories have no age limit, and the message now says nothing has been saved.

## 0.3.0 — 5 December 2026

### Added

- Pictures. Stories show the picture their feed provides, on cards, in list rows and in the story pane. CraftPeep never visits article pages to find one. Pictures load over https only, are size-capped, shrunk to the size drawn and cached. Settings → General → Pictures: Always, Only for the story I open, or Never, with the space used and Remove All.
- Cards. Any view can be a list or cards (View menu, ⌥⌘1 and ⌥⌘2, or the toolbar), remembered per view. In cards, Overview is a front page: the digest and developing topics, the top story large, then the rest.
- Five new desktop widgets: Top Story, Developing Topics, New Models, Search Trends and Read Later. News List can show pictures.
- Widgets scroll when their stories do not fit, and load rows as they appear.
- Show On → All Displays puts a copy of a widget on every connected display; each copy remembers where you put it.

### Changed

- Stored stories are read again once after updating so they get their pictures; the first refresh takes longer.
- More quantised model copies are left out of New AI Models.

## 0.2.0 — 5 December 2026

### Added

- Developing topics. When a subject suddenly appears in many separate stories (an encryption scare, a chief executive under investigation), CraftPeep groups them under one topic in the sidebar and at the top of Overview, and includes it in alerts once. Rules only. On this release's test data it found the December encryption scare on 4 December, when no single story had more than two sources.
- A daily update notification (Settings → Alerts): the five most important unread stories of the last day at a time you choose, whatever the news.
- Security sources in a Security folder: BleepingComputer, Krebs on Security, Schneier on Security, The Hacker News, SecurityWeek, Dark Reading and The Record.
- New AI models: trending new models from the Hugging Face Hub, without quantised copies and personal fine-tunes, in an AI Models folder.
- Trends: Techmeme, Lobsters, and Google Trends' UK "Trending now" searches kept only when they are about technology (most days none are).
- Rename a source from the sidebar (right-click → Rename Source…).
- MIT licence.

### Fixed

- Google News search feeds split one news event into many stories, one per publisher, because every headline ended in " - Publisher". The publisher named in the feed is now read, taken off the headline and counted as its own source. Schema v12.

## 0.1.0 — 21 November 2026

First pre-alpha release.

### Added

- Updates through Sparkle 2: Check for Updates… in the app menu and a daily check, from the latest GitHub release's appcast. Updates must carry the publisher's EdDSA signature. `scripts/release.sh` builds the DMG, release notes and signed appcast.
- A daily trending alert (Settings → Alerts): at a chosen time (10:00 by default), one notification with up to three stories from chosen sources covered by 3 or more publications (5 for Very strong) or 300+ Hacker News points. Rules only, no repeats. Schema v11.

### Changed

- Bundle identifier is now `dev.kollol.CraftPeep`; the version starts at 0.1.0.


### Added

- Folders. Each source can sit in one folder, set from Settings → Sources; the sidebar lists folders with their sources and each folder has its own story list. OPML import keeps a file's folders (and files an existing unfoldered source into them); export writes them. Catalogue sources start in Community, Tech News, AI Labs, Developer and Analysis. Schema v10.
- The News widget's title is a menu: Overview, AI, Latest, Saved or any folder, remembered per widget.
- A redesigned widget: symbol tile header with an unread count, a featured first story, coloured source tiles, kind tags, and a footer with the update time, refresh and settings. Widget spec gains `symbol`, `where.view`, `width`, `height`, text `design` and the list `index`.
- A Settings button at the bottom of the main window's sidebar.

### Fixed

- Feeds that failed after an OPML import now say why in plain words (removed by the publisher, blocked, temporary server problem, moved to plain http) instead of a bare HTTP code.

### Added

- A trust level menu beside every source in Settings → Sources, so imported feeds need not stay Unverified. Changing it re-labels stored stories.
- Plain http can be allowed for a single feed, for sites that offer nothing else. CraftPeep refuses http, including redirects to it, for every other feed. Schema v9.

- OPML import refused .opml files on Macs where no other app declares the OPML type: the open panel greyed them out. The app now declares the type (`org.opml.opml`) and also accepts the anonymous type macOS assigns before that registration.

- Several Hacker News submissions of the same news no longer show as separate stories: near-identical headlines from one community source now join (similarity of 0.8 or more). A publisher's own similar posts still stay apart, and a follow-up such as a ground stop being lifted stays separate from the stop itself.
- Show HN, Ask HN, Tell HN and Launch HN posts join a story only by sharing its link. Two unrelated projects with similar titles had been merged.

### Added

- Single-key shortcuts in the story list (J/K, Space or N, M, S, F, O or Return, R), listed in Settings → General.
- Failing and quiet-for-30-days filters in Settings → Sources, with each source's newest story date.
- Unread count as a number, a dot or hidden.

### Fixed

- Open Original's menu shortcut is now Command-Return; plain Return could fire while typing a search.

- Reader basics, after comparing with NetNewsWire: JSON Feed support; OPML import and export in Settings → Sources; every source listed in the sidebar with its own story list; Mark All as Read (Command-K).

### Changed

- The app may now save files the user chooses (for OPML export); previously it could only read them.

- Widget appearance (M6c). Five styles (Automatic, Light, Dark, Clear, Tinted) and nine colours per widget, chosen from the right-click menu or in Settings → Widgets with a live preview. Widgets now use the system widgets' continuous corner, and both bundled widgets have a coloured symbol header. Schema v8.

- AI widget builder (M6b). Describe a widget in words; the model picks a widget from the gallery and its settings, which are checked against the catalogue, previewed with live data, and added only on approval. Existing widgets can be changed the same way.

- Widget platform, first part (M6a).
  - Several widgets on the desktop at once, each with its own size, settings and position. Schema v7.
  - Rising Repositories widget; `query` sources can now read repositories.
  - Widgets tab in Settings with a gallery, live previews and settings controls generated from each widget's definition.

- Developer Radar (M5a).
  - Fast-growing GitHub repositories from the official search API, with no token needed.
  - Star growth measured from CraftPeep's own daily readings; estimates are labelled as estimates.
  - Follow Releases adds a project's release feed, so new versions appear as stories.
  - Schema v6: repositories, star snapshots, key-value settings for the engine.

- First desktop widget (M4c), off by default.
  - Widget spec 0.2 with a `query` source that reads stories from the local store and needs no permissions.
  - `WidgetRuntime` and `WidgetRender`: declarative widget files drawn with native SwiftUI; nothing is executed.
  - News List widget in three sizes, in a desktop-level window that remembers where it was put.

### Changed

- Widget files may no longer ask for `commands` or `files` permissions; those were never implemented and are now refused.

- AI layer (M4b), off by default.
  - `AI` target with Anthropic and OpenAI-compatible providers over plain HTTPS; no SDK dependency.
  - Story summaries on request, cached; a daily briefing whose every item cites stored stories.
  - API keys in the Keychain; usage ledger with estimated cost; daily token limit. Schema v5.
  - AI settings pane with a plain statement of what is sent and to whom.

- Reading experience (M4a).
  - Three-pane window with Overview, AI Intelligence, Technology News and Saved.
  - Story detail showing every source, support level, the rule behind a label, and ranking reasons.
  - Read state, Read Later and Favourite; saved stories are never cleaned up. Schema v3.
  - Filter by kind; search within a section.
  - Settings: row density, menu bar item, open at login, sources (switch off, add, remove, health), interests and mutes.
  - Menu bar item with an unread count and the top unread stories.
  - Debug-only helper that lets the app photograph its own windows for UI checks.

### Fixed

- Publication dates in the future are now treated as missing. Scheduled posts in one feed had shown as "in 18 hours" and ranked as brand new. Schema v4 corrects stored rows.

### Added earlier

- Intelligence core (M3): `Intelligence` target.
  - Story clustering by shared URL and by headline similarity across sources within 72 hours.
  - Rule-based Hype Filter classification, recording which rule fired and a confidence band.
  - Verification status from source tiers; company, technology and topic tagging.
  - Ranking by named factors with human-readable reasons; interests and mutes.
  - Schema v2: clusters, cluster entities, interests.
- Due-based refresh with exponential backoff for failing sources, checked every five minutes.
- Retention: articles older than 90 days are not stored and are removed; fetch log kept 14 days.
- Catalogue grown from 17 to 34 verified sources.
- App: Top and Latest views with one row per story, reasons for ranking, and a popover listing every source.
- Opt-in live evaluation that prints clusters, labels and the ranked list from the real catalogue.

- Ingestion slice (M2): `Domain`, `Persistence` and `Ingestion` targets.
  - RSS 2.0, RSS 1.0 and Atom parser; Hacker News adapter using the Algolia search API.
  - HTTPS-only client with conditional requests, no cookies, a 5 MB response cap and a 200-item cap per feed.
  - Plain-text cleaning, URL canonicalisation, validation, per-source deduplication.
  - SQLite schema v1 (sources, articles, fetch log) with FTS5 search, through GRDB 7.12.0.
  - Bundled catalogue of 16 feeds plus Hacker News, each checked on 10 November 2026.
  - Refresh service: bounded concurrency, per-source failure isolation, health recorded per source.
- App: searchable story list, refresh on launch when stale and on Cmd+R, failing-source popover.
- Opt-in live smoke test for the catalogue (`CRAFTPEEP_LIVE=1`).
- Project documentation under `Docs/` and `CLAUDE.md`.

### Changed

- Product direction: intelligence platform with widgets as one surface (ADR-001).
- Package renamed from `WidgetProCore` to `CraftPeepKit`; `WidgetData` target renamed `WidgetRuntime`.
- Minimum macOS 15 (was 14 in the package and 26.6 in the app project). The package also declares iOS 18.
- App Sandbox now allows outgoing network connections.
- "WidgetPro" naming replaced in the widget schema and examples.

### Removed

- A duplicate copy of the widget spec tests that had been placed in `Sources/`.
