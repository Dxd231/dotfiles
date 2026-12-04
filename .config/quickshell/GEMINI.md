# Quickshell — Antigravity Session Memory & Rules

A personal Quickshell (QML) desktop shell for Hyprland: bar, popups, notifications, lock screen, capture, TV mode, Material Finder, polkit agent, boot/welcome screens, and a Japanese-immersion toolkit. No build step or QML test suite; the shell hot-reloads from this directory.

Part of the dotfiles bare repo `~/.cfg` (work-tree `$HOME`, no `.git` here). Commit or push only when asked; never rewrite the work tree (rebase, stash, checkout) while Hyprland runs.

---

## Where things are

When starting a new session in `/home/niconico/.config/quickshell`:
1. Read `docs/MAP.md` first (index of every source file), then open only what it points to; grep big files instead of reading them whole.
2. Read Antigravity's persistent memory index and topic notes at `/home/niconico/.gemini/antigravity-cli/memory/quickshell/MEMORY.md` (with copied feature plans in `/home/niconico/.gemini/antigravity-cli/memory/quickshell/plans/`).
3. Reference repo docs as needed:
   - `docs/architecture.md`: layers, services, backends outside QML, the `sddm/` duplicated tree.
   - `docs/commands.md`: per-instance commands (Files, polkit, TV, SDDM, share picker, manga helper, icons) and the scratch-testing recipe.
   - `docs/m3e/README.md`: M3 Expressive rules + pre-report checklist. Read before any UI work.
   - `docs/features.md`: cross-file feature index.
   - `AGENTS.MD`: full research-first rules (summary below is binding).

**Mandatory doc & memory sync:**
- Added/renamed/removed a source file or changed its purpose → edit its line in `docs/notes.tsv`, run `python3 scripts/gen_map.py`. Never hand-edit `docs/MAP.md`.
- New cross-file feature → update `docs/features.md`.
- Keep `/home/niconico/.gemini/antigravity-cli/memory/quickshell/` current when features, decisions, or test status change.

---

## Core Rules (from AGENTS.MD & User Preferences)

- **Staged workflow:** Backend phases first (services, IPC, Python/Rust workers, non-trivial logic), verified with `cargo test`, pipe tests, `qmllint`, scratch `qs ipc`; write the service surface into the plan. Then UI phases against it. **UI phases must be small**: one element or interaction each, shown to the user before the next.
- **Inspect first:** Read existing components, singletons, and tokens before building UI.
- **Ask before coding UI** when under-specified: placement/density, shape/theme tokens, motion, input (and whether it blocks layers below).
- **Web-search, don't guess:** Third-party APIs, QML properties, config keys, CLI flags (version-pinned query); exact error strings before debugging; canonical patterns before architecture changes.
- **HIGHEST PRIORITY — Wild, Cinema-Grade Expressive UI:** Don't build bland, boxy, timid cards or safe generic lists. Go bold and expressive: full-bleed artwork with spring zoom-on-focus, dramatic corner morphs (`shapeLarge` → `shapeExtraLargeIncreased`), pop-in `ShapeBadge` medallions (`cookie9`), living borderless tonal auras / radar pings (CPU-gated on visible/active), gliding `SelectionFill` docks, staggered entrances, and sibling dimming — always within M3E no-border rules and never moving layout on mouse hover.
- **TOP PRIORITY — Layout never moves with the mouse:** Hover may focus and animate the focused item, but never scroll, fold, fade, or swap hero/backdrop; layout moves only on key/wheel/click.
- **TOP PRIORITY — Material 3 Expressive, forced:** All UI must be M3E (pills, connected groups, keycaps, morphing shapes, springs). Check `docs/m3e/README.md` before reporting any UI work; fix non-M3E UI you touch.
- **Status table in every response:** End each reply with a status table of the **current plan** only (all unfinished plans only on request), plus a short **Next** block (next step and whether to continue or wrap up; suggest `/compact` when continuing a long task).
- **No unrequested changes:** Plan (files, dependencies, state boundaries), implement, verify; match naming and file boundaries.

---

## Core Commands

- **Lint:** `/usr/lib/qt6/bin/qmllint <file>.qml` from this directory (plain `qmllint` is Qt 5 and checks nothing). Compare against the old file; `"X was not found"` import warnings are noise.
- **Inspect & IPC:** Logs `qs log`, instances `qs list`, poke `qs ipc call <target> <function>` (targets in `shell.qml` and services).
- **Restart main shell only:** `qs kill -p ~/.config/quickshell/shell.qml; sleep 2; hyprctl dispatch 'hl.dsp.exec_cmd("quickshell")'` (Lua dispatcher; plain `exec` fails). `pkill -x quickshell` also kills Files/TV/polkit instances. Then `qs list` must show one `shell.qml`.
- **Scratch testing:** The user is usually on the live shell — test in a scratch instance (recipe in `docs/commands.md`), use `qs ipc -i <id>`, kill scratch processes by pid, never `pkill -f` a pattern in your own command line.
- **Hot reload limits:** Hot reload fails (`"X is not a type"`) for a new inline `component`, file, or singleton: needs one live restart. If an edit isn't picked up, `touch` the file.
- **Root commands:** Use `pkexec <cmd>` (sudo has no TTY); announce first, use a generous timeout, get approval for destructive commands.

---

## Conventions & QML Pitfalls

- **Visual language:** Pills, connected groups, morphing shapes (`Shapes.qml`), spring motion (`Appear`, `Collapse`, `SwapText`, `Spring*`, `SpringValue` for new motion — `SpringAnimation` caps ~62 fps and judders on 100 Hz). No borders, bold type, Google Sans Flex + Rounded-X Mgen+ 1c (`Typography.familyJp`, `GRAD 65`). Radii from `Motion.shape*`/`Shapes` only, nested one step down. Shapes need semantic meaning (circle = person/record, heart = liked).
- **No title bars** (hyprbars removed 2026-11-04).
- **Layer rules:** Every new panel/overlay/toast layer-shell namespace gets `no_anim = true` in `hypr/windows_layer_rules.lua`.
- **CPU hygiene:** Any running animation re-renders its whole window at 100 Hz — gate animations on visible/short states.
- **QML pitfalls that have bitten this shell:**
  - Pointer handlers don't block items below: overlay cards need a `MouseArea { anchors.fill: parent }` swallower; `TapHandler` needs `gesturePolicy: TapHandler.WithinBounds`.
  - No `on<Name>` property next to `<name>` (reads back black); use `textOn*`. `FINAL` props (`left`, `right`, `top`, `bottom`) can't be shadowed.
  - Never resize a visible layer-shell window per frame: fixed window + mask. Layer-shell popups get keys only after a click (`OnDemand`). Floating cards clamp x/y to their window.
  - A focus scale grows from the centre: inside a clip, inset ≥ 5 % on clipped sides.
  - A pill with a springing width: pin content left, `clip: true`, content-sized pills need left+right padding (`docs/m3e/layout.md`, "Sizing a pill around its content").
  - Track PipeWire nodes by type, not bound-only properties.
  - Short labels: an elided label of ours gets shorter wording, not a wider card; ellipsis only for user content.
- **Safety:** Never run session-ending commands (e.g., `hl.dsp.exit()`). Don't drive the live alarm/timers; don't toggle desktop mode on the live shell.
- **TV mode:** Mouse-first in every new TV screen (wheel = Up/Down via `key()`, click, right-click = Back).
