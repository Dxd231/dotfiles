# Unverified notes (not from source)

Written by Antigravity from web summaries, not from androidx/MDC source. Per `CLAUDE.md`, check a claim
against `~/Projects/m3-source` before relying on it; move what holds into the right file with its citation
and delete the rest.

## [Antigravity] Reference: Material 3 Expressive + Google Smart TV Layout

Researched 2026-11-15 as a compact design reference for Phase 2 UI work combining **Material 3 Expressive (M3E)** and **Google TV / Android TV 10-foot UI** (`androidx.tv.material3`) using this repo's tokens (`Colors`, `Motion`, `Shapes`, `Typography`, `TvMetrics`, `TvState`).

### 1. Material 3 Expressive (M3E) Core Pillars

- **Motion Physics System (`Spatial` vs `Effects` springs):** M3E replaces fixed duration/easing curves with spring physics schemes (`Expressive` as the default for engaging/hero moments; `Standard` for utilitarian flows):
  - **Spatial springs:** Drive position, size, scale, rotation, and corner radius (`Motion.shape*`). Expressive spatial springs intentionally overshoot slightly before settling to feel alive and physical.
  - **Effects springs:** Drive color, opacity, and elevation/scrim fades **without overshoot or bounce** so state tints and cross-fades never flash.
- **Shape & Morphing:**
  - **35-shape expressive library** (`Shapes.qml` / `MaterialShapes.js`): reserved for imagery crops, avatars, hero badges, loading indicators (`LoadingIndicator`), and empty states—never on text-heavy cards, rows, or sheets.
  - **Corner radius scale** (`Motion.shape*`): `none` (0) → `extraSmall` (4) → `small` (8) → `medium` (12) → `large` (16) → `largeIncreased` (20) → `extraLarge` (28) → `extraLargeIncreased` (32) → `extraExtraLarge` (48) → `full`. Always nest inner corners one step down from their parent container.
  - **State-driven morphing:** Shapes morph only to communicate state changes (e.g., circle → `cookie9` on focus/selection, squircle → circle when playing) or loading progression—never purely as static decoration.
- **Typography & Editorial Hierarchy:**
  - Emphasized type weights (`Typography.qml` emphasized roles + Google Sans Flex / Zen Maru Gothic) create clear hero moments and editorial contrast against `on_surface_variant` metadata.
- **Color & Dynamic Tonal Pairing:**
  - Preserve Material You dynamic tonal harmony (wallpaper-derived `Colors`, or cover-derived `TvState.accent*` / `tonal` in Music) and always pair surface roles (`X` + `on_X`). Avoid stark un-tinted high-contrast blocks (like raw `inverse_surface`) inside tonal lists when `accentContainer` / `onAccentContainer` preserves both legibility and palette cohesion.
- **Expressive Components:**
  - `ButtonGroup` / connected pill groups (`ConnectedButton`, `SelectionFill`) for related actions and navigation tabs.
  - `SplitButton` for primary action + attached menu trigger.
  - `LoadingIndicator` (contained or bare morphing shape) for short waits, and `WavyProgress` for active media playback/scrubbing.

### 2. Google Smart TV / Android TV 10-Foot Layout

- **Viewing Distance & Canvas:**
  - Designed for a **10-foot (~3 m) leanback** living-room experience in strict **16:9 landscape** (`1920×1080` target; Android TV baseline `960×540` mdpi where `1 dp = 2 px` at 1080p).
  - **Overscan-safe area:** Keep all interactive controls, titles, and navigation inside a **~5% safe margin** (Android TV baseline: `48 dp` horizontal / `27 dp` vertical; in this shell's `TvMetrics`: `safeX: 64 px`, `safeTop: 32 px`). Full-bleed backdrops and ambient washes bleed to the screen edges behind the safe area.
- **D-Pad Single-Focus Paradigm:**
  - Only **one** element is focused at a time (`TvState`). Focus must be unmistakable from across the room without relying on a pointer cursor:
    - **Scale & Lift:** `1.1×` focus scale (`TvMetrics.focusScale`) + `Elevation` lift (level 3) + corner expansion (`16 → 28` on cards) + subtle dimming (`85%`) on unfocused sibling cards.
    - **Clipping clearance:** Any `1.1×` scaled item inside a clipping viewport or shelf needs at least **5% inset clearance** on clipped edges so focused corners or `cookie9` medallions never clip.
    - **Container focus (lists/sheets):** Use tonal container shifts (`TvState.accentContainer` / `TvState.onAccentContainer`) + `StateLayer` rather than thin 1 px outlines, reserving `secondary_container` + check icon for the active/selected value.
- **Typography & Information Density:**
  - Prioritize large artwork, generous breathing room, and short scannable lines (max 2 lines for card/hero titles, concise `·`-separated metadata). Avoid dense multi-column paragraphs or thin hairlines that break down at 10 feet.
- **Google TV Layout Grammar:**
  - **Top Navigation Cluster:** Compact top-left search button + connected tab group (`SelectionFill`) + settings; top-right utility shortcuts (Ambient, Power), weather, and clock (`TvTopBar`).
  - **Immersive Hero + Ambient Backdrop:** Top-left hero column (`displayMedium` title, concise metadata, progress, 1 primary filled pill + 1 tonal pill) over a full-bleed backdrop (`TvBackdrop`) protected by directional dark scrims (left-to-right + bottom-to-top) so foreground text stays legible over bright artwork.
  - **Content Shelves & Card Ratios:** Horizontal scrolling carousels (`TvRow`) pinned cleanly below the hero, bleeding off the right edge to cue scrollability. Stick to three standard card aspect ratios per row: **16:9** (episodes, videos, wide resumes), **2:3** (posters/books), and **1:1** (albums/playlists), plus circular tiles for people/artists/apps.
  - **Contextual Side Sheets & PiP:** Secondary controls (Quick Settings, Player Settings, Help, Comments/About) open as **right-edge modal side sheets** (`560–880 px` wide, `shapeExtraExtraLarge`, `40%` scrim) rather than full-page detours; active playback shrinks to a corner **PiP mini player** (`480×270`) when browsing away.
