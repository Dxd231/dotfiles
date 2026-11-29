# Architecture

Moved from CLAUDE.md (2026-11-15).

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

