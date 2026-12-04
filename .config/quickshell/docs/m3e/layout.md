# Layout: Android 16 grammar and sizing

Part of `docs/m3e/` (index: `README.md`).

## Layout grammar (Android 16 / M3E, user-adopted 2026-11-21)

The user wants the shell to *lay out* like Android 16's M3E (Pixel), not only to use its tokens: where buttons
go, which shape and size they take, what carries a label. The model is the m3.material.io toolbar hero image
(icon toolbars with the primary action as a rounded-square FAB beside them, app bars with one trailing filled
action, the XL→XS button scale). User decisions 2026-11-21: **icon-only when the meaning is obvious, labels the M3E
way; the primary action is a plain rounded square (no spinning or abstract shape); the macOS borrowings (dock,
Spotlight launcher, Mission Control, Finder) follow this grammar too.** Numbers below are androidx-main
`compose/material3` tokens [MDC, read 2026-11-21].

- **Floating toolbar** [`FloatingToolbarTokens`, `FloatingToolbarDefaults`]: 64 high, fully round, 8 padding on all
  sides, 4 between items, 16 from the screen edge. *Standard* = `surface_container` with `on_surface(_variant)`
  icons; *vibrant* = `primary_container` with `on_primary_container` icons, a selected item there turns
  `surface_container` / `on_surface`. Elevation level 1 when it sits beside a FAB, 0 alone. Content = small (40)
  icon buttons with 24 icons, standard style. Groups inside are split by space, never dividers. Too many actions:
  the rest go behind a trailing ⋮ (overflow menu). One toolbar holds one kind of control; don't mix a segmented
  control, labelled buttons and icon buttons in one pill.
  A selected (toggled) icon in a toolbar stays a **circle** (tonal fill); the toggle round → square swap is for
  standalone icon buttons only (m3.material.io toolbar images; user, 2026-11-21: `checkedRadius: height / 2`).
- **Toolbar + FAB** [`HorizontalFloatingToolbarWithFabLayout`]: the screen's main action leaves the toolbar and
  becomes a FAB 8 px beside it (usually at the end), vertically centred on it. FAB = 56 square at 16 corners
  (`shapeLarge`), 24 icon, growing toward 80 (`shapeLargeIncreased`, 28 icon) when the toolbar collapses. Colours:
  with a standard toolbar the FAB is `primary_container` / `on_primary_container`; with a vibrant toolbar it is
  `tertiary_container` / `on_tertiary_container`. FAB elevation level 2, hover 3. A destructive or "live" main
  action (hang up, stop recording) may use `error` / `on_error`, as in the hero image. The FAB is a plain rounded
  square: no `MaterialShape`, no spin [user 2026-11-21]; its press squeezes the corners one step (state change,
  spring), like every M3E button.
  **Toggle FAB** [androidx `ToggleFloatingActionButton`, FloatingActionButtonMenu.kt]: a FAB that holds a state
  (recording) runs one `checkedProgress` on the expressive fast spatial spring (800 / 0.6): corners lerp from the
  size's corner to a full circle, colour from the container to primary (or error), icon 24 → 20, icon swaps at 0.5.
  Shell: `Fab { checked; checkedRole: "error"; checkedIcon: "stop" }` (user, 2026-11-21: recording = red circle).
- **Labels in a toolbar** [M3 toolbar hero image + androidx `ToggleButton` samples]: an action toolbar is
  icon-only, and every icon button carries a plain tooltip (androidx samples wrap each toolbar `IconButton` in a
  `TooltipBox`). Labels are used only when the toolbar *switches between views or modes* (the "Photos · Memories ·
  Library" pill): every item shows its text, and the selected one gains its leading icon inside a
  `secondary_container` pill that slides to it. Use labels when an icon alone would be guessed (a mode name,
  a value like "3 s"); use icon-only when the symbol is the meaning (share, download, close, ⋮).
- **Tooltips** (the pattern; androidx `Tooltip.kt`, `internal/BasicTooltip.kt`, `tokens/{Plain,Rich}TooltipTokens.kt`,
  `samples/TooltipSamples.kt`; gallery Tooltips tab).
  - **Which one.** *Plain* names a control: every icon-only button carries one (androidx toolbar, rail and app-bar
    samples wrap each `IconButton` in `TooltipBox { PlainTooltip }`). One short noun or verb, no separating dots
    (`·`), no mouse instructions, the shortcut inline in parentheses (`Search chats (Ctrl+Shift+K)`) [shell, user
    2026-12-02]. *Rich* explains a feature: optional title, a sentence or two, at most one action (the sample's
    `RichTooltip` on an Info icon: title + text + one `TextButton`) [androidx samples]. A plain tooltip holds only brief
    descriptive text and doesn't repeat text already visible in the UI [M3 material.io/go/design-tooltips, via search
    snippet 2026-12-04], so a labelled button gets none, unless the tooltip adds its shortcut
    (`Save (Ctrl+S)`) [shell, user 2026-12-04]. Never put what the user must know to finish a task only in a tooltip
    [shell, user 2026-12-04].
  - **Plain** [`PlainTooltipTokens`, `PlainTooltip`]: `inverse_surface` / `inverse_on_surface`, `shapeExtraSmall` (4),
    bodySmall, 4 × 8 padding, min 40 × 24, max 280 wide [shell, user 2026-12-04; source `plainTooltipMaxWidth` 200].
  - **Rich** [`RichTooltipTokens`, `RichTooltip`]: `surface_container`, `shapeMedium` (12), shadow level 2, max 320
    wide, 16 px sides. Title titleSmall `on_surface_variant`, baseline 28 from the top (`HeightToSubheadFirstLine`);
    text bodyMedium `on_surface_variant`, baseline 24 below the title or the top, 16 below
    (`HeightFromSubheadToTextFirstLine`, `TextBottomPadding`); alone, 4 above and below. Action: labelLarge `primary`
    text button, box at least 36 high, 8 below (`ActionLabelMinHeight`, `ActionLabelBottomPadding`).
  - **Position** [`TooltipPositionProviderImpl`]: above (default), below, left, right, start, end; flips to the other
    side when it doesn't fit, centred on the anchor across, clamped to the window. 4 px from the anchor
    (`SpacingBetweenTooltipAndAnchor`). Use below near the top edge (bar, app bars), left/right beside a rail.
  - **Caret** [`TooltipDefaults.caretSize`, `DefaultTooltipCaretShape`, `TooltipCaretShape`]: opt-in, 16 × 8, pointing
    at the anchor's centre and kept clear of the corners. Shell: the 4 px gap is to the caret's tip (the source lets
    it reach into the anchor) [shell].
  - **Motion** [`TooltipBox`]: scale 0.8 ⇄ 1 on FastSpatial (expressive 800 / 0.6), alpha on FastEffects (3800 / 1),
    from the bubble's centre, both ways.
  - **Timing.** The source shows on mouse enter and hides on exit; shell: after a 500 ms hover rest, at once within
    400 ms of another tooltip closing, hidden on press [shell, user 2026-12-04]. One at a time
    (`BasicTooltipDefaults.GlobalMutatorMutex`). The source's rich tooltip is persistent (closes on action or outside
    click); shell hover bridge: stays while the pointer is on the anchor or the card, closes 300 ms after leaving
    both, on the action, or on Esc [shell, user 2026-12-04].
  - **Never moves the layout** (hover rule): the bubble is drawn in the window's content item (or `host`). A rich
    card takes the pointer: in a masked layer-shell window, give it a `host` inside the input region.
  - Shell: `Components/Tooltip.qml` (`Tooltip { text; keys; position; caret }`), `Components/RichTooltip.qml`
    (`RichTooltip { title; text; actionText; onActionClicked }`), shared placement in `Components/TooltipState.js`.
- **Icon button scale** [`XSmall…XLargeIconButtonTokens`; the shell's `Components/IconButton` already follows it]:
  height 32 / 40 / 56 / 96 / 136, icon 20 / 24 / 24 / 32 / 40. Round = full corners; square = medium (12) for
  xs and s, large (16) for m, extraLarge (28) for l and xl. Pressed squeezes to small / small / medium / large /
  large. A selected *square* toggle goes fully round; a selected *round* toggle goes square (medium / medium /
  large / extraLarge / extraLarge). Narrow / default / wide widths change only the side padding.
- **Small app bar** [`AppBarTokens`, `AppBarSmallTokens`] (heads of panels and sheets): 64 high, 4 leading and
  trailing space, leading navigation icon (back / close) in `on_surface`, title titleLarge `on_surface`, optional
  subtitle labelMedium `on_surface_variant`, trailing icons `on_surface_variant`; at most one trailing *filled*
  action (round, the panel's confirm or add), the rest standard. No title bars on windows; this is for panel
  headers inside our own surfaces. Background `surface`, `surface_container` once its content scrolls under it.
- **Button groups** [`ButtonGroup.kt`]: standard groups 12 apart (small), connected groups 2 apart
  (`ConnectedSpaceBetween`), the pressed button of a standard group widens by 15 % (`ExpandedRatio`) and its
  neighbours give way; a checked connected button goes fully round. Connected = one choice among a few
  (segments), standard = independent actions.
- **Placement** [M3 toolbar guidance via 9to5google, 2026-11-21; shell]: contextual actions for what's on screen
  go in a floating toolbar at the bottom centre (or the trailing edge, vertical); a panel's own navigation and
  confirm go in its app bar; nothing is pinned into a corner of a card as a lone ✕. Closing is Esc / click-outside /
  the app bar's leading close.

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
- A springing pill with a trailing action (toast with Undo) must not spill on *any* frame: anchor the action to the
  pill's live right edge (`anchors.right`, 8 px), put the label in a `clip: true` box between the icon and the
  action, `clip: true` on the pill, and size the pill from the label's capped width + both pads. Fade/scale the
  action in and out instead of toggling `visible`. Back-to-back toasts (Saved → Removed + Undo within a second)
  spilled Undo past the end otherwise (`Modules/SpotifyPlaylistMenu.qml`, 2026-11-11). Check it with a per-frame
  offscreen harness, not one screenshot. [shell]

- A trailing item inside a fully round field (keycap, clear button) is inset from the end by the same gap it has
  above and below: `inset = (field height − item height) / 2`, right-anchored, so it stays concentric with the
  round end at any label width. A fixed slot with the item centred let "Ctrl F" spill into the curve and touch it.
  The text keeps clear `inset + item width + 6`. (`Components/TextField.qml`, 2026-11-10.) [shell]
- Icon glyphs are font outlines and must be filled non-zero (`ShapePath.WindingFill`), like a font renderer.
  Crossing strokes are separate contours (the slash of `link_off`, the middle of `x`, the bar of `a`); the
  ShapePath default `OddEvenFill` cuts holes where they overlap. Seen on the GPU curve renderer; the software
  backend hides it, so check icons with `QT_QUICK_BACKEND=rhi QSG_RHI_BACKEND=opengl`. Source: ShapePath docs
  (fillRule default OddEvenFill; WindingFill = non-zero), https://doc.qt.io/qt-6/qml-qtquick-shapes-shapepath.html [shell]
