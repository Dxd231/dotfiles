# Material 3 Expressive: the rules this shell follows

Read this before building or changing any UI. It collects the M3 / M3 Expressive guidance that applies to a
desktop shell, maps each rule to this repo's components, and says where each rule comes from. When a task needs
something that isn't here, look it up for that one task and **add what you find to this file** (with its source),
so the note grows instead of being re-researched.

m3.material.io renders with JavaScript, so fetch tools only see its title. Its text reaches us through search
snippets. The Android component docs on GitHub (`material-components-android/docs/**.md`, raw) are full text
and official. Third-party summaries have been wrong (one gave large = 20 dp); check numbers against the
official tokens.

Legend: **[M3]** official m3.material.io text · **[MDC]** official material-components docs/tokens ·
**[shell]** this repo's own decision (memory files / user requests).

## Shape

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
- Morph rules in the shell [shell, shape-system memory]: morph = state change, spin = something is running, at most
  one spinner per surface, masks use calm/festive shapes and never spin, no thin shapes under 36 px.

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
- Springs keep their velocity when retargeted. Use them for anything that can change mid-flight. [MDC]
- **New motion uses `Components/SpringValue.qml`**, not `Behavior { Spring {} }`. `Spring` is a `SpringAnimation`,
  which steps in fixed 16 ms slices (~62 updates/s) and judders on the user's 100 Hz screen. `SpringValue` integrates
  the real frame time and takes the MDC stiffness / damping ratio above directly. Opacity and colour (`Fade`,
  `ColorFade`) already run every frame. [shell, user request 2026-11-07]

## Components

- **Buttons** [M3 via the m3-catalog rules]: one filled (primary) action per surface, the rest tonal or text.
  Labels on one line, sentence case, at most one leading icon. Toggle icons are filled when selected.
- **Button groups** [MDC ButtonGroup.md, new in Expressive]: *standard* groups keep one size and stay on one
  line. *Connected* groups use one colour style and hold toggles or segments; the pressed one changes width and
  shape. → `ConnectedButton` (2 px gaps, round ends, 8 px inner corners, 4 when pressed, fully round when selected).
- **Loading indicator** [MDC LoadingIndicator.md]: for waits under ~5 s; it replaces most indeterminate circular
  spinners. Morphing shapes, optionally contained in a round container. → `LoadingIndicator`. Longer or
  measurable work: `WavyProgress` / `WavyRing`.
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
- **Destructive bulk actions** [shell, 2026-11-08]: a quiet icon button whose first press grows (width spring) into an
  `error_container` pill that asks ("Clear history?"); the second press acts, and Esc or 4 s turns it back. No dialog
  for one undoable-feeling step; the change of colour role + shape is the state change. → `ClipboardManager` wipe.

- **Navigation rail, expressive** [MDC NavigationRail.md, 2026-11-09]: collapsed 96 dp wide (80 in baseline M3), item
  min height 64, items 4 apart, icon 24. Active indicator 56 × 32 full-round; expanded (icon-start) indicator hugs the
  label, 56 high. Active label colour goes on_surface_variant → secondary, not bold. The expanded rail **replaces the
  navigation drawer** ("The navigation drawer is being deprecated in the Material 3 expressive update", MDC
  NavigationDrawer.md); expanded width 220–360 is third-party (m3-expressive-react #178). → file manager sidebar.
- **Narrow Files windows** [shell, 2026-11-11, on the rail rules above and M3 window size classes (medium 600–839)]:
  under 840 px the sidebar springs from the expanded rail (232) to an icon rail (80: 56 px pill rows, names and
  section titles fade out); M3 rail labels are optional, so the hovered row's name shows in a plain tooltip
  (`inverse_surface`, extra-small corners, bodySmall) beside the rail. The search pill folds into a 40 px round
  icon button whenever the folder's name would be cut beside it, and unfolds while it has the keys or a query.
  The gallery gives up room in turn: strip shrinks to 56, then the caption fades, then the strip.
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
- **Conflict dialog** [shell, 2026-11-10, on the basic dialog rules]: icon (`file_copy`/`folder_copy`, secondary),
  centred headline "Replace “x”?", supporting text saying the old one goes to the Trash; both items as a connected pair
  of two-line rows on `surface_container` (48 px thumbnail, where it is, size/date, a `tertiary_container` "Newer"
  pill); an "Apply to all" switch row while the job has items left; Skip / Keep both / Replace text buttons. The scrim
  does not dismiss it (a choice is required); Esc = Skip, Enter = Replace. → `files/Ui/ConflictDialog`.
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
- **Finder → M3E** [Apple support 102650 shortcut list; Tahoe sidebar per MacStories review, 2026-11-09]: sidebar →
  expanded rail on an inset card; toolbar → 56 px row, back/forward + view switcher as connected groups; path bar →
  breadcrumb chips; preview pane (Shift+Cmd+P) → supporting pane; Quick Look (Space) → modal card over a 32 % scrim;
  icon/list/gallery views → image-tile grid / expressive list rows / carousel hero + filmstrip; trash → snackbar with
  Undo; long copy → determinate wavy progress pill.
- **Files grid, colour and hero** [shell, 2026-11-11, the user picked mock-up w3; from the checklist rules "one
  emphasized element per surface" and "containers for imagery"]: containers are for real pictures; a folder at
  preview size (≥ 64 px) has no well and is drawn as a tonal folder (back `primary_container`, front `primary`, the
  app icon's), whose front tips open on hover and further on a drop. Reading kinds (text, code, PDF, documents) sit
  on `tertiary_container`, archives and audio on `secondary_container`; text pages are light `inverse_surface` sheets.
  The headline's hero is the place glyph on a 9-sided cookie (a tag view wears the tag's colour), turning one lobe on
  a spring per folder change. → `files/Ui/Thumb.qml`, `Format.tone()`, `FilesWindow.qml` hero.
- **Nearby devices / incoming transfer** [shell, 2026-11-11, on the shape rules above: avatars are imagery, so an
  abstract shape is allowed there]: a device is a round avatar (`ShapeBadge`, `calmRest`: circle at rest, cookie9 under
  the pointer), siblings one shape; the transfer's state is the change: turning = waiting for the other side, a wavy
  ring around a shrunken avatar = sending, morph to clover4 on `primary` with a check = sent, `error_container` = declined
  or failed. The incoming card is the bar-pill pattern (`AnkiLearnToast`): device cookie, one sentence, tonal Decline +
  filled Accept, then a `WavyProgress`, then filled Show. → `files/Ui/ShareCard`, `Modules/LocalSendCard`.

## Colour and type

- Container roles are fills only; text and icons on them use the matching `on_*` role. [M3 colour roles]
- Contrast: text 4.5:1, icons and large text 3:1. [Android core app quality, via m3-catalog]
- No decorative typefaces for body text. [M3] Emphasized type styles mark the key text (`emphasized: true`).
  Fonts: Google Sans, Zen Maru Gothic for Japanese, bold type, no borders. [shell]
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
  `jp: true` text is Zen Maru Gothic and gets no grade. Mixed Latin/Japanese text (glosses) stays plain Flex:
  `~/.config/fontconfig/fonts.conf` appends Zen Maru Gothic to Google Sans Flex / Google Sans, so Japanese glyphs
  fall back to Zen Maru, not Noto Sans CJK (QML has no `font.families` list in Qt 6.12). [shell, 2026-11-11]
- `jp: true` text always takes the heavy weight mapping (regular → Medium, medium/bold → Bold) via
  `Typography.weight(role, emphasized, jp)`: Zen Maru Regular at 400 read thin in the transcript. [user, 2026-11-11]
- Component roles (androidx-main tokens, checked 2026-11-09): chip labels (assist, filter, input, suggestion) and
  tonal buttons = labelLarge; tabs = titleSmall; horizontal nav-rail item = labelLarge, vertical nav-rail and nav bar
  = labelMedium; badge = labelSmall; small app bar title = titleLarge, its subtitle = labelMedium. [androidx tokens]
- Emphasized type is for attention: important actions ("begin recording") and important information ("unread
  messages"), and the most important item gets the strongest treatment. [M3 blog "Start building with M3 Expressive"]
  Emphasized everywhere flattens the hierarchy back out; keep baseline for chrome and emphasize the selected/active
  or the one key item. [secondary sources, consistent with the blog] A value and its unit share one style.

## Sizing a pill around its content

- A pill that hugs its content needs `width = leftPad + content.implicitWidth + rightPad`. Add both pads. The row's
  `x`/`anchors.leftMargin` is the left pad, so a width of `content + N` with N below that margin spills the last item
  past the edge. [shell]
- Padding is not uniform: an inner pill button (`Button size: "xs"`) sits closer to the edge (about 8px) than text
  (16-20px). When the trailing item is a button, give the right side the smaller pad, never less than 8.
  Example: the Spotify toast spilled "Add anyway" because its width was `content + 12` with a 20px left margin
  (fixed to `content + 28`, `Modules/SpotifyPlaylistMenu.qml`). [shell]
- If the width is capped (`Math.min(...)`), cap the elidable label by what is left after the other items and both
  pads, so the cap and the pill agree.
- A pill whose width springs (`Behavior on width/Layout.preferredWidth`) lags its content: the label takes its new
  width at once, so for a few frames it is wider than the pill. With `anchors.centerIn` it then spills over both ends
  (icon outside on the left, text past the right). Pin the content to the left pad (`anchors.left` + `leftMargin`)
  and set `clip: true` on the pill, so the growing pill reveals the new words. Example: the clipboard preview's
  "Image · PNG · 60 KiB · 12:51" pill (`Modules/ClipboardManagerView.qml`, 2026-11-09). [shell]

- A trailing item inside a fully round field (keycap, clear button) is inset from the end by the same gap it has
  above and below: `inset = (field height − item height) / 2`, right-anchored, so it stays concentric with the
  round end at any label width. A fixed slot with the item centred let "Ctrl F" spill into the curve and touch it.
  The text keeps clear `inset + item width + 6`. (`Components/TextField.qml`, 2026-11-10.) [shell]
- Icon glyphs are font outlines and must be filled non-zero (`ShapePath.WindingFill`), like a font renderer.
  Crossing strokes are separate contours (the slash of `link_off`, the middle of `x`, the bar of `a`); the
  ShapePath default `OddEvenFill` cuts holes where they overlap. Seen on the GPU curve renderer; the software
  backend hides it, so check icons with `QT_QUICK_BACKEND=rhi QSG_RHI_BACKEND=opengl`. Source: ShapePath docs
  (fillRule default OddEvenFill; WindingFill = non-zero), https://doc.qt.io/qt-6/qml-qtquick-shapes-shapepath.html [shell]

## Tags (Files, 2026-11-10)

- Storage: the `user.xdg.tags` extended attribute, the tags joined with `,`, split on `,` skipping empty parts, no
  escaping (so a tag name can't hold a comma); an empty list removes the attribute. Dolphin, Baloo and
  KFileMetaData use the same key. Source: KDE kfilemetadata `src/usermetadata.cpp` (`setTags`/`tags`); freedesktop
  CommonExtendedAttributes. [shell]
- Colours: M3 has no tag colours; the 7 are Finder's dark-mode hues harmonized toward the wallpaper's source colour
  (M3 custom-colour harmonize: material-color-utilities `blend.ts`, rotation = min(diff × 0.5, 15°) on the HCT hue,
  chroma and tone kept). We turn the HSL hue instead and cap it at 6° (15° on HSL made red orange and blue cyan).
  matugen's `custom_colors` didn't fit: its generated tones are pastel (tone 80) and lift grey's chroma, so Grey
  came out blue. [shell, render-checked]
- Shapes: tag marks are small circles (dots, under 36 px: no abstract shapes), a tag without a colour is a ring;
  several on one item overlap like Finder's, cut apart by a ring of the background colour. A selected tag filter
  chip swells its dot into a round check in the tag's colour. [shell]

## Drag and drop (Files, 2026-11-10)

- M3 gives a dragged item the 16 % state layer and a raised elevation (see Components above); it has no drop-target
  component. Ours, in the same language: the drop target fills `primary_container` (`on_primary_container` content)
  and swells on a fast spring (tiles 1.05, rows 1.02, pills 1.04-1.06); a drop on the open folder tints the content
  8 % primary. No outline: a ring around the target reads as a border here. [shell, `files/Ui/FilesWindow.qml`]
- What a drop does is spelled out in a pill by the pointer ("Move to X", "Copy to X", "Move to the Trash",
  "Duplicate"), in the plain-tooltip colours (`inverse_surface` / `inverse_on_surface`) so it reads over any tile;
  labelLarge emphasized, words swap with `SwapText`, width springs with the content pinned left and clipped (see the
  pill rule above). The pill waits until the action is known, so it never says one thing and then another. [shell]
- The picture under the pointer is Finder's stack: the lead item's preview with up to two more fanned (±6°) behind it,
  and a `primary` count badge when there are several. Siblings keep the tile shape. [Finder; shell]
- On Wayland the action is fixed before the drop, from what the target accepted last (`wl_data_offer.set_actions`),
  so the target decides it on every move, not at the drop. [codebrowser.dev qtbase qwaylanddatadevice.cpp]
  Qt's default actions: Ctrl → Copy, Shift → Move, Alt → Link, none → the QDrag's default (Move when it is offered),
  else Copy (`QPlatformDrag::defaultAction`, `QQuickDrag` calls `exec(supportedActions)`). [codebrowser.dev qtbase
  qplatformdrag.cpp, qtdeclarative qquickdrag.cpp]

## Checklist before reporting UI work done

1. Do siblings share one shape? Is every shape difference a state or the single hero?
2. Is there one primary action, are the actions grouped (connected or standard), are shortcuts keycaps?
3. Are radii from `Motion.shape*` and nested one step down? Are abstract shapes only on imagery or decoration?
4. Enter/exit + state motion on everything? Spatial springs for movement, effects fades for colour and opacity,
   speed matched to size?
5. Colour roles paired (`X` + `on_X`), no borders or outlines for selection?
6. Does every content-sized pill's width include both left and right padding, with the last item inside the edge
   (also when an action button appears)?

## Sources

- m3.material.io/styles/shape/overview-principles (text via search snippets, 2026-11-07)
- github.com/material-components/material-components-android `docs/theming/Motion.md`,
  `docs/components/ButtonGroup.md`, `docs/components/LoadingIndicator.md`
- github.com/yschimke/m3-catalog PR #543 (a rule set distilled from m3.material.io and the Android quality guidelines)
- m3.material.io/foundations/interaction/states/state-layers (search snippets, 2026-11-07)
- Expressive list states: m3.material.io Lists quoted in floor/material PR #38, minop1205/m3-expressive-react #224,
  jethac/slint PR #44 (2026-11-07); `material-components-android/docs/components/Card.md`, `Carousel.md`
- `material-components-android/docs/components/Carousel.md`, `DatePicker.md` (raw GitHub, 2026-11-08)
- Focus ring: material-web `tokens/_md-comp-focus-ring.scss`, `docs/components/focus-ring.md` (2026-11-08)
- Corner tokens: material-web `md-sys-shape` tokens, which `Motion.qml` already matches
- `material-components-android/docs/components/NavigationRail.md`, `NavigationDrawer.md`, `SideSheet.md`, `Snackbar.md`, `Tabs.md`;
  m3.material.io/components/search/specs and side-sheets/specs (snippets); support.apple.com/en-us/102650;
  macstories.net macOS 26 Tahoe review (2026-11-09)
- Floating toolbar: `material-components-android/docs/components/FloatingToolbar.md`; pub.dev/packages/m3_floating_toolbar;
  github.com/floor/mtrl PR #310. Panes: m3.material.io/styles/spacing (2026-11-09)
- Type scale: android.googlesource.com androidx-main `compose/material3/.../tokens/TypeScaleTokens.kt` (2026-11-09)
- Component type roles: same tokens dir, `AssistChipTokens`, `FilterChipTokens`, `BadgeTokens`, `NavigationBarTokens`,
  `NavigationRail*ItemTokens`, `PrimaryNavigationTabTokens`, `AppBarSmallTokens` (2026-11-09)
- Emphasized type: m3.material.io/blog/building-with-m3-expressive ("Guide attention with typography") (2026-11-09)
- Tags: github.com/KDE/kfilemetadata `src/usermetadata.cpp`; github.com/material-foundation/material-color-utilities
  `typescript/blend/blend.ts`; matugen wiki Configuration (custom_colors) (2026-11-10)
