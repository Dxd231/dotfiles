# M3E components

Part of `docs/m3e/` (index: `README.md`). Shell surfaces built from these live in `surfaces/`.

## Components

- **Buttons** [M3 via the m3-catalog rules]: one filled (primary) action per surface, the rest tonal or text.
  Labels on one line, sentence case, at most one leading icon. Toggle icons are filled when selected.
- **Button groups** [MDC ButtonGroup.md, new in Expressive]: *standard* groups keep one size and stay on one
  line. *Connected* groups use one colour style and hold toggles or segments; the pressed one changes width and
  shape. → `ConnectedButton` (2 px gaps, round ends, 8 px inner corners, 4 when pressed, fully round when selected).
- **Pick one of a few (single select)** [androidx `samples/ButtonGroupSamples.kt` SingleSelectConnectedButtonGroupSample;
  mdc `docs/components/Chip.md`, 2026-11-21]: a connected group of toggle buttons, icon + label, the icon filled
  when checked (role radio). Filter chips are for filtering content ("use tags or descriptive words to filter
  content"), not for choosing how an action runs. → `ConnectedButton` (`showCheck: false`, `iconFilled: selected`);
  OcrCard's engine re-read.
- **Chips** [androidx `tokens/FilterChipTokens.kt`, `AssistChipTokens.kt`, 2026-11-21]: the flat chip needs a 1 px
  outline (no borders here), so `Chip` is the *elevated* chip: unselected `surface_container_low` + level-1 shadow
  (2 on hover, 0 disabled), selected `secondary_container` keeps the shadow. On popups (`surface_container`) it
  reads a step darker than the panel; that is the spec, not a bug. [user chose exact, 2026-11-21]
- **Loading indicator** [MDC `docs/components/LoadingIndicator.md`; M3 loading-indicator/guidelines, 2026-12-04]: for
  short, indeterminate-only waits between `200 ms` and `5 s` (replaces most indeterminate circular spinners). Morphing
  shapes, optionally contained in a round container. → `LoadingIndicator`. Never transitions into a determinate bar.
  Longer (`> 5 s`), measurable, or indeterminate→determinate work: `WavyProgress` / `WavyRing` (full usage matrix below).
- **Toolbars**: emphasize one action; floating toolbars use round buttons. [M3 via m3-catalog] → a 56 px
  `surface_container_high` pill, groups 16 px apart, no dividers. [shell]
  Dock focus = a small `primary` dot gliding under the focused app (the user's macOS-like pick, 2026-11-08), running
  apps a 4 px `on_surface_variant` dot; no highlight shape behind the icon. [shell]
- **FAB**: one per screen, FAB menu 2–6 labelled items. **Navigation bar**: 3–5 labelled destinations, one active.
  [M3 via m3-catalog]
- **Text fields**: the label stays visible. [M3 via m3-catalog] Search fields are 40 px full-round
  (`TextField { compact: true }`). [shell]
- **Dialogs**: actions on the trailing edge, confirm closest to it. [M3 via m3-catalog] Basic dialog [MDC Dialog.md;
  m3.material.io dialogs/specs, 2026-11-09]: `surface_container_high`, 28 corners, 280–560 wide, 24 padding, optional
  icon (24, `secondary`), headline headlineSmall `on_surface`, 16 to the supporting text (bodyMedium
  `on_surface_variant`), 24 to the actions: text buttons, end-aligned, 8 apart; scrim 32 %. No close X (that is the
  full-screen dialog's header, and full-screen dialogs are for compact windows only; medium and up use a basic
  dialog). Dialogs hug their content (width 280–560, height grows with it until the window runs out, then the body scrolls).
  → Files Quick Look (`files/Ui/QuickLookSheet`): a basic dialog with the preview as its body, sized to it (a picture
  sets the shape, text/folders take their height), springing between items.
- **Lists** [shell]: connected rows, 2 px apart, large outer and extra-small inner corners; selected or current =
  colour role + shape change (the row rounds), never an outline.
  - **Expressive list item states** [M3 Lists, quoted by several ports; baseline lists are marked "Not recommended.
    Use expressive lists instead."]: rest 4 dp inner / 16 dp outer, **hovered 12 dp**, focused / pressed / dragged /
    **selected 16 dp all round** ("Selected list items have a 16dp corner radius all around"). When states overlap the
    shape follows pressed > dragged > selected > focused > hovered > rest. The shape moves on the fast spatial spring and
    the colour on the default effects spring. The state layer takes the row's shape.
- **State layers** [M3 Interaction > States]: an overlay in the content (`on_*`) colour, one at a time: hover 8 %,
  focus 10 %, pressed 10 %, dragged 16 %, disabled content 38 %. (12 % for focus/press is the old M2 value.)
- **Cards / image tiles** [MDC Card.md]: hover and drag raise the card (elevation) plus the state layer; checked shows
  a check icon and changes the foreground colour. Carousel items are masked on `shapeAppearanceExtraLarge` and change
  only the mask as they move. Nothing in M3 morphs a tile into an abstract shape on hover: hover is a quiet state
  (layer, lift, corner step); the stronger change is kept for selected/playing.
- **Card vs dialog tokens** [androidx compose/material3 tokens/ElevatedCardTokens.kt, FilledCardTokens.kt,
  OutlinedCardTokens.kt, DialogTokens.kt, MenuTokens.kt]: elevated card = surface_container_low, level 1 (hover 2,
  dragged 4), CornerMedium (12); filled = surface_container_highest, level 0, 12; outlined = surface + 1 dp
  outline_variant, level 0, 12 (needs a border: not used here); dialog = surface_container_high, level 3,
  CornerExtraLarge (28), and is modal. Menu container = surface_container, level 2. A non-modal floating result
  (no focus, goes on its own) is an elevated card, with the rarer actions behind a ⋮ at the top end.
  → `Modules/CaptureCard` [shell, 2026-11-21, user's pick].
  → Files grid tiles [shell, 2026-11-11]: rest largeIncreased (20), hovered / selected / drop target extraLarge (28),
  pressed large (16: a press squeezes, like a connected button's inner corners); the picture inside nests one step
  down (16 / 20 / 12) and both move on the fast spatial spring.
- **Carousel** [MDC Carousel.md]: items are *masked* as they scroll ("mask and unmask items as they are scrolled across
  the viewport"); nothing rotates or tilts. Item corners are `shapeAppearanceExtraLarge`, the same on every item.
  Hero layout: one large item (at most twice as wide as tall) with small items beside it. → `WallpaperCard` keeps
  every card upright on extraLarge corners. [shell]
  - **Mask, don't scale** [MDC `carousel/res/values/dimens.xml`, 2026-11-08]: all items keep one height; only the mask
    width changes, interpolated between keylines (MDC `KeylineState`). Small items are `small_item_size_min/max` =
    **40–56 dp**, gone items 1 dp, small-item corner 28 dp. No fade, no scale, no shadow on side items; the picture
    stays still at the large-item size and the mask crops it. Overlays fade with the mask width (Carousel.md's
    `lerp(1, 0, 0, 80, maskRect.left)` example). Gap 8 dp (the Carousel.md sample uses 4 dp margins each side).
    → `WallpaperSwitcher` keylines: hero `cardWidth`, medium/small share the rest 72:28, 56 px edge sliver.
- **Date picker** [MDC DatePicker.md]: selected day = `colorPrimary` fill with `colorOnPrimary` text; today =
  `colorPrimary` text with a 1dp `colorPrimary` outline. We have no outlines, so today is a `secondary_container`
  circle instead [shell]. Day indicators are one size (the cell) and one shape; the selection never changes shape
  between picks. → `CalendarPopup`.
- **Shape traps seen in this shell** [shell, 2026-11-08]: per-item silhouettes in a button row (power menu), a
  selection that cycles through shapes on every pick (calendar), several spinners on one surface while nothing runs
  (wallpaper picker), abstract shapes on badges under 36px (immersion streak/best, palette dots), and sibling panels
  with different cover masks (continue card). Fix: one shape for siblings, circles for small badges, spin only while
  working, morph only on a real state change.
- **Menus, as androidx builds them** [compose/material3 Menu.kt DropdownMenuGroup + MenuDefaults.kt + tokens/
  SegmentedMenuTokens.kt, StandardMenuTokens.kt, MenuTokens.kt; read 2026-11-21]: an expressive menu has no card
  around it. It is a column of groups 2 dp apart (GroupSpacing), each its own surface: surface_container_low,
  shadow level 2, 2 dp vertical padding. Group corners: alone = large (16); first = large top / small (8) bottom;
  last = small top / large bottom; middle = small; once hovered and left, a group settles to small (inactiveGroupShape,
  fast spatial spring). Items: 44 high, inset 4 dp, no fill of their own (state layer only), label labelLarge (code;
  the token says bodyLarge, marked TODO), icons 20, 12 dp icon gap; shapes first = medium top / xs bottom, last =
  xs top / medium bottom, middle and alone = xs; selected = medium on tertiary_container. Hover does not change an
  item's corners. → `Components/MenuGroup` + `MenuItem { grouped: true }` (CaptureCard ⋮ menu, 2026-11-21).
  Pick-one / toggle rows: `MenuItem { selected }` (SelectableDropdownMenuItem): tertiary_container +
  on_tertiary_container, all corners medium, leading icon → check. Give grouped items `x: 4; width: parent.width - 8`.
  The older shell menus below (rows filled on one extra-large card) differ from this.
- **Menus** [shell]: `MenuItem` rows in a vertical connected group on an extra-large card; leave unavailable
  items out instead of greying them. Several groups stack 8 apart (no dividers). A context menu grows (scale spring + fade) out of
  the pointer corner and flips to the other side at the window edges. → `files/Ui/FileMenu`.
  Keep the card short (~10 rows): everyday actions on it, the rarer ones behind a "More ▸" row that opens a second card
  beside it (the same side card as "Open with ▸", hover-rest to open). [shell, 2026-11-11]
- **Expressive (vertical) menus** [m3.material.io/components/menus/specs, snippet, 2026-11-11]: the M3E variant
  ("rounded corners, standard and vibrant color styles, more selection states, and submenu motion"); groups are
  split by a gap (or a divider). Numbers from ports that read the `md.comp.menus.*` tokens / Compose `MenuDefaults`
  (floor/material PR #305, material-esm PR #143/#151, hfournier/astro-components #161; they mostly agree):
  container 16 corners, 4 padding, items 44 high (one port says 48) 2 apart, item corners 4 with 12 on the group's
  outer ends, **selected item = a 12-corner pill in `tertiary_container` / `on_tertiary_container`** (no check
  mark in the expressive look), 2 between groups. Ports disagree on whether tertiary is the standard or the vibrant
  style; confirm against androidx `MenuDefaults.kt` before relying on it.
- **Shortcuts** [shell]: a `KeyCap` beside the action, never "· F" text.
- **Keyboard focus** [MDC material-web `tokens/_md-comp-focus-ring.scss`, `docs/components/focus-ring.md`, 2026-11-08]:
  M3's indicator is a ring, 3 px `secondary`, 2 px outside the item, growing to 8 px on arrival. This shell has no
  outlines, so the user picked a **focus back plate** instead (2026-11-08) [shell]: a filled `secondary` plate behind
  the focused item, concentric corners, peeking out 6 px (swells to 10 px on arrival), one plate that glides between
  items on a spatial spring so the move shows its direction. Keyboard focus only, never hover. (The manga
  library had one; its 2026-11-08 rebuild dropped it, so no live example now.)
  - **Never put the plate behind an item that already has a fill** [shell, 2026-11-09]: a plate peeking out around
    a filled selected tile reads as a thick border (Files grid, the user said it "feels off"). Where focus and
    selection are the same item, move the selected fill itself instead: one `secondary_container` card under the
    items, gliding to the selection on per-edge springs, the leading edge stiffer so it stretches toward where it
    goes (like the sidebar's gliding pill). → `files/Ui/SelectionFill`.
  - **Several selected** [shell, 2026-11-09, user's pick; M3 "checked card" = colour + check icon]: each selected
    item gets its own `secondary_container` fill plus a small round check badge on its preview (grid) or in place of
    its kind glyph (list); with one selected, the gliding fill alone stays. The focused item is the one the fill
    glides to.
  - **Big icon / thumbnail views: NEVER glide the focus indicator** [shell, user rule 2026-11-15]: in a view of
    big icons or thumbnails (icon grids, picture/thumbnail grids, cover shelves) the selected fill or focus plate
    fades: the old one fades out in place while the new one fades in on the new item (two slots taking turns; a
    layout shift on the same item moves the lit one without a fade). A bare crossfade looks crude (user
    2026-11-15): use **fade + grow**: the new fill fades in (`Fade` default) while a SpringValue grows it from 92 %
    (stiffness 900, ratio 0.7, a slight overshoot), its badge pops in from 0.5 a beat behind; the old fill fades
    out faster (`Fade` fast) while it shrinks to 96 %, so two full fills never show at once. A glide sweeps over the other big
    items. Compact lists and rows still glide. → `Modules/AppLauncherView.qml` home grid (fades) next to its Recent
    list (glides). Older gliding fills on thumbnail views (e.g. `files/Ui/SelectionFill` on Files' grid) predate
    the rule: switch them when touched.
- **Destructive bulk actions** [shell, 2026-11-08]: a quiet icon button whose first press grows (width spring) into an
  `error_container` pill that asks ("Clear history?"); the second press acts, and Esc or 4 s turns it back. No dialog
  for one undoable-feeling step; the change of colour role + shape is the state change. → `ClipboardManager` wipe.

- **Navigation rail, expressive** [MDC NavigationRail.md, 2026-11-09]: collapsed 96 dp wide (80 in baseline M3), item
  min height 64, items 4 apart, icon 24. Active indicator 56 × 32 full-round; expanded (icon-start) indicator hugs the
  label, 56 high. Active label colour goes on_surface_variant → secondary, not bold. The expanded rail **replaces the
  navigation drawer** ("The navigation drawer is being deprecated in the Material 3 expressive update", MDC
  NavigationDrawer.md); expanded width 220–360 is third-party (m3-expressive-react #178). → file manager sidebar.
- **Side sheet** [MDC SideSheet.md; max from m3.material.io specs snippet]: standard sheets sit beside the content (no
  scrim, `surface`, elevation 0), modal sheets cover it (scrim, `surface_container_low`, dismiss on outside tap);
  256 dp sample width, 400 max, large corners, 16 dp margin when detached. Standard sheet anatomy [m3.material.io
  side-sheets/specs, 2026-11-09]: `surface` container, optional `outline_variant` divider, titleLarge headline in
  `on_surface_variant`, 24 dp side padding. → Get Info (modal). Not the preview pane: see Supporting pane.
  Ours [shell, 2026-11-10] (`files/Ui/InfoSheet`): detached modal sheet, 16 clear of the window on three sides,
  `surface_container_low`, extra-large corners like the window's other cards, width 30 % of the window clamped
  300–400; slides in from the trailing edge on the expressive spring (380 / 0.8), out at 700 / 1; sections Appear
  in steps. Headline "Info" + close icon button. Choices in it are connected groups (app list rows: the default is
  `secondary_container` and fully rounded; permission bits: connected buttons, a mixed bit shows a dash icon).
- **Supporting pane** [m3.material.io canonical-examples/supporting-pane + breakpoints/expanded, 2026-11-09]: the
  canonical layout for content that supports the focus pane: at expanded widths a **fixed 360 dp pane** on the leading
  or trailing side (compact/medium: below, or a bottom sheet). Facts inside it are two-line list items (72 high, 16
  side padding, headline bodyLarge `on_surface`, supporting bodyMedium `on_surface_variant`) [M3 list tokens via
  material-web list.md]. Ours [shell]: Files' preview pane is one, as a third card like the sidebar
  (`surface_container`, extra-large corners, 12 px spacer, no divider), only in windows ≥ 840 (narrower it stays
  folded; no bottom-sheet fallback yet), width springs open. → `files/Ui/PreviewPane`.
- **Search bar** [m3.material.io search specs, snippet]: 56 dp high, 16 dp side padding, expands on focus; a docked
  search view is 360–720 dp wide. Our compact 40 px search pill stays the default inside toolbars. [shell]
  Colour: search bar = `surface_container_high` [androidx `tokens/SearchBarTokens.kt`]; every other field
  (compact or not) is a filled text field, `surface_container_highest` [`FilledTextFieldTokens.kt`]. `TextField { search }`
  picks it; it defaults on for a compact field whose leading icon is `search`. [2026-11-21]
- **Snackbar** [MDC Snackbar.md]: one at a time (a new one replaces the old), an action such as Undo for the step just
  done, 8 dp margin, body-medium text. Use it for undoable file operations, not for errors that need a choice.
  Tokens [MDC Snackbar.md, 2026-11-09]: container `inverse_surface`, text `inverse_on_surface`, action text button
  `inverse_primary`, extra-small corners, 6 dp elevation (our level 3). Ours [shell] (`files/Ui/Snackbar`): it leaves
  after 6 s but not while hovered; a new message gives a small scale kick so the swap is seen; the same slot turns into
  the destructive-confirm pill (`error_container`, full round, bold text) for "delete for good?". Measure the text in
  the weight it is drawn in, or the springing width elides it.
  Progress [shell, 2026-11-10, user's pick]: a copy/move running past 400 ms takes the same slot as a full-round 64 px
  pill on the same `inverse_surface`: verb + name (bodyMedium, bold) over a determinate `WavyProgress` (`inverse_primary`
  on a 24 % `inverse_on_surface` track), the amount (labelMedium) at the bar's end, and the snackbar's text button
  reading Cancel. When the job ends its Undo snackbar takes over, so height, corners and width spring between the two.
  The wave stops while the job waits on a question. Quick jobs never show the pill.
- **Breadcrumbs**: M3 has none (no component in MDC or m3.material.io, checked 2026-11-09). Our pick [shell]: path
  segments as chips with chevrons between, the current one in `primary` text; click to go, type to edit.
- **Tabs** [MDC Tabs.md; m3.material.io/components/tabs/specs, 2026-11-09]: primary tabs sit at the top of the content
  under the app bar. Container 48 dp (64 with icon over label), inline icon 24 dp with 8 dp to the label, titleSmall
  label, active label/icon `primary`, the rest `on_surface_variant`; the state layer fills the (square) tab. Active
  indicator: **a 3 dp line** (secondary tabs 2 dp), shape 3/3/0/0, at least 24 dp, as wide as the content on primary
  tabs, sliding between tabs; a 1 dp divider under the row. No M3E change to tabs was found (Compose only split the
  indicator into Primary/SecondaryIndicator). M3 tabs don't close: document tabs (browser/Finder) have no M3 spec.
  Ours [shell]: Finder shows the bar only with 2+ tabs; no divider (no borders); the indicator stretches toward the
  next tab (SelectionFill); a close button on the active/hovered tab is our extension. Not a pill: a full-height pill
  is the nav rail/bar indicator, and was the first, non-canonical try. → `files/Ui/TabStrip`.
- **Floating toolbar** [MDC FloatingToolbar.md; sizes from ports of the androidx code (pub.dev m3_floating_toolbar, floor/mtrl
  PR #310), 2026-11-09]: a full-round (50 %) container, standard colour `surface_container` (vibrant `primary_container`),
  64 dp high, 8 dp padding, items 4 dp apart, 16 dp from the edge, icon buttons (40 dp in 48 dp slots, 24 dp icons). It
  may hide on scroll (`HideViewOnScrollBehavior`); then pad the content by its height. Elevation: Level0 alone, Level1
  with a FAB in Compose; we give it a level-2 shadow because the content scrolls under it. [shell] → Files toolbar.
  Mutually exclusive view toggles in it are one connected button group (`ConnectedButton`, 40 px high, 48 wide,
  24 px icons, filled icon when picked) instead of loose icon buttons. [shell, from "Button groups" above, 2026-11-11]
  Selection bar [shell, 2026-11-10, user's pick]: with 2+ items selected the same pill morphs into the vibrant
  colour (`primary_container`, icons `on_primary_container`): close, the count (rolling digits), copy, cut, trash, More;
  its width springs and both layouts sit pinned to the leading pad under `clip`, cross-fading with a small scale.
  It doesn't tuck away on scroll while a selection is up. → `files/Ui/FloatingToolbar`.
- **Panes** [m3.material.io/styles/spacing, 2026-11-09]: panes are layout containers; medium and up use 24 dp margins and
  a 24 dp spacer between panes (a drag handle sits in it when resizable). No official pane corner radius was found. Files
  uses 12 px margins/spacer (Hyprland already gaps the window) and extra-large corners on both panes. [shell]

## Wavy progress indicators (`WavyProgress`, `WavyRing`, `WavyProgressMath.js`)
Ported directly from `androidx.compose.material3` (`WavyProgressIndicator.kt`, `internal/LinearWavyProgressModifiers.kt`, `internal/CircularWavyProgressModifiers.kt`, `ProgressIndicator.kt`, `tokens/{Linear,Circular}ProgressIndicatorTokens.kt`, `tokens/MotionTokens.kt`) **[androidx]**:
- **Linear (`WavyProgress.qml`):** Quadratic-to-cubic Bézier wave (`controlY = min(height - strokeWidth, amplitude * 2)`) sliced by arc-length `CubicPathMeasure` (`progressPathScale = fullLength / fullWidth`). Tokens: thickness `4` (thick `8`), amplitude `3`, determinate wavelength `40`, indeterminate wavelength `20`, gap `4`, stop dot `4` (shrinks smoothly as progress reaches the end), wave speed `1 wavelength/s`. Amplitude eases over `500 ms` (`EasingStandard (0.2, 0, 0, 1)` increasing, `EasingEmphasizedAccelerate (0.3, 0, 0.8, 0.15)` decreasing); `flattenEnds` flattens at `<= 0.1` and `>= 0.95` on progress bars and stays off on media scrubbers (`handle: true`) **[shell]**. Indeterminate runs the 2-line `1750 ms` cycle (head/tail delays `0/250/650/900 ms`, durations `1000/1000/850/850 ms`) with `2.5×` accelerated exit handoff to determinate.
- **Circular (`WavyRing.qml`):** Smooth circular track (`RoundedPolygon.circle(n).normalized()`) + wavy active arc morphed from `circle` to `RoundedPolygon.star(n, innerRadius=0.75, rounding=CornerRounding(0.35, 0.4), innerRounding=CornerRounding(0.5)).normalized()` via `GraphicsShapes.js`, sliced along arc-length with counter-rotated wave drift (`-waveOffset * 360°`). Tokens: thickness `4` (thick `8`), amplitude `1.6` at `48 px` container, wavelength `15` (`n = max(5, round(2πr / wavelength))`), gap `4`. Indeterminate runs the `6000 ms` cycle (`1080°` global rotation + 4×`90°` `EasingEmphasizedDecelerate` bursts every `1500 ms` + `0.10 → 0.87 → 0.10` sweep) with `300..600 ms` handoff. Preserves shell extensions (`overdrive` second lap + inner cubic wave, `secondValue` 3-way split, `quicken`/`pace`, explicit `waves`/`gap`, `flattenEnds: false` by default on goal dials) **[shell]**.

### When to use `LoadingIndicator` vs `WavyProgress` vs `WavyRing` vs flat `LinearProgress`
Grounded in `mdc docs/components/LoadingIndicator.md`, `mdc docs/components/ProgressIndicator.md`, and `m3.material.io` Expressive guidelines (verified 2026-12-04) **[M3][MDC]**:

| Scenario / Expected wait | Component | Variant & rules |
|---|---|---|
| **Instant (`< 200 ms`)** | None | Do not show an indicator; delay appearance ~200–250 ms for fast local ops (e.g. `FilesWindow` slow-disk timer) so quick loads never flash. |
| **Short indeterminate (`200 ms – 5 s`)**, unmeasurable | `LoadingIndicator` | Shape-morphing indicator; replaces indeterminate circular spinners for quick fetches, searches, local DB/disk reads, pull-to-refresh, PAM/polkit checks, video seek buffering, app launch. **`contained: true`** over busy imagery/video or floating refresh; **`contained: false`** on clean tonal surfaces or inline beside text/in buttons. **Never** transition a `LoadingIndicator` into a determinate progress indicator. |
| **Long wait (`> 5 s`)**, unmeasurable | `WavyProgress` or `WavyRing` (`indeterminate: true`, `waving: true`) | Use a progress indicator when waits routinely exceed 5 s (e.g. Proton/gamescope game launch, AI/LLM thinking, long Wi-Fi/BT scans, recursive folder size). The wavy active track makes long waits feel less static. |
| **Starts unknown, then reports progress** | `WavyProgress` or `WavyRing` (`indeterminate` → `value`) | Bind `indeterminate` to the connecting/probing/waiting phase and `value` (`0..1`) once progress arrives (downloads, file copy/extract, LocalSend send/receive, ffmpeg encode, batch OCR/upgrade). Both components run the authentic androidx exit→determinate handoff automatically. |
| **Measurable / ongoing active process** | `WavyProgress` (linear) or `WavyRing` (circular) | **Linear (`WavyProgress`):** along the edge/top/bottom of a card, header, snackbar, toast, download row, or media scrubber (`handle: true` for scrubbers; `showStop: true` + `flattenEnds: true` for progress bars). **Circular (`WavyRing`):** centered inside a card, avatar, dial, countdown, or hero ring. |
| **Static metrics, paused states, or micro slots (`< 24 px`)** | Flat `LinearProgress` or `WavyProgress` with `amplitude: 0` | M3E cautions that waves lose legibility at very small sizes and shouldn't animate when nothing is actively running. Keep static meters (disk %, daily task ratio, volume bar), paused transfers/media, and micro indicators flat. |

- **Track thickness** [MDC `docs/components/ProgressIndicator.md`]: default `4 px`, thick `8 px` (for thick circular wavy, recommended container size is `>= 52 px`; thick flat circular `>= 44 px`).
- **Consistency** [M3]: keep the same variant (linear vs circular) for equivalent actions across a surface.
