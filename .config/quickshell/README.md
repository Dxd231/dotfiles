# Quickshell desktop shell

A personal desktop shell for **Hyprland**, written in QML on [Quickshell](https://quickshell.org). It replaces the bar, launcher, dock, notifications, lock screen, screenshot tool and many standalone apps. It also has a Japanese-immersion toolkit: a manga reader, a headless Anki client, OCR, an immersion tracker and a link to the mpv player.

Everything follows **Material 3 Expressive**: pills, connected button groups, morphing shapes, keycaps and spring motion on every enter, exit and state change. There are no borders and the type is bold. Fonts are Google Sans (Flex) and Zen Maru Gothic, and colours come from the wallpaper through matugen.

> **Showcase.** A 2 min 12 s tour of every panel: `~/Videos/Video_2026-11-09_14-41-19.mp4` (see [Showcase](#showcase)).

---

## Contents

- [Showcase](#showcase)
- [Bar](#bar)
- [Launcher, dock and windows](#launcher-dock-and-windows)
- [Control center, notifications, OSD](#control-center-notifications-osd)
- [Screenshots, recording and screen share](#screenshots-recording-and-screen-share)
- [Clipboard](#clipboard)
- [Japanese immersion](#japanese-immersion)
- [Productivity and wellbeing](#productivity-and-wellbeing)
- [Music and Spotify](#music-and-spotify)
- [Wallpaper and desktop](#wallpaper-and-desktop)
- [Power, lock, login and session restore](#power-lock-login-and-session-restore)
- [Extras](#extras)
- [Keybinds](#keybinds)
- [IPC reference](#ipc-reference)
- [Layout of the repo](#layout-of-the-repo)
- [Running and developing](#running-and-developing)

---

## Showcase

The tour was recorded with the shell's own recorder (`qs ipc call capture recordScreen`) on an empty workspace while the panels were opened over IPC. In order:

desktop widgets peek → launcher (home, calc mode, emoji mode) → control center → notification center → calendar → system status → volume OSD → tasks → immersion → Anki mining → focus timer → alarm → wellbeing → keybind cheat sheet → Mission Control → media shelf → wallpaper carousel → blackboard → OCR card → manga library → Anki review → Anki browser → Spotify player → power menu.

To record a fresh one: `SUPER + CTRL + Print` (whole screen), then `SUPER + ALT + R` to stop. The trim card appears afterwards.

---

## Bar

A full-width floating toolbar at the top (`Modules/Bar.qml`) built from 32 px M3 Expressive chips.

- **Workspaces**: a track with a springing active indicator.
- **Media chip**: equalizer badge and a marquee title. A click opens **Now playing**: cookie-shaped spinning artwork (drag or scroll it to seek), wavy progress, a transport button group and a synced-lyrics pane.
- **Clock** (centre, alone): rolling digits. The time pill opens the **quick alarm** and the date opens an M3 **calendar** whose selection blob springs between days.
- **Tracker chips** on the right, as one connected group:
  - **Anki**: cards mined today against the goal (a ring that takes a second lap past the goal), plus a learning-step pill when cards are due.
  - **Focus**: the pomodoro.
  - **Immersion**: today's listening and reading time.
  - **Tasks**: pending habits only.
  - **Wellbeing**: screen time, and an eye-break nudge.
  - **Recording / Replay**: shown only while a recording or the replay buffer runs.
- **Tray** with M3 context menus, a **volume** chip (scroll to change, click for the per-app mixer) and a **system status** popup. The status popup has a shape that changes with the machine's state, wavy CPU/memory dials that ripple harder under load, a one-minute history and storage bars.
- **Screen frame**: rounded corners drawn around the desktop.

## Launcher, dock and windows

**Launcher**: Spotlight-style, `SUPER + Space`.
- With no query it shows pins and a most-used grid plus recent items. Typing gives sectioned results (apps, games, windows, actions) ranked by frecency, with a "Top hit" first.
- A calculator/units answer (qalc) appears as a hero on top with rolling digits, and a DuckDuckGo row comes last.
- **Prefix modes**, each with its own key:

  | Prefix | Mode | Key |
  |---|---|---|
  | `>` | run a command (Shift+Enter runs it in kitty; keeps history) | `SUPER+CTRL+X` |
  | `?` | web search | `SUPER+CTRL+W` |
  | `:` | emoji (most-picked first) | `SUPER+.` |
  | `/` | files (fd), Shift+Space = Quick Look | `SUPER+CTRL+F` |
  | `=` | calculator | `SUPER+CTRL+E`, XF86Calculator |
  | `@` | open windows | `SUPER+CTRL+A` |

- Tab or Right unfolds an app's desktop actions, Alt+1-9 picks a row, Shift+Enter runs the alternate action.

**Dock** (`Modules/AppDock.qml`): an M3 floating toolbar with the launcher as its paired button.
- macOS-like gliding focus dot and running dots. A loading shape shows while a pin launches.
- Drag to reorder, pin or unpin.
- **Badges**: unread counts and progress pills (Unity LauncherEntry, else unread notifications).
- **Hover peek**: a live thumbnail. **Window picker**: thumbnails of each window.
- **Right-click menu**: the app's windows, **Recent files**, desktop actions, *Show all windows* (App Exposé), keep/remove, minimize all, close all.
- **Drop files** from a file manager on an icon to open them in that app.
- **Downloads stack**: a grid of the newest downloads with live progress while files arrive. Space opens Quick Look.

**Quick Look**: a macOS-style preview of pictures, video frames, PDF pages, audio covers, text and folders, with Open and Show in folder. It opens from the launcher's file mode and the Downloads stack.

**Window management**:
- **App switcher** `SUPER+Tab`, like Cmd+Tab: let go of SUPER to switch. Q quits, H hides, ↓ shows the app's windows.
- **Mission Control** `SUPER+``: the workspace's windows in a grid under a workspace strip. **App Exposé** (`SUPER+SHIFT+``) shows one app's windows from every workspace.
- **Desktop mode** `SUPER+SHIFT+D`, per workspace: switches between scrolling tiling and a floating desktop. Move windows with SUPER+drag. There are no title bars.
  - **Edge snap** shows a preview of where the window lands.
  - **Snap layouts**: drag a window to the top edge to get five layouts, then drop it on a cell. **Snap Assist** then offers the other windows for the empty cell.
  - **Shake** a dragged window to park the others, and shake again to bring them back.
  - **Keyboard tiling**: `SUPER+CTRL+arrows` for halves (press again for quarters or fill), C to centre, R to restore. Fill above the dock with `SUPER+F`, minimize to the dock with `SUPER+SHIFT+M`.
  - **Hide** the app with `SUPER+ALT+H`, hide the others with `SUPER+ALT+SHIFT+H`, show the desktop with `SUPER+D`.
- **Hot corners**: rest 250 ms in a corner. Top-left opens the notification center, top-right Mission Control, bottom-left shows the desktop and bottom-right opens the media shelf. A quarter-circle charges out of the corner while you wait.

## Control center, notifications, OSD

- **Control center** `SUPER+C`: Android-16 style quick-settings tiles with detail pages for Wi-Fi and Bluetooth. It also holds a night-light slider, keep-awake (timed or indefinite), DND and the **grayscale / low-colour** cycle (`SUPER+SHIFT+F12`).
- **Notifications** `SUPER+SHIFT+C`: popups, plus a left-side center with history, DND and per-app mute.
- **Volume OSD**: one pill with a morphing mute badge, a slider, a big percentage and a shortcut to the full mixer.
- **Copy toast**: an M3 snackbar for "Copied" and "Undo" messages.

## Screenshots, recording and screen share

Owned by `Services/Capture.qml`; window- and workspace-aware.

- **Picker** (`Print`): photo or video of a region, window, workspace or screen. Options include a delay (0/3/5/10 s), whether to show the pointer, and audio (off, system, or system + microphone).
- **Direct shots**: `CTRL+Print` region, `ALT+Print` focused window, `SHIFT+Print` screen. `CTRL+SHIFT+Print` takes a **workspace panorama**: every window of the workspace at its layout position, including scrolled-off ones, over the wallpaper. Window shots work for off-screen windows too.
- **Recording** (gpu-screen-recorder): `SUPER+Print` start/stop, `SUPER+SHIFT+Print` pause, `SUPER+CTRL+Print` whole screen, `SUPER+ALT+R` stop. A start toast and a bar chip show while it runs. Afterwards a card lets you copy, edit, **compress**, **trim** the start and end, drag the file out, open it, show it in its folder, or delete it (with Undo).
- **Replay buffer**: `SUPER+ALT+Print` turns it on or off, and `SUPER+ALT+SHIFT+Print` saves the last moments as a clip.
- **Screen-share picker** for xdg-desktop-portal-hyprland (`Picker/run.sh`): the same overlay in share mode.
- **Freeze** the screen with `SUPER+SHIFT+X`, and pick a colour with `SUPER+G`.

## Clipboard

`SUPER+V`: the launcher's Spotlight twin over cliphist.
- Type filters (All, Text, Links, Images, Videos) and day sections (Pinned, Today, Yesterday, This week, Earlier).
- A large preview for text and code, links, colour swatches, images, looping muted video and missing files.
- **Enter pastes** into the window underneath (wtype). Shift+Enter copies, Alt+P pins (pins survive a wipe) and Delete removes.
- Video and file clips are copied back as `text/uri-list`, so a recording pastes as a file.

## Japanese immersion

- **mpv link** (`Services/Mpv.qml`): follows the m3e-mpv player (which draws its own subtitles, lookup, mining and Jimaku panel) or plain mpv over its IPC socket.
- **Jimaku subtitles**: auto-fetch with cleaning rules, and a picker panel (Alt+j in mpv).
- **Word parsing** (`scripts/lexicon.py`, fugashi/UniDic or Sudachi):
  - The **word popup** shows the dictionary entry via the Yomitan API, pitch accent graphs, frequency, a kanji view and known/learning status from Anki.
  - Spellings merge by JMdict id.
  - **Batch i+1 mining** gets candidates for m3e-mpv's Mine page.
- **Manga reader** `SUPER+M`, backed by the Rust helper `qs-manga` (SQLite progress, folder watch, thumbnails):
  - The library has Reading/All/Finished/Recent pills and a volume-cover grid with progress badges.
  - Spread, single-page and vertical-scroll reading, with a page scrubber. The backdrop is a blurred wash of the page plus big shapes that morph on every page turn.
  - **Page OCR in the background** (comic-text-detector + manga-ocr). Hover a speech bubble to read and look up its words.
  - Can import Kavita progress.
- **OCR snip** `SUPER+A`: freezes the monitor so you can pick a region, reads it with manga_ocr (manga) or PaddleOCR, copies the text and shows a card with word lookups. It can relay to a Texthooker page over WebSocket and keeps a history.
- **Immersion tracker**: listening time from mpv and reading time from the manga reader, ttu and Kavita. It also keeps per-day goals and a heatmap, plus manual logs with Undo. AniList syncs covers, titles and progress.
- **Anki**:
  - **Mining panel** (bar chip): today against the goal, streak, heatmap, latest words and the review queue.
  - **Headless Anki client**, replacing Anki desktop. `scripts/anki_worker.py` owns the collection and serves AnkiConnect on :8765 and AJT furigana on :8766.
  - **Review** `SUPER+N`: native card faces (Kiku notetype) and an answer bar with intervals and keycaps (Space/1/S/R/F/Z).
  - **Browser** `SUPER+SHIFT+N`: Anki search syntax, filter chips, multi-select bulk actions and a note editor.
  - Learning steps keep their time. A toast says when cards come due with the overlay closed, and stays quiet while video plays, manga is open or a window is fullscreen.
  - `qs ipc call ankireview desktop` hands the collection to Anki desktop for add-on updates.

## Productivity and wellbeing

- **Tasks**: daily habits with per-day counts, chosen weekdays, reminders, notes, streaks and a GitHub-style heatmap with a day list. It also gives a **Sunday recap** and Undo toasts. Busy and rest days (`DayMarks`) are shared by every streak.
- **Focus timer**: a pomodoro with a wavy dial. You can't pick a break; it is earned by finishing a focus session. It runs one timer per task and keeps a whitelist.
- **Alarm**: a quick countdown ("in 10 minutes") or a clock time ("at 07:30").
- **Wellbeing**: screen time and breaks. Eye breaks only nudge the bar chip. A long-break card waits for a pause in input and then becomes the countdown.

## Music and Spotify

- **Now playing** popup and the **media shelf** (on the right screen edge or the bottom-right hot corner).
- **Synced lyrics** for any MPRIS player, tuned for Japanese songs.
- **Own Spotify client** `SUPER+S`, which replaces the official app:
  - The playback engine is Soloist (headless Connect), with the Web API for the library.
  - The player is a spinning record: grab and turn it to scrub, flick to coast. It has a wavy seek bar, synced lyrics or the queue, and accents taken from the cover.
  - Library (playlists, albums, liked, recent), search with type-ahead, a track menu, an add-to-playlist picker with a duplicate check, and new playlists.

## Wallpaper and desktop

- **Wallpaper picker** `SUPER+W`: a full-screen M3 hero carousel (keyline masks, spring and fling) over `~/Pictures/Wallpapers`, plus a random online slot and a grid of every wallpaper. Matugen colour mode and preference live here too, and it can rotate the wallpaper.
- **Desktop widgets** under the windows: quote of the day, now playing, word of the day (from recently mined cards), "continue watching/reading" and a clock (digital or analog). `SUPER+ALT+L` peeks at them over a scrim, `SUPER+ALT+W` shows or hides them all, and `SUPER+K` / `SUPER+ALT+K` bring back the clock or change its face.
- **Blackboard** `SUPER+B`: a scribble and paste board with text boxes, pasted pictures and resize handles.

## Power, lock, login and session restore

- **Power menu** `CTRL+ALT+Delete`: a hero shape springs into each action's own shape as the selection moves. Buttons have keycaps.
- **Closing apps**: shutdown waits for windows to close cleanly and shows which are still open.
- **Session restore**: the shell remembers which apps were open on which workspace (and where they floated, and the file mpv was playing). It offers to bring them back in a new Hyprland session.
- **Lock screen** (`qs ipc call lockscreen lock`): the blurred wallpaper with a field of soft shapes. The **SDDM theme** in `sddm/` is built from the same components.

## Extras

- **Keybind cheat sheet** `SUPER+/`: reads the live Hyprland binds and groups them into tabs by their descriptions.
- **Clawd**: a draggable pixel mascot that chats through `claude -p` (`SUPER+H` hides it).
- **Health**: `qs ipc call health report` says which outside dependencies are up (Anki library, AJT, Yomitan, OCR and others).
- **MemWatch**: a leak watch that logs memory to `~/.local/state/quickshell/memwatch.log` and notifies after each +400 MB.
- **Font switch**: `qs ipc call font toggle` swaps Google Sans Flex (M3E weights) and classic Google Sans.
- **Lazy loading**: rarely-open views are built on demand and freed 2 min after they close.

---

## Keybinds

`SUPER+/` shows all of them live. The source is `~/.config/hypr/keybinds.lua`.

| Area | Key | Action |
|---|---|---|
| Apps | `SUPER+Space` | Launcher |
| | `SUPER+.` / `SUPER+CTRL+X W F E A` | Emoji / run, web, files, calc, windows |
| | `SUPER+C` / `SUPER+SHIFT+C` | Control center / notifications |
| | `SUPER+V` | Clipboard |
| | `SUPER+W` | Wallpaper picker |
| | `SUPER+M` | Manga reader |
| | `SUPER+N` / `SUPER+SHIFT+N` | Anki review / browser |
| | `SUPER+S` | Spotify |
| | `SUPER+B` | Blackboard |
| | `SUPER+K` / `SUPER+ALT+K` | Desktop clock / clock face |
| | `SUPER+ALT+L` / `SUPER+ALT+W` | Widgets peek / show-hide all |
| | `SUPER+ALT+N` / `SUPER+ALT+Q` | Next word / next quote |
| | `SUPER+H` | Toggle Clawd |
| | `SUPER+G` | Colour picker |
| | `SUPER+/` | Cheat sheet |
| Windows | `SUPER+Tab` / `SUPER+SHIFT+Tab` | App switcher |
| | `SUPER+ALT+`` | Next window of this app |
| | `SUPER+`` / `SUPER+SHIFT+`` | Mission Control / App Exposé |
| | `SUPER+SHIFT+D` | Tiling ⇄ desktop mode (this workspace) |
| | `SUPER+SHIFT+M` / `SUPER+CTRL+M` | Minimize / restore |
| | `SUPER+CTRL+←→↑↓ C R` | Keyboard tiling, centre, restore |
| | `SUPER+D` | Show desktop |
| | `SUPER+ALT+H` / `SUPER+ALT+SHIFT+H` | Hide app / hide others |
| | `SUPER+F` | Column width (desktop mode: fill above the dock) |
| Capture | `Print` | Capture picker |
| | `CTRL+Print` / `ALT+Print` / `SHIFT+Print` / `CTRL+SHIFT+Print` | Region / window / screen / workspace |
| | `SUPER+Print` / `SUPER+SHIFT+Print` / `SUPER+ALT+R` | Record / pause / stop |
| | `SUPER+CTRL+Print` | Record the whole screen |
| | `SUPER+ALT+Print` / `SUPER+ALT+SHIFT+Print` | Replay buffer / save replay |
| | `SUPER+A` | OCR snip |
| | `SUPER+SHIFT+X` | Freeze the screen |
| System | `CTRL+ALT+Delete` | Power menu |
| | `SUPER+SHIFT+F11` / `SUPER+SHIFT+F12` | Night light / grayscale cycle |
| | `SUPER+Z`, `SUPER+=`, `SUPER+-` | Screen zoom |

## IPC reference

Every panel can be driven with `qs ipc call <target> <function> [args]`. These are the main targets:

| Target | Functions |
|---|---|
| `launcher` | `toggle open close mode(key) emoji` |
| `dock` | `toggle pin(appId) unpin(appId) openPin(index)` |
| `switcher` / `mission` | `step commit cancel act cycleApp` / `toggle open app(cls) focusedApp close` |
| `desktop` | `toggle set(mode) mode minimize fill hide hideOthers showDesktop tile(dir) restore dragStart dragEnd` |
| `controlcenter` | `toggle show hide toggleWifi toggleBluetooth toggleNightLight setGamma toggleGrayscale setGrayscaleMode …` |
| `notifications` | `toggle show hide toggleDnd clear mute(app) unmute(app)` |
| `osd` / `volumePopup` / `systemstatus` / `calendar` | `volumeUp volumeDown mute show` / `toggle` / `toggle show hide` / `toggle show hide` |
| `capture` | `open photo video region pick(mode,target) screen window workspace record recordScreen recordWindow stop pause replay saveReplay cancel share(out) state` |
| `ocr` | `snip again clipboard dismiss region(x,y,w,h) rerun(engine) history demo(text) state last` |
| `clipboard` | `toggle open close` |
| `manga` | `toggle library open(vol) close next prev mode(m) zoom(f) page(n) ocr rescan importKavita state` |
| `ankireview` / `anki` / `ankipanel` | `toggle open browse search(q) again good undo desktop learning later status` / `refresh goal(n) review` / `toggle` |
| `immersion` | `toggle open close log(title,minutes) goal(minutes) tab(name) undo sync …` |
| `jimaku` / `jimakuPanel` / `subs` / `anilist` | `fetch hints` / `toggle` / `sync mine known ignore furigana focus state` / `rematch sync` |
| `tasks` | `toggle add(name,time) done(name) mark skip note archive recap undo …` |
| `focus` / `alarm` / `wellbeing` / `wellbeingpanel` | `toggle start pause skip reset` / `toggle inMinutes(m) at(time) stop cancel` / `status pause(min) resume toggle` / `toggle` |
| `spotify` / `mprispopup` / `shelf` | `toggle open close login logout status` / `toggle` / `toggle show hide filter(kind)` |
| `wallpaper` | `toggle open close next previous random rotateNow keep setMode(mode) setPreference(pref)` |
| `widgets` / `clock` | `toggle(name) toggleAll peek unpeek next(name) list …` / `toggle setFace(name) cycleFace toggleLayer` |
| `blackboard` | `toggle open close clear paste undo text(t)` |
| `keybinds` / `clawd` | `toggle` / `toggle toggleHide ask(text)` |
| `powermenu` / `power` / `session` / `lockscreen` | `toggle select(i)` / `run(kind) cancel force dryrun(on)` / `snapshot restore show` / `lock` |
| `health` / `memwatch` / `font` / `daymarks` | `report check refresh` / `report check` / `toggle select(name) get` / `set get dump` |

## Layout of the repo

| Path | What |
|---|---|
| `shell.qml` | `ShellRoot`: creates the bar, every popup and overlay, and the IPC handlers |
| `Colors.qml`, `Motion.qml`, `Typography.qml`, `Shapes.qml`, `Paths.qml` | Design tokens (Colors is generated by matugen) |
| `Components/` | Shared M3 Expressive widgets: `Chip`, `Button`, `Appear`, `Collapse`, `SpringValue`, `MorphShape`, `ShapeMask`, `KeyCap`, wavy progress… |
| `Modules/` | Bar chips, popups, cards and fullscreen overlays |
| `Services/` | Singletons that hold state and own processes, sockets and files |
| `scripts/` | Python and shell workers (lexicon, Anki worker, OCR, Spotify, lyrics, Jimaku, AniList, wallpaper) |
| `reader/` | `qs-manga`, the Rust manga backend (`reader/install.sh`) |
| `sddm/` | The SDDM login theme, assembled from the shell's components |
| `Picker/` | The xdg-desktop-portal-hyprland screen-share picker |
| `docs/` | `MAP.md` (generated file index), `features.md` (developer feature → file index), `m3e.md` (M3 Expressive rules) |

## Running and developing

```sh
quickshell                          # run (hot-reloads from this folder)
qs log                              # logs
qs list                             # running instances (expect exactly one)
pkill -TERM -x quickshell; sleep 2; hyprctl dispatch 'hl.dsp.exec_cmd("quickshell")'   # restart
/usr/lib/qt6/bin/qmllint Modules/Foo.qml                                               # lint (the qmllint on PATH is Qt 5)
reader/install.sh                   # build + install qs-manga
python3 scripts/gen_icons.py        # regenerate the icon table
python3 scripts/gen_map.py          # regenerate docs/MAP.md from docs/notes.tsv
```

Developer notes (testing in a scratch instance, QML pitfalls, conventions) are in `CLAUDE.md`, `AGENTS.MD` and `docs/`.

**Outside dependencies**: Hyprland (Lua config), matugen, cliphist + wtype, grim, gpu-screen-recorder, fd, qalc, ffmpeg/ffmpegthumbnailer, playerctl, mpv / m3e-mpv, Anki (Python library) + AnkiConnect clients, Yomitan (browser API), manga-ocr / PaddleOCR, Soloist, hyprsunset, hyprpicker.
