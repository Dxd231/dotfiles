# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A personal Quickshell (QML) desktop shell for Hyprland: bar, popups, notifications, lock screen, screen capture, and a Japanese-immersion toolkit (mpv subtitles, manga reader, Anki, OCR). There is no build step or test suite for the QML; the shell hot-reloads from this directory.

The directory is part of the user's dotfiles, a bare repo at `~/.cfg` with work-tree `$HOME`. There is no `.git` here. Commit or push only when asked, and never rewrite the work tree (rebase, stash, checkout) while Hyprland is running.

## Research-first rules (from `AGENTS.MD`)

`AGENTS.MD` is mandatory. Quickshell and Qt APIs change quickly, so don't guess them.

- **Inspect first.** Before building or overhauling UI, read the existing components, singletons and design tokens so you don't duplicate a primitive.
- **Read `docs/m3e.md` before UI work.** It holds the researched M3 Expressive rules and a pre-report checklist. Research only what it lacks, then add it there with the source.
- **Ask before coding UI.** If a visual or interaction request is under-specified, ask targeted questions before writing code. Cover these four areas:
  - Placement and density: bar chip, floating card, drawer, modal overlay or desktop widget.
  - Shape and theme: which `Motion.shape*` or `Shapes` tokens, and how it binds to the `Colors` palette.
  - Motion: enter and exit, springs, hover and focus states.
  - Input: pointer, gesture, global key or IPC, and whether it blocks the layers below.
- **Web-search before using third-party APIs.** Check function signatures, QML properties, config keys and CLI flags. Never invent them from memory. If a key or property can't be confirmed in local source, search first, with a version-pinned query (`"<library>" v<major> <feature> documentation`).
- **Web-search before debugging non-trivial errors.** Search the exact error string and framework version before proposing edits, whether it's a runtime exception, a linter failure or a compiler error.
- **Research architecture changes.** Do this before refactoring core subsystems, handling breaking version changes or adding background workers. Look up the current canonical pattern for concurrency and lifecycle.
- **Workflow:** scope and align, research and inspect, present a concise plan (files, dependencies, state boundaries), then implement and verify with Qt 6 `qmllint` (see Commands) or the available commands. Make no unrequested changes, and match the repo's naming and file boundaries.

## Finding code fast (read this before exploring)

`docs/MAP.md` is the index of every source file: a feature -> files table, then one line per file with its size, what it does, the singletons it uses and who uses it. Read it first, open only the files it points to, and grep instead of reading whole files (several are 50-100 KB).

Keeping it current is part of every change:
- Added, renamed or removed a file, or changed what a file is for: edit its line in `docs/notes.tsv` (`path<TAB>one-line summary`), then run `python3 scripts/gen_map.py`. It reports files with no note and notes for files that no longer exist.
- New feature that spans files: add it to `docs/features.md`.
- Never hand-edit `docs/MAP.md`; it is regenerated.

## Commands

- Run the live shell: `quickshell`. Logs: `qs log`. Instances: `qs list`.
- Restart: `pkill -TERM -x quickshell; sleep 2; hyprctl dispatch 'hl.dsp.exec_cmd("quickshell")'`. Hyprland uses the Lua dispatcher, so plain `exec` fails. Afterwards `qs list` must show exactly one instance of `~/.config/quickshell/shell.qml`. Once the file manager (`files/`, its own instance) runs, `pkill -x quickshell` kills it too: stop only the main shell with `qs kill -p ~/.config/quickshell/shell.qml` (`qs kill -p <path>` targets one config; checked in scratch 2026-11-09).
- Lint a file: `/usr/lib/qt6/bin/qmllint <file>.qml`. Plain `qmllint` on the PATH is Qt 5: it exits 255 with no output, so it checks nothing. Run it from this directory and compare against the old file copied into the same folder, because "X was not found" import warnings are normal noise. `.qmlls.ini` is set up for qmlls.
- Poke a running shell: `qs ipc call <target> <function>`. The `IpcHandler` targets are defined in `shell.qml` and some services, e.g. `health report`, `capture`, `ocr`, `font` (`toggle` swaps Google Sans Flex with M3E weights and classic static Google Sans), `focus`, `immersion`, `tasks`, `desktop` (`toggle`, `fill`, `minimize`, `dragStart`/`dragEnd`).
- No title bars: hyprbars was removed (2026-11-04, the user dislikes title bars). Windows in desktop mode are moved with SUPER+drag and minimized/filled by keybind.
- Manga helper (Rust): `reader/install.sh` builds `qs-manga` into `~/.cache/qs-manga/target` and installs it to `~/.local/bin/qs-manga`.
- Files (own file manager, its own instance): `files/install.sh` builds the Rust helper `qs-files` into `~/.cache/qs-files/target` and installs it to `~/.local/bin/qs-files`; `cd files/helper && CARGO_TARGET_DIR=~/.cache/qs-files/target cargo test` runs its tests. Run the window with `qs -n -p ~/.config/quickshell/files/shell.qml` (`QS_FILES_PATH` sets the start folder); drive it with `qs ipc -p ~/.config/quickshell/files/shell.qml call files state|open <path>|sort <key>|key back`. In a scratch instance, IPC stops answering after a hot reload: restart it. `files/run.sh [--new-window] [path|file://uri …]` opens a folder (or a file's folder with it selected) in the running Files, else starts it; it is the Exec of `files/material-finder.desktop.in` (`install.sh` writes `~/.local/share/applications/material-finder.desktop`, and the D-Bus service file for `files/fm1.py`, the org.freedesktop.FileManager1 daemon that makes a browser's "Show in folder" open Files; the default folder handler is set by hand with `xdg-mime`, done 2026-11-10), and the shell's "Show in folder" links go through `Paths.showInFiles(path)`. Ctrl+N or IPC `files newWindow <path>` opens another window in the same instance (one `Services/TabSet` each); IPC acts on the window that last had the keys. Restart only this instance with `qs kill -p ~/.config/quickshell/files/shell.qml` (not `pkill -x quickshell`, which kills the bar too). Keyboard-driven scratch tests work under `gamescope --backend headless` with `QT_QPA_PLATFORM=xcb` and `xdotool` (offscreen can't deliver typed text); unset `HYPRLAND_INSTANCE_SIGNATURE` there so `run.sh`'s `hyprctl` can't touch the real session.
- Icons: `python3 scripts/gen_icons.py` regenerates `Components/IconPaths.qml` from `Components/icons.json` (it picks up icon names used as string literals in `.qml` and `.js` files).
- SDDM theme: `sddm/build.sh` assembles it from the shell's own components. `sddm/install.sh` installs it, and `sddm/sync.sh` copies the matugen palette and wallpaper into it.
- Share picker: `Picker/run.sh` is the xdg-desktop-portal-hyprland `custom_picker_binary`. It asks the running shell (`qs ipc call capture share <file>` opens `CaptureOverlay` in share mode, `Capture.share()`), then turns the JSON choice into an xdph `[SELECTION]` line. It falls back to the stock `quickshell-share-picker` when no shell answers. It still short-circuits when `Services/Capture.qml` has left a preselect note.

### Testing without disturbing the user

The user is usually using the live shell. IPC `open/close`, synthetic input and every edit land in their real panels. Test in a scratch instance instead:

1. `rsync` the config to the scratchpad, excluding `reader/target`.
2. Run `qs -p <copy>/shell.qml` with its own `XDG_STATE_HOME` and `XDG_CACHE_HOME`. Feature env vars: `QS_MANGA_DB`, `QS_MANGA_OUT`, `QS_MPV_SOCKET` (pins one player socket), `QS_YOMITAN_API=http://127.0.0.1:1` (offline).
3. With two instances running, use `qs ipc -i <id> call ...`. Without `-i` it hits the real shell.
4. Kill scratch processes by pid. Never `pkill -f` or `pgrep -f` with a pattern that appears in your own command line.

Hot reload fails with "X is not a type" when an inline `component` is added or a brand-new component file or singleton is referenced. A new file needs one live restart. If an edit isn't picked up, `touch` the file.

## Architecture

**Entry and wiring.** `shell.qml` is the `ShellRoot`. It instantiates `Bar` and every popup or overlay from `Modules/`, passes each popup an `anchorItem` from the bar, and registers the `IpcHandler`s. Popups are created once and opened and closed by property or IPC, not loaded on demand.

**Layers.**
- `Services/*.qml` are `pragma Singleton` objects that hold state and own the external processes, sockets and files: `Mpv`, `Manga`, `Lexicon`, `Anki`, `Capture`, `Ocr`, `Jimaku`, `AniList`, `Tasks`, `Pomodoro`, `Session`, `Power` and others. They are imported with `import qs.Services`. UI in `Modules/` binds to them. `Services/Health.qml` summarizes which outside dependencies are up, and it reads statuses the owning services already keep.
- `Modules/*.qml` are the bar chips, popups, cards and fullscreen overlays. `Components/*.qml` is the shared widget set (M3 Expressive: `Chip`, `Appear`, `Collapse`, `Spring*`, `MorphShape`, `ShapeMask`, `KeyCap` and so on).
- Root-level singletons `Colors`, `Motion`, `Typography` and `Shapes` are registered in `qmldir`. `Colors` is generated from matugen. Radii come from `Motion.shape*` or `Shapes.qml`, never literals.

**Backends outside QML.** Services talk to helpers over pipes or sockets:
- `reader/` is the Rust helper `qs-manga`. It does line-delimited JSON over stdin and stdout (`proto.rs`), scans the manga folders, keeps progress in SQLite and runs OCR. Only file paths travel over the pipe, and QML loads the pixels. `Services/Manga.qml` starts it on demand and stops it after `keepSec`.
- `scripts/*.py` are Python workers, e.g. `lexicon.py` (word parsing and the Yomitan API, for the manga reader, the OCR card and the immersion card's comprehension figure; m3e-mpv runs its own copy), `jimaku.py`, `anilist.py`, `ocr_server.py`, `manga_ocr_worker.py`, `texthook_ws.py` and `wallfetch.py`.
- The video player is m3e-mpv (`~/Projects/m3e-mpv`, class `m3e-mpv`), which draws its own subtitles, lookup, mining and Jimaku panel; the shell's subtitle overlay is retired. `Services/Mpv.qml` links over JSON IPC to `/tmp/m3e-mpv-socket` first, else plain mpv's `/tmp/mpv-socket`, and moves over when m3e-mpv appears (`Mpv.app` says which; `QS_MPV_SOCKET` pins one). `Mpv.resume()` launches m3e-mpv. The player loads `~/.config/mpv/scripts/lexicon.lua` for its Alt+ keys, so keep that file. Plain mpv is only for ordinary videos: its immersion scripts (immersion.lua, jimaku.lua, texthooker websocket, sub-skip, wheel-sub, autosubsync, retiming) were moved to `~/.config/mpv/retired/` (2026-11-09), and `lexicon.lua` returns early outside m3e-mpv.
- The shell no longer writes any files outside this directory (kitty is always 0.85 transparent+blur from kitty.conf).
- External apps: Anki (AnkiConnect), Yomitan API (in the browser), AniList, Jimaku, gpu-screen-recorder, Hyprland (`/usr/bin/hyprctl`).

**Duplicated trees.** `sddm/` is a separate QML config that reuses this shell's components. `sddm/build.sh` copies a fixed list of components and strips `import qs` lines. When you add a dependency to a component that the SDDM theme uses, update that list. The greeter has no Quickshell.

## Conventions that matter here

- All UI is Material 3 Expressive (pills, connected groups, morphing shapes, spring motion). Every new or changed component gets enter and exit motion and state-change motion (`Appear`, `Collapse`, `SwapText`, `Spring`). No borders, bold type. Fonts are Google Sans and Zen Maru Gothic. Nest corner radii one step down from their container.
- QML pitfalls that have bitten this shell:
  - Pointer handlers don't block delivery to items below. Overlay cards need a `MouseArea { anchors.fill: parent }` swallower, and `TapHandler` needs `gesturePolicy: TapHandler.WithinBounds`.
  - Don't name a property `on<Name>` next to `<name>`. It reads back black, so use `textOn*`.
  - FINAL Item properties (`left`, `right`, `top`, `bottom`) can't be shadowed.
  - Don't resize a visible layer-shell window per frame. Use a fixed-size window with a mask. Jerky panels are usually this.
  - A layer-shell popup only gets keyboard focus after a click inside it (`OnDemand`, not `Exclusive`).
  - Floating cards clamp x and y to their window.
  - A pill with a springing width lags its content. Centred content then spills over both ends when it changes, so pin the content to the left pad and give the pill `clip: true` (see `docs/m3e.md`, "Sizing a pill around its content").
  - Track PipeWire nodes by type, not by bound-only properties (this has crashed the tracker).
  - Use `Components/SpringValue.qml` for reader motion, because `SpringAnimation` caps at about 62 fps.
- Never run session-ending commands (e.g. `hl.dsp.exit()`) to "check" something. Don't drive the user's live alarm or timers, and don't toggle desktop mode on the live shell (it moves every real window).
- Work in phases: plan first. The user tests pointer and visual behaviour, so give them concrete steps to try.
- End every finished task with a short **Next** block: the next step (from the feature's memory file or plan), and whether to keep going in this session or wrap up. Suggest wrapping up when the task is done or the conversation has grown long: first update the relevant memory file, then tell the user to `/clear` (new task) or `/compact` (same task, need the details kept).
