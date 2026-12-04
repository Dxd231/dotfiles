# Quickshell desktop shell

A personal desktop shell for **Hyprland**, written in QML on [Quickshell](https://quickshell.org). It replaces the bar, launcher, dock, notifications, lock screen, screenshot tool and many standalone apps. It also has a Japanese-immersion toolkit: a manga reader, a headless Anki client, OCR, an immersion tracker and a link to the mpv player.

Everything follows **Material 3 Expressive**: pills, connected button groups, morphing shapes, keycaps and spring motion on every enter, exit and state change. There are no borders and the type is bold. Fonts are Google Sans Flex and Rounded-X Mgen+ 1c (Japanese), and colours come from the wallpaper through matugen.

---

## Contents

- [Screenshots](#screenshots)
- [Bar](#bar)
- [Launcher, dock and windows](#launcher-dock-and-windows)
- [Control center, notifications, OSD](#control-center-notifications-osd)
- [Screenshots, recording and screen share](#screenshots-recording-and-screen-share)
- [Clipboard](#clipboard)
- [Japanese immersion](#japanese-immersion)
- [Productivity and health](#productivity-and-health)
- [Music](#music)
- [Wallpaper and desktop](#wallpaper-and-desktop)
- [Power, lock, login and session restore](#power-lock-login-and-session-restore)
- [Separate apps](#separate-apps)
- [Extras](#extras)
- [Keybinds](#keybinds)
- [IPC reference](#ipc-reference)
- [Layout of the repo](#layout-of-the-repo)
- [Running and developing](#running-and-developing)

---

## Screenshots

Taken on an empty workspace with each panel opened over IPC (`qs ipc call <target> open`, then `grim`).

| | |
|---|---|
| <img src="../../assets/desktop.png" width="400"><br>Desktop, bar, widgets and dock | <img src="../../assets/launcher.png" width="400"><br>Launcher |
| <img src="../../assets/music.png" width="400"><br>Music | <img src="../../assets/wallpaper.png" width="400"><br>Wallpaper picker |
| <img src="../../assets/immersion.png" width="400"><br>Immersion | <img src="../../assets/focus.png" width="400"><br>Focus timer |
| <img src="../../assets/tasks.png" width="400"><br>Tasks | <img src="../../assets/manga-library.png" width="400"><br>Manga library |
| <img src="../../assets/manga-reader.png" width="400"><br>Manga reader, hovering a bubble | |

---

## Bar

Floating islands along the top of the screen (`Modules/TopBar/`), with clicks passing through the gaps between them.

- **Left**: the notification bell, **workspaces** (a track with a springing active indicator) and the **media** island: an equalizer badge and a marquee title. A click opens **Now playing**: cookie-shaped spinning artwork (drag or scroll it to seek), wavy progress, a transport button group and a synced-lyrics pane.
- **Clock** (centre): rolling digits. The time pill opens the **quick alarm** and the date opens an M3 **calendar** whose selection blob springs between days.
- **Live island**: shown only while something runs: a recording or the replay buffer, downloads, a LocalSend transfer, the focus timer.
- **Trackers** on the right, as one connected group:
  - **Tasks**: pending habits only.
  - **Hydration**: glasses today against the goal.
  - **Immersion**: today's listening and reading time.
  - **Anki**: cards mined today against the goal (a ring that takes a second lap past the goal), plus a learning-step pill when cards are due.
- **System**: CPU and memory, which open the **system status** popup (a shape that changes with the machine's state, wavy CPU/memory dials that ripple harder under load, a one-minute history and storage bars), then **volume** (scroll to change, click for the per-app mixer), keep-awake and the **tray** with M3 menus.
- **Power**: a detached button at the far right that opens the power menu.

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
- **Launches land where they started**: an app opens on the workspace it was launched from, even if you switch away while it starts (Hyprland's initial-workspace token). A snackbar shows while it loads.

**Dock** (`Modules/Dock/`, `Services/Dock.qml`): an M3 floating toolbar with the launcher as its paired button.
- macOS-like gliding focus dot and running dots. A loading shape shows while a pin launches.
- Drag to reorder, pin or unpin.
- **Badges**: unread counts and progress pills (Unity LauncherEntry, else unread notifications).
- **Hover peek**: a live thumbnail. **Window strip**: thumbnails of each window.
- **Apps without a desktop file** (Wine/Proton games, AppImages, hand-run binaries) keep their own icon and name, and can be pinned and relaunched.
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

- **Quick settings** `SUPER+C`: an Android 16 style shade on the left, as two stacked cards: quick-settings tiles on top (detail pages for Wi-Fi and Bluetooth, night light, keep-awake timed or indefinite, DND and the **grayscale / low-colour** cycle, `SUPER+SHIFT+F12`) and notifications below.
- **Notifications** `SUPER+SHIFT+C`: heads-up popups (at most three; swipe sideways to dismiss), plus history, DND and per-app mute in the shade.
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
- **Annotate**: draw on a screenshot (the Edit button on the capture card) or live over the screen (`SUPER+SHIFT+A`). Live mode can let clicks through to the windows below with only the toolbar catching input (`SUPER+CTRL+A`), and can fade the drawing out after 5 or 10 s.

## Clipboard

`SUPER+V`: the launcher's Spotlight twin over cliphist.
- Type filters (All, Text, Links, Images, Videos) and day sections (Pinned, Today, Yesterday, This week, Earlier).
- A large preview for text and code, links, colour swatches, images, looping muted video and missing files.
- **Enter pastes** into the window underneath (wtype). Shift+Enter copies, Alt+P pins (pins survive a wipe) and Delete removes.
- Video and file clips are copied back as `text/uri-list`, so a recording pastes as a file.

## Japanese immersion

- **mpv link** (`Services/Mpv.qml`): follows the m3e-mpv player (which draws its own subtitles, lookup, mining and Jimaku panel) or plain mpv over its IPC socket.
- **Jimaku subtitles**: auto-fetch with cleaning rules, and a picker panel (Alt+j in the player).
- **Local subtitles**: when Jimaku has nothing, `scripts/transcribe.py` makes them with silero VAD and anime-whisper, as a queue that runs in the background (started from the player's Jimaku panel).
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
- **Anime suggestions**: an own ranking (`scripts/anime_recs.py`) of the AniList and MyAnimeList recommendations for the shows you watch most and the ones you heart. They show in the immersion panel and TV mode.
- **Anki**:
  - **Mining panel** (bar chip): today against the goal, streak, heatmap, latest words and the review queue.
  - **Headless Anki client**, replacing Anki desktop. `scripts/anki_worker.py` owns the collection and serves AnkiConnect on :8765 and AJT furigana on :8766.
  - **Review** `SUPER+N`: native card faces (Kiku notetype) and an answer bar with intervals and keycaps (Space/1/S/R/F/Z).
  - **Browser** `SUPER+SHIFT+N`: Anki search syntax, filter chips, multi-select bulk actions and a note editor.
  - Learning steps keep their time. A toast says when cards come due with the overlay closed, and stays quiet while video plays, manga is open or a window is fullscreen.
  - `qs ipc call ankireview desktop` hands the collection to Anki desktop for add-on updates.

## Productivity and health

- **Tasks**: daily habits with per-day counts, chosen weekdays, reminders, notes, streaks and a GitHub-style heatmap with a day list. It also gives a **Sunday recap** and Undo toasts. Busy and rest days (`DayMarks`) are shared by every streak.
- **Focus timer**: a pomodoro with a wavy dial. You can't pick a break; it is earned by finishing a focus session. It runs one timer per task and keeps a whitelist.
- **Alarm**: a quick countdown ("in 10 minutes") or a clock time ("at 07:30").
- **Hydration**: glasses or cups against a daily goal, with a streak, a weekly view and a heatmap. Reminders come at an interval but stay quiet during fullscreen, video, manga, TV mode, DND or the lock screen, and the notification has Drink and Snooze buttons.

## Music

- **Now playing** popup and the **media shelf** (on the right screen edge or the bottom-right hot corner).
- **Synced lyrics** for any MPRIS player, tuned for Japanese songs.
- **Music client** `SUPER+S` (`Modules/Music/`), one app for **Spotify and YouTube Music** that replaces the official apps:
  - Spotify plays through Soloist (headless Connect) with the Web API for the library. YouTube Music plays through a private headless mpv that keeps going across shell restarts.
  - Home (jump back in, quick picks, your artists), Explore (moods and genres, shelves built from your top artists), a Library filtered by `All | Spotify | YT Music`, and one search across both.
  - A collapsible navigation rail, lyrics or the queue in a side pane, a floating player dock that expands into a now-playing stage with a morphing cover and wavy progress, and radio.

## Wallpaper and desktop

- **Wallpaper daemon**: the shell draws the wallpaper itself, in its own instance (`wallpaper/`, which replaced awww, kept only as a fallback). Changes play an M3 Expressive transition (a cut, a shape reveal or a fade-through) and the picture follows the pointer with a little parallax.
- **Wallpaper picker** `SUPER+W`: a full-screen M3 hero carousel (keyline masks, spring and fling) over `~/Pictures/Wallpapers`, plus online wallpapers and a grid of every wallpaper. Matugen colour mode and preference live here too, and it can rotate the wallpaper.
- **Desktop widgets** under the windows: quote of the day, now playing, word of the day (from recently mined cards), weather, hydration, "continue watching/reading" and a clock (digital or analog). `SUPER+ALT+L` peeks at them over a scrim, `SUPER+ALT+W` shows or hides them all, and `SUPER+K` / `SUPER+ALT+K` bring back the clock or change its face.
- **Blackboard** `SUPER+B`: a scribble and paste board with text boxes, pasted pictures and resize handles.

## Power, lock, login and session restore

- **Power menu** `CTRL+ALT+Delete`: a hero shape springs into each action's own shape as the selection moves. Buttons have keycaps.
- **Closing apps**: shutdown waits for windows to close cleanly and shows which are still open.
- **Session restore**: the shell remembers which apps were open on which workspace (and where they floated, and the file mpv was playing). It offers to bring them back in a new Hyprland session.
- **Lock screen** (`qs ipc call lockscreen lock`): the blurred wallpaper with a field of soft shapes. The **SDDM theme** in `sddm/` is built from the same components.
- **Welcome screen** (`welcome/`): after SDDM, a Japanese greeting over the blurred login background that stays until the wallpaper is ready.
- **Boot** (`boot/`): an M3 Expressive rEFInd menu and Plymouth splash.

## Separate apps

Each runs as its own Quickshell instance, so a restart of the main shell leaves it alone.

- **Files** `SUPER+E` (`files/`, "Material Finder"): a two-pane file manager with tabs, big previews, a preview pane and Quick Look, backed by a Rust helper (`files/helper`). It also opens archives and disk images and sends files with LocalSend.
- **TV mode** `SUPER+SHIFT+T` (`tv/`): a 10-foot overlay for anime, manga, music, YouTube and games, driven by keys, the mouse or a phone remote over the LAN. `SUPER+Escape` goes home.
- **Character chat** `SUPER+ALT+C` (`chat/`): roleplay with a character card and lorebook, with swipes, regenerate, edit and rewind.
- **Polkit agent** (`polkit/`): the password dialog for root actions, in place of mate-polkit's GTK window.
- **LocalSend**: receives in the shell (accept or decline from a notification) and sends from Files.

- **Keybind cheat sheet** `SUPER+/`: reads the live Hyprland binds and groups them into tabs by their descriptions.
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
| | `SUPER+S` | Music (Spotify + YouTube Music) |
| | `SUPER+E` | Files (a new window each press) |
| | `SUPER+SHIFT+T` / `SUPER+Escape` | TV mode / TV home |
| | `SUPER+ALT+C` | Character chat |
| | `SUPER+B` | Blackboard |
| | `SUPER+K` / `SUPER+ALT+K` | Desktop clock / clock face |
| | `SUPER+ALT+L` / `SUPER+ALT+W` | Widgets peek / show-hide all |
| | `SUPER+ALT+N` / `SUPER+ALT+Q` | Next word / next quote |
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
| | `SUPER+SHIFT+A` / `SUPER+CTRL+A` | Live annotate / let clicks through |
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
| `focus` / `alarm` / `hydration` | `toggle open close start pause reset toggleTimer` / `toggle open close inMinutes(m) at(time) stop cancel` / `add remove undo status setGoal snooze setReminder …` |
| `music` / `spotify` / `mprispopup` / `shelf` | `toggle open close playPause next prev radio state` / `toggle open close play login logout status` / `toggle` / `toggle show hide filter(kind)` |
| `annotate` | `toggleLive clickThrough markup tool(name) color(c) width(w) undo redo clear copy save close …` |
| `recs` / `weather` / `localsend` / `tv` | `refresh rank favorite dismiss favorites` / `state refresh locate pin unpin` / `state accept decline scan setVisibility` / `shown state power …` |
| `wallpaper` | `toggle open close next previous random rotateNow keep setMode(mode) setPreference(pref)` |
| `widgets` / `clock` | `toggle(name) toggleAll peek unpeek next(name) list …` / `toggle setFace(name) cycleFace toggleLayer` |
| `blackboard` | `toggle open close clear paste undo text(t)` |
| `keybinds` | `toggle` |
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
| `scripts/` | Python and shell workers (lexicon, Anki worker, OCR, Spotify, YouTube Music, lyrics, Jimaku, AniList, anime suggestions, transcription, annotate, wallpaper) |
| `reader/` | `qs-manga`, the Rust manga backend (`reader/install.sh`) |
| `sddm/` | The SDDM login theme, assembled from the shell's components |
| `Picker/` | The xdg-desktop-portal-hyprland screen-share picker |
| `wallpaper/` | The wallpaper daemon (own instance) |
| `files/`, `tv/`, `chat/`, `polkit/` | Separate apps, each its own instance (see [Separate apps](#separate-apps)) |
| `welcome/`, `boot/` | The welcome screen after SDDM, and the rEFInd menu and Plymouth splash |
| `gallery/` | A bench of every M3 Expressive shape and morph, for development |
| `docs/` | `MAP.md` (generated file index), `features.md` (developer feature → file index), `m3e/README.md` (M3 Expressive rules) |

## Running and developing

```sh
quickshell                          # run (hot-reloads from this folder)
qs log                              # logs
qs list                             # running instances (expect exactly one)
qs kill -p ~/.config/quickshell/shell.qml; sleep 2; hyprctl dispatch 'hl.dsp.exec_cmd("quickshell")'   # restart the main shell only
/usr/lib/qt6/bin/qmllint Modules/Foo.qml                                               # lint (the qmllint on PATH is Qt 5)
reader/install.sh                   # build + install qs-manga
python3 scripts/gen_icons.py        # regenerate the icon table
python3 scripts/gen_map.py          # regenerate docs/MAP.md from docs/notes.tsv
```

Developer notes (testing in a scratch instance, QML pitfalls, conventions) are in `CLAUDE.md` and `docs/`.

**Outside dependencies**: Hyprland (Lua config), matugen, cliphist + wtype, grim, gpu-screen-recorder, fd, qalc, ffmpeg/ffmpegthumbnailer, playerctl, mpv / m3e-mpv, Anki (Python library) + AnkiConnect clients, Yomitan (browser API), manga-ocr / PaddleOCR, Soloist, ytmusicapi + yt-dlp (YouTube Music), hyprsunset, hyprpicker. Optional: anime-whisper + silero VAD (local subtitles), a Rust toolchain (`reader/`, `files/helper`).
