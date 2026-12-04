# Material 3 Expressive: the rules this shell follows

Read this file before building or changing any UI, then open only the part the task needs. When a task needs
something that isn't written down, look it up in the source, then **add it to the right file with its citation**.
That way the notes grow and the same question doesn't get researched twice.

## Ground truth: the local source clone

Read the source from `~/Projects/m3-source/` with Read and grep. Don't web-fetch it: the local copy is faster
and costs fewer tokens.

- `androidx/`: a sparse, shallow clone of androidx-main.
  - `compose/material3/material3/src/commonMain/kotlin/androidx/compose/material3/` holds the components
    (`Menu.kt`, `FloatingToolbar.kt`, …), `MotionScheme.kt`, and `tokens/*Tokens.kt`.
  - `compose/material3/material3/samples/` holds the official usage samples.
  - `graphics/graphics-shapes/src/commonMain/` holds `RoundedPolygon` and `Morph`.
- `mdc/`: material-components-android. `docs/components/*.md` and `docs/theming/*.md` are the official
  prose docs. `lib/java/.../color` and `lib/java/.../motion` are also checked out.
- `systemui/`: AOSP `platform/frameworks/base`, branch `android16-qpr2-release` (45034f06, 2025-11-07), sparse
  no-cone: `packages/SystemUI/res/values*`, `res/layout`, `src/.../qs/{panels,tiles}`, `src/.../shade`, and the
  compose `qs`/`notifications`/`shade`/`scene` features. Layout ground truth for the notification shade and quick
  settings (tile grid, `OverlayShade`); androidx stays the token source. Cite as `systemui …/CommonTile.kt`.
  Refresh: `git -C ~/Projects/m3-source/systemui fetch --depth=1 --filter=blob:none origin <branch>` + checkout.
- Refresh with `git -C ~/Projects/m3-source/androidx pull --depth=1`, and the same for `mdc`. To add a
  folder, run `git -C … sparse-checkout add <dir>`. The clone was taken on 2026-11-21 (androidx ebe79641,
  mdc 6061a69).
- Cite a file as `androidx …/tokens/MenuTokens.kt` or `mdc docs/components/Menu.md`.
- m3.material.io renders with JavaScript, so it only reaches us through search snippets. Treat it as
  secondary. Third-party summaries have been wrong (one gave large = 20 dp).

Legend: **[M3]** m3.material.io text · **[MDC]** material-components docs/tokens · **[androidx]** compose
source · **[shell]** this repo's own decision (memory files / user requests).

## Files

| File | What's in it |
|---|---|
| `foundations.md` | Shape (corner scale, abstract shapes, the shape library, loading indicator), motion (springs, `SpringValue`), colour and type |
| `components.md` | Buttons, button groups, toolbars, FAB, fields, dialogs, lists, state layers, cards, carousel, menus, focus, rails, sheets, search, snackbar, tabs, panes |
| `layout.md` | The Android 16 layout grammar (toolbar + FAB, icon-only + tooltips, the plain + rich tooltip pattern, app bars), sizing a pill around its content |
| `surfaces/files.md` | Files (Material Finder): narrow windows, conflict dialog, Finder mapping, grid, nearby devices, tags, drag and drop |
| `surfaces/tv.md` | TV 10-foot overlay: metrics, pointer, settings rows, add-game steps, Games tab |
| `surfaces/other.md` | Polkit auth dialog, Mission Control |
| `surfaces/shade.md` | Notification shade + quick settings (Android 16 dual shade, from the SystemUI clone) |
| `surfaces/widgets.md` | Desktop widgets (Android 16 / M3E silhouettes, XXL corners, paired color blocks, 100 Hz physics) |
| `sources.md` | The older web sources (before the local clone) |
| `unverified.md` | Antigravity's notes, not checked against the source. Don't rely on them until they are verified |

## Checklist before reporting UI work done

1. Do siblings share one shape? Is every shape difference a state or the single hero?
2. Is there one primary action, are the actions grouped (connected or standard), are shortcuts keycaps (only for non-obvious shortcuts in tooltips/menus/help — never a redundant `[Esc] Cancel`/`Close` hint in a dialog footer)?
3. Are radii from `Motion.shape*` and nested one step down? Are abstract shapes only on imagery or decoration?
4. Enter/exit + state motion on everything? Spatial springs for movement, effects fades for colour and opacity,
   speed matched to size?
5. Colour roles paired (`X` + `on_X`), no borders or outlines for selection?
6. **Icons:** never Unicode emoji or media/dingbat glyphs (`⏯`, `⏭`, `⏮`, `⌂`, etc.). Always use Material Symbols
   via `Icon { name: "..." }` and run `python3 scripts/gen_icons.py`.
7. **Icon-only buttons & layout grammar:** Does **every** icon-only button (`IconButton`, `Fab`, icon-only `Clickable`) have a `Tooltip { text: "..."; keys: "..." }` (with `position: "below"` near the top edge)? Does a feature that needs explaining use a `RichTooltip` (title, a sentence or two, at most one action) rather than a long plain one (layout.md "Tooltips")? No tooltip repeating a visible label unless it adds the shortcut, and no must-know info only in a tooltip? Is the main action a rounded-square FAB outside the toolbar? Is the toolbar icon-only with tooltips (labels only for a mode switch), one kind of control per pill, 64 high, overflow behind ⋮?
8. Does every content-sized pill's width include both left and right padding, with the last item inside the edge
   (also when an action button appears)? If its width springs, is the trailing item anchored to the live edge and
   the label clipped, so no frame spills (back-to-back content changes)?
9. Is every number you used cited to a file in `~/Projects/m3-source/` (or marked [shell] with the user's decision)?
