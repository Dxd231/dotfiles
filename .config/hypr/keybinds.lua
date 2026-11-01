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
local mod = "SUPER"
hl.bind(
	mod .. "+ ALT + S",
	hl.dsp.exec_cmd("~/.local/bin/save-clipboard-image-now"),
	{ description = "Capture: Save clipboard image" }
)
hl.bind(mod .. "+ P", hl.dsp.window.pin(), { description = "Windows: Pin window" })
hl.bind(
	mod .. "+ O",
	hl.dsp.window.set_prop({ prop = "opaque", value = "toggle" }),
	{ description = "Windows: Toggle opacity" }
)
hl.bind(mod .. "+ T", hl.dsp.exec_cmd("kitty"), { description = "Apps: Terminal" })
hl.bind(mod .. "+ space", hl.dsp.exec_cmd("qs ipc call launcher toggle"), { description = "Apps: App launcher" })
hl.bind(
	mod .. "+ period",
	hl.dsp.exec_cmd("qs ipc call emojipicker toggle"),
	{ description = "Apps: Emoji picker" }
)
hl.bind(mod .. "+ SHIFT + R", hl.dsp.exec_cmd("~/appkill.sh"), { description = "Apps: Kill an app" })
hl.bind(mod .. " + H", hl.dsp.exec_cmd("qs ipc call clawd toggleHide"), { description = "Apps: Toggle Clawd" })
hl.bind(
	mod .. "+ W",
	hl.dsp.exec_cmd("qs -p .config/quickshell/shell.qml ipc call wallpaper toggle"),
	{ description = "Apps: Wallpaper picker" }
)
hl.bind(mod .. "+ M", hl.dsp.exec_cmd("qs ipc call manga toggle"), { description = "Apps: Manga reader" })
hl.bind(mod .. " + B", hl.dsp.exec_cmd("qs ipc call blackboard toggle"), { description = "Apps: Blackboard" })
hl.bind(
	mod .. "+ C",
	hl.dsp.exec_cmd("qs -p .config/quickshell/shell.qml ipc call controlcenter toggle"),
	{ description = "Apps: Control center" }
)
hl.bind(
	mod .. "+ SHIFT + C",
	hl.dsp.exec_cmd("qs -p .config/quickshell/shell.qml ipc call notifications toggle"),
	{ description = "Apps: Notifications" }
)
hl.bind(
	mod .. " + Tab",
	hl.dsp.window.cycle_next({ next = true }),
	{ description = "Windows: Cycle windows in workspace" }
)
hl.bind(
	mod .. " + SHIFT + Tab",
	hl.dsp.window.cycle_next({ next = false }),
	{ description = "Windows: Cycle windows in workspace (reverse)" }
)
hl.bind("CTRL + ALT + Delete", hl.dsp.exec_cmd("qs ipc call powermenu toggle"), { description = "System: Power menu" })
hl.bind("XF86PowerOff", hl.dsp.exec_cmd("qs ipc call powermenu toggle"), { description = "System: Power menu" })

hl.bind(
	mod .. " + E",
	hl.dsp.exec_cmd(
		'kitty sh -c \'tmp="$(mktemp -t yazi-cwd.XXXXXX)"; yazi --cwd-file="$tmp"; if cwd="$(cat -- "$tmp")" && [ -n "$cwd" ]; then cd -- "$cwd"; fi; rm -f -- "$tmp"; exec zsh\''
	),
	{ description = "Apps: File manager (yazi)" }
)
hl.bind(
	mod .. " + G",
	hl.dsp.exec_cmd("pkill hyprpicker || hyprpicker -a -l"),
	{ description = "Apps: Colour picker" }
)
hl.bind(mod .. "+ V", hl.dsp.exec_cmd("qs ipc call clipboard toggle"), { description = "Apps: Clipboard history" })
hl.bind(
	mod .. "+ SHIFT + V",
	hl.dsp.exec_cmd("pidof clipse && pkill clipse || kitty --class clipse -e clipse"),
	{ description = "Apps: Clipboard history (clipse)" }
)
hl.bind(
	mod .. "+ SHIFT + F11",
	hl.dsp.exec_cmd("killall hyprsunset || hyprsunset &"),
	{ description = "System: Toggle night light" }
)
hl.bind(mod .. "+ SHIFT + X", hl.dsp.exec_cmd("wl-freeze -a"), { description = "Capture: Freeze the screen" })
hl.bind(mod .. " + A", hl.dsp.exec_cmd("qs ipc call ocr snip"), { description = "Capture: OCR snip" })
hl.bind("XF86Calculator", hl.dsp.exec_cmd("gnome-calculator"), { description = "Apps: Calculator" })

local autoscroll_shortcut = "SUPER + H"

hl.bind(autoscroll_shortcut, function()
	if hl.plugin.hypr_autoscroll then
		hl.plugin.hypr_autoscroll.middle_mode("toggle")
	end
end, {
	description = "Apps: Toggle middle-button autoscroll",
})

-- === Audio Controls ===
hl.bind(
	"XF86AudioRaiseVolume",
	hl.dsp.exec_cmd("qs ipc call osd volumeUp"),
	{ locked = true, repeating = true, description = "System: Volume up" }
)
hl.bind(
	"XF86AudioLowerVolume",
	hl.dsp.exec_cmd("qs ipc call osd volumeDown"),
	{ locked = true, repeating = true, description = "System: Volume down" }
)
hl.bind("xf86audiomute", hl.dsp.exec_cmd("qs ipc call osd mute"), { locked = true, description = "System: Mute" })
hl.bind("XF86AudioStop", hl.dsp.exec_cmd("playerctl play-pause"), { description = "System: Play / pause" })

-- === Window Management ===
hl.bind(mod .. " + Delete", hl.dsp.window.close(), { description = "Windows: Close window" })
local mainMod = "SUPER"

local col_wide = true

hl.bind(mainMod .. " + F", function()
	if col_wide then
		hl.dispatch(hl.dsp.layout("colresize 0.6"))
	else
		hl.dispatch(hl.dsp.layout("colresize 1.0"))
	end
	col_wide = not col_wide
end, { description = "Layout: Toggle column width" })
hl.bind(
	mod .. " + SHIFT + F",
	hl.dsp.window.fullscreen({ mode = "fullscreen" }),
	{ description = "Windows: Fullscreen" }
) -- 0 = real fullscreen
hl.bind(
	mod .. " + SHIFT + T",
	hl.dsp.window.float({ action = "toggle" }),
	{ description = "Windows: Toggle floating" }
)
--hl.bind("ALT + left",               hl.dsp.group.active({ direction = "b" }))
--hl.bind("ALT + right",              hl.dsp.group.active({ direction = "f" }))
hl.bind(mod .. " + U", hl.dsp.focus({ window = "floating" }), { description = "Windows: Focus a floating window" })

-- =============================================================================
-- Focus Navigation
-- =============================================================================

hl.bind(mod .. " + left", hl.dsp.layout("move -col"), { description = "Layout: Previous column" })
hl.bind(mod .. " + down", hl.dsp.focus({ direction = "down" }), { description = "Layout: Focus window below" })
hl.bind(mod .. " + up", hl.dsp.focus({ direction = "up" }), { description = "Layout: Focus window above" })
hl.bind(mod .. " + right", hl.dsp.layout("move +col"), { description = "Layout: Next column" })

hl.bind(mod .. " + ALT + right", hl.dsp.layout("cyclenext"), { description = "Layout: Cycle windows forward" })
hl.bind(mod .. " + ALT + left", hl.dsp.layout("cycleprev"), { description = "Layout: Cycle windows backward" })

hl.bind(mod .. " + SHIFT + mouse_down", hl.dsp.layout("move +col"), { description = "Layout: Next column" })
hl.bind(mod .. " + SHIFT + mouse_up", hl.dsp.layout("move -col"), { description = "Layout: Previous column" })
hl.bind(mod .. " + SHIFT + period", hl.dsp.layout("move +col"), { description = "Layout: Next column" })
hl.bind(mod .. " + SHIFT + comma", hl.dsp.layout("move -col"), { description = "Layout: Previous column" })

-- hl.bind(mod .. " + D",                  hl.dsp.layout("fit_into_view"))

-- =============================================================================
-- Window Movement
-- =============================================================================

hl.bind(
	mod .. " + SHIFT + left",
	hl.dsp.window.move({ direction = "left" }),
	{ description = "Windows: Move window left" }
)
hl.bind(
	mod .. " + SHIFT + down",
	hl.dsp.window.move({ direction = "down" }),
	{ description = "Windows: Move window down" }
)
hl.bind(mod .. " + SHIFT + up", hl.dsp.window.move({ direction = "up" }), { description = "Windows: Move window up" })
hl.bind(
	mod .. " + SHIFT + right",
	hl.dsp.window.move({ direction = "right" }),
	{ description = "Windows: Move window right" }
)
hl.bind(
	mod .. " + SHIFT + H",
	hl.dsp.window.move({ direction = "left" }),
	{ description = "Windows: Move window left" }
)
hl.bind(
	mod .. " + SHIFT + J",
	hl.dsp.window.move({ direction = "down" }),
	{ description = "Windows: Move window down" }
)
hl.bind(mod .. " + SHIFT + K", hl.dsp.window.move({ direction = "up" }), { description = "Windows: Move window up" })
hl.bind(
	mod .. " + SHIFT + L",
	hl.dsp.window.move({ direction = "right" }),
	{ description = "Windows: Move window right" }
)
-- NOTE: SHIFT+down/up each fire twice (movewindow + swapcol), same as original

-- =============================================================================
-- Column Navigation
-- =============================================================================

hl.bind(mod .. " + Home", hl.dsp.focus({ window = "first" }), { description = "Layout: Jump to first window" })
hl.bind(mod .. " + End", hl.dsp.focus({ window = "last" }), { description = "Layout: Jump to last window" })
-- === Workspace Navigation ===

hl.bind(mod .. " + Page_Down", function()
	local current = hl.get_active_workspace().id
	if current < 9 then
		hl.dispatch(hl.dsp.focus({ workspace = current + 1 }))
	end
end, { description = "Workspaces: Next workspace" })

hl.bind(mod .. " + Page_Up", function()
	local current = hl.get_active_workspace().id
	if current > 1 then
		hl.dispatch(hl.dsp.focus({ workspace = current - 1 }))
	end
end, { description = "Workspaces: Previous workspace" })

hl.bind(mod .. " + SHIFT + Page_Down", function()
	local current = hl.get_active_workspace().id
	if current < 9 then
		hl.dispatch(hl.dsp.window.move({ workspace = current + 1 }))
	end
end, { description = "Workspaces: Send window to next workspace" })

hl.bind(mod .. " + SHIFT + Page_Up", function()
	local current = hl.get_active_workspace().id
	if current > 1 then
		hl.dispatch(hl.dsp.window.move({ workspace = current - 1 }))
	end
end, { description = "Workspaces: Send window to previous workspace" })

-- === Move To Workspaces ===
for i = 1, 10 do
	local key = (i == 10) and "0" or tostring(i)
	hl.bind(
		mod .. " + " .. key,
		hl.dsp.focus({ workspace = i }),
		{ description = "Workspaces: Go to workspace" }
	)
	hl.bind(
		mod .. " + SHIFT + " .. key,
		hl.dsp.window.move({ workspace = i, follow = false }),
		{ description = "Workspaces: Send window to workspace" }
	)
end

-- === Mouse Wheel Navigation ===
hl.bind(mod .. " + mouse_up", function()
	local current = hl.get_active_workspace().id
	if current > 1 then
		hl.dispatch(hl.dsp.focus({ workspace = current - 1 }))
	else
		hl.dispatch(hl.dsp.focus({ workspace = 1 }))
	end
end, { description = "Workspaces: Previous workspace" })
hl.bind(mod .. " + mouse_down", function()
	local current = hl.get_active_workspace().id
	if current < 10 then
		hl.dispatch(hl.dsp.focus({ workspace = current + 1 }))
	else
		hl.dispatch(hl.dsp.focus({ workspace = 10 }))
	end
end, { description = "Workspaces: Next workspace" })
-- === Column Management ===
-- bind = $mod, bracketleft, layoutmsg, promote

-- === Sizing & Layout ===
hl.bind(mod .. " + R", hl.dsp.layout("promote"), { description = "Layout: Promote window" })

hl.bind(mod .. " + R", hl.dsp.layout("promote"), { description = "Layout: Promote window" })

-- =============================================================================
-- Resize
-- =============================================================================

-- Mouse drag
hl.bind(mod .. " + mouse:272", hl.dsp.window.drag(), { description = "Windows: Move window (drag)" })
hl.bind(mod .. " + mouse:273", hl.dsp.window.resize(), { description = "Windows: Resize window (drag)" })

-- Keyboard pixel resize (code:20 = [-_], code:21 = [=+])
hl.bind(mod .. " + SHIFT + code:20", hl.dsp.layout("colresize -0.1"), { description = "Layout: Narrower column|−" })
hl.bind(mod .. " + SHIFT + code:21", hl.dsp.layout("colresize +0.1"), { description = "Layout: Wider column|=" })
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
-- Screenshots
-- =============================================================================

-- Handled by the Quickshell shell (qs ipc call capture ...): window and workspace aware.
-- Print / the macro key opens the picker (photo or video; region, window, workspace or screen)
local function capture(fn, description)
	return hl.dsp.exec_cmd("qs ipc call capture " .. fn), { description = "Capture: " .. description }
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

-- === System Controls ===

hl.bind(mod .. " + S", hl.dsp.workspace.toggle_special("music"), { description = "Workspaces: Music scratchpad" })
hl.bind(
	mod .. " + SHIFT + S",
	hl.dsp.window.move({ workspace = "special:music", follow = false }),
	{ description = "Workspaces: Send window to music scratchpad" }
)

hl.bind(
	mod .. " + D",
	hl.dsp.workspace.toggle_special("texthooker"),
	{ description = "Workspaces: Texthooker scratchpad" }
)
hl.bind(
	mod .. " + SHIFT + D",
	hl.dsp.window.move({ workspace = "special:texthooker", follow = false }),
	{ description = "Workspaces: Send window to texthooker scratchpad" }
)

hl.bind(mod .. " + N", hl.dsp.workspace.toggle_special("note"), { description = "Workspaces: Notes scratchpad" })
hl.bind(
	mod .. " + SHIFT + N",
	hl.dsp.window.move({ workspace = "special:note", follow = false }),
	{ description = "Workspaces: Send window to notes scratchpad" }
)

-- DPMS toggle: wrapped in a timer per wiki recommendation to avoid undefined behavior
hl.bind(mod .. " + SHIFT + P", function()
	hl.timer(function()
		hl.dispatch(hl.dsp.dpms({ action = "toggle", monitor = "HDMI-A-1" }))
	end, { timeout = 500, type = "oneshot" })
end, { description = "System: Toggle second monitor" })

-- GAMMA CONTROL

local current = 100

local function gamma(change)
	return function()
		current = current + change
		current = math.max(0, math.min(100, current))
		hl.dispatch(hl.dsp.exec_cmd("hyprctl hyprsunset gamma " .. current))
		hl.dispatch(
			hl.dsp.exec_cmd(
				string.format('notify-send -t 1000 -h int:value:%d "Gamma" "Current Gamma: %d%%"', current, current)
			)
		)
	end
end

hl.bind(mod .. " + F11", gamma(5), { description = "System: Gamma up" })
hl.bind(mod .. " + F10", gamma(-5), { description = "System: Gamma down" })

-- Cheat sheet (Quickshell): lists every bind above by its description
hl.bind(
	mod .. " + slash",
	hl.dsp.exec_cmd("qs ipc call keybinds toggle"),
	{ description = "Apps: Shortcut cheat sheet" }
)

-- hl.bind(mod .. " + X", function()
--     local ws = hl.get_active_workspace()
--     if ws == nil then return end
--
--     local current = ws.tiled_layout
--     local next_layout = current == "dwindle" and "scrolling" or "dwindle"
--
--     hl.workspace_rule({
--         workspace = tostring(ws.id),
--         layout = next_layout
--     })
--     os.execute("notify-send 'Layout:' '" .. next_layout .. "' &")
-- end)
--
-- hyprland.lua
-- hl.bind("SUPER + D", function()
--     hl.plugin.scrolloverview.overview("toggle")
-- end)
