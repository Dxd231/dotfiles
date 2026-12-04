--██╗  ██╗███████╗██╗   ██╗██████╗ ██╗███╗   ██╗██████╗ ███████╗#
--██║ ██╔╝██╔════╝╚██╗ ██╔╝██╔══██╗██║████╗  ██║██╔══██╗██╔════╝#
--█████╔╝ █████╗   ╚████╔╝ ██████╔╝██║██╔██╗ ██║██║  ██║███████╗#
--██╔═██╗ ██╔══╝    ╚██╔╝  ██╔══██╗██║██║╚██╗██║██║  ██║╚════██║#
--██║  ██╗███████╗   ██║   ██████╔╝██║██║ ╚████║██████╔╝███████║#
--╚═╝  ╚═╝╚══════╝   ╚═╝   ╚═════╝ ╚═╝╚═╝  ╚═══╝╚═════╝ ╚══════╝#

-- ==================
-- KEYBINDINGS
-- ==================
-- Every bind carries a description "<Tab>: <Action>". The Quickshell cheat sheet (SUPER + /) reads the live
-- bind list and files each bind under the tab named before the colon; binds without one land in "Other".
-- hyprctl cannot name a code:NN key, so those descriptions end with "|<label>" (the key as it should be shown).
-- Sections follow the cheat sheet's tab order: Apps, Windows, Layout, Workspaces, Capture, System.
local mod = "SUPER"

-- A call into the running Quickshell instance
local function qs(call)
	return hl.dsp.exec_cmd("qs ipc call " .. call)
end

-- =============================================================================
-- Apps
-- =============================================================================

hl.bind(mod .. " + T", hl.dsp.exec_cmd("kitty"), { description = "Apps: Terminal" })
hl.bind(mod .. " + space", qs("launcher toggle"), { description = "Apps: App launcher" })
hl.bind(mod .. " + period", qs("launcher emoji"), { description = "Apps: Emoji search (launcher)" })
-- The launcher's other prefix modes, each opened straight from its own key
for _, m in ipairs({
	{ "X", "run", "Run a command" },
	{ "W", "web", "Web search" },
	{ "F", "files", "File search" },
	{ "E", "calc", "Calculator" },
	{ "A", "windows", "Window search" },
}) do
	hl.bind(mod .. " + CTRL + " .. m[1], qs("launcher mode " .. m[2]), { description = "Apps: " .. m[3] .. " (launcher)" })
end
hl.bind(
	mod .. " + E",
	hl.dsp.exec_cmd("~/.config/quickshell/files/run.sh --new-window"),
	{ description = "Apps: File manager (Material Finder, a new window each press)" }
)
-- TV: the 10-foot mode, its own Quickshell instance (tv/run.sh switches modes; TV's own keys: the "tv" submap at
-- the end of this file)
hl.bind(mod .. " + SHIFT + T", hl.dsp.exec_cmd("~/.config/quickshell/tv/run.sh toggle"), { description = "Apps: Switch to TV mode" })
for _, key in ipairs({ mod .. " + Escape", "XF86HomePage" }) do
	hl.bind(key, hl.dsp.exec_cmd("~/.config/quickshell/tv/run.sh home"), { description = "Apps: TV mode, Home" })
end
-- Claude's desk tools (~/.claude/tools/desk): panic switch, blocks/unblocks every mouse and key call; no shell needed
hl.bind(mod .. " + SHIFT + Escape", hl.dsp.exec_cmd("~/.claude/tools/desk/block.sh toggle"), { description = "Claude: block/unblock desk control" })
hl.bind(mod .. " + C", qs("controlcenter toggle"), { description = "Apps: Quick settings" })
hl.bind(mod .. " + SHIFT + C", qs("notifications toggle"), { description = "Apps: Notifications" })
hl.bind(mod .. " + ALT + C", hl.dsp.exec_cmd("~/.config/quickshell/chat/run.sh toggle"), { description = "Apps: Character chat" })
hl.bind(mod .. " + V", qs("clipboard toggle"), { description = "Apps: Clipboard history" })
hl.bind(mod .. " + W", qs("wallpaper toggle"), { description = "Apps: Wallpaper picker" })
hl.bind(mod .. " + M", qs("manga toggle"), { description = "Apps: Manga reader" })
hl.bind(mod .. " + B", qs("blackboard toggle"), { description = "Apps: Blackboard" })
hl.bind(mod .. " + S", qs("spotify toggle"), { description = "Apps: Spotify player" })
hl.bind(mod .. " + N", qs("ankireview toggle"), { description = "Apps: Anki review" })
hl.bind(mod .. " + SHIFT + N", qs("ankireview browse"), { description = "Apps: Anki card browser" })
hl.bind(
	mod .. " + K",
	qs("clock toggleLayer"),
	{ description = "Apps: Desktop clock (brings it back, then peeks at the widgets)" }
)
hl.bind(mod .. " + ALT + K", qs("clock cycleFace"), { description = "Apps: Desktop clock face" })
hl.bind(mod .. " + ALT + W", qs("widgets toggleAll"), { description = "Apps: Desktop widgets show/hide all" })
hl.bind(mod .. " + ALT + L", qs("widgets peek"), { description = "Apps: Desktop widgets peek over windows" })
hl.bind(mod .. " + ALT + N", qs("widgets next word"), { description = "Apps: Desktop widgets next word" })
hl.bind(mod .. " + ALT + Q", qs("widgets next quote"), { description = "Apps: Desktop widgets next quote" })
hl.bind(mod .. " + G", hl.dsp.exec_cmd("pkill hyprpicker || hyprpicker -a -l"), { description = "Apps: Colour picker" })
hl.bind(mod .. " + SHIFT + R", hl.dsp.exec_cmd("~/appkill.sh"), { description = "Apps: Kill an app" })
hl.bind("XF86Calculator", qs("launcher mode calc"), { description = "Apps: Calculator (launcher)" })

-- =============================================================================
-- Windows
-- =============================================================================

hl.bind(mod .. " + Delete", hl.dsp.window.close(), { description = "Windows: Close window" })
hl.bind(
	mod .. " + SHIFT + F",
	hl.dsp.window.fullscreen({ mode = "fullscreen" }),
	{ description = "Windows: Fullscreen" }
)
hl.bind(mod .. " + P", hl.dsp.window.pin(), { description = "Windows: Pin window" })
hl.bind(
	mod .. " + SHIFT + D",
	hl.dsp.exec_cmd("qs ipc call desktop toggle"),
	{ description = "Windows: Toggle this workspace's tiling / desktop mode" }
)
hl.bind(mod .. " + SHIFT + M", qs("desktop minimize"), { description = "Windows: Minimize to the dock" })
hl.bind(mod .. " + CTRL + M", qs("desktop restore"), { description = "Windows: Restore last minimized" })
hl.bind(
	mod .. " + O",
	hl.dsp.window.set_prop({ prop = "opaque", value = "toggle" }),
	{ description = "Windows: Toggle opacity" }
)
hl.bind(mod .. " + U", hl.dsp.focus({ window = "floating" }), { description = "Windows: Focus a floating window" })
-- macOS-style window keys (the shell's Desktop service; both tiling and desktop mode)
hl.bind(mod .. " + ALT + H", qs("desktop hide"), { description = "Windows: Hide the app" })
hl.bind(mod .. " + ALT + SHIFT + H", qs("desktop hideOthers"), { description = "Windows: Hide the other apps here" })
hl.bind(mod .. " + D", qs("desktop showDesktop"), { description = "Windows: Show desktop" })
for _, tile in ipairs({
	{ "left", "left", "Tile left half (again: quarter)" },
	{ "right", "right", "Tile right half (again: quarter)" },
	{ "up", "up", "Tile top half (again: fill)" },
	{ "down", "down", "Tile bottom half" },
	{ "C", "center", "Centre window" },
	{ "R", "restore", "Restore size from before tiling" },
}) do
	hl.bind(mod .. " + CTRL + " .. tile[1], qs("desktop tile " .. tile[2]), { description = "Windows: " .. tile[3] })
end

-- App switcher, like Cmd+Tab: SUPER+Tab opens it and steps, letting go of SUPER switches. Hyprland keeps the
-- keys in the "switcher" submap, so a quick tap can't leave it open. Each call carries the session id and the
-- running step count, because the shell gets every call as its own process and they may arrive out of order.
-- The outer binds stay live inside the submap (submap_universal): a submap can't rebind its own entry keys.
local switcher = { id = "", steps = 0 }
local function switcher_call(fn, extra)
	hl.dispatch(qs("switcher " .. fn .. " " .. switcher.id .. " " .. switcher.steps .. (extra or "")))
end
local function switcher_step(delta)
	return function()
		-- TV mode has no windows to switch between (its keys live in the "tv" submap, below)
		if hl.get_current_submap() == "tv" then
			return
		end
		if hl.get_current_submap() ~= "switcher" then
			switcher.id = tostring(os.time()) .. tostring(math.random(100, 999))
			switcher.steps = 0
			hl.dispatch(hl.dsp.submap("switcher"))
		end
		switcher.steps = switcher.steps + delta
		switcher_call("step")
	end
end
local function switcher_end(fn)
	return function()
		if hl.get_current_submap() ~= "switcher" then
			return
		end
		switcher_call(fn)
		hl.dispatch(hl.dsp.submap("reset"))
	end
end
hl.bind(
	mod .. " + Tab",
	switcher_step(1),
	{ submap_universal = true, description = "Windows: App switcher (let go of SUPER to switch)" }
)
hl.bind(
	mod .. " + SHIFT + Tab",
	switcher_step(-1),
	{ submap_universal = true, description = "Windows: App switcher, backwards" }
)
hl.bind(mod .. " + ALT + grave", qs("switcher cycleApp"), { description = "Windows: Next window of this app" })
-- Mission Control: the current workspace's windows spread into a grid, workspaces in a strip on top
hl.bind(mod .. " + grave", qs("mission toggle"), { description = "Windows: Mission Control" })
-- App Exposé: the focused app's windows from every workspace
hl.bind(mod .. " + SHIFT + grave", qs("mission focusedApp"), { description = "Windows: All windows of this app" })
hl.define_submap("switcher", function()
	for _, key in ipairs({ "SUPER + Super_L", "SUPER + Super_R" }) do
		hl.bind(key, switcher_end("commit"), { release = true, transparent = true })
	end
	hl.bind(mod .. " + escape", switcher_end("cancel"))
	hl.bind("escape", switcher_end("cancel"))
	hl.bind(mod .. " + right", switcher_step(1))
	hl.bind(mod .. " + left", switcher_step(-1))
	hl.bind(mod .. " + Q", function()
		switcher_call("act", " quit")
	end)
	hl.bind(mod .. " + H", function()
		switcher_call("act", " hide")
	end)
	-- the selected app's windows from every workspace, in Mission Control (like Cmd+Tab then ↓)
	hl.bind(mod .. " + down", function()
		switcher_call("act", " windows")
		hl.dispatch(hl.dsp.submap("reset"))
	end)
end)

-- Move: arrows and vim keys
for _, keys in ipairs({
	{ "left", "H", "left" },
	{ "down", "J", "down" },
	{ "up", "K", "up" },
	{ "right", "L", "right" },
}) do
	local move = hl.dsp.window.move({ direction = keys[3] })
	local description = { description = "Windows: Move window " .. keys[3] }
	hl.bind(mod .. " + SHIFT + " .. keys[1], move, description)
	hl.bind(mod .. " + SHIFT + " .. keys[2], move, description)
end

-- Mouse drag
-- The drag dispatcher asks Hyprland to call this same bind again when the button is let go, so the function runs
-- once on press and once on release; the shell hears both for edge snapping (a plain release bind never fires here).
local dragging = false
hl.bind(mod .. " + mouse:272", function()
	dragging = not dragging
	hl.dispatch(hl.dsp.window.drag())
	hl.dispatch(qs("desktop " .. (dragging and "dragStart" or "dragEnd")))
end, { mouse = true, description = "Windows: Move window (drag)" })
hl.bind(mod .. " + mouse:273", hl.dsp.window.resize(), { description = "Windows: Resize window (drag)" })

-- Height (code:20 = [-_], code:21 = [=+])
hl.bind(
	mod .. " + ALT + code:20",
	hl.dsp.window.resize({ x = 0, y = -50, relative = true }),
	{ repeating = true, description = "Windows: Shorter window|−" }
)
hl.bind(
	mod .. " + ALT + code:21",
	hl.dsp.window.resize({ x = 0, y = 50, relative = true }),
	{ repeating = true, description = "Windows: Taller window|=" }
)

-- =============================================================================
-- Layout (scrolling)
-- =============================================================================

-- In desktop mode (the shell sets qs_desktop through hyprctl eval) there are no columns, so the same key fills
-- the screen above the dock instead, like a macOS zoom; SUPER + SHIFT + F stays true fullscreen.
local col_wide = true
hl.bind(mod .. " + F", function()
	if qs_desktop then
		hl.dispatch(qs("desktop fill"))
		return
	end
	hl.dispatch(hl.dsp.layout(col_wide and "colresize 0.6" or "colresize 1.0"))
	col_wide = not col_wide
end, { description = "Layout: Toggle column width (desktop mode: fill above the dock)" })
hl.bind(mod .. " + R", hl.dsp.layout("promote"), { description = "Layout: Promote window" })

hl.bind(mod .. " + left", hl.dsp.layout("move -col"), { description = "Layout: Previous column" })
hl.bind(mod .. " + right", hl.dsp.layout("move +col"), { description = "Layout: Next column" })
hl.bind(mod .. " + SHIFT + comma", hl.dsp.layout("move -col"), { description = "Layout: Previous column" })
hl.bind(mod .. " + SHIFT + period", hl.dsp.layout("move +col"), { description = "Layout: Next column" })
hl.bind(mod .. " + SHIFT + mouse_up", hl.dsp.layout("move -col"), { description = "Layout: Previous column" })
hl.bind(mod .. " + SHIFT + mouse_down", hl.dsp.layout("move +col"), { description = "Layout: Next column" })
hl.bind(mod .. " + up", hl.dsp.focus({ direction = "up" }), { description = "Layout: Focus window above" })
hl.bind(mod .. " + down", hl.dsp.focus({ direction = "down" }), { description = "Layout: Focus window below" })
hl.bind(mod .. " + ALT + left", hl.dsp.layout("cycleprev"), { description = "Layout: Cycle windows backward" })
hl.bind(mod .. " + ALT + right", hl.dsp.layout("cyclenext"), { description = "Layout: Cycle windows forward" })
hl.bind(mod .. " + Home", hl.dsp.focus({ window = "first" }), { description = "Layout: Jump to first window" })
hl.bind(mod .. " + End", hl.dsp.focus({ window = "last" }), { description = "Layout: Jump to last window" })

hl.bind(mod .. " + SHIFT + code:20", hl.dsp.layout("colresize -0.1"), { description = "Layout: Narrower column|−" })
hl.bind(mod .. " + SHIFT + code:21", hl.dsp.layout("colresize +0.1"), { description = "Layout: Wider column|=" })

-- =============================================================================
-- Workspaces
-- =============================================================================

local WORKSPACES = 10

-- Focus (or send the window to) the workspace `delta` away, staying within 1..WORKSPACES.
-- Does nothing on a special workspace (negative id).
local function step_workspace(delta, send)
	return function()
		local ws = hl.get_active_workspace()
		if ws == nil or ws.id < 1 then
			return
		end
		local target = ws.id + delta
		if target < 1 or target > WORKSPACES then
			return
		end
		if send then
			hl.dispatch(hl.dsp.window.move({ workspace = target }))
		else
			hl.dispatch(hl.dsp.focus({ workspace = target }))
		end
	end
end

for i = 1, WORKSPACES do
	local key = (i == 10) and "0" or tostring(i)
	hl.bind(mod .. " + " .. key, hl.dsp.focus({ workspace = i }), { description = "Workspaces: Go to workspace" })
	hl.bind(
		mod .. " + SHIFT + " .. key,
		hl.dsp.window.move({ workspace = i, follow = false }),
		{ description = "Workspaces: Send window to workspace" }
	)
end

hl.bind(mod .. " + Page_Up", step_workspace(-1), { description = "Workspaces: Previous workspace" })
hl.bind(mod .. " + Page_Down", step_workspace(1), { description = "Workspaces: Next workspace" })
hl.bind(mod .. " + mouse_up", step_workspace(-1), { description = "Workspaces: Previous workspace" })
hl.bind(mod .. " + mouse_down", step_workspace(1), { description = "Workspaces: Next workspace" })
hl.bind(
	mod .. " + SHIFT + Page_Up",
	step_workspace(-1, true),
	{ description = "Workspaces: Send window to previous workspace" }
)
hl.bind(
	mod .. " + SHIFT + Page_Down",
	step_workspace(1, true),
	{ description = "Workspaces: Send window to next workspace" }
)

-- Scratchpads: SUPER+key toggles, SUPER+SHIFT+key sends the window there
-- for _, pad in ipairs({
-- 	{ "N", "note", "Notes" },
-- }) do
-- 	local key, name, label = pad[1], pad[2], pad[3]
-- 	hl.bind(
-- 		mod .. " + " .. key,
-- 		hl.dsp.workspace.toggle_special(name),
-- 		{ description = "Workspaces: " .. label .. " scratchpad" }
-- 	)
-- 	hl.bind(
-- 		mod .. " + SHIFT + " .. key,
-- 		hl.dsp.window.move({ workspace = "special:" .. name, follow = false }),
-- 		{ description = "Workspaces: Send window to " .. label:lower() .. " scratchpad" }
-- 	)
-- end

-- =============================================================================
-- Capture
-- =============================================================================

-- Handled by the Quickshell shell (qs ipc call capture ...): window and workspace aware.
-- Print / the macro key opens the picker (photo or video; region, window, workspace or screen)
local function capture(fn, description)
	return qs("capture " .. fn), { description = "Capture: " .. description }
end
for _, key in ipairs({ "Print", "XF86Launch1" }) do
	hl.bind(key, capture("open", "Capture picker"))
	hl.bind("CTRL + " .. key, capture("region", "Screenshot a region"))
	hl.bind("ALT + " .. key, capture("window", "Screenshot the focused window")) -- the focused window, straight away
end
hl.bind("SHIFT + Print", capture("screen", "Screenshot the whole screen")) -- the whole screen, straight away
hl.bind("CTRL + SHIFT + Print", capture("workspace", "Screenshot the workspace")) -- every window of this workspace, scrolled-off ones included
-- Screen recording: SUPER+Print starts the picker in video mode, and stops a running recording
hl.bind(mod .. " + Print", capture("record", "Record (start / stop)"))
hl.bind(mod .. " + SHIFT + Print", capture("pause", "Pause recording"))
hl.bind(mod .. " + ALT + R", capture("stop", "Stop recording"))
hl.bind(mod .. " + CTRL + Print", capture("recordScreen", "Record the whole screen"))
-- Replay buffer: SUPER+ALT+Print turns it on and off, SUPER+ALT+SHIFT+Print saves the last moments as a clip
hl.bind(mod .. " + ALT + Print", capture("replay", "Replay buffer on / off"))
hl.bind(mod .. " + ALT + SHIFT + Print", capture("saveReplay", "Save the replay buffer"))

hl.bind(mod .. " + A", qs("ocr snip"), { description = "Capture: OCR snip" })
hl.bind(mod .. " + SHIFT + A", qs("annotate toggleLive"), { description = "Capture: Live screen annotate" })
hl.bind(mod .. " + CTRL + A", qs("annotate clickThrough"), { description = "Capture: Annotate click-through" })
hl.bind(mod .. " + SHIFT + X", hl.dsp.exec_cmd("wl-freeze -a"), { description = "Capture: Freeze the screen" })
hl.bind(
	mod .. " + ALT + S",
	hl.dsp.exec_cmd("~/.local/bin/save-clipboard-image-now"),
	{ description = "Capture: Save clipboard image" }
)

-- =============================================================================
-- System
-- =============================================================================

hl.bind("CTRL + ALT + Delete", qs("powermenu toggle"), { description = "System: Power menu" })
hl.bind("XF86PowerOff", qs("powermenu toggle"), { description = "System: Power menu" })

-- Audio and media (locked: they work on the lock screen too)
hl.bind(
	"XF86AudioRaiseVolume",
	qs("osd volumeUp"),
	{ locked = true, repeating = true, description = "System: Volume up" }
)
hl.bind(
	"XF86AudioLowerVolume",
	qs("osd volumeDown"),
	{ locked = true, repeating = true, description = "System: Volume down" }
)
hl.bind("XF86AudioMute", qs("osd mute"), { locked = true, description = "System: Mute" })
-- the shell's `media` target reaches its own players too (YT Music, Soloist); playerctl if it's down
for _, media in ipairs({
	{ "XF86AudioPlay", "play-pause", "Play / pause", "playPause" },
	{ "XF86AudioPause", "play-pause", "Play / pause", "playPause" },
	{ "XF86AudioStop", "play-pause", "Play / pause", "playPause" },
	{ "XF86AudioNext", "next", "Next track", "next" },
	{ "XF86AudioPrev", "previous", "Previous track", "previous" },
}) do
	hl.bind(
		media[1],
		hl.dsp.exec_cmd("qs ipc call media " .. media[4] .. " || playerctl " .. media[2]),
		{ locked = true, description = "System: " .. media[3] }
	)
end

-- Screen zoom
local MAX_ZOOM = 3
local MIN_ZOOM = 1
local ZOOM_TOGGLE_FACTOR = 1.5

---@param offset number|nil  nil toggles between MIN_ZOOM and ZOOM_TOGGLE_FACTOR
local function zoom(offset)
	local current = hl.get_config("cursor.zoom_factor")
	if offset ~= nil then
		current = current + offset
	elseif current ~= MIN_ZOOM then
		current = MIN_ZOOM
	else
		current = ZOOM_TOGGLE_FACTOR
	end
	current = math.max(MIN_ZOOM, math.min(MAX_ZOOM, current))
	hl.config({ cursor = { zoom_factor = current } })
end

hl.bind(mod .. " + Z", function()
	zoom()
end, { description = "System: Toggle screen zoom" })
hl.bind(mod .. " + code:21", function()
	zoom(0.5)
end, { repeating = true, description = "System: Zoom in|=" })
hl.bind(mod .. " + minus", function()
	zoom(-0.5)
end, { repeating = true, description = "System: Zoom out" })

-- Colour
hl.bind(
	mod .. " + SHIFT + F11",
	hl.dsp.exec_cmd("killall hyprsunset || hyprsunset"),
	{ description = "System: Toggle night light" }
)
hl.bind(
	mod .. " + SHIFT + F12",
	qs("controlcenter toggleGrayscale"),
	{ description = "System: Cycle grayscale / low colour" }
)

local gamma_level = 100

local function gamma(change)
	return function()
		gamma_level = math.max(0, math.min(100, gamma_level + change))
		hl.dispatch(hl.dsp.exec_cmd("hyprctl hyprsunset gamma " .. gamma_level))
		hl.dispatch(
			hl.dsp.exec_cmd(
				string.format(
					'notify-send -t 1000 -h int:value:%d "Gamma" "Current Gamma: %d%%"',
					gamma_level,
					gamma_level
				)
			)
		)
	end
end

hl.bind(mod .. " + F11", gamma(5), { description = "System: Gamma up" })
hl.bind(mod .. " + F10", gamma(-5), { description = "System: Gamma down" })

-- =============================================================================
-- Cheat sheet (Quickshell): lists every bind above by its description
-- =============================================================================

hl.bind(mod .. " + slash", qs("keybinds toggle"), { description = "Apps: Shortcut cheat sheet" })

-- =============================================================================
-- TV mode
-- =============================================================================
-- While TV mode is on (tv/run.sh, TvState) Hyprland sits in this submap, so only TV's keys work and nothing of the
-- desktop (launcher, switcher, Mission Control, window moves) can open over it, like SteamOS's Game mode. TV enters
-- and leaves it itself; when the TV process ends (even a crash) run.sh resets it, and SUPER+SHIFT+T with no TV
-- running resets it too.
local function tv(call)
	return hl.dsp.exec_cmd("~/.config/quickshell/tv/run.sh " .. call)
end
local function tv_ipc(call)
	return hl.dsp.exec_cmd("qs ipc -p ~/.config/quickshell/tv/shell.qml call tv " .. call)
end
hl.define_submap("tv", function()
	hl.bind(mod .. " + SHIFT + T", tv("desktop"), { description = "TV: Switch to Desktop" })
	for _, key in ipairs({ mod .. " + Escape", "XF86HomePage" }) do
		hl.bind(key, tv("home"), { description = "TV: Home" })
	end
	-- the panic switch for Claude's desk tools stays everywhere
	hl.bind(mod .. " + SHIFT + Escape", hl.dsp.exec_cmd("~/.claude/tools/desk/block.sh toggle"), { description = "TV: Block/unblock desk control" })
	-- TV's own power menu (Desktop, Sleep, Lock, Restart, Shut down; tv/Ui/TvPower)
	for _, key in ipairs({ "CTRL + ALT + Delete", "XF86PowerOff" }) do
		hl.bind(key, tv_ipc("power"), { description = "TV: Power menu" })
	end
	hl.bind("XF86AudioRaiseVolume", tv_ipc("volume up"), { locked = true, repeating = true, description = "TV: Volume up" })
	hl.bind("XF86AudioLowerVolume", tv_ipc("volume down"), { locked = true, repeating = true, description = "TV: Volume down" })
	hl.bind("XF86AudioMute", tv_ipc("volume mute"), { locked = true, description = "TV: Mute" })
	for _, media in ipairs({
		{ "XF86AudioPlay", "play-pause" },
		{ "XF86AudioPause", "play-pause" },
		{ "XF86AudioStop", "play-pause" },
		{ "XF86AudioNext", "next" },
		{ "XF86AudioPrev", "previous" },
	}) do
		-- TV decides: Spotify (its Soloist isn't MPRIS), the video in the corner, or playerctl for a full-screen video
		hl.bind(media[1], tv_ipc("media " .. media[2]), { locked = true, description = "TV: Media" })
	end
	-- a screenshot of the whole screen, straight away (the capture picker is desktop UI)
	for _, key in ipairs({ "Print", "XF86Launch1" }) do
		hl.bind(key, qs("capture screen"), { description = "TV: Screenshot" })
	end
end)
