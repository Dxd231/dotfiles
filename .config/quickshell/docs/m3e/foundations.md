# M3E foundations: shape, motion, colour and type

Part of `docs/m3e/` (index: `README.md`).

## Shape

- **No number corners** [shell, 2026-11-14 sweep]. Every radius is a `Motion.shape*` token, `Motion.shapeFull` for a
  fully round dot or bar, or `height / 2` when it must spring (a spring from `shapeFull`'s 9999 snaps at the end).
  Off-scale values (10, 14, 15, 18) went to the nearest token. Left as numbers on purpose: `Slider`'s 2 px inner
  track corners (the M3 slider spec) and rings drawn around a frame (`frame.radius + offset`).
- **Use abstract shapes sparingly.** [M3, Shape > Overview & principles] "Be intentional when using shapes in
  product UI. Don't compromise clarity for the sake of visual design." Caution: "Shapes without clear meaning
  behind why they're different can add more visual clutter than delight."
  - So sibling items in a list or grid share **one** shape. A shape may differ only to say something: a state
    (hover, selected, playing, done, error) or the one hero element on a surface.
  - Bad (built once, then fixed): a cover grid where every cover got a different shape picked from its id.
- **Abstract shapes go on imagery and decorative UI.** [M3] Image crops, avatars, hero art, loading, celebration and
  empty states are fine. Keep them off text-heavy containers and primary content containers (cards, rows, sheets,
  dialogs), which use the corner scale.
- **Essential shapes can morph to communicate change.** [M3] A morph means "this changed state". Never morph
  just to decorate.
- **Shape is versatile, not semantic.** [M3] Don't give one shape a fixed meaning that users must learn. The
  meaning comes from the change and the context. (Our one exception: `boom` only for error, recording or
  ringing. [shell])
- **Emphasize aesthetic moments with shape** [M3]: one expressive hero per surface (the now-playing cover, a
  lock-screen field, an empty state), not on every element.
- **Corner scale** [MDC tokens = `Motion.shape*`]: none 0, extraSmall 4, small 8, medium 12, large 16,
  largeIncreased 20, extraLarge 28, extraLargeIncreased 32, extraExtraLarge 48, full. Never use literals. Nest one
  step down from the container. [shell]
- **Lopsided shapes** [shell, picked 2026-11-13 from mockups in the gallery's Fit tab]: M3 gives no shape a fixed
  job ("Shape is versatile, not semantic"), so the shell places a lopsided shape only where its direction says
  something: `fan` with its square corner in the corner it grows from (hot corners; the dock Downloads stack
  rests as a circle and is a fan while its grid is open; unseen downloads = a still primary-container `softBurst`
  in place of a dot; hover is only the state layer cropped to the shape, 2026-11-14),
  `heart` for liked (Like toggle morphs circle -> heart), `ghostish` for empty states. Never spin them, keep them
  at 40 px or more, put the icon on the shape's centroid (`Components/ShapeIcon`, `Shapes.info().cx/cy`), one per
  surface. Refused after the trial: `arch` cover crops, `arrow`/`slanted` behind Up next.
- Morph rules in the shell [shell, shape-system memory]: morph = state change, spin = something is running, at most
  one spinner per surface, masks use calm/festive shapes and never spin, no thin shapes under 36 px.
- **The real shape library** [androidx `compose/material3/.../MaterialShapes.kt` + `graphics/graphics-shapes`,
  read 2026-11-13]: 35 shapes (Circle, Square, Slanted, Arch, Fan, Arrow, SemiCircle, Oval, Pill, Triangle,
  Diamond, ClamShell, Pentagon, Gem, Sunny, VerySunny, Cookie4/6/7/9/12Sided, Ghostish, Clover4/8Leaf, Burst,
  SoftBurst, Boom, SoftBoom, Flower, Puffy, PuffyDiamond, PixelCircle, PixelTriangle, Bun, Heart). Each is a
  `RoundedPolygon`: vertices with a per-vertex `CornerRounding(radius, smoothing)`, repeated (and mirrored) around
  the centre, then `normalized()` into the unit square, centred by its bounds. Pill and Oval are **diagonal**; Boom
  has 15 near-sharp spikes; Pentagon has straight sides. A `Morph` measures both outlines, matches corners by
  distance (convex only with convex), cuts the cubics so they pair up and interpolates them, so corners travel
  to corners. The shell's port: `Components/GraphicsShapes.js`, `Components/MaterialShapes.js`, `Shapes.poly/morph`,
  `Components/MaterialShape.qml`; look at them in `gallery/shell.qml`. Since S3 (2026-11-13) every shell shape
  component draws from them (`MorphShape`, `ShapeBadge`, `ShapeMask`, `LoadingIndicator`, `WeatherGlyph`); the old
  polar table is gone. Turning shapes are drawn at `Shapes.spinFit` (farthest point on the box's inscribed
  circle), still ones fill the box. [shell, 2026-11-13]
- **Loading indicator motion** [androidx `LoadingIndicator.kt`]: indeterminate = Morphs through SoftBurst →
  Cookie9 → Pentagon → Pill → Sunny → Cookie4 → Oval and back; a new morph every 650 ms on
  `spring(dampingRatio 0.6, stiffness 200, visibilityThreshold 0.1)` (it overshoots: the raw progress goes into the
  morph and the rotation); rotation = progress × 90 + 90° per finished morph + one linear turn per 4666 ms;
  48 dp container, 38 dp shape, scaled by `calculateScaleFactor` so every shape fits while it turns. Determinate
  = Circle (turned 18°) → SoftBurst by progress, rotating −180° over the range. → `Components/LoadingIndicator.qml`
  (indeterminate, on this timing since S3).

## Motion

- **Springs, two kinds** [MDC Motion.md]: *spatial* (position, size, scale, radius; may overshoot) and *effects*
  (colour, opacity; never overshoot). Speed follows size or distance: **fast** for small parts (switches, buttons),
  **default** for things that cover part of the screen (sheets, drawers), **slow** for full-screen moves.
  - Standard scheme: fast 1400/0.9, default 700/0.9, slow 300/0.9; effects 3800/1, 1600/1, 800/1 (stiffness/damping).
  - Expressive scheme (ours, `Motion.spring*Spatial`): fast 800/0.6, default 380/0.8, slow 200/0.8.
  - In QML: `Spring { speed }` for spatial, `Fade` / `ColorFade` for effects.
- **Container transform** [MDC Motion.md]: "designed for transitions between UI elements that include a container. This
  pattern creates a visible connection between two UI elements"; the containers are the shared element and "their
  contents are swapped" while they transform. Use it only when the two places are visibly the same element. The
  launcher tried growing out of the dock button; the user found it Windows-like and wanted it centred and
  Spotlight-like (2026-11-08), so it now pops from its bar (scale 0.92 → 1 + fade) and opens downward. [shell]
- **Spotlight in M3E terms** [shell, 2026-11-08]: Spotlight's capsule = a full-round M3 search bar on
  surface-container-high with elevation; its results window = a separate card (extra-large corners) 8 px below; its
  Apps/Files/… buttons = round tonal icon buttons at the bar's end whose label slides out on hover; "Top hit" = a
  section header over the best match. Keep the M3E parts: spring motion, shape-badge selection, colour roles.
- Every component gets enter/exit and state-change motion (`Appear`, `Collapse`, `SwapText`). Nothing snaps. [shell]
- **One spring per size change** [shell, 2026-11-21; spec from androidx `tokens/ExpressiveMotionTokens.kt`]: when a part
  inside a card springs (a list opening, a `Collapse`), the card's height follows its content directly. A second
  spring on the container lags behind and the content spills out (OcrCard history, fixed 2026-11-21). Part-of-screen
  size changes use the default spatial spring, 380 / 0.8.
- Springs keep their velocity when retargeted. Use them for anything that can change mid-flight. [MDC]
- **New motion uses `Components/SpringValue.qml`**, not `Behavior { Spring {} }`. `Spring` is a `SpringAnimation`,
  which steps in fixed 16 ms slices (~62 updates/s) and judders on the user's 100 Hz screen. `SpringValue` integrates
  the real frame time and takes the MDC stiffness / damping ratio above directly. Opacity and colour (`Fade`,
  `ColorFade`) already run every frame. [shell, user request 2026-11-07]
- **Kicks and shakes are springs too** [shell, 2026-11-14]. A shape morph or a feedback kick is `spring.jump(from)`
  then `spring.target = rest` on a `SpringValue` with `Motion.landingStiffness` / `Motion.landingRatio` (the old
  `springLanding` bounce). A shaking icon (bell, reminder, ringing alarm) is `Components/Wiggle.qml`, not hand-written
  keyframe angles: one fling and a loose spring, so every shake swings and settles alike. No `SpringAnimation` left in
  Modules/ or Components/ except `Spring.qml` itself.

## Colour and type

- Container roles are fills only; text and icons on them use the matching `on_*` role. [M3 colour roles]
- Which container role each component uses (androidx `tokens/<Name>Tokens.kt`, checked 2026-11-21). Pick the
  component first, then its role; don't pick a `surface_container_*` step by eye. [androidx tokens]

  | Role | Components |
  |---|---|
  | `surface` | top app bar (at rest), collapsed nav rail, standard nav drawer, tabs, outlined card |
  | `surface_container_low` | elevated card, elevated chips (unselected), bottom sheet, modal nav drawer, expressive standard menu |
  | `surface_container` | floating + docked toolbar (standard), baseline menu, rich tooltip, nav bar, bottom app bar, modal expanded rail, app bar on scroll, toggle filled (icon) button unselected |
  | `surface_container_high` | dialog, search bar, search view |
  | `surface_container_highest` | filled card, filled text field, switch track (off), slider inactive track is `secondary_container` |
  | `inverse_surface` | plain tooltip, snackbar, outlined toggle button selected, slider value label |
  | `primary_container` | FAB (default), vibrant floating toolbar |
  | `secondary_container` | tonal button, selected chip / segment / menu item (baseline), FAB secondary |
  | `tertiary_container` | selected item in the expressive standard menu; vibrant menu container |

  Shell rules built on it (user-approved 2026-11-21, fix 4):
  - Popups (`BarPopup`) are `surface_container`; a section card inside one is a **filled card = `highest`**, never `high`.
  - List rows, connected form groups and their empty-state boxes are **segmented list items = `surface`**
    (androidx `ListTokens.ItemSegmentedContainerColor`, expanded rows too); selected = `secondary_container`.
  - Hover is a state layer (`on_surface` 8%), never a lighter fill.
  - Progress / empty-day tracks (ring track, empty heatmap cells) = `secondary_container`; heatmap today = `tertiary_container`.
  - Value badges (scrub time) and hint pills over windows = `inverse_surface`.
  - Toggle icon buttons off on a popup = tonal (`secondary_container`; on = `secondary` or the item's own accent).
  - No androidx counterpart (bar chips on the bar, info pills): `high`, the one-step lift; neutral info pills sit one step from their parent.
  - Wells inside a `highest` card (video frame, caption box, stat tiles) and tab tracks = `surface`.
  - Connected switches unselected = `secondary_container` (like `ConnectedButton`); a floating toolbar = `surface_container` + level 3.
  - Snackbar-like toasts = `inverse_surface` + `inverse_on_surface`.
  - Hero cards filled with a seeded colour (Immersion book card) keep their own palette inside.
  - TV (`tv/`) keeps its own focus system (idle `high` at ~85% alpha over cinematic backdrops, focus = `TvState.accentContainer`);
    no TV tokens in m3-source, so only tracks and toasts follow the rules above (user said "do the rest in one go", 2026-11-21).
  - Files: list rows = `surface` on the `surface_container_low` content card; the sidebar stays `surface_container` (spec: standard drawer = `surface`; kept as a pane).

- Palette generator: Quickshell (main shell, Files, TV, polkit, welcome, SDDM) uses its own Material 3 Expressive
  generator (`scripts/m3e_colors/generate.mjs`, backed by `@materialx/material-color-utilities` with
  `SpecVersion.SPEC_2025` by default and an A/B `2025`/`2021` toggle in `WallpaperSwitcher.qml`'s Style drawer),
  atomically writing `~/.local/state/quickshell/colors.json` and syncing SDDM. `matugen` 4.2 stays in parallel for
  the other 29 desktop app templates with `[templates.quickshell]` disabled. [shell, 2026-11-28]
- Contrast: text 4.5:1, icons and large text 3:1. [Android core app quality, via m3-catalog]
- No decorative typefaces for body text. [M3] Emphasized type styles mark the key text (`emphasized: true`).
  Fonts: Google Sans, Rounded-X Mgen+ 1c for Japanese (was Zen Maru, then M PLUS Rounded 1c; 2026-11-30), bold type, no borders. [shell]
- Type scale = androidx `TypeScaleTokens` (androidx-main, checked 2026-11-09); `Typography.scale` matches it role
  for role. Weights: regular 400, medium 500, bold 700. Emphasized = 500 for display/headline/title-large/body,
  700 for title-medium/small and labels. Nothing in the scale is 900 (`Font.Black`). Baseline tracking was
  revised: body-medium and title-medium are 0.2 (emphasized keeps 0.25 / 0.15). [androidx tokens]
- Set text through `StyledText { role }`, not literal `pixelSize`/`Font.Bold`: the role carries tracking, weight
  and (flex) the `opsz` axis, which plain `Text` misses. Large clock numerals are the accepted exception. [shell]
  `RollingDigits` takes the same `role` (+ `emphasized`, default true); a `TextEdit` can't be a `StyledText`, so it
  sets `Typography.size/weight/tracking(role)` itself. [shell]
- Flex text also carries `GRAD 50` (`Typography.grade`): grade thickens strokes without widening glyphs, so
  layouts don't shift. Weight 400 alone read thin and soft on the dark palette through Qt's distance-field text
  (side-by-side render 2026-11-11, user agreed). Keep weights per the scale; tune `grade`, not weights. [shell]
  `jp: true` text is Rounded-X Mgen+ 1c (`Typography.familyJp`) and gets no grade. Mixed Latin/Japanese text (glosses) stays plain Flex:
  `~/.config/fontconfig/fonts.conf` appends Rounded-X Mgen+ 1c to Google Sans Flex / Google Sans / Google Sans Code, so Japanese
  glyphs fall back to it, not Noto Sans CJK (QML has no `font.families` list in Qt 6.12). [shell, 2026-11-11]
  Fallback glyphs can't follow Flex's axes, so `StyledText` sets `font.weight` from `Typography.fallbackWeight(axes)`:
  the Mgen+ static weight whose stems match Flex's `wght` + GRAD/2 (500 / 700 / Heavy 800 / Black 900; measured
  stems 2026-11-30). Capping at Bold made ASCII `?()` look heavier than the kana in emphasized lines. [shell]
  Text that is `jp` or holds kana/kanji/full-width forms (`Typography.hasJp`) goes further: Flex takes the `wght`
  that reads as heavy as that Mgen+ step (500/700/800/900 → 480/540/600/660, matched by eye at 14 and 22 px;
  equal stems still looked Latin-heavy) and GRAD 0 (`Typography.jpAxes`), so Latin, digits and ASCII punctuation
  sit level with the kana. Pure Latin text keeps the role's own axes. [user, 2026-11-30]
- `jp: true` text always takes the heavy weight mapping (regular → Medium, medium/bold → Bold) via
  `Typography.weight(role, emphasized, jp)`: the JP Regular at 400 read thin in the transcript. [user, 2026-11-11]
- Component roles (androidx-main tokens, checked 2026-11-09): chip labels (assist, filter, input, suggestion) and
  tonal buttons = labelLarge; tabs = titleSmall; horizontal nav-rail item = labelLarge, vertical nav-rail and nav bar
  = labelMedium; badge = labelSmall; small app bar title = titleLarge, its subtitle = labelMedium. [androidx tokens]
- Emphasized type is for attention: important actions ("begin recording") and important information ("unread
  messages"), and the most important item gets the strongest treatment. [M3 blog "Start building with M3 Expressive"]
  Emphasized everywhere flattens the hierarchy back out; keep baseline for chrome and emphasize the selected/active
  or the one key item. [secondary sources, consistent with the blog] A value and its unit share one style.

### Cinematic & editorial typography (Google Sans Flex)

M3 Expressive expands the 15-style baseline scale to **30 styles** (15 baseline + 15 emphasized; `androidx …/tokens/TypeScaleTokens.kt`, `mdc docs/theming/Typography.md`) and pairs it with **variable-font editorial treatments** to create distinct emotional moments rather than uniform utilitarian lists [M3 Typography / Applying type].

- **Google Sans Flex 6-axis design space** (`Typography.qml`, `StyledText.qml`):
  - `opsz` (`6..144`): auto-tracks rendered `pixelSize` so display headlines get sculpted proportions while small labels stay open and legible.
  - `wdth` (`25..151`): expands hero/editorial titles (`116–132`) for magazine/poster presence, or condenses tracked eyebrows (`92`).
  - `wght` (`1..1000`): drives bold visual anchor contrast (up to `950` on single-surface cinematic heroes; never `900+` on body or chrome).
  - `ROND` (`0..100`): tunes personality from crisp editorial terminals (`16`) to warm playful rounds (`70–100`).
  - `GRAD` (`0..100`): thickens ink density **without changing glyph advance widths**, enabling layout-safe hover/active emphasis and dark-theme optical balance (`Typography.grade = 65`).
  - `slnt` (`-10..0`): subtle kinetic lean (`-6`) reserved for live/temporal indicators.
- **Kinetic Mix pairing grammar** [shell, `Typography.presets` in `Typography.qml`]:
  - **One hero voice per surface (`preset: "cinematic"`):** `wdth 132, wght 950, ROND 16, GRAD 100, tracking -0.6` — ultra-wide, crisp concert-poster punch for the single focal title (Now Playing track title, Detail page title).
  - **Playful display (`preset: "hero"`):** `wdth 126, wght 860, ROND 70, GRAD 70, tracking -0.4` — bouncy Android 16 poster voice for lock/welcome/full-bleed showcase banners.
  - **Editorial rhythm (`preset: "editorial"`):** `wdth 116, wght 820, ROND 45, GRAD 65, tracking -0.2` — warm, confident voice for page titles, section headers, artist links, and active synced lyrics.
  - **Tracked kickers (`preset: "eyebrow"`):** `wdth 92, wght 800, ROND 40, GRAD 70, tracking +0.9` — condensed, crisp uppercase metadata (`SPOTIFY · ALBUM`, `PLAYLIST`, `TOP HIT`).
  - **Live callouts (`preset: "live"`):** `wdth 106, wght 840, ROND 80, GRAD 90, slnt -6` — kinetic indicator for active/live temporal states.
  - **Chrome & body stay baseline:** Never apply `cinematic` or `hero` to body paragraphs, list subtitles, or toolbar chrome — high contrast between expressive display and calm body is what makes editorial typography feel intentional.
- **State-driven axis morphs:** Bind `StyledText { active: hovered || pressed }` for layout-safe tactile emphasis (`GRAD +40`, `ROND +35` animated on `Motion.expressiveDefaultEffects`). Use `RollingDigits` for numeric counters and scrubbers so digits roll instead of jittering.
- **Japanese / CJK optical parity:** `StyledText` detects kana/kanji/full-width characters via `Typography.hasJp(text)` and automatically routes through `Typography.jpAxes()` + `Typography.fallbackWeight()`, so `Rounded-X Mgen+ 1c` and mixed Latin/digits sit optically level even when `preset: "cinematic"` or `"editorial"` is active.
