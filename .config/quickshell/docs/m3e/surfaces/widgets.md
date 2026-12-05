# M3E Desktop Widgets (Android 16)

Part of `docs/m3e/` (index: `README.md`).

Design grammar for the desktop widget family hosted by `Modules/DesktopWidgets.qml` on `Components/DesktopCard.qml` (`WidgetClock`, `WidgetWeather`, `WidgetNowPlaying`, `WidgetContinue`, `WidgetWord`, `WidgetQuote`).

---

## Core Android 16 / M3E Widget Rules

### 1. Silhouettes & Corner Scale
- **Plated cards** default to **`Motion.shapeExtraLargeIncreased` (32 px)** [M3E shape tokens: XL Increased = 32 dp] so glanceable blocks separate boldly from the desktop wallpaper.
- **Editorial / pill faces** (e.g., `WidgetQuote`, digital clock outer corners, hovered bento tiles) step up to **`Motion.shapeExtraExtraLarge` (48 px)** [M3E XXL = 48 dp].
- **Nested inner containers** step down by at least one token: `Motion.shapeLargeIncreased` (20 px) or `Motion.shapeLarge` (16 px) inside 32 px cards, `Motion.shapeMedium` (12 px) for tight connected seams. Never use literal corner radii.
- **Unplated sculptural faces** (`DesktopCard.plated: false`) let expressive geometry stand directly on the desktop without a grey wrapper box:
  - `WidgetClock`: interlocking two-tone digital blocks + docked pill, or scalloped `cookie12`/`cookie9` analog dial.
  - `WidgetWeather` (simple face): Android 16 M3E slanted `-38°` organic pebble (`252 × 162`, `secondary_container`) uniting two overlapping circles — a lower-left `surface_container` stage (`124 px` `MaterialShape`, resting `"circle"` and morphing to the live condition's M3E shape on hover) with an Android Weather v4 SVG, overlapped by an upper-right `primary_container` circle (`138 px`) holding the giant Google Sans Flex temperature + H/L.
  - `WidgetContinue`: unplated split-bento full-bleed cover tiles that morph `shapeExtraLarge` (28 px) → `shapeExtraExtraLarge` (48 px) on hover.

### 2. Color-Blocked Surfaces & Pairing
- **Bold tonal blocks, not muted grey:** Every widget owns a distinct paired M3E role (`primary_container` / `on_primary_container`, `secondary_container` / `on_secondary_container`, `tertiary_container` / `on_tertiary_container`, or `MediaPalette.accentContainer` / `textOnAccentContainer`).
- **Strictly paired roles:** Never mix `on_surface` onto a colored container or vice versa; every surface fill uses its matching `on_*` / `textOn*` foreground.
- **No gradients, no borders** [shell]: Over cover art or blurred backdrops, use flat M3E tonal scrims (`Qt.alpha(role, alpha)`) or solid tonal bottom docks for guaranteed ≥ 4.5:1 text contrast.

### 3. Expressive Typography
- Use `StyledText { role; preset }` and `RollingDigits { role; preset }` (never raw `Text` with literal weights/tracking).
- **Dramatic scale contrast:** Pair oversized Google Sans Flex display numerals (`preset: "clock"` / `"hero"`, `ROND` 70–100, `wdth` 120–126, `wght` 860) with compact, crisp `labelMedium`/`labelLarge` metadata pills.
- **Japanese text:** Always `jp: true` (Zen Maru Gothic, heavy weight mapping) for headwords, titles, lyrics, and proverbs.
- **Rendering:** Never use `Text.CurveRendering` on Google Sans Flex (prose or numerals — `Text.QtRendering` avoids dark hairline seams across overlapping variable-font contours like `t`, `2`, `4`).

### 4. Tactile 100 Hz Physics & Controls
- **100 Hz `SpringValue` only:** Zero `SpringAnimation` / `Spring {` behaviors in widgets or shared widget primitives (`DesktopCard`, `HourlyStrip`).
- **Fidget-friendly press & drag:** `DesktopCard` applies a subtle press bounce (`0.985` via `800 / 0.65` `SpringValue`) and drag lift (`1.035` via `650 / 0.72`), with the top-right drag grip (`36 × 36`, `10 px` inset) morphing from circle → `shapeMedium` while active.
- **Android 16 Play/Pause morph:** Active media primary control morphs between full circle (paused) and `Motion.shapeLarge` (16 px) squircle (playing) via 100 Hz `SpringValue`.
- **Layout never moves with the mouse** [shell]: Hover may scale art, morph corners, or reveal a `ShapeBadge` medallion, but never scrolls, folds, or shifts sibling layout.
- **Tooltips mandatory:** Every icon-only button (`IconButton`, drag grip, refresh button) carries a `Tooltip`.

### 5. Top-Right Grip Clearance & CPU Hygiene
- **Grip clearance:** Keep primary interactive controls and key text clear of the top-right `52 × 52` corner so the hover-revealed `drag_pan` grip never blocks clicks.
- **CPU gating (`seen`):** Continuous animations (clock ticks, spinning medallions, `WavyProgress` / `WavyRing` waves, timers) MUST gate on `seen` (supplied by `DesktopWidgets.qml`) so hidden widgets under tiled windows cost 0% CPU.

---

## Widget Family Matrix

| Widget | Plated | Primary Role | Signature Android 16 Element |
|---|---|---|---|
| `WidgetClock` | No | `primary_container` + `tertiary_container` | 108 px interlocking XXL blocks + At-a-Glance dock / `cookie12` dial with bold `12/3/6/9` |
| `WidgetWeather` | No | `secondary`/`primary_container` + `surface_container` well | Unified Android 16 card (32 px): front `secondary_container` (morphing collapse icon, 56 px temp + H/L, 4-hr strip, 2-day well, live telemetry) ↔ back `primary_container` (14-day `TempGraph` + 7-day well) / `-38°` slanted pebble compact face |
| `WidgetNowPlaying` | Yes (32 px) | `MediaPalette.accentContainer` | 52 px circle↔squircle Play/Pause + `cookie4`→`sunny` cover + 12 px `WavyProgress` |
| `WidgetContinue` | No | Full-bleed art + `primary`/`tertiary_container` dock | Split-bento 28→48 px hover morph + unobstructed top art + `cookie9`→`sunny` play medallion |
| `WidgetWord` | Yes (32 px) | Front `primary_container` / Back `secondary_container` | Two-tone 3D flip + 44 px Zen Maru headword + `tertiary` hanko `ShapeBadge` seal |
| `WidgetQuote` | Yes (48 px) | `tertiary_container` | XXL 48 px soft-pill editorial + bleeding `sunny` cutout + 6 px pull-quote bar |
| `WidgetHydration` | No (32 px self-plate) | `primary`/`secondary`/`tertiary_container` | 144 px `WavyRing` (overdrive double-lap) + `cookie9`→`star4` watermark + inline `+1`/`-1` quick-log dock |
