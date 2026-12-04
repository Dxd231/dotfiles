# dotfiles

Arch, Hyprland, Quickshell, Neovim. Colours come from the wallpaper through matugen.

<img src="assets/desktop.png" width="800">

## What is in here

- `.config/quickshell`: the shell. Bar, dock, launcher, quick settings and notifications, lock screen, wallpaper daemon and picker, clipboard, a music client, a file manager, a TV mode, a manga reader, a headless Anki client and a few panels of my own (below). [Its README](.config/quickshell/README.md) has the full list, the keybinds and the IPC.
- `.config/hypr`: Hyprland config in Lua, plus a small plugin (`plugins/capture-offscreen`) that lets the shell take pictures of windows scrolled off screen.
- `.config/matugen`: templates that turn the wallpaper colours into Quickshell, Hyprland, GTK, Qt, Kvantum, browser and editor themes.
- `.config/mpv`: mpv for ordinary videos, with an M3 Expressive OSC (`scripts/m3osc`). Japanese shows play in m3e-mpv, a separate player with its own subtitles, lookup, mining and Jimaku panel. The old immersion scripts are kept in `retired/`.
- `.config/nvim`: LazyVim.
- `wallpaper/`: wallpapers.

## Panels

**Launcher.** Spotlight-style, `SUPER+Space`. With no query it shows pins, the most-used apps and recent items. Results are ranked by frecency, a calculator answer comes first, and prefixes switch to commands, web search, emoji, files or windows. An app opens on the workspace it was launched from, even if you switch away while it starts.

<img src="assets/launcher.png" width="800">

**Focus timer.** A pomodoro in the bar. Focus, short break and long break roll into each other without stopping. A break is only earned by finishing a focus session, and a finished session counts toward a task.

<img src="assets/focus.png" width="800">

**Immersion tracker.** Counts time spent on Japanese media. Video in m3e-mpv is logged automatically when the audio is Japanese. Books from ttu are read from their own data, and manga from the reader below. There is an adaptive daily goal, a streak, the shows you are in the middle of, and anime suggestions ranked from the AniList and MyAnimeList recommendations of what you watch most.

<img src="assets/immersion.png" width="800">

**Tasks.** Daily habits with a target per day, reminders, a streak and a heatmap.

<img src="assets/tasks.png" width="800">

**Music.** One client for Spotify and YouTube Music (`SUPER+S`): home, explore, library and search across both, synced lyrics or the queue at the side, and radio. Spotify plays through Soloist and YouTube Music through a private headless mpv, so music keeps playing across shell restarts.

<img src="assets/music.png" width="800">

**Wallpaper.** The shell draws the wallpaper itself, with M3 Expressive transitions (a shape reveal or a fade-through) and parallax. `SUPER+W` opens the picker: a full-screen carousel of local and online wallpapers, with the colour mode next to it.

<img src="assets/wallpaper.png" width="800">

**Manga reader.** A fullscreen overlay with its own Rust backend (`.config/quickshell/reader`, `qs-manga`) that reads the manga folders and archives directly. Spread, single page and vertical scroll, right to left per series, zoom and pan, a page scrubber with bookmarks, and progress that picks up where you stopped. Text is read ahead of you by a background worker (comic-text-detector for the bubbles, a manga-ocr model for the text), only while the computer is idle. Hovering a bubble opens its words with the same underlines and word card as the rest of the shell, so a word can be marked known or mined into Anki with the sentence and a picture of the bubble and its panel. Wrong text can be fixed or a junk bubble hidden (right click). The top bar shows how much of the volume you can already read ("84% known"), and finished volumes go to AniList.

<img src="assets/manga-library.png" width="800">

<img src="assets/manga-reader.png" width="800">

**Subtitles and words.** m3e-mpv draws the subtitles, lookups and mining itself. The shell does the word work behind it: words are cut with fugashi (or Sudachi), looked up through the Yomitan API and marked known or learning from Anki. Japanese subtitles come from jimaku.cc, and when there are none, `anime-whisper` can make them locally.

Also in there: screenshots and screen recording (with a replay buffer and trim), drawing over the screen or a screenshot, an OCR snip overlay for anything on screen (manga-ocr or PaddleOCR), synced lyrics for whatever is playing, a hydration tracker, an alarm, a calendar with weather, desktop widgets, LocalSend, a polkit dialog, a character chat app, and a restore of the last session after a reboot.

## Setup

The repo is a bare repo with `$HOME` as the work tree.

```sh
git clone --bare git@github.com:Dxd231/dotfiles.git $HOME/.cfg
alias cfg='git --git-dir=$HOME/.cfg --work-tree=$HOME'
cfg checkout        # move any existing files out of the way first
cfg config status.showUntrackedFiles no
```

Needed for the shell: quickshell, hyprland, matugen, cliphist, wl-clipboard, wtype, grim, slurp, gpu-screen-recorder, mpv. awww is only a fallback for when the shell's wallpaper daemon keeps dying. Optional: manga-ocr or paddleocr for the OCR overlay, ydotool. For the manga reader: a Rust toolchain (`.config/quickshell/reader/install.sh` builds `qs-manga`), libarchive and unrar for archives, and a venv at `~/.venv/mokuro` with mokuro and manga-ocr for the page text. For word lookups: a Python venv with fugashi and unidic-lite at `~/.venv`, and the Yomitan API extension in a running browser. For music: Soloist (Spotify), and ytmusicapi with yt-dlp (YouTube Music).

Fonts: Google Sans Flex (Google Sans as the classic fallback) and Rounded-X Mgen+ 1c for Japanese.

Quickshell hot-reloads, but a new component file needs a shell restart before it is picked up.
