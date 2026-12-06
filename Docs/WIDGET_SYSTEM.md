# Widget System

Status: the store-bound `query` source, the runtime, the renderer, the News List and the desktop window are implemented (11 November 2026). The gallery and an AI builder that chooses among bundled widgets and their settings are implemented too (12 November 2026); composing new layouts by AI is not, and is not planned. Where this document and the code differ, ROADMAP.md (M4c) lists the differences. [SPEC.md](SPEC.md) describes spec v0.1 as currently implemented in `WidgetSpec` and `WidgetExpr`. This document describes how that work is adapted to CraftPeep and what changes in spec v0.2.

## Position

A widget is a declarative JSON document rendered by trusted SwiftUI code. No model output is ever executed. The existing spec, loader, validator and expression interpreter already satisfy this and are kept.

Three things change relative to spec v0.1.

### 1. Widgets bind to the store, not to the network

In v0.1 each widget declares its own `http` and `rss` sources and fetches for itself. That is the container model: two news widgets fetch twice, nothing is deduplicated, there is no history, and every widget carries a network permission.

In CraftPeep, ingestion owns all fetching. A widget declares a **query** against the local store:

```json
"data": {
  "stories": {
    "type": "query",
    "from": "clusters",
    "where": { "entities": ["OpenAI", "Anthropic", "Google DeepMind"], "kinds": ["shipping", "announcement"], "sinceHours": 48 },
    "sort": "rank",
    "limit": 5
  }
}
```

Consequences:

- A widget of this kind needs no network permission at all. Its install sheet says "reads your CraftPeep stories".
- Refresh is free: the widget observes the database and redraws when ingestion writes.
- Clustering, classification, ranking and read state apply automatically.
- The AI builder only has to choose a template and fill a query, a much smaller target than inventing HTTP calls and JSON paths.

`from` is a closed set. Implemented: `stories`, `repositories`, `topics`, `usage` (CraftPeep's own memory and disk use). Planned: `quotes`, `briefing`, later `facts`, `events`. `where` fields are validated per collection. A query compiles to a parameterised repository call, never to SQL text from the spec.

### 2. Templates sit on top of the component vocabulary

The brief asks for fixed templates; the repo has a component tree (`vstack`, `text`, `list`, `chart`, and so on). These are compatible. A **template** is a parameterised component tree shipped with the app:

| Template | Parameters | Release |
|---|---|---|
| News List | query, count, show summary, show source, density | MVP |
| Stock Watchlist | symbols, show sparkline, show change as percent or value | v0.2 |
| Metric Grid | list of metric bindings, columns | v0.2 |
| Single Metric | one binding, comparison period | v0.2 |
| Sparkline Chart | series binding, range | v0.2 |
| Repository List | language, topic, window, count | v0.2 |
| Timeline | cluster or entity, range | v0.3 |
| Comparison | two or more entities and a metric | v0.3 |
| Event Calendar | calendars, horizon | v0.3 |
| Research List | categories, interests, count | v0.3 |

A widget instance references a template and supplies parameters:

```json
{ "spec": "0.2", "template": "news-list", "params": { "query": { ... }, "count": 5, "showSummary": true } }
```

The runtime expands it to a full component tree. Free-form `view` trees remain valid spec for hand-written widgets and a possible later "advanced" builder mode, but the AI builder targets templates. This keeps generation reliable, keeps every generated widget on a tested layout, and means a template improvement reaches every instance.

### 3. Capabilities removed or gated

| v0.1 capability | Decision | Reason |
|---|---|---|
| `permissions.commands` | Remove from the schema | Arbitrary command execution contradicts the security model and the sandbox. Present in the models today, never implemented. |
| `permissions.files` | Remove | Same. |
| `system` sources (CPU, battery, Now Playing) | Remove from scope | Off-mission; Kakuchi's territory. `time` stays. |
| `http`, `rss` sources inside a widget | Keep in the spec, disabled in the runtime until a later release | Useful for a personal one-off (a build status endpoint). When enabled: HTTPS only, hosts declared and approved, redirects confined to declared hosts, private and loopback addresses refused, response size capped, `secrets.*` only in headers. Never offered by the AI builder. |
| `ai` source inside a widget | Replace with a binding to stored summaries and briefings | Widgets must not spend AI budget on refresh. The intelligence layer generates; widgets display. |

These are schema changes to existing, tested code and are listed in DECISIONS.md for approval.

## Layers

```
Definition                     Data                          Rendering
----------                     ----                          ---------
widget_instance row            WidgetRuntime                 WidgetRender
  spec_json (validated)          resolve template              SwiftUI component per type
  settings                       compile query bindings        template layouts per size
  size, position                 observe repositories          theme tokens
                                 evaluate {{ }} with           loading / empty / error /
                                 WidgetExpr (step-limited)     stale states
                                 -> WidgetViewModel
```

- **Definition** is inert data. Loading a definition performs no I/O.
- **Data** is the only layer that touches repositories. It produces an immutable view model: resolved values plus a state (`loading`, `ready(asOf:)`, `empty`, `stale(asOf:)`, `failed(reason)`).
- **Rendering** is a pure function of view model and size. It cannot fetch, and it has no access to the expression scope beyond what the runtime resolved.

Every template must define all five states. `stale` is shown when the newest underlying data is older than the template's expectation, with the age visible.

## Hosting

| Surface | Mechanism | Release |
|---|---|---|
| In-app preview and gallery | SwiftUI view in the main window | MVP |
| Desktop | One borderless `NSPanel` per widget at desktop level, SwiftUI hosted inside, position persisted per display | MVP (one widget type) |
| Floating / always on top | Same panel at floating level with `fullScreenAuxiliary`; optional click-through that fades the widget as the pointer nears | 0.4 (Keep on Top) |
| Menu bar Pulse | Purpose-built view, not a generic widget host | MVP |
| System widgets (WidgetKit) | Separate extension reading a shared container; timeline-driven, refresh budget set by the system | Later |

### Canvas

- **Snapping.** A widget settles once the mouse is up and it has stopped moving, never during a drag. It is kept on its display, pulled onto screen edges and neighbouring widgets' edges within 12 pt, and kept 12 pt from other widgets. If it was dropped on another widget it moves to the nearest free spot; if the display has no free spot big enough, it stays where it was dropped.
- **Desktop icons.** A strip on the right of the main display, 120 pt wide unless changed (0 to 480 pt, Settings → Widgets → Desktop icons), is kept clear for Finder's icons (ADR-016). Tidy Up, a dropped widget settling and new widgets stay out of it; a widget already in it stays until moved or tidied. The strip is outlined on the desktop while its width changes.
- **Tidy Up** lays each display's widgets out in columns from the top-right corner of its free area, keeping the order they sat in. Widgets that do not fit move to the free space of the other displays, in display order, after that display's own widgets; copies shown on every display stay on theirs. Any that fit nowhere stay where they were, and a short notice at the top of the main display says how many. The widgets glide there together, each starting 40 ms after the one before, top-right first, over 0.42 s; nothing waits for the animation. With Reduce Motion on they jump. **Undo Tidy Up** glides them back to the positions from before the last Tidy Up; dragging any widget forgets them.
- **Text size** is per widget (schema v17): Small, Default, Large or Extra Large (0.88, 1, 1.15 and 1.3 times the usual size), from the right-click menu or Settings → Widgets. It scales the text and badges a widget's spec draws, not the frame's header. Widget sizes stay fixed, so larger text shows fewer rows and cuts off with an ellipsis.
- **Settings → Widgets** lists widgets on the desktop as cards with a remove button at the top-left of each preview. The gallery leaves out widgets already on the desktop; a widget with settings can be added again from its card (Add Another), for example a second News list for a folder.
- **Lock Widget Positions** and **Hide All Widgets** apply to every widget and are remembered between launches (preferences, not the database).
- **Keep on Top** and **Click Through** are per widget (schema v15). Click Through is only available on top. The pointer is polled ten times a second while some widget lets clicks through, so no Accessibility or Input Monitoring permission is needed. A click-through widget cannot be right-clicked, so it is turned off from the Widgets menu, the menu bar popover or Settings → Widgets.
- **Docking** (schema v16). A widget let go more than half past the left or right edge of its display, or flicked towards that edge (faster than 1,500 pt/s sideways over the last 0.12 s of the drag) from the outer third of the display, slides off and leaves a 14 × 72 pt tab level with where it was. Clicking the tab slides it back to its stored position. Edges that border another display never dock, and widgets shown on every display are never docked. Docking is also in the widget's right-click menu (Dock to Edge), and Widgets → Docked Widgets brings any of them back if a tab is behind a window.
- **Pop-in.** Widgets that come on screen (at launch, Show All, a new desktop, Reset) appear one after another, 70 ms apart, top-right first: each fades in over 0.28 s and rises 10 pt. With Reduce Motion on they only fade. Tidy Up waits until they have finished.
- **Desktops.** Widgets → Desktops switches to a whole set of widgets in one step. Three starters ship with the app (Morning Brief, Developer, Minimal); they name bundled widgets only, carry no positions, and are arranged on the main display. Save This Desktop writes the current widgets to `Desktops/<name>.craftpeeplayout` in Application Support (names are trimmed, stripped of `/`, `:` and control characters, and cut to 60 characters); Delete Desktop moves the file to the Trash. Every switch goes through the layout file checks below and keeps the widgets it replaces for Restore Previous Widgets.
- **Reset Widgets** clears every widget's position, per-display placements and dock, takes it out of the menu bar and notch shelf, turns off Click Through, unlocks and shows them, recreates their windows and arranges them. Settings, sizes and looks are kept, and the layout before is kept for Restore Previous Widgets; if it cannot be written, nothing is reset.
- The commands live in each widget's right-click menu, a Widgets menu in the menu bar and the menu bar item's popover.

### Menu bar and notch (ADR-014)

- **Show in Menu Bar** (schema v18, `in_menu_bar`) adds an `NSStatusItem` for the widget, in addition to its desktop window: the widget's symbol and, if its file declares one, its glance (cut to 24 characters, in monospaced digits so the bar does not shuffle on refresh). Clicking the item shows the whole widget in a transient popover at its usual size. At most four widgets, oldest first; the toggle is unavailable when four are on. Hide All Widgets does not hide them.
- **Notch shelf** (schema v18, `in_notch`). On a display whose `NSScreen.auxiliaryTopLeftArea` and `auxiliaryTopRightArea` leave a gap, a borderless window exactly the size of that gap sits above the menu bar (main menu level + 2). Resting the pointer on it for 0.15 s, or clicking it, opens a black shelf, joined to the notch and rounded at the bottom, holding up to three widgets side by side (large ones drawn at medium). It grows down out of the notch over 0.3 s (fades with Reduce Motion) and closes 0.25 s after the pointer leaves. While it is open the pointer's position is checked ten times a second (AppKit sends no exit event for a window that appears under the pointer); a shelf opened with the pointer elsewhere closes after 4 s if the pointer never arrives, and it never closes while a mouse button is down. The trigger window watches only the pointer over itself, so no permission is needed. Displays without a notch get nothing. The trigger window exists only while some widget is in the notch and the shelf is switched on (Settings → Widgets → Notch).
- Imports and desktop switches that would go past either limit keep the oldest widgets in place and turn the rest off. Debug builds have Widgets → Open Notch Shelf, to open it without a pointer.

### User widgets and search (ADR-015)

- **Write New** in Settings → Widgets (AI on) sends the description and three bundled widget files, as examples, to the provider. The model returns a widget file as a JSON string in a fixed schema; the app sets its `id` (`user.<slug>-<suffix>`), `spec` and `version`, drops `permissions`, `author` and `$schema`, then decodes it with `WidgetSpecLoader` and `UserWidgetPolicy`. One correction round sends the problems back; a second failure is an error. The result is drawn with real data and saved to `user_widget` only when the user keeps it.
- `UserWidgetPolicy` applies on every read of a user widget, not just when it is written: at most 64 KB, 14 levels deep and 400 components; only `query` and `time` sources; no network, system or AI permissions; no `secret` settings; no `clear` action; and a picture's `url` or an `openURL` value must be a single `{{ }}` that reads a field, with no string literals, joining, function calls or settings, so a file cannot build an address out of what it shows. A stored file that stops passing is skipped, not deleted.
- User widgets appear in the gallery marked Yours, with a delete button (which also removes their copies on the desktop). Change with words on a placed user widget rewrites its file, keeping the id and bumping the minor version.
- **Search** in the gallery ranks bundled and user widgets locally by name, description, setting labels and the kind of data read; every typed word must match the start of a word somewhere. There is no online catalogue.

### Layout files

Export Widget Layout writes a `.craftpeeplayout` JSON file: per widget, its id, settings, size, style, colour, displays, position, per-display placements, layer and click-through. Settings declared `secret` are never written. Import treats the file as untrusted: read off the main actor and at most 1 MB, at most 50 widgets, a known format and version; settings kept only if the widget declares them with that type (numbers clamped to the declared range, strings cut to 1,000 characters, secrets dropped); unknown sizes, displays and layers fall back to defaults; coordinates must be finite and within ±100,000; widgets this version does not ship are skipped and named. The user sees what will be added and chooses Replace or Add. Replacing first writes the current widgets to `previous-widgets.craftpeeplayout` in Application Support, and replaces nothing if that fails; Restore Previous Widgets swaps them back.

Desktop panels and WidgetKit widgets are different things with different limits. The same spec can feed both because rendering is a pure function of view model and size, but WidgetKit cannot update live and cannot run our observers. Nothing in the UI should call the desktop panels "system widgets".

## AI builder workflow (v0.2)

```
1  User describes the widget
2  Builder prompt = system instructions + template catalogue + query schema
                    + lists of valid entities, sources and symbols from the store
                    (no article text, no feed content)
3  Model returns a structured object: { template, params, name, rationale }
4  Decode -> schema validation -> semantic validation
     - template exists; params match its schema
     - every entity, source and symbol exists, or is reported back as unknown
     - limits within bounds
5  On failure: send the validation errors back, at most two retries
6  Preview with live data from the store
7  User approves -> persist widget_instance -> place
8  Edits ("show only three", "add Meta") send the current spec plus the request
   and return a JSON patch limited to params; validated the same way
```

Notes:

- Provider structured-output features are used where available; the validator is the authority regardless.
- The builder never sees retrieved content, so a hostile headline cannot influence widget generation.
- If the request cannot be met by any template or data the store has, the builder says so and names what is missing. It does not approximate with a different widget silently.
- Simple edits (count, size, sort, add or remove an entity) are also available as ordinary settings controls, with no AI involved.

## Changes to existing code implied by this document

1. Add `query` to `WidgetDataSourceType` with a typed payload; add `template` and `params` to `WidgetDefinition`; bump the spec to 0.2 and refuse 0.1 files with a clear message or migrate them.
2. Remove `commands` and `files` from `WidgetPermissions` and the schema.
3. Rename the placeholder `WidgetData` target to `WidgetRuntime`.
4. Replace `ai` and `system` source types as described.
5. Rename "WidgetPro" to CraftPeep in SPEC.md, the schema `$schema` URL and example IDs.
6. Delete the duplicate `Sources/WidgetSpec/WidgetSpecTests.swift`.

None of this is done. It is scheduled in M4 and M5 of [ROADMAP.md](ROADMAP.md), except item 6, which is housekeeping.
