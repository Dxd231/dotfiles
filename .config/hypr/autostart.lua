-- █████╗ ██╗   ██╗████████╗ ██████╗ ███████╗████████╗ █████╗ ██████╗ ████████╗
--██╔══██╗██║   ██║╚══██╔══╝██╔═══██╗██╔════╝╚══██╔══╝██╔══██╗██╔══██╗╚══██╔══╝
--███████║██║   ██║   ██║   ██║   ██║███████╗   ██║   ███████║██████╔╝   ██║
--██╔══██║██║   ██║   ██║   ██║   ██║╚════██║   ██║   ██╔══██║██╔══██╗   ██║
--██║  ██║╚██████╔╝   ██║   ╚██████╔╝███████║   ██║   ██║  ██║██║  ██║   ██║
--╚═╝  ╚═╝ ╚═════╝    ╚═╝    ╚═════╝ ╚══════╝   ╚═╝   ╚═╝  ╚═╝╚═╝  ╚═╝   ╚═╝

-- ==================
-- STARTUP APPS
-- ==================
hl.on("hyprland.start", function()
	-- the welcome screen first, before anything slow: covers the gap after SDDM until the shell is up (once per login)
	hl.exec_cmd("~/.config/quickshell/welcome/run.sh")
	-- files copied in a file manager are kept as their file:// list (the shell clipboard shows them as files)
	hl.exec_cmd("wl-paste --watch ~/.config/quickshell/scripts/clip_store.sh")
	hl.exec_cmd("wl-paste --type image --watch cliphist store")
	-- the shell's own polkit dialog (its own qs instance; run.sh falls back to mate-polkit if it keeps failing)
	hl.exec_cmd("~/.config/quickshell/polkit/run.sh")
	hl.exec_cmd("fcitx5")
	hl.exec_cmd("persepolis")
	hl.exec_cmd("hyprsunset")
	hl.exec_cmd("~/material-bibata-cursor/scripts/cursor_matugen.sh")
	-- hyprpm plugins (none enabled now); -n keeps it quiet when one fails to load
	-- hl.exec_cmd("hyprpm reload -n")
	-- own plugin: windows scrolled off-screen can still be captured (Mission Control pictures); rebuilds itself
	-- after a Hyprland update, log in ~/.cache/hypr-plugins/capture-offscreen.log
	hl.exec_cmd("~/.config/hypr/plugins/capture-offscreen/load.sh")
	hl.exec_cmd("quickshell")
	-- TV mode comes back if it was the mode left last (like SteamOS); after the shell, which it reports to
	hl.exec_cmd("sh -c 'sleep 3; ~/.config/quickshell/tv/run.sh restore'")
	hl.exec_cmd("dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP")
	-- the shell's own wallpaper daemon (own qs instance); run.sh falls back to awww-daemon if it keeps crashing
	hl.exec_cmd("~/.config/quickshell/wallpaper/run.sh")
	hl.exec_cmd("hyprctl dispatch 'hl.dsp.focus({ workspace = 1 })'")
	hl.exec_cmd("otd-daemon")
end)
