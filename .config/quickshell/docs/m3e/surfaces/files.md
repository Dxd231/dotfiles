# Surface: Files (Material Finder, `files/`)

Part of `docs/m3e/` (index: `../README.md`).

## Components as Files uses them

- **Narrow Files windows** [shell, 2026-11-11, on the rail rules above and M3 window size classes (medium 600–839)]:
  under 840 px the sidebar springs from the expanded rail (232) to an icon rail (80: 56 px pill rows, names and
  section titles fade out); M3 rail labels are optional, so the hovered row's name shows in a plain tooltip
  (`inverse_surface`, extra-small corners, bodySmall) beside the rail. The search pill folds into a 40 px round
  icon button whenever the folder's name would be cut beside it, and unfolds while it has the keys or a query.
  The gallery gives up room in turn: strip shrinks to 56, then the caption fades, then the strip.
- **Conflict dialog** [shell, 2026-11-10, on the basic dialog rules]: icon (`file_copy`/`folder_copy`, secondary),
  centred headline "Replace “x”?", supporting text saying the old one goes to the Trash; both items as a connected pair
  of two-line rows on `surface_container` (48 px thumbnail, where it is, size/date, a `tertiary_container` "Newer"
  pill); an "Apply to all" switch row while the job has items left; Skip / Keep both / Replace text buttons. The scrim
  does not dismiss it (a choice is required); Esc = Skip, Enter = Replace. → `files/Ui/ConflictDialog`.
- **Finder → M3E** [Apple support 102650 shortcut list; Tahoe sidebar per MacStories review, 2026-11-09; androidx M3E pass 2026-12-01]: sidebar →
  expanded rail on an inset card (`androidx …/tokens/NavigationRailColorTokens.kt`: `secondary_container` active pill, `on_secondary_container` active icon/label, `on_surface_variant` inactive); toolbar → 64 px floating pill + detached 56 px rounded-square FAB 8 px beside it (`androidx …/FloatingToolbar.kt` `HorizontalFloatingToolbarWithFabLayout`, `FloatingToolbarTokens.kt`: standard `surface_container_high` + `primary_container` New folder/New tab FAB; vibrant selection bar `primary_container` / `on_primary_container` with `surface_container` / `on_surface` checked buttons + `tertiary_container` Get Info FAB); tabs → `androidx …/tokens/PrimaryNavigationTabTokens.kt` 3 px `primary` bottom indicator matching content width (min 24 px); path bar → breadcrumb chips (`secondary_container` current, `primary_container` reserved for drops); search bar → elevated pill (`androidx …/tokens/SearchBarTokens.kt`) + icon-labelled connected scope buttons (`SingleSelectConnectedButtonGroupSample`); header/list/preview metadata → clean editorial typography (no decorative pills); preview pane (Shift+Cmd+P) → supporting pane; Quick Look (Space) → modal card over a 32 % scrim; icon/list/gallery views → image-tile grid / expressive segmented list rows (`androidx …/tokens/ListTokens.kt`, 100 Hz `SpringValue` `ExpressiveMotionTokens.SpringFastSpatial` across all `files/Ui/*.qml`); trash → snackbar with Undo; long copy → determinate wavy progress pill.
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
