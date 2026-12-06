# Design system

The app's shared look lives in `App/CraftPeep/CraftPeep/DesignSystem/`. Screens use these tokens and components rather than writing their own values. How widgets draw their own content is defined by the widget spec and `WidgetRender`, not here.

## Tokens (`Tokens.swift`)

| Token | Values | Use |
|---|---|---|
| `Spacing` | `xxs` 2, `xs` 4, `s` 6, `m` 8, `l` 12, `xl` 16, `xxl` 20. Aliases: `tight` = 2, `row` = 8, `block` = 12, `page` = 20 | All padding and stack spacing |
| `Radius` | `tile` 4, `small` 6, `control` 8, `picture` 10, `card` 12, `largeCard` 14, `widget` 22, `shelf` 28 | Every rounded corner |
| `Motion` | `quick` 0.15 s, `fade` 0.18, `standard` 0.2, `popIn` 0.28, `shelf` 0.3, `glide` 0.42; `settleCurve`; `reduced`; `animation(_:)` | Every animation, SwiftUI and AppKit |

Rules:

- A value off the scale needs a reason in a comment. The known exception is the desktop widget's header and footer (9, 10, 13 and 14 pt), which line up with the content drawn by `WidgetRender`.
- Nested rounded shapes use a smaller radius than the shape around them.
- Every animation checks Reduce Motion: SwiftUI through `Motion.animation(_:)`, which returns no animation; AppKit through `Motion.reduced`, which turns moves into jumps or fades.
- Text uses system text styles (`.caption`, `.headline` and so on), never fixed point sizes, so it follows the system text size. The one exception is the source monogram, which is drawn in proportion to its tile.

## Colour

System and semantic colours throughout (`.primary`, `.secondary`, `.tertiary`, `.quaternary`, `accentColor`). Fixed colours exist only in `WidgetPalette` (the light and dark widget backgrounds and the graphite tint) and in the `warning` badge's light-mode text, a deep orange, because system orange on its pale wash is about 2.5:1. Meaning never rests on colour alone; every badge carries text and kinds carry symbols.

## macOS accessibility and window state

Shared components read these settings themselves, so screens get them for free:

| Setting | What changes |
|---|---|
| Increase Contrast | `IconButton` circles get an edge; `neutral` and `outline` badges get a secondary edge; card edges darken |
| Reduce Transparency | The Clear widget style becomes the same solid material as Automatic. Other system materials turn opaque by themselves |
| Reduce Motion | See `Motion` above |
| Inactive window | A selected card's accent edge turns grey, as AppKit selection does |

Interactive components answer the pointer like AppKit's borderless buttons: `IconButton` brightens on hover and darkens while pressed; cards strengthen their edge on hover.

## Components

| Component | File | Styles |
|---|---|---|
| `Badge`, `.badgeStyle(_:)` | `Badge.swift` | `neutral` (kind, Yours), `outline` (entities, repository topics), `accent` (NEW), `warning` (developing topics), `count` (unread over a coloured surface) |
| `KindBadge` | `Badge.swift` | A story's kind with its symbol |
| `NewBadge`, `NewLabel` | `Badge.swift` | NEW beside features from the current release (see `NewFeature` in Domain) |
| `IconButton` | `IconButton.swift` | Sizes `regular` (24 pt drawn, 28 pt clickable) and `compact` (20 pt, 24 pt); fills `material`, `subtle`, `floating`. Hover, pressed and disabled states. `help` is also the accessibility label unless `label` is given |
| `.cardSurface(radius:isSelected:isHovering:)` | `CardSurface.swift` | The story card surface: control background, continuous corner, hairline edge, selection |
| `WidgetStyle`, `WidgetTint`, `WidgetAppearance`, `WidgetPalette` | `WidgetPalette.swift` | Widget backgrounds and tints |
| `StoryPicture`, `SourceTile` | `StoryPicture.swift` | Story pictures and source monograms |
| `FlowLayout` | `FlowLayout.swift` | Wrapping rows of tags |
| Display names | `Labels.swift` | The words for source trust levels, story kinds, verification and interest levels |
| `Density`, `UnreadBadgeStyle` | `Design.swift` | Reader display preferences |

## Checking

`open --env CRAFTPEEP_SNAPSHOT=components build/Build/Products/Debug/CraftPeep.app` photographs every token and component side by side in light and dark (Debug builds only). PNGs land in the app container under `Application Support/CraftPeep/snapshots`.
