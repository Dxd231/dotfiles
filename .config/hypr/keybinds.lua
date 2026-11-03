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
hl.bind(mod .. " + period", qs("emojipicker toggle"), { description = "Apps: Emoji picker" })
hl.bind(
	mod .. " + E",
	hl.dsp.exec_cmd(
		'kitty sh -c \'tmp="$(mktemp -t yazi-cwd.XXXXXX)"; yazi --cwd-file="$tmp"; if cwd="$(cat -- "$tmp")" && [ -n "$cwd" ]; then cd -- "$cwd"; fi; rm -f -- "$tmp"; exec zsh\''
	),
	{ description = "Apps: File manager (yazi)" }
)
hl.bind(mod .. " + C", qs("controlcenter toggle"), { description = "Apps: Control center" })
hl.bind(mod .. " + SHIFT + C", qs("notifications toggle"), { description = "Apps: Notifications" })
hl.bind(mod .. " + V", qs("clipboard toggle"), { description = "Apps: Clipboard history" })
hl.bind(mod .. " + W", qs("wallpaper toggle"), { description = "Apps: Wallpaper picker" })
hl.bind(mod .. " + M", qs("manga toggle"), { description = "Apps: Manga reader" })
hl.bind(mod .. " + B", qs("blackboard toggle"), { description = "Apps: Blackboard" })
hl.bind(mod .. " + K", qs("clock toggle"), { description = "Apps: Desktop clock" })
hl.bind(mod .. " + ALT + K", qs("clock cycleFace"), { description = "Apps: Desktop clock face" })
hl.bind(mod .. " + H", qs("clawd toggleHide"), { description = "Apps: Toggle Clawd" })
hl.bind(mod .. " + G", hl.dsp.exec_cmd("pkill hyprpicker || hyprpicker -a -l"), { description = "Apps: Colour picker" })
hl.bind(mod .. " + SHIFT + R", hl.dsp.exec_cmd("~/appkill.sh"), { description = "Apps: Kill an app" })
hl.bind("XF86Calculator", hl.dsp.exec_cmd("gnome-calculator"), { description = "Apps: Calculator" })

-- =============================================================================
-- Windows
-- =============================================================================

hl.bind(mod .. " + Delete", hl.dsp.window.close(), { description = "Windows: Close window" })
hl.bind(mod .. " + SHIFT + F", hl.dsp.window.fullscreen({ mode = "fullscreen" }), { description = "Windows: Fullscreen" })
hl.bind(mod .. " + SHIFT + T", hl.dsp.window.float({ action = "toggle" }), { description = "Windows: Toggle floating" })
hl.bind(mod .. " + P", hl.dsp.window.pin(), { description = "Windows: Pin window" })
hl.bind(
	mod .. " + O",
	hl.dsp.window.set_prop({ prop = "opaque", value = "toggle" }),
	{ description = "Windows: Toggle opacity" }
)
hl.bind(mod .. " + U", hl.dsp.focus({ window = "floating" }), { description = "Windows: Focus a floating window" })
hl.bind(mod .. " + Tab", hl.dsp.window.cycle_next({ next = true }), { description = "Windows: Cycle windows in workspace" })
hl.bind(
	mod .. " + SHIFT + Tab",
	hl.dsp.window.cycle_next({ next = false }),
	{ description = "Windows: Cycle windows in workspace (reverse)" }
)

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
hl.bind(mod .. " + mouse:272", hl.dsp.window.drag(), { description = "Windows: Move window (drag)" })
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

local col_wide = true
hl.bind(mod .. " + F", function()
	hl.dispatch(hl.dsp.layout(col_wide and "colresize 0.6" or "colresize 1.0"))
	col_wide = not col_wide
end, { description = "Layout: Toggle column width" })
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
for _, pad in ipairs({
	{ "S", "music", "Music" },
	{ "D", "texthooker", "Texthooker" },
	{ "N", "note", "Notes" },
}) do
	local key, name, label = pad[1], pad[2], pad[3]
	hl.bind(
		mod .. " + " .. key,
		hl.dsp.workspace.toggle_special(name),
		{ description = "Workspaces: " .. label .. " scratchpad" }
	)
	hl.bind(
		mod .. " + SHIFT + " .. key,
		hl.dsp.window.move({ workspace = "special:" .. name, follow = false }),
		{ description = "Workspaces: Send window to " .. label:lower() .. " scratchpad" }
	)
end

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
hl.bind(mod .. " + CTRL + Print", capture("recordScreen", "Record the whole screen"))
-- Replay buffer: SUPER+ALT+Print turns it on and off, SUPER+ALT+SHIFT+Print saves the last moments as a clip
hl.bind(mod .. " + ALT + Print", capture("replay", "Replay buffer on / off"))
hl.bind(mod .. " + ALT + SHIFT + Print", capture("saveReplay", "Save the replay buffer"))

hl.bind(mod .. " + A", qs("ocr snip"), { description = "Capture: OCR snip" })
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
for _, media in ipairs({
	{ "XF86AudioPlay", "play-pause", "Play / pause" },
	{ "XF86AudioPause", "play-pause", "Play / pause" },
	{ "XF86AudioStop", "play-pause", "Play / pause" },
	{ "XF86AudioNext", "next", "Next track" },
	{ "XF86AudioPrev", "previous", "Previous track" },
}) do
	hl.bind(media[1], hl.dsp.exec_cmd("playerctl " .. media[2]), { locked = true, description = "System: " .. media[3] })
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
