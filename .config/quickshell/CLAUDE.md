# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A personal Quickshell (QML) desktop shell for Hyprland: bar, popups, notifications, lock screen, screen capture, and a Japanese-immersion toolkit (mpv subtitles, manga reader, Anki, OCR). There is no build step or test suite for the QML; the shell hot-reloads from this directory.

The directory is part of the user's dotfiles, a bare repo at `~/.cfg` with work-tree `$HOME`. There is no `.git` here. Commit or push only when asked, and never rewrite the work tree (rebase, stash, checkout) while Hyprland is running.

`AGENTS.MD` asks for a web search before using third-party APIs or debugging non-trivial errors (Quickshell and Qt APIs change quickly). Follow it.

## Commands

- Run the live shell: `quickshell`. Logs: `qs log`. Instances: `qs list`.
- Restart: `pkill -TERM -x quickshell; sleep 2; hyprctl dispatch 'hl.dsp.exec_cmd("quickshell")'`. Hyprland uses the Lua dispatcher, so plain `exec` fails. Afterwards `qs list` must show exactly one instance.
- Lint a file: `qmllint <file>.qml`. `.qmlls.ini` is set up for qmlls.
- Poke a running shell: `qs ipc call <target> <function>`. The `IpcHandler` targets are defined in `shell.qml` and some services, e.g. `health report`, `capture`, `ocr`, `focus`, `immersion`, `tasks`.
- Manga helper (Rust): `reader/install.sh` builds `qs-manga` into `~/.cache/qs-manga/target` and installs it to `~/.local/bin/qs-manga`.
- Icons: `python3 scripts/gen_icons.py` regenerates `Components/IconPaths.qml` from `Components/icons.json`.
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
- The video player is m3e-mpv (`~/Projects/m3e-mpv`, class `m3e-mpv`), which draws its own subtitles, lookup, mining and Jimaku panel; the shell's subtitle overlay is retired. `Services/Mpv.qml` links over JSON IPC to `/tmp/m3e-mpv-socket` first, else plain mpv's `/tmp/mpv-socket`, and moves over when m3e-mpv appears (`Mpv.app` says which; `QS_MPV_SOCKET` pins one). `Mpv.resume()` launches m3e-mpv. The player loads `~/.config/mpv/scripts/lexicon.lua` for its Alt+ keys, so keep that file. Plain mpv's tracker scripts live in the user's mpv config.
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
  - Track PipeWire nodes by type, not by bound-only properties (this has crashed the tracker).
  - Use `Components/SpringValue.qml` for reader motion, because `SpringAnimation` caps at about 62 fps.
- Never run session-ending commands (e.g. `hl.dsp.exit()`) to "check" something. Don't drive the user's live alarm or timers.
- Work in phases: plan first. The user tests pointer and visual behaviour, so give them concrete steps to try.
- End every finished task with a short **Next** block: the next step (from the feature's memory file or plan), and whether to keep going in this session or wrap up. Suggest wrapping up when the task is done or the conversation has grown long: first update the relevant memory file, then tell the user to `/clear` (new task) or `/compact` (same task, need the details kept).
