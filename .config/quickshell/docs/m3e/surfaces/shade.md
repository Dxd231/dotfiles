# Notification shade + quick settings

Part of `docs/m3e/` (index: `../README.md`). Android 16 dual shade, ported from the SystemUI clone
(`~/Projects/m3-source/systemui`, android16-qpr2-release). Paths below are under `packages/SystemUI/`.

## Layout [shell, user 2026-11-22]

- **Combined left shade**: two stacked floating cards on the left inside one overlay (`Modules/QuickSettingsPanel.qml`,
  namespace `quickshell:center`): Quick Settings on top, Notifications directly below with a `10 px` gap (stays alive
  when empty with the Android 16 / M3E empty shade view; hides only while a QS detail page is open). Open state is unified
  on `Notifications.centerOpen`: leading bell on the bar's left, `SUPER+C`, `SUPER+SHIFT+C`, top-left hot corner, and both
  `controlcenter` / `notifications` IPC targets toggle it.
- **Desktop M3E proportions**: `424 px` wide, `12 px` from the screen edge, `28 px` (`Motion.shapeExtraLarge`) outer
  corner radius (matching `BarPopup`, `VolumePopup`, `SystemStatusPopup`), `16 px` inner padding, floating vertical
  expand from the top.

## Quick-settings card [shell, user 2026-11-22]

- **Header** (32 px): `ddd d MMM · uptime` on the left; tonal `xs` Lock (`lock`) and Power (`power_settings_new`)
  `IconButton`s on the right (replaces the Android 48 px `BuildNumber` bottom footer).
- **Core 2-column grid** (`QsGrid`, `columns: 4`, `rowHeight: 58`, `gap: 8`): 6 large tiles (Internet, Bluetooth,
  Night light, Do not disturb, Power mode, LocalSend). Dual-target icon box `44×44` (`Motion.shapeMedium` on ↔ full
  circle off, 22 px icon); tile corners morph `Motion.shapeLarge` (16) on ↔ full pill off; `titleSmall` + `labelMedium`;
  6 px container bounce.
- **Gamma slider** (below core tiles): sleek `Slider` (`size: "s"`, `trackHeight: 30`, `brightness_6` end icon, value
  indicator).
- **Secondary icon strip** (`QsGrid`, `columns: 6`, `rowHeight: 46`, `gap: 6`): 6 balanced icon-only toggles (Dark
  theme, Mic mute, Airplane, Hotspot, Grayscale, Desktop mode) in one full row with zero orphan holes; corners morph
  `Motion.shapeMedium` (12) on ↔ full pill off.
- **Capture toolbar** (`ConnectedButton`, `height: 40`, `spacing: 2`): full-width 4-segment M3E connected bar for
  one-shot desktop tools (`Shot`, `Rec`/`Stop`, `OCR`, `Pick`).

## Notifications [shell, user 2026-11-22]

- Second floating card in `Modules/QuickSettingsPanel.qml` directly below Quick Settings (`10 px` gap): same `424 px`
  width, `12 px` left margin, `28 px` corner, `surface_container`, `16 px` padding; height springs from 0 to its
  content (clamped to remaining screen height), then scrolls.
- **Header** (36 px): `Notifications` + `RollingDigits` count pill on the left; Muted apps drawer pill (when muted apps
  exist), Fullscreen silence toggle, and Clear all on the right (no duplicate DND button — DND lives in Quick Settings
  directly above).
- **Segmented stack**: history cards nest one step down inside the 28 px shade card — outer corners `20 px`
  (`Motion.shapeLargeIncreased`, pressed `12`), inner `4 px` (`Motion.shapeExtraSmall`); `NotifGroupHeader` `60 px`
  tall; Silent section header `36 px` tall with `10 px` top gap.
- **Empty shade** (`systemui res/layout/empty_shade_view.xml`, `dimens.xml`, `strings.xml`): stays visible when `count === 0`
  with a centered `56×56` `ShapeBadge` (`cookie9` rest / `clover4` when DND active), `"No notifications"` (`empty_shade_text`)
  + `"You're all caught up"` (or muted apps count), and when Do Not Disturb is active switches to `"Notifications paused"`
  (`modes_suppressing_shade_text`) + `"Do not disturb is on"` + a 1-tap tonal `"Turn off Do not disturb"` button.

## Tile details [shell, user 2026-11-22]

- The detail view replaces the whole panel body, cross-fading both ways; keeps `surface_container`.
- **Frame** (`QsDetails.qml`): 40 px title row with `xs` back `IconButton`, centred `titleMedium` title, `bodySmall`
  subtitle, `260–540 px` height range.
- **Entries** (`QsDetailEntry.qml`): `56 px` rows, `14/16` pads, `20 px` icon (Wi-Fi) / `24 px` icon (Bluetooth),
  `16 px` outer / `4 px` inner M3E segmented corners (`Motion.shapeLarge` / `Motion.shapeExtraSmall`), `2 px` gap.
  Wi-Fi toggle row `52 px`, Bluetooth toggle row `48 px`, Scan pill `40 px` (`Motion.shapeFull`).

## Heads-up popups (U10)
- Placement: over the notification shade's card column (`x: 12 + 16`, `width: 424 - 32`), 8 below the bar.
- Shape: standalone card, all corners `Motion.shapeExtraLarge` 28 (pressed 16); same content/colours as history cards; level 3 elevation (4 hovered).
- Motion: slide in from off the left screen edge and exit back to the left (so stacked cards never cross each other); the stack moves on the standard spring.
- Stack: at most 3 (user pick); a 4th makes the oldest leave as on timeout. Timeout pauses on hover/expand/menu.
- Gestures: sideways swipe = dismiss (history too); close button / timeout = slide off left and hide (stays in history); right click = inline menu.
- Layer: `quickshell:popup` has blur off in hypr rules (opaque cards).
