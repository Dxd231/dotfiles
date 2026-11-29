# Surface: TV (10-foot overlay, `tv/`)

Part of `docs/m3e/` (index: `../README.md`).

## TV (10-foot overlay, `tv/`, approved 2026-11-12)

The numbers live as named constants in `tv/Ui/TvMetrics.qml`. Screen 1920×1080.
- **Each tab has its own character** (2026-11-13, replaces "every section = same hero+rows"): a tab may bring its
  own page layout (home grid of mixed-size tiles, YouTube grid, anime cinematic, manga shelf, music shaped art;
  plan `tv-tabs-own-character.md`), while the top bar, focus, springs, details page, player and sheets stay shared.
  Each tab leans on one colour role of the wallpaper palette (`TvState.sectionRoles`: home primary, YouTube tertiary,
  anime primary, manga secondary, music tertiary, games secondary; never a colour from the art, except Music, below): the selected tab
  pill is `<role>_container` (ColorFade as it glides), and the filled pill, progress bars, the details list's current
  row and the search field's accents use the role. Grids are `TvGrid` (cells fill in on a diagonal from the top left,
  one spring). A page with its own art can drop the full-bleed backdrop (`backdrop: false` → blurred wallpaper).
- **Home bento** (R1, 2026-11-13, user picks): blurred wallpaper (no backdrop). Greeting at y 104: headlineLarge
  emphasized Zen Maru おはよう (5–10) / こんにちは (10–18) / こんばんは, titleMedium date under it. Tiles from y 216,
  440 high, 24 apart: Resume (left, the rest of the width) and a 520-wide column of Weather over Now playing.
  Tile face (`TvTileFace`): `shapeExtraLarge` → `shapeExtraExtraLarge` on focus, level 3, scale 1.02 (Resume) /
  1.04 (small tiles), press 20 px corners. Resume: art fills it (posters: blurred self + crisp poster right), a
  `surface` scrim from the left (94 % → 82 % at half → 0 at 85 %), titleMedium accent label, displaySmall title,
  meta, wavy progress, Resume (filled) + Details pills: the keys land on the pills. Weather is glance only: the
  condition's own shape (sunny, cookie9, clover8, pill, cookie4, flower, boom; morphs once when it changes) in the
  role container, displayMedium temp, label, H/L + rain. Now playing: art in a 160 px shape (circle at rest →
  cookie9 on focus, power-menu spring), "Now playing / Paused / Last played" in the accent, titleLarge title, a 48 px
  play/pause circle (container → full accent on focus) and a wavy progress stepped once a second while it plays.
  The rest of Continue is one row under the tiles (row label at y 696). Entrance: greeting, Resume, Weather, Now
  playing, row, 60 ms apart (lift 24, from 0.96).
- **YouTube page** (R2, 2026-11-13, user picks): blurred wallpaper (no backdrop, no hero: the thumbnails are the
  pictures). From y 112 (clipped there): the **channel strip** at +24: 88 px avatars, 120 apart, a circle at rest,
  the picked channel morphs to cookie9 (`TvShapeArt`, stiffness 420 / 0.7) with its name in the accent under it;
  focus 1.1 + level 3 and the name (labelLarge emphasized) under it; a 16 px accent dot top-right = a video in
  Subscriptions not looked at yet (pops on the fast spring); the strip scrolls on a spring keeping the focused avatar
  one in. Order: YouTube's own (/feed/channels "Most relevant"; user, 2026-11-14). **Feed chips** at +156: 48 high, full
  round, 12 apart, titleSmall (emphasized when selected), 22 px icon; selected = `<role>_container` (ColorFade), rest
  `surface_container_high` 85 %; a round search chip leads; a picked channel adds a chip with its 28 px avatar and a ✕
  that pops in from 0.8 while the others slide on a spring (x laid out by hand, 380 / 0.8). **Grid** from +244: four
  `tile` cards 408×230 (pitch 440 × 350), title titleMedium on two lines (emphasized on focus) + labelLarge
  `on_surface_variant` byline "channel · age · views", the caption riding the focus growth 12 px under the face.
  Past the second line strip and chips scroll away with the grid (fading) and the line above the focus sits 16 px
  under the clip. An empty feed = one headlineSmall emphasized line where the grid starts. OK on an avatar picks it
  (again = all), Back clears it, then returns to the first card of Subscriptions. Entrance: strip, chips (60 ms),
  grid (120 ms, diagonal fill); a feed change replays the fill.
- **Manga reading room** (R3, 2026-11-14, user picks): blurred wallpaper + a floor wash of the role's container
  (0 at 35 % height → 30 % at the bottom). Hero from y 124: the open spread, sharp, 452 high (pages at their own
  aspects, 720 px thumbs), `shapeLarge` + level 3, a 64 px fold shadow at the gutter; the series' Japanese title set
  vertically (tategaki: displaySmall Zen Maru, balanced columns, Latin cut off) 40 px right of it; spread + title
  centred right of the text column. Text column bottom-aligned with the spread: titleMedium role label, volume,
  "p." + displayLarge RollingDigits + "/ N", WavyProgress, Continue + Volumes pills. Shelves from y 632, 404 apart
  (the Library one peeks; focusing it scrolls the room up one shelf and fades the hero): 176×264 books standing on a
  14 px plank (surface_container_highest, surface_bright 4 px lip, level 2). Book focus: scale 1.1 from its foot,
  tipped 10° about x towards you (Qt Rotation projects), corners `shapeMedium` → `shapeLarge` (a book, not a tile:
  the 16 → 28 card rule doesn't fit a 176-wide cover), spine shade, light on its top. Shelves slide in 240 px from
  the right, 80 ms apart.
- **Anime cinematic** (R4, 2026-11-15, user picks: cinematic banner layout, episode stills over AniList banners,
  franchises grouped, no airing countdown): the backdrop is a sharp full-HD still from the shown part (AniList banners
  are 1900×400, too thin to fill a hero), the most detailed of three frames 25 s apart where you left off (else 5 min
  into the episode to play), letterbox bars cropped; it cuts in with the backdrop's cross-fade, settling 1.06 → 1
  once. Until it is made (≤ 0.9 s wait, then) the banner stands in. Hero text from y 196 over the shared scrims:
  displayLarge emphasized title (Zen Maru when Japanese, 2 lines), titleLarge romaji, titleMedium meta in
  `on_surface_variant` (a part: year · format · episodes; a franchise: "3 seasons · 1 special · 4 movies · 2015–2024"),
  then titleMedium emphasized accent "where you are" (a franchise prefixes the part) over a 360 px WavyProgress, then
  pills: Resume/Play (filled), Episodes / Seasons & movies (tonal), Mark watched (tonal, check). Rows as TvRowsPage
  (pinned at pinY, from the second row the hero folds to its title at headlineLarge): the hero's strips first (a
  franchise's parts as 16:9 banner cards, then the shown part's episodes as 16:9 frames with the episode number in
  displayMedium emphasized standing in, progress, a 32 px check on the role container when watched), then Continue
  watching (16:9), then Library (16:9 `banner` 400×225, ~4 across, TV landscape cards; was 2:3 `cover` until the user asked for "wider cards, more TV" 2026-11-15; art = the AniList banner only when it is really widescreen (≤ 2:1; most are 4.75:1 strips that crop to a face), else the full-HD still of the part to go on with; OK/click on a Library card opens the show's details page (2026-11-15, user: focusing the hero instead was useless; Continue cards still play): a franchise opens on the part to go on with ("Anime details page" below; the 48 px part tabs over a list are gone); the title sits on the card in titleLarge emphasized white over a black 0 → 72 % scrim along the foot (55 % of the height), and the focus caption keeps only the detail line; no stack plates (they read as glitchy slivers); the hero's folded title fades out while the focus is in Continue/Library (it disagreed with a hovered card); the row's cards sit `headExtra` lower so the 48 px filter group and the 1.1 focus growth keep 16 px apart). Calm revision [shell, user picks 2026-11-15, after
  "doesn't feel like TV UI anymore"]: no Movies / Not started / Finished rows; Library has a connected button group
  (48 px, 2 px gaps, ConnectedButton) 32 px right of its label: All · Watching · Not started · Finished · Movies (empty
  ones left out); it is a focus stop between Continue and the cards, grows 1.1 from its left end when focused, the
  selected segment turns `primary` then; Left/Right swap the row at once and the strip rises in again (Appear lift 16,
  from 0.98). Only the pinned row shows its cards; the row under it peeks as its label alone (0.6, a click goes there);
  rows above fade out. While the focus is in Continue or Library the backdrop's still blurs (blur 48 on a 480×270
  decode, brightness −0.24, spring 180/1) and sharpens again on the way up to the hero strips. A franchise poster's
  next two covers stand behind it (each 6 % smaller from the foot, scrim 22 % per step) hidden at rest, fanning out
  on focus (7° per step about the foot, 10 px right; stiffness 420 / 0.7); no badges at rest: the focus caption
  names the count ("3 seasons · 2 movies").

- **Anime details page** (2026-11-15, user picks: Google TV scroll, synopsis + genres + score + Related, frames all
  sharp, anime only; "get wild", replaces the list + part tabs): `TvAnimeDetails`, its own navigator. Over the part's
  still: from y 148 a titleMedium emphasized accent kicker ("Season 2  ·  2 of 5"), displayLarge emphasized title
  (Zen Maru when Japanese, 2 lines), titleLarge romaji; 20 below, the AniList score in a 64 px `cookie9` ShapeBadge on
  the role container (titleLarge emphasized; it spins in from −140° once, 160 / 0.55) beside titleMedium emphasized
  "year  ·  N episodes  ·  studio" + labelLarge "AniList score"; genre InfoPills (≤ 5); bodyLarge synopsis (3 lines,
  ≤ 820 wide, `on_surface_variant`); where you are + 360 px WavyProgress; Resume · Episode N (filled) + Mark watched.
  Lines come in on one push spring (260 / 0.85) staggered by start fraction (0, .08, .14 … .45), rising 20–24 px.
  Shelves from y ≥ 720: **Seasons & movies** = shaped medallions, 176 px TvShapeArt of each part's still, 216 apart,
  a circle at rest, a `cookie9` while shown or focused (420 / 0.7), no halo (user 2026-11-15: per-part shapes on a
  halo were too dramatic and clipped); focus 1.1 from the foot; titleMedium name (accent + emphasized
  when shown; long names cut to their subtitle) + labelLarge state ("Now showing", "Watched", "Episode 7", "Movie");
  a 40 px accent check when finished. Left/Right swap the season at once; hover focuses only; a click swaps.
  **Episodes** = TvRow `tile` (16:9 408×230 frames, captions always under), entered on the episode to continue.
  **Related** = TvRow `poster` covers of the AniList relations (not CHARACTER/OTHER), detail "Sequel · Movie · 2019"
  (+ "· In library"); OK on one in the franchise swaps to it, on another show in the library opens its page, else a
  toast. Folding (keys or wheel only, never hover or click): the hero fades, the focused shelf's label springs to
  y 236 (380 / 0.85), shelves above it fade, the backdrop goes `deep` (blur), and a pinned header comes in at y 112
  (headlineMedium emphasized title + titleMedium emphasized accent "Season 2  ·  Episode 2 · 4 h ago", 16 px drop).
  The player grows from the pressed pill or episode card (`launchFrom`).
- **Music** (R5, 2026-11-15, user picks: Google TV hero over shelves, cover + lyrics now page, TV drives Soloist
  itself): **colours follow the art** (user: the role colour beside a cover "would be awkward"): while the Music tab,
  the now-playing page or a music details page shows, `TvState.accent*` and the tonal fill (`TvState.tonal`, used by
  TvPill / TvBarButton) come from the cover behind (64 px quantize, the most colourful swatch; desktop player tones:
  accent L .78, on-accent .14, container .3, on-container .9). **Sibling covers share one shape** (user, 2026-11-15, after
  per-playlist abstract shapes; M3 "shapes without clear meaning" caution): covers are rounded squares; a person is a circle (artists, → cookie9 on focus), the
  song you control or that plays is a record (squircle → circle). Tab: the hero (cover 380 at y 132, displayMedium
  title, titleLarge artist · album, titleMedium accent "Now playing · <context>", 560 px WavyProgress stepped 1/s,
  pills prev · Play/Pause (filled) · next · Like (heart, outlined until liked) · Queue · Lyrics) over shelves pinned
  at pinY (Recently played, Playlists, Albums, Your top artists, Liked songs); a shelf focus previews the card in the
  hero (keys/wheel/click only), past the first shelf the hero fades. Now page: cover 520 at (128, 140) + headlineMedium
  title; right panel from x 768: lyrics (current line headlineLarge emphasized, the rest headlineSmall at 50 %, the
  column springs to keep it at a third) or the queue (80 px rows, `TvState.accentContainer` / `onAccentContainer` focus [Antigravity]); foot at y 860: full-width
  WavyProgress seek (handle when focused, ←/→ ±10 s) and the pills shuffle · prev · Play/Pause · next · repeat | Like ·
  Queue/Lyrics. Corner song card (playing, nothing else shows it): 440×112 bottom-right, surface_container_high,
  shapeLarge, level 2, 88 px record cover, a bar stop after the video mini; slides off like it under a key-focused card.
- **Safe area** 64 px left/right, 32 px top. Rows start at x 64 and run off the right edge (the peek says "more").
- **Top bar** (56 px row at y 32): the section tabs are one connected pill group (titleMedium); the selected tab
  is a full-round pill in the tab's `<role>_container` that glides and stretches (`files/Ui/SelectionFill`), the rest
  `on_surface` at 80 %. Right: round search button, clock (titleLarge, `RollingDigits`), weather glyph + temp.
  With the keys in the bar, the focused tab gets the 10 % focus state layer.
  **G1 regroup (2026-11-15, after Google TV's 2025 home: nav + search top left, clock top right, a shortcut group;
  aftvnews.com/google-tv-redesign-reorganizes-the-home-navigation-menu):** left = search circle · tab group ·
  settings circle (gear; + `volume_off` as a pill while muted; replaces the status pill), 16 apart; right = shortcut
  group (Ambient `wallpaper`, power; 12 apart) · weather · clock last. Keys: Left past the first tab = search,
  Right past the last = settings → Ambient → power; a button not usable yet (`TvState.barOff`) is hidden + skipped.
- **Mini player (G4 picture-in-picture, 2026-11-15; Google TV's PiP):** Back / Home / a tab change while a video
  PLAYS springs the player frame into the bottom-right corner (480×270 at 64 px in, `shapeLarge`, level 3) and it
  plays on; paused + Back = the old shrink-away. Bare video (no controls, no subtitles), thin wavy progress over a
  soft foot scrim; title + pause/✕ `TvBarButton`s over a top scrim while hovered or focused. It is the top bar's
  stop after power (focus 1.1). P / OK / click = grow back from the corner; Space / media keys = pause; Back on it /
  right click / ✕ = stop (paused, fades out); the end of the file stops it. A MouseArea swallows the pointer.
- **Backdrop**: wide art fills the screen. Narrow art: the same picture blurred and darkened fills it, and the
  crisp poster sits right (height 520, right edge 1856, `shapeExtraLarge`, level-3 `Elevation`). Scrims: left→right
  `surface` 90 % over the left 55 % fading to 0; bottom→top `surface` 95 % fading to 0 at 45 % height. No art: the
  blurred wallpaper.
- **Hero text** (left, max 46 % wide, title y≈220): displayMedium emphasized title (2 lines, `jp` when Japanese),
  titleMedium meta in `on_surface_variant` joined by " · ", a 360-wide `WavyProgress` only with progress, one filled
  primary pill (56 high, titleMedium) + one tonal pill.
- **Rows**: label titleLarge 16 px above the cards, cards 24 apart, rows 40 apart. The focused row's label sits on
  y≈600 (the row stack's y springs there); rows above fade out, rows below at 0.6. From the 2nd row the hero goes
  compact: meta, progress and pills fold away (`Collapse`) and the title springs down to headlineLarge.
- **Cards** (one shape per row, rest corners `shapeLarge` 16): 16:9 320×180 (4 px `primary` progress along the
  bottom, duration on an `inverse_surface` labelSmall pill with xs corners); 2:3 160×240; square 200; round app
  tile 120 (`surface_container_high` circle, 64 px icon, name under it). Placeholder: `surface_container_high` + the
  kind glyph.
  A manga volume being read (16:9): the current two-page spread, sharp, fills the card (scrim 12 %, 26 % focused);
  the cover floats inset 12 px, corners concentric (card corner − 12, min `shapeSmall`), level 2 → 3 shadow; it
  springs from flush to inset when the pages load and lifts 6 px + scale 1.06 on focus (user pick 2026-11-12).
  Anime 16:9 cards stay a plain frame (no floating cover: the hero already shows it big; user pick).
  An AniList banner backdrop is blurred like narrow art, with the show's cover as the crisp poster on the right.
- **Focus** (TV-Material's 1.1 scale, without its border): scale 1.1 on the fast spatial spring, level-3 lift,
  corners 16 → 28; the other cards of the row at 85 %; a caption under the focused card only (labelLarge emphasized
  + labelMedium). Press: 1.04 and corners 12. Hover moves focus; no separate hover look.
- **Details page** (all but anime): same backdrop; displaySmall title, meta `InfoPill`s, filled Play pill + tonal actions; an
  expressive list on a `surface_container` extra-large card: rows 72 high, 2 px gaps, rest corners 4 inside /
  16 outside, focused 16 all round; number, title, length, `check` when watched; the current one
  `secondary_container` with a wavy progress bar.
- **Motion**: open = backdrop fades and settles 1.04 → 1, top bar drops 16 px, hero text in a 40 ms stagger, rows
  rise 24 px in a 60 ms stagger; exit = the reverse, fast. Focus change: backdrop cross-fades ~400 ms with the new
  art settling 1.03 → 1 once, hero text `SwapText`, row scroll springs keeping the focused card one card in. Tab
  change: the pill glides, rows cross-fade with a 24 px slide in the direction of travel. Details push: the title
  springs from the hero spot to the details spot while the list rises. Nothing loops while idle. On a tab change the
  hero and the backdrop wait for the swap and change with the new rows (the hero fades and slides with them).
- **Details list position**: it opens centred on the current entry (the next episode, the volume being read), and
  Down from the pills lands on that entry, not the first.
- **Player Up next** (2026-11-12): over the paused video, above m3e-mpv's control card (which stays up while
  paused): a white titleLarge label ("Up next", "Next episodes", "More from <channel>") and 16:9 304×171 cards with
  the title (titleMedium emphasized, white, 2 lines) and length over a bottom scrim; a soft black gradient from the
  bottom behind the strip. It rises 24 px on the default spring; the strip follows the card's top on a spring.
  Cards focus like row cards (1.1, level 3, 16 → 28, others 85 %). At the end of the last file the first card shows
  a 48 px wavy ring (primary on 25 % white) around a play glyph counting 10 s, and the label adds "· in N".
- **YouTube player controls** (`TvYtView`, 2026-11-14, user picked YouTube-on-TV style): a black gradient from the
  bottom (0 → 45 % at 55 % of its height → 85 %; it covers 55 % of the screen, 80 % while Up next is up, springing).
  Bottom-up from 48 px above the edge, x 64: a row of 56 px round `TvBarButton`s 16 apart (focused = the tab's
  accent fill + on-accent glyph, 1.1, level 3; the 10 % focus layer can't be seen over video), 24 gap, times
  (titleMedium white "0:47 / 3:26", emphasized while scrubbing; "−2:39" at 70 % on the right), 8 gap, the seek bar,
  28 gap, the channel (40 px round avatar + titleMedium white 85 %), 12 gap, the title (headlineMedium emphasized
  white, 2 lines). Seek bar = the M3E slider: at rest an 8 px full-round track (active = accent, inactive = white
  28 %, buffered = white 42 %); with the keys on it the track springs to 16 px, a 4 × 44 px accent handle grows in
  and 6 px gaps open on both sides of it (700 / 0.8). The block rises 24 px and fades in (380 / 0.85), goes faster
  (600 / 1); it hides 4.5 s after the last key while playing, stays while paused. mpv's subtitles move above the
  block (or above Up next) while it shows. Up next over this view draws no scrim of its own.
  **Chapters + scrub preview (Y2, 2026-11-14, user picks):** with two or more chapters the track splits into one
  full-round piece per chapter, 4 px apart; the piece under the handle springs 4 px thicker (6 px with the keys on the
  bar; 500 / 0.8); the chapter title sits 16 px after the times in titleMedium white 85 % ("·   title", SwapText,
  elided before the remaining time). Shift+Left/Right (and media prev/next) jump to the next chapter's start, or back
  to this one's (the previous one within its first 3 s). **Scrub preview** (user pick 2026-11-14: YouTube's storyboards
  are 160 px for many videos and looked bad scaled up; a live keyframe scrub of the paused video showed nothing on
  YouTube): the video plays on, the handle moves, and a frame card shows the spot: m3e-mpv's Thumbnailer (a second
  headless core on the video stream) decodes it at the card's width. Card 40 % of the width (≤ 800 px), 16:9 or the
  video's aspect, `shapeExtraLarge`, level-3 shadow, centred in the space over the controls; under it (16 px) a 48 px
  accent pill, titleMedium emphasized on-accent, "time  ·  chapter". The video dims 50 % behind it. In: opacity +
  scale 0.9 → 1 from the bottom (500 / 0.8); out 700 / 1. A LoadingIndicator holds the card until the first frame.
  Once the keys rest (600 ms) an exact seek; Back mid-scrub drops the scrub (the video never moved).
  **SponsorBlock** (Y3, 2026-11-14): sponsor / self-promotion / interaction skip on their own; the other kinds are
  offered. Segments are marked on the bar in `secondary` (the auto-skipped kinds at 70 %), and a highlight is a
  secondary dot that fades while the handle passes it, plus a round "star" button. The pill sits at x 64, 24 px over the
  title while the controls show and 48 px off the bottom edge when they hide. It looks like TvBarButton: 56 px, full
  round, surface_container_high 85 %; with the keys on it (Up from the bar) it gets the accent fill, 1.1 from its left
  edge, level 3. Content pinned to a 24 px left pad, 24 px glyph, 12 gap, titleMedium. Two forms: "↶ **Undo** Skipped
  <kind>" (75 % on the second label; a 4 px bar along the bottom runs the 5 s down) and "⏭ **Skip <kind>**". The width
  springs (600 / 0.8) inside a clip. In: opacity, scale 0.9 → 1 and rising 16 px (500 / 0.75); out 700 / 1.
  **Settings sheet** (Y4, 2026-11-14, user picks: right side sheet, one "tune" button, captions button stays a quick
  toggle): the quick settings' look (560 wide, 24 px off the edges, `surface_container`, `shapeExtraExtraLarge`,
  level 3, scrim 40 %; 72 px rows on `surface_container_high` 2 px apart, 16 at a group's ends, 4 inside, the focused
  row 16 all round with the focus layer; the current choice on `secondary_container` with a check). Root "Settings":
  Quality / Speed / Captions with what each is now and a chevron; OK (or Right) opens the list on its current
  choice, Back (Left, right click, the arrow button) goes up, then closes. A page change is a shared-axis slide: in
  from 48 px on the side it comes from, fading (500 / 0.9). In/out like the quick settings (380 / 0.85, 600 / 1).
  Quality = Auto (≤1080p) + the video's heights; it reloads the same spot in place. Speed 0.5–2×, kept. Captions = Off,
  the player's tracks ("In the player"), then "From YouTube" (Japanese, English, Vietnamese first; made by people
  before auto-generated); a spinner on a track while it downloads. No machine translations (YouTube 429s them).
  **Like / Save** (Y7, 2026-11-14, user picks: player + details page, fill + pop + toast): M3 toggles, so the glyph
  is outlined while off and filled once on (`thumb_up`; `bookmark_add` → `bookmark_added`), and it pops 0.6 → 1
  (600 / 0.55). In the player, the left-group round buttons sit on `secondary_container` when on; on the details page,
  tonal TvPills after Play ("Like"/"Liked", "Save"/"Saved"). Both stay dimmed (38 %) and skipped by the keys until the
  account's state is read. A press applies at once; a snackbar confirms ("Liked", "Saved to Watch later"), and a
  refusal reverts it with an error toast. Over a playing video the snackbar moves to the top centre (48 px down,
  dropping in; the move springs 300 / 0.85), since the bottom belongs to the controls. Source: the commands in
  YouTube's own watch page (`like/like`, `like/removelike`, `browse/edit_playlist` on WL), checked live 2026-11-14.
  **Channel page + Subscribe** (`TvChannel`, Y8 2026-11-14, user picks: banner header + grid; opens from the video
  details channel line, the player's channel line and search; Unsubscribe confirms): the banner (6:1) as a 260 px
  extra-large-corner card across the safe area, the same banner blurred as the backdrop (TvBackdrop `soft`); a 176 px
  round avatar (morphs to cookie9 while Subscribe has the focus), displaySmall name, titleMedium "@handle · N
  subscribers · N videos", one bodyLarge description line, then the Subscribe TvPill: filled accent "+ Subscribe",
  tonal "✓ Subscribed" (the glyph pops on the change); tab chips as the YouTube page's (Videos · Shorts · Live ·
  Playlists, the ones the channel has); the 4-column tile grid (bylines drop the channel's name). Header scrolls away
  with the grid. Channel lines (details page, player) focus as a pill growing behind avatar + name (tonal on the page,
  accent over video), 1.1 from the left end, a chevron sliding in. Search results show a channel as a 16:9 card of its
  blurred avatar with the round avatar centred (cookie on focus). **Unsubscribe** (`TvConfirm`): M3's basic dialog at
  TV size (680 wide, 40 padding, avatar 96, headlineMedium question, bodyLarge consequence, actions trailing: tonal
  Cancel focused first, Unsubscribe on `error`/`on_error` closest to the edge), opening like the power sheet. Source:
  the header and subscribe/unsubscribe commands of YouTube's channel page (innertube `browse`), checked live 2026-11-14.
- **Danmaku** (`TvDanmaku`, Y4b 2026-11-14, user picks: bare text + shadow, top third ~5 lanes, live + stream
  replays, sheet switch on by default and kept): niconico-style chat over the video, not a Material surface, so no
  container: bold Zen Maru (`displaySmall`, 36 px at 1080p), white, Super Chats `primary_fixed`, one soft shadow over
  the whole layer (MultiEffect, black 0.9, blur 0.45, y +2). Lanes = top third / 5 (72 px), 16 px from the top; every
  message crosses in 7 s linear (long lines faster), 64 px apart; topmost lane where it neither touches the last tail
  nor catches it before it exits; no lane = wait, dropped once 3 s late. Paused = frozen in place. The switch row
  ("Danmaku", "Live chat over the video" / "Chat replay over the video") shows only on a stream with a chat; the
  layer fades (spring 300 / 1). It sits under the controls and the sheet's scrim. Source: yt-dlp's
  `downloader/youtube_live_chat.py` (innertube `live_chat/get_live_chat`, `get_live_chat_replay` + `playerOffsetMs`).
- **About & comments panel** (`TvYtPanel`, Y5 2026-11-14, user picks: Down = a tabbed shelf, the video shrinks to
  the left, one scrolling list). Up next over the YouTube player turns its title into tab pills (48 px, titleMedium,
  24 px side pads, 20 px glyph, 12 apart): its own tab ("More from …", `playlist_play`) on `secondary_container`,
  then About (`info`) and Comments (`comment`) on surface_container_high 85 %; the focused one gets the tab's accent,
  1.1 and level 3, like the player's buttons. Down from the buttons opens the shelf playing or paused (on the
  cards, or the About tab when there are none); Up from the cards = the tabs. OK on About/Comments: the video springs
  (300 / 0.85 in, 500 / 1 out) from full screen into a `shapeExtraLarge` frame at x 48, as wide as the space left of
  the panel, centred 32 px above the middle, on `surface`; it keeps playing (a scale of the full-size video under a
  MultiEffect round mask: no per-frame resize of the mpv item). Under it (20 px) a 6 px progress line (accent on
  on_surface 16 %) and the play glyph + time in titleSmall. The panel: a third of the width, 24 px off the edges,
  `surface_container`, `shapeExtraExtraLarge`, level 3, sliding 64 px in; one list in a `shapeExtraLarge` viewport:
  headlineSmall title, the channel (44 px avatar, name, subscribers), the numbers in bodyLarge, the description card
  (surface_container_high, `shapeLarge`, five lines + "Show more"; open = whole, a long one scrolls 60 % of the
  viewport per Down before the focus moves), then "Comments" + count and the TvComment group (first five, Show more).
  The focused row is kept 96 px under the viewport's top. Back/Left (right click, a click on the video) closes;
  the controls come back on the seek bar once the video is 70 % grown back. The skip pill hides meanwhile.
- **End screen** (`TvYtEnd`, Y6 2026-11-14, user picks: hero next + row, queue → channel → Recommended, Autoplay
  switch in the sheet (on, kept), 10 s, no creator end-screen cards). The last video ending springs the video
  (300 / 0.85 in, 500 / 1 out) into a `shapeExtraLarge` frame 32 % wide, top right (y 120, right edge at the 64 px
  safe area), over a grab of the last frame blurred (blurMax 64, saturation −0.35, black 60 % scrim). Under the frame
  (24 px) the finished title (titleMedium emphasized white 85 %, 2 lines) and a tonal Replay pill. Left at x 64:
  headlineMedium emphasized white "Up next" + titleLarge white 75 % "in N" (SwapText); a 640×360 hero card
  (`shapeExtraLarge`, level 1 → 3 + 1.04 from its top-left while Play now is focused, length chip bottom right on black
  70 %, a 6 px accent line filling along its bottom with the countdown); headlineSmall emphasized title (2 lines),
  titleMedium white 75 % byline; 18 px, then Play now (filled; a 36 px wavy ring fills around its glyph) and Cancel
  (tonal; folds away, width + fade + 0.8 scale, once stopped). Along the bottom (80 px off the edge): titleLarge "More
  from …" / "Recommended" / "More to watch" and Up next's 304×171 cards, one in from the left. Tonal pills over this
  backdrop take the accent fill when focused (`TvPill.accentFocus`; the weight stays, so the width doesn't jump).
  The parts fade/rise in after the frame starts to shrink (column 32 px, strip 48 px later). Countdown stops on
  Cancel, Back, or the keys/pointer leaving the hero; Back again leaves the player. No cards: "That's the end" +
  "Replay it, or Back to leave", the keys on Replay.

- **Mode splash** (2026-11-13, Desktop ⇄ TV like SteamOS): in = a still of the desktop sinks to 0.92 on the default
  spring (stiffness 300) into black, corners 0 → `shapeExtraLarge`, dimming 45 %; the `surface` cover fades over it
  with a 320 px `primary_container` MorphShape (scale 0.5 → 1, −30° → 0) holding a 136 px `on_primary_container`
  glyph (`tv` / `desktop_windows`) and the displayLarge emphasized mode name 40 px under it; the shape steps through
  cookie9 → softBurst → sunny → cookie4 → pentagon every 700 ms only while the cover is up. It holds ≥ 900 ms and until
  Home has rows (≤ 2.4 s), then the home's normal open plays over it while the cover fades. Out = the home's exit
  under the rising cover, a 650 ms hold, then the cover shrinks to 0.94 as it fades onto the live desktop.
- **Volume HUD**: 72×320 full-round `surface_container_high` pill, right edge at the 64 px safe area, vertically
  centred, level-3 lift; `primary` fill 8 px inset with its own full-round ends (springs to the level), titleMedium
  emphasized number on top, 28 px volume glyph at the foot in `on_primary`; muted = `surface_container_highest` fill +
  `volume_off`. Slides in 24 px + fades, holds 1.6 s.
- **System UI (M2, 2026-11-13)**: top bar right side = search circle, clock, weather, a tonal **status pill**
  (`secondary_container`, Wi-Fi / Bluetooth / volume glyphs 24 px, 12 apart, 20 px pads; a changed glyph pops in
  from 0.6) and a round **power button** (56 px, `surface_container_high` 85 %); with the keys on them (Right past
  the last tab) they focus like cards (1.1, level 3, focus layer).
  **Power menu** = centre sheet over a 60 % `scrim`: `surface_container_high` card, `shapeExtraExtraLarge`, level 3,
  headlineMedium emphasized "Power", five 128 px tiles 24 apart (Desktop pentagon, Sleep cookie4, Lock cookie9 in
  primary; Restart sunny tertiary; Shut down boom error); a resting tile is a circle in the role's container, the
  focused one morphs circle → its shape (stiffness 420, ratio 0.7) into the role's full colour and grows 1.1, its
  label emphasized; the bodyLarge description under the row swaps (SwapText). Opens: scrim fades, card rises 24 px
  from 0.92 (380 / 0.8); closes faster (600 / 1).
  **Quick settings** = right side sheet (600 wide, 24 px from the edges, `surface_container`, `shapeExtraExtraLarge`,
  level 3) over a 40 % scrim, sliding in 48 px; headlineSmall emphasized title; one expressive list in groups
  (titleSmall emphasized `on_surface_variant` labels): rows 72 high on `surface_container_high`, 2 px gaps, corners
  4 inside / 16 at group ends, focused 16 all round + focus layer on `TvState.accentContainer` / `TvState.onAccentContainer`
  ([Antigravity (2026-11-15)]: replaced the stark white `inverse_surface` / `inverse_on_surface` focus from androidx.tv
  `ListItemDefaults` across `TvQuick`, `TvYtSheet`, `TvHelp`, and `TvMusicNow` so focused list items harmonize with each
  tab's M3E tonal palette; `TvQuick`'s focused volume row track uses `Qt.alpha(onAccentContainer, 0.22)` and fill uses
  `TvState.accent` for contrast); selected (current output, connected network or device) = `secondary_container` +
  check; switches on toggle rows; the volume row is a 24 px full-round track with a springing `primary` fill (or
  `TvState.accent` while focused). The list scrolls on a spring to keep the focused row centred.
  **Cheat sheet** (C1, 2026-11-15, `tv/Ui/TvHelp`; user picks: ? / F1 / OK held 0.8 s, opens on this screen, tab
  pills for the rest, right side sheet, keys + mouse): the quick settings' sheet at 880 wide (a playing video pauses
  under it). Tab pills 48 high (selected = the tab's accent, an 8 px accent dot on the screen the keys were on);
  rows as the quick settings' list but sized to their text: key caps 40 high (`surface_container_highest`,
  `shapeSmall`, titleSmall emphasized; "or" or "/" between choices) in a 232 px column, titleMedium text, the mouse's
  way as a `secondary_container` chip (mouse glyph + labelLarge) on the right. The group the keys were on has an
  accent label + "This screen" pill (`<role>_container`). A tab change slides the rows 48 px in from that side + fade.
  Hover only tints a row; the wheel / keys move the focus. A footer of caps says how to work the sheet.

### TV pointer (researched 2026-11-13)

Two exclusive input modes, as on LG webOS (Magic Remote) and Enact Spotlight; every screen must work with keys alone.
- **Enter pointer mode** only on a real move: Enact compares the pointer's coordinates, because scrolling content
  fires mouse-move events without a real move (our `pointerLive()` guard does the same). Steam Big Picture also
  wants a move "above a threshold" before it shows the cursor, so a nudged mouse doesn't steal the focus.
- **Leave it** on any arrow key, OK or Back (webOS: an arrow key switches to 5-way and the cursor is not drawn).
  Steam hides the cursor on gamepad input. The cursor shows only while the pointer drives.
- **Hand-off**: the next key starts from what the pointer last focused. If the pointer was over empty space, Enact
  focuses the nearest control from the pointer's position in the key's direction (`spotNextFromPoint`).
- **Lists don't scroll to a hovered item** in pointer mode (Enact Scroller fix; our `pointerMode` hold). To reach
  off-screen items: the wheel, or `hoverToScroll` edge zones (Sandstone/Limestone), or explicit page arrows.
- **System cursor timeout**: the webOS TV hides its arrow ~5 s after the remote rests. On Hyprland,
  `cursor:hide_on_key_press` and `cursor:inactive_timeout` can be changed at runtime with
  `hyprctl eval 'hl.config({ cursor = { ... } })'`; they go back to the config's values on reload.
- In QML, `HoverHandler { cursorShape: Qt.BlankCursor }` hides the cursor over an item. A hovered child's own
  `cursorShape` (e.g. PointingHandCursor) wins over the root's, so the children have to follow the mode too.

Built (2026-11-13): no Hyprland change, TV hides the cursor itself; 12 px threshold; right button = Back; row page
arrows = 56 px TvBarButton circles (`surface_container_high` 85 %, chevron) centred on the strip's safe edges, spring
in from 0.6 + fade (600 / 0.8) while the pointer is over a row with more that way; a click pages a screen less one.

**Mouse first in every new TV screen (user priority, 2026-11-14).** Each new TV page, sheet, menu or overlay must be
fully usable by mouse, not only by keys: a wheel notch = Up/Down (one step per 120 angle units, a touchpad's small
deltas add up; Shift or a sideways touchpad swipe = Left/Right where it makes sense), a click = focus + OK, right
click = Back, scrollable strips also drag. Route the wheel through the screen's own `key()` so wheel and keys share
one path. Built: stage rows (TvStage), quick settings, YouTube settings sheet, Up next strip, YouTube player zones
(TvPlayer, 180 ms gap so one spin can't run through every zone).

**Never scroll to follow the mouse (user ban, 2026-11-14).** Hover may move the focus, but a strip or list must not
scroll because a card under the pointer took the focus: the content slides under a resting hand and chases it. Every
scroll that follows `index` holds while the focus came from hover (snapshot the current scroll, bind the target to it)
and lets go only on a deliberate step (a key or wheel notch along that axis). Fixed in TvYtEnd's strip
(`_hoverHeld`, released by Left/Right); TvRow (`_anchored`) and TvGrid (`pointerMode` hold) already did this.
**Where the wheel moves the focus through a list, hover must not move it at all** (user, same day: "hover focus and
scroll focus shouldn't work at the same time", seen in TvYtPanel's comments: the focus sat on one comment, the pointer
on another). There hover gets only the M3 hover tint; a click focuses + acts. Done in TvYtPanel.

**TOP RULE: the layout never moves because of where the mouse is (user, 2026-11-15).** Hover may move the focus
and play the focus animation (scale 1.1, shape morph, lift, caption): those are fine. What hover must never do is
move or change the layout: no scroll, no row/shelf pin or fade, no hero fold, no hero text or backdrop swap, no
strip inserted or removed. Pattern: keep a separate *view* value (`viewRow`, `viewSpot`, a held art) that keys,
the wheel and clicks set, and that ignores hover (or holds while `TvState.pointerMode`). Audit 2026-11-15 fixed:
TvMangaPage room scroll + shelf fade (`viewRow`), TvAnimeDetails shelf fade + scroll (`viewSpot`), TvSection hero
item (held in pointer mode, so rows sections' hero/backdrop stay), TvStage search backdrop (`_searchArt`), TvQuick
and TvYtSheet list scroll (`hoverHeld`). Already held: TvRowsPage, TvAnimePage, TvHomePage art, TvGrid, TvRow,
TvYtEnd, TvDetails, TvYouTubePage strip.

Sources: webostv.developer.lge.com/develop/guides/magic-remote, …/guides/system-ui-visibility;
github.com/enactjs/enact packages/spotlight/src/{spotlight,pointer}.js; enactjs/sandstone CHANGELOG (hoverToScroll);
steamcommunity.com SteamClientBeta discussion 3546050190337199858; wiki.hypr.land/configuring/core/config-options;
doc.qt.io/qt-6/qml-qtquick-hoverhandler.html.

### TV settings: key rows (U2b, 2026-11-15)
- A secret is typed **inline**: OK / click opens the row (height spring, `editH` 88) into the shell's own `PasswordPill`
  (one shape per character; Show swaps to the text) with tonal Show / Paste pills and a filled Save pill. The page owns
  one hidden `TextInput` that takes the typing; the pill only draws. Enter saves, Esc / Back / right click cancel, Down
  goes to the pills (Left/Right between them, Up back to the field). Hover moves the pills' focus only when the keys
  are already on the pills, never out of the field.
- Each key row ends in a status pill (Not set / Saved / Checking / Works / Failed); good = `TvState.accent`, bad =
  `error`, else tonal. Delegates persist, so a change cross-fades (SwapText) and the width springs with the content
  pinned to the left pad (clipped). A failed test's reason replaces the row's second line, in plain words for a
  refused key.
- A page whose rows can outgrow the screen scrolls on keys and clicks only (`_reveal()`), never on hover.

### TV settings: folder rows (U2c, 2026-11-16)
- A list setting (games roots) is one row per entry inside the same connected group, then an "Add …" row with a
  `chevron_right`. OK / click on an entry opens it like a key row (same height spring) into a row of tonal pills
  (Browse, Make first, Remove as the error pill); the row's `expand_more` turns 180° with the spring. A pill that can't
  apply (Make first on the first entry) is `off` and skipped by Left/Right and hover. Up / Down / Back / a second click
  close the pills.
- Removing asks first through the shared TvConfirm dialog (`TvState.ask`), Cancel focused; the toast says what
  happened. A path setting reuses the add-game folder browser in a picking mode, never a text field.

### TV add game: step 2 (U4, 2026-11-16)
- Same page as the folder browser; the step slides in from the right (Back slides it out). The breadcrumb cross-fades
  into a step pill (connected group: Folder done with a check and clickable, Program tonal, Match dimmed), and
  "Add game" (filled) takes Use this folder's place. A loading indicator sits left of the pill while it looks/adds.
- Title row: a standalone row (shapeLarge, morphs to a pill on focus), "Title" label + titleLarge value, edit glyph.
  OK opens it in place into an unmasked PasswordPill + a Keep pill; Enter/Keep keeps, Esc/Back cancels, Up/Down keep
  and move, a click on another row keeps.
- Exes: one connected group (104 high); the exe's own icon at 56 px (else a tonal circle with the kind glyph), file
  name + subfolder, chips (Best match = tonal/accent, Windows/Linux = neutral), a radio that pops on choose. OK on an
  exe chooses it and moves the focus to Add game; the top exe is preselected.
- While adding, the rows dim to 0.6 and take no input.

### TV add game: step 3 Match (U5, 2026-11-16)
- Opens only when `match` gives no auto pick; slides in like step 2. Step pill: Folder + Program done (clickable),
  Match tonal. "Add game" adds with the chosen card ("Looking…" while the first match runs).
- Search row: same shape/behaviour as the Title row (search glyph, "Search" label + the query), OK opens the field +
  a Search pill; Enter searches again (the title stays).
- One row of 2:3 `cover` TvCards (200×300, TV focus 1.1, others dimmed) starting under the label "Which game is
  this?" (SwapText: "Searching…" / "Nothing found for …"), running off the right edge, scrolling on keys/clicks only.
  Under each: a radio + titleMedium title (2 lines), then a source chip (VNDB / IGDB / Touhou; accentContainer when
  focused) + the year. Last card = No match (glyph `label_off`, "Keep “title”"). First card preselected; OK chooses
  and moves to Add game.
- Loading: the M3E LoadingIndicator in the cards' place; the cards then come in from the right, each a little later.
- No IGDB key: a bodyLarge note at the label's right ("No IGDB key: VNDB and Touhou only").

### TV Games tab (U6, 2026-11-16)
User picks: banner hero + one shelf; card OK = details page; hero art cross-fades, logo springs in. `tv/Ui/TvGamesPage`,
own navigator. The backdrop is the shown game's hero art (cover-only = the narrow-art look, none = blurred
wallpaper). Hero column at x 64, 46 % wide, bottom 48 px over the shelf label (pinY): titleMedium emphasized accent
kicker ("Last played 2 weeks ago" / "Not played yet"), the logo (≤ 640×180, left/bottom aligned; no logo =
displayMedium emphasized title, Zen Maru when Japanese), titleMedium `on_surface_variant` "9.4 h played · Windows ·
genres", then Play (filled; "Back to game" while it runs) + Details (tonal) pills. The hero follows the shelf focus on
keys, wheel and clicks only (hover just focuses). A game change: kicker and info SwapText; the logo block fades out
90 ms, swaps, and rises 16 px on a spring (380 / 0.8) while fading in. Shelf "Your games" at pinY: TvRow `cover`
(200×300 2:3), newest played first, an Add game card (plain placeholder + `add` glyph) at the end; a game with only a
128 px icon shows it 96 px in the middle of the card (`item.centerIcon`), never blown up. Up from the shelf = the
pills, Down back. The shelf slides in 240 px from the right (380 / 0.85, 160 ms after the hero) on entering the tab.

### TV Search: Separated YouTube, Spotify & Library Scopes (2026-11-22)
- `TvSearch.qml` adds a 52 px connected pill dock directly below the search field (`YouTube` · `Spotify` · `Library`) with a gliding `SelectionFill` (`TvState.accentContainer`), focus spring scale, level-3 `Elevation`, and `StateLayer`. `Tab` / `Shift+Tab` in the input or clicking/OK on a pill switches scope; hover only focuses.
- Contextual entry: `TvMusicPage` adds a tonal `Search` pill (`openSearch("", "spotify")`), `TvYouTubePage` opens `"youtube"`, and `/` works on any TV tab (inferring `"spotify"` on Music, `"youtube"` elsewhere).
- Separate persisted recents (`tv-yt-searches.json` vs `tv-spotify-searches.json`), scope-specific `searchBusy` spinner and `SwapText` status, and tailored results layouts: `YouTube` & `Library` use the 4-column 16:9 `TvGrid`; `Spotify` cross-fades to a spring-scrolled structured layout (circular `TvCard` Artists morphing to `cookie9` on focus, 2-column expressive Song rows that play on OK/click, and square `TvCard` Albums).

### TV Airing & Live Guide (2026-11-22)
- `TvGuidePage.qml` uses a gliding `SelectionFill` 7-day pill dock, a connected `All · My Shows` filter dock (also `SelectionFill`), and a keyboard-focusable `Refresh` pill (`zone === "days"`).
- **Pointer-vs-view decoupling**: hovering a card only moves the visual focus; `viewIndex` / `viewShow` (the blurred banner/poster backdrop and right-hand Spotlight Pane) update only on keys, wheel, day/filter change, or click.
- **Live Now on YouTube shelf**: smooth `SpringValue` height collapse/expand (`liveH`), horizontal `SpringValue` scroll across all live/upcoming streams (pointer-mode edge arrows), breathing LIVE dot gated on `visible && active`, and per-card focus spring (`1.05`, `shapeLarge` → `shapeExtraLarge`, level-3 `Elevation`).
- **Schedule Grid & Spotlight Pane**: `SpringValue`-scrolled 2-column grid with staggered day/filter entrance (`gridIn`), airing-soon tertiary accent pills, and `In library` / `Planning` badges; right-hand Spotlight Pane pairs an optional banner wash, level-3 poster, spinning `cookie9` AniList score `ShapeBadge`, `SwapText` title/studio/air-time, genre `InfoPill`s (≤ 3), 3-line synopsis, and keyboard-focusable **Open in Library** (`TvAnimeDetails` via `TvAnime.byAlId`) / **Open on AniList** pills.
