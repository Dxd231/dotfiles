# Other shell surfaces

Part of `docs/m3e/` (index: `../README.md`). Polkit dialog, Mission Control.

- **Auth dialog** [shell, 2026-11-12, on the basic dialog rules]: the polkit password question. Sculptural morphing
  `ShapeBadge` (`cookie9` → `flower` typing → `sunny` spinning busy → `cookie4` error) in `primary` / `error`;
  standard freedesktop/polkit `iconName`s (`drive-removable-media` → `usb`, `drive-harddisk` → `hard_drive`,
  `preferences-system` → `settings`, `package-*` → `inventory_2`, etc.) map to native Material Symbols Rounded glyphs
  tinted `on_primary` (`error` in `on_error` on failure), falling back to `image://icon/` only for custom app icons
  and `shield_lock` when empty; centred headline "Authentication required", polkit's message as supporting
  text; a tonal xs chip with the account (`switch_account`) only when polkit offers more than one (a click cycles);
  the lock screen's password pill (`Components/PasswordPill`: pill → squircle while typing, a shape per character,
  shake + `error_container` on a wrong password, loading indicator while checking), the Caps Lock pill folding in under
  it; a "Details" text row with a turning chevron folds out the action id and account on `surface_container`;
  Cancel (text) / Authenticate (filled, confirming one last). The scrim takes clicks but doesn't dismiss (an answer is
  required); the window takes the keys (Exclusive) so typing starts at once; Enter = Authenticate, Esc = Cancel.
  → `polkit/AuthDialog`.
- **Mission Control & App Exposé** [androidx `FloatingToolbarTokens`, `HorizontalFloatingToolbarWithFabLayout`,
  `FabBaselineTokens`, `ExpressiveMotionTokens`; shell 2026-12-02]: backdrop = blurred wallpaper (small picture
  scaled up, drawn once) under a 55 % `surface` tint.
  - **Top bar:** `Row` (`8 px` gap) of a `surface_container` workspace strip (`shapeExtraLargeIncreased` = 32,
    level 1 beside the FAB) + a detached `56×56` `shapeLarge` `primary_container` New Workspace `Fab` (which also
    acts as a drag-drop target, toggling to circle/`primary`/`check` on drag-over). Each workspace tile is one
    unified `ClippingRectangle` (`shapeLarge` → `shapeLargeIncreased` active → `shapeExtraLarge` drop target,
    `surface_container_high` → `primary_container` → `primary`) with a nested `shapeSmall` miniature box and kanji
    label (no double-framed backdrop fill). In **App Exposé**, the top bar becomes a `64 px` full-round app identity
    pill (`cookie9` `ShapeBadge` + editorial title + clean window-count subtitle) + detached `secondary` `grid_view`
    `Fab` to switch to All Workspaces.
  - **Cards:** rest on level 1 (`shapeLarge` = 16); focused card lifts to level 3 with expressive `800 / 0.6`
    corner morph (`shapeExtraLargeIncreased` = 32), subtle `1.025` focus scale, morphing bottom `ShapeBadge`
    (`circle` → `cookie9`, `primary_container`), and `primary_container` title pill; unfocused siblings gently dim
    to `0.62` opacity (no `-8 px` back-plate, no lone corner `✕`). Empty workspaces show a centered `clover4`
    emblem + editorial label.
  - **Bottom contextual toolbar:** `64 px` `Components/Toolbar` (`FloatingToolbarTokens`, `16 px` from bottom)
    with icon-only `40 px` `IconButton`s + `Tooltip`/`KeyCap` (Move prev/next workspace `Shift+←/→`, tonal
    `error_container` Close `Del`, Dismiss `Esc`) paired with a detached `56×56` `primary_container` Focus `Fab`
    (`↵`) that collapses smoothly when no window is selected. → `Modules/MissionControl`.
