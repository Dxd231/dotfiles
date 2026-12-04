--██╗    ██╗██╗███╗   ██╗██████╗  ██████╗ ██╗    ██╗███████╗     █████╗ ███╗   ██╗██████╗     ██╗      █████╗ ██╗   ██╗███████╗██████╗     ██████╗ ██╗   ██╗██╗     ███████╗███████╗
--██║    ██║██║████╗  ██║██╔══██╗██╔═══██╗██║    ██║██╔════╝    ██╔══██╗████╗  ██║██╔══██╗    ██║     ██╔══██╗╚██╗ ██╔╝██╔════╝██╔══██╗    ██╔══██╗██║   ██║██║     ██╔════╝██╔════╝
--██║ █╗ ██║██║██╔██╗ ██║██║  ██║██║   ██║██║ █╗ ██║███████╗    ███████║██╔██╗ ██║██║  ██║    ██║     ███████║ ╚████╔╝ █████╗  ██████╔╝    ██████╔╝██║   ██║██║     █████╗  ███████╗
--██║███╗██║██║██║╚██╗██║██║  ██║██║   ██║██║███╗██║╚════██║    ██╔══██║██║╚██╗██║██║  ██║    ██║     ██╔══██║  ╚██╔╝  ██╔══╝  ██╔══██╗    ██╔══██╗██║   ██║██║     ██╔══╝  ╚════██║
--╚███╔███╔╝██║██║ ╚████║██████╔╝╚██████╔╝╚███╔███╔╝███████║    ██║  ██║██║ ╚████║██████╔╝    ███████╗██║  ██║   ██║   ███████╗██║  ██║    ██║  ██║╚██████╔╝███████╗███████╗███████║
-- ╚══╝╚══╝ ╚═╝╚═╝  ╚═══╝╚═════╝  ╚═════╝  ╚══╝╚══╝ ╚══════╝    ╚═╝  ╚═╝╚═╝  ╚═══╝╚═════╝     ╚══════╝╚═╝  ╚═╝   ╚═╝   ╚══════╝╚═╝  ╚═╝    ╚═╝  ╚═╝ ╚═════╝ ╚══════╝╚══════╝╚══════╝

-- =============================================================================
-- Window Rules
-- =============================================================================

-- Float various utility apps
hl.window_rule({ match = { class = "org%.wezfurlong%.wezterm" }, float = true })
hl.window_rule({ match = { class = "org.pulseaudio.pavucontrol" }, float = true })
hl.window_rule({ match = { class = "nm-connection-editor" }, float = true })
hl.window_rule({ match = { class = "blueman-manager" }, float = true })
hl.window_rule({ match = { class = "steam" }, float = true })
hl.window_rule({ match = { class = "xdg-desktop-portal" }, float = true })
hl.window_rule({ match = { class = "xdg-desktop-portal-gtk" }, float = true })
hl.window_rule({ match = { class = "zoom" }, float = true })
hl.window_rule({ match = { class = "waypaper" }, float = true })
hl.window_rule({ match = { class = "Waydroid" }, float = true })
hl.window_rule({ match = { class = "zalo" }, float = true })
-- hl.window_rule({ match = { class = "org.kde.dolphin" },            opacity = "0.7 override 0.7 override 0.7 override" })

-- Jisho lookup window opened from the subtitle word card (Services/Lexicon.qml lookupOnline)
hl.window_rule({ match = { class = "qs-lookup" }, float = true, size = { 1000, 760 }, center = true, pin = true })

-- Files, the shell's own file manager (files/shell.qml, class qs-files): tiles like any app; floating (desktop mode) it opens at its own size
hl.window_rule({ match = { class = "qs-files" }, size = { 1120, 720 }, center = true })

-- Character chat (chat/shell.qml, class qs-chat): tiles like any app; floating it opens at its own size
hl.window_rule({ match = { class = "qs-chat" }, size = { 1200, 780 }, center = true })

hl.window_rule({ match = { class = "org.gnome.Calculator" }, float = true, size = { 360, 616 }, stay_focused = true })

hl.window_rule({ match = { class = "librewolf", title = "Picture-in-Picture" }, float = true, border_size = 0 })

-- Steam games: fullscreen + immediate (tearing)
hl.window_rule({ match = { class = "steam_app_default" }, fullscreen = true, immediate = true })
hl.window_rule({ match = { class = "steam_app_3224770" }, fullscreen = true })

-- kitty: transparency
-- hl.window_rule({ match = { class = "kitty" }, opacity = "0.8 override 0.8 override 0.8 override" })
hl.window_rule({ match = { class = "^th" }, opacity = "1 override 1 override 1 override" })
-- Fullscreen apps
hl.window_rule({ match = { class = "org.vinegarhq.Sober" }, fullscreen = true })
hl.window_rule({ match = { class = "com.mojang.minecraft" }, fullscreen = true })

-- Desktop gremlins overlay: no decoration
hl.window_rule({
	match = { title = "ilgwg_desktop_gremlins.py" },
	no_blur = true,
	no_shadow = true,
	border_size = 0,
})

-- =============================================================================
-- Workspace Rules
-- =============================================================================

-- Workspaces 1–8 on DP-3
hl.workspace_rule({ workspace = "1", monitor = "DP-3", default = true })
hl.workspace_rule({ workspace = "2", monitor = "DP-3", persistent = true })
hl.workspace_rule({ workspace = "3", monitor = "DP-3", persistent = true })
hl.workspace_rule({ workspace = "4", monitor = "DP-3", persistent = true })
hl.workspace_rule({ workspace = "5", monitor = "DP-3", persistent = true })
hl.workspace_rule({ workspace = "6", monitor = "DP-3", persistent = true })
hl.workspace_rule({ workspace = "7", monitor = "DP-3", persistent = true })
hl.workspace_rule({ workspace = "8", monitor = "DP-3", persistent = true })
hl.workspace_rule({ workspace = "9", monitor = "DP-3", persistent = true })
hl.workspace_rule({ workspace = "10", monitor = "DP-3", persistent = true })

-- -- Workspace 9 on HDMI-A-1 with master layout and custom gaps
-- hl.workspace_rule({ workspace = "name:1",
--     monitor  = "DP-3",
--     layout   = "master",
-- })

-- Special workspace 1: dwindle with large outer gaps
hl.workspace_rule({ workspace = "s[1]", layout = "scrolling", gaps_out = 70, gaps_in = 20 })

-- hl.workspace_rule({ workspace = "1",
--     layout   = "dwindle",
-- })

-- ~/.config/hypr/hyprland.lua

hl.window_rule({
	match = { class = "^(com.gabm.satty)$" },
	float = true,
})

-- Or as a named rule (if you want a handle to toggle it dynamically)
hl.window_rule({
	name = "mpv-render-unfocused",
	match = { class = "^(mpv|m3e-mpv)$" },
	render_unfocused = true,
})

hl.window_rule({
	float = true,
	center = true,
	size = "500 500",
	match = {
		class = "hyprland-share-picker",
	},
})

hl.window_rule({
	match = { title = ".*Private Browsing.*" },
	no_screen_share = true,
})
-- =============================================================================
-- Layer Rules
-- =============================================================================

hl.layer_rule({
	match = { namespace = "snappy-switcher" },
	blur = true,
	ignore_alpha = 0.5,
	animation = "slide",
})

hl.layer_rule({
	match = { namespace = "quickshell:manga" },
	blur = false,
	no_anim = true,
})

hl.layer_rule({
	match = { namespace = "quickshell:thebar" },
	blur = false,
	ignore_alpha = 0.2,
	blur_popups = true,
	no_anim = true,
})

hl.layer_rule({
	match = { namespace = "quickshell:wallpaperswitcher" },
	blur = true,
	ignore_alpha = 0.3,
	blur_popups = true,
	no_anim = true,
})

hl.layer_rule({ match = { namespace = "selection" }, animation = "fade" })

hl.layer_rule({
	match = { namespace = "quickshell:mypopup" },
	blur = true,
	ignore_alpha = 0.3,
})

hl.layer_rule({
	match = { namespace = "quickshell:popup" },
	-- cards are opaque; blur only caught the shadows (a hard-edged blurred patch around the stack)
	blur = false,
	no_anim = true,
})

hl.layer_rule({
	match = { namespace = "quickshell:polkit" },
	blur = false,
	no_anim = true,
})

-- TV (tv/shell.qml, its own instance): an opaque full-screen overlay with its own spring reveal
hl.layer_rule({
	match = { namespace = "quickshell:tv" },
	blur = false,
	no_anim = true,
})

-- black under a TV game (Modules/TvGameUnderlay.qml)
hl.layer_rule({
	match = { namespace = "quickshell:tvgame" },
	blur = false,
	no_anim = true,
})

hl.layer_rule({
	match = { namespace = "quickshell:powermenu" },
	blur = true,
	ignore_alpha = 0.3,
	no_anim = true,
})

hl.layer_rule({
	match = { namespace = "quickshell:mpris_popup" },
	blur = true,
	ignore_alpha = 0.5,
	no_anim = true,
})

hl.layer_rule({
	match = { namespace = "quickshell:calendar_popup" },
	blur = true,
	ignore_alpha = 0.3,
	no_anim = true,
})

hl.layer_rule({
	match = { namespace = "quickshell:dock" },
	blur = false,
	ignore_alpha = 0.3,
	no_anim = true,
})

hl.layer_rule({
	match = { namespace = "quickshell:applauncher" },
	blur = false,
	ignore_alpha = 0.3,
	no_anim = true,
})

hl.layer_rule({
	match = { namespace = "quickshell:wallpaperswitcher" },
	blur = true,
	ignore_alpha = 0.3,
	no_anim = true,
})

hl.layer_rule({
	match = { namespace = "quickshell:keybinds" },
	blur = true,
	ignore_alpha = 0.3,
	no_anim = true,
})

hl.layer_rule({
	match = { namespace = "quickshell:osd" },
	blur = false,
	ignore_alpha = 0.3,
	no_anim = true,
})

hl.layer_rule({
	match = { namespace = "quickshell-share-picker" },
	blur = false,
	ignore_alpha = 0.3,
	animation = "popin 50%",
})

hl.layer_rule({
	match = { namespace = "quickshell:clipboardmanager" },
	blur = false,
	ignore_alpha = 0.3,
	no_anim = true,
})

hl.layer_rule({
	match = { namespace = "quickshell:center" },
	blur = true,
	ignore_alpha = 0.3,
	no_anim = true,
})

hl.layer_rule({
	match = { namespace = "quickshell:volume_popup" },
	blur = false,
	ignore_alpha = 0.3,
	no_anim = true,
})

hl.layer_rule({
	match = { namespace = "quickshell:ocr" },
	blur = false,
	no_anim = true,
})

hl.layer_rule({
	match = { namespace = "quickshell:ocrcard" },
	blur = false,
	no_anim = true,
})

-- Screenshot / recording panels (the shell animates them itself)
for _, ns in ipairs({
	"quickshell:capture", -- the picker
	"quickshell:capturecard", -- the result card
	"quickshell:capturecount", -- the delay countdown
	"quickshell:captureframe", -- brackets around a region being recorded
	"quickshell:capturegrab", -- the hidden window that renders window / workspace shots
	"quickshell:rectoast", -- the recording start toast / stop pill
}) do
	hl.layer_rule({
		match = { namespace = ns },
		blur = false,
		no_anim = true,
	})
end

-- Claude's desk glow (click-through edge frame while Claude uses the mouse/keyboard)
hl.layer_rule({
	match = { namespace = "quickshell:deskglow" },
	blur = false,
	no_anim = true,
})

-- Mission Control animates its own windows and scrim
hl.layer_rule({
	match = { namespace = "quickshell:mission" },
	blur = false,
	no_anim = true,
})

hl.layer_rule({
	match = { namespace = "quickshell:quicksettings" }, -- the right panel of the dual shade (Modules/QuickSettingsPanel)
	blur = true,
	ignore_alpha = 0.3,
	no_anim = true,
})

hl.layer_rule({
	match = { namespace = "quickshell:controlcenter" },
	blur = true,
	ignore_alpha = 0.3,
	no_anim = true,
})

hl.layer_rule({
	match = { namespace = "quickshell:system_status_popup" },
	blur = true,
	ignore_alpha = 0.3,
	no_anim = true,
})

hl.layer_rule({
	match = { namespace = "quickshell:dock_preview" },
	blur = true,
	ignore_alpha = 0.3,
	no_anim = true,
})

-- Remaining quickshell panels: no compositor animation, the shell animates them itself
for _, ns in ipairs({
	"quickshell:ankireview",
	"quickshell:ankitoast", -- "Anki cards ready" when a learning step comes due
	"quickshell:annotate", -- Screen annotate overlay (markup & live)
	"quickshell:app_switcher",
	"quickshell:blackboard",
	"quickshell:break_card",
	"quickshell:break_dim",
	"quickshell:closing_apps",
	"quickshell:closing_goodbye",
	"quickshell:closing_tint",
	"quickshell:copy_toast",
	"quickshell:desktop_widgets",
	"quickshell:files-picker", -- the file chooser card (files/Ui/PickerCard)
	"quickshell:hotcorner",
	"quickshell:localsend", -- LocalSend coming in: ask / progress / Show (Modules/LocalSendCard)
	"quickshell:lyric_pill", -- Floating synced lyric pill (Modules/LyricPill)
	"quickshell:music", -- Unified M3E Music Client (Modules/Music/MusicView)
	"quickshell:quick_actions", -- M3E FloatingActionButtonMenu speed dial (Modules/QuickActionsMenu)
	"quickshell:quicklook", -- Quick Look beside the dock's Downloads stack
	"quickshell:screen_frame",
	"quickshell:session_restore",
	"quickshell:shape_burst", -- Daily milestone ShapeBurst overlay above all panels (Modules/TopBar/TopBar)
	"quickshell:shelf",
	"quickshell:snap_preview",
	"quickshell:snapassist",
	"quickshell:snaplayouts",
	"quickshell:subs",
	"quickshell:tray_menu", -- M3E grouped tray menu (Modules/TopBar/TopBarTrayMenu)
	"quickshell:wallpaper", -- wallpaper/shell.qml (own instance, the wallpaper daemon on the Background layer)
	"quickshell:welcome", -- welcome/shell.qml (own instance, after SDDM)
}) do
	hl.layer_rule({
		match = { namespace = ns },
		no_anim = true,
	})
end

hl.window_rule({ match = { class = "librewolf" }, idle_inhibit = "fullscreen" })
