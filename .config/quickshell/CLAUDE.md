# CLAUDE.md

Personal Quickshell (QML) shell for Hyprland: bar, popups, notifications, lock, capture, Japanese-immersion tools. No build step or test suite; hot-reloads from this directory. Part of the dotfiles bare repo `~/.cfg` (work-tree `$HOME`, no `.git` here): commit/push only when asked; never rebase/stash/checkout while Hyprland runs.

## Read on demand
- `docs/MAP.md`: index of every file. Read first; grep big files, don't read them whole.
- `docs/commands.md`: restart, IPC, per-instance commands, scratch-testing recipe, hot-reload limits.
- `docs/qml-pitfalls.md`: QML/layer-shell traps that have bitten this shell. Read before writing QML.
- `docs/m3e/README.md`: M3E rules index + pre-report checklist. Read before UI work. Ground truth: `~/Projects/m3-source/` (grep, don't web-fetch).
- `docs/architecture.md`, `docs/features.md`, `AGENTS.MD` (full research-first rules).

## Rules
- Plan, implement, verify. No unrequested changes; match naming and file boundaries.
- Backend phases first (verify with `cargo test`, pipe tests, qmllint, scratch `qs ipc`; write the service surface into the plan), then small UI phases: one element each, shown to the user before the next.
- UI under-specified (placement/density, shape tokens, motion, input and whether it blocks layers below)? Ask before coding. Inspect existing components and tokens first.
- Web-search third-party APIs, QML properties, config keys, CLI flags and exact error strings; don't guess.
- File added/renamed/removed or repurposed: edit `docs/notes.tsv`, run `python3 scripts/gen_map.py` (never hand-edit MAP.md). New cross-file feature: `docs/features.md`.

## Commands
- Lint: `/usr/lib/qt6/bin/qmllint <file>.qml` from this directory (plain `qmllint` is Qt 5). "X was not found" import warnings are noise.
- `qs log`, `qs list`, `qs ipc call <target> <function>`.
- Restart the main shell only: `qs kill -p ~/.config/quickshell/shell.qml; sleep 2; hyprctl dispatch 'hl.dsp.exec_cmd("quickshell")'`, then `qs list` must show one `shell.qml`. Not `pkill -x quickshell` (kills Files/TV/polkit).
- The user is on the live shell: test in a scratch instance (`docs/commands.md`), use `qs ipc -i <id>`, kill by pid, never `pkill -f` a pattern in your own command line.
- Never run session-ending commands (`hl.dsp.exit()`), drive the live alarm/timers, or toggle desktop mode on the live shell.

## Style
- M3 Expressive everywhere. Sizes, shapes, colour roles and motion come from `~/Projects/m3-source/`, not memory; the source wins unless the user decided otherwise. Not covered there: say so and ask.
- Pills, connected groups, morphing shapes, spring motion. Every new/changed component gets enter/exit and state-change motion (`Appear`, `Collapse`, `SwapText`, `SpringValue`). Radii from `Motion.shape*`/`Shapes`, nested one step down.
- No borders, no title bars; Google Sans Flex + Rounded-X Mgen+ 1c (JP, fontconfig fallback + `Typography.familyJp`).

## Finishing
The user tests pointer and visual behaviour: give concrete steps. End each finished task with a short **Next** block: next step, and whether to continue or wrap up (to wrap up: update the memory file, suggest `/clear` or `/compact`).
