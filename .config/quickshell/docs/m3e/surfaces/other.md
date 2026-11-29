# Other shell surfaces

Part of `docs/m3e/` (index: `../README.md`). Polkit dialog, Mission Control.

- **Auth dialog** [shell, 2026-11-12, on the basic dialog rules]: the polkit password question. Icon (the request's
  `iconName`, else `shield_lock`, secondary), centred headline "Authentication required", polkit's message as supporting
  text; a tonal xs chip with the account (`switch_account`) only when polkit offers more than one (a click cycles);
  the lock screen's password pill (`Components/PasswordPill`: pill → squircle while typing, a shape per character,
  shake + `error_container` on a wrong password, loading indicator while checking), the Caps Lock pill folding in under
  it; a "Details" text row with a turning chevron folds out the action id and account on `surface_container`;
  Cancel (text) / Authenticate (filled, confirming one last). The scrim takes clicks but doesn't dismiss (an answer is
  required); the window takes the keys (Exclusive) so typing starts at once; Enter = Authenticate, Esc = Cancel.
  → `polkit/AuthDialog`.
- **Mission Control** [shell, 2026-11-13, user's picks; on the toolbar, focus-plate and card rules above]: backdrop =
  the wallpaper blurred (small picture scaled up, drawn once) under a 55 % `surface` tint. The workspace strip is one
  floating `surface_container` card (32 corners, level 2) with the workspaces as tiles (16 corners) on a 20-corner
  `secondary_container` fill that glides to the current one and, during a drag, to the one under the pointer as
  `primary_container`; kanji labels; "+" = a round tonal tile. Cards rest on level 1, the chosen one lifts to level 3
  with corners 16 → 28 and a `secondary` back plate 8 px out that fades in place (a gliding plate felt too busy, user 2026-11-13) (no dimming of the others); a
  44 px round app icon over each card's bottom edge, every title under its card (labelLarge `on_surface_variant`,
  the chosen one a `primary_container` pill measured in the emphasized weight so it doesn't resize), a tonal xs
  close button on the hovered card's corner. Cards take off 26 ms apart and fly back together. → `Modules/MissionControl`.
