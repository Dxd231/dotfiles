//@ pragma AppId qs-wallpaper
import QtQuick
import Quickshell
import qs
import qs.Services
import qs.Ui

// The shell's wallpaper daemon (replaced awww), run as its own Quickshell instance (qs -n -p wallpaper/shell.qml,
// kept up by wallpaper/run.sh from hypr/autostart.lua) so a main-shell restart or crash never blanks the desktop.
// Services/Wall is the state + IPC `wallpaper`; Ui/WallLayer draws one screen on the Background layer with the
// transitions (Ui/WallTransition and its kinds) and workspace parallax.
ShellRoot {
    id: root

    Variants {
        model: Quickshell.screens

        WallLayer {}
    }
}
