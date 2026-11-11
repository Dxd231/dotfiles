pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Components
import qs.Services

// The app launcher's handle, always built: the dock, IPC and the Launcher service use it. The launcher itself
// (AppLauncherView) is built on first open and freed 10 min after it closes (Components/LazyPanel.qml).
Scope {
    id: root

    property var dock: null
    property alias isOpenLauncher: panel.isOpen
    // builds the launcher ahead of a likely open (the dock's launcher button calls it on hover)
    function prewarm() { panel.prewarm(); }

    // the service's window filter, icons and focusing come from the dock, also while the view is unloaded
    Binding {
        target: Launcher
        property: "dock"
        value: root.dock
    }

    LazyPanel {
        id: panel
        openProp: "isOpenLauncher"
        // opened often and by keybind (no hover to prewarm on), so it stays built longer than the other panels
        keepMs: 600000
        AppLauncherView {
            onIsOpenLauncherChanged: panel.isOpen = isOpenLauncher
        }
    }

    IpcHandler {
        target: "launcher"
        function toggle(): void { panel.toggle(); }
        function open(): void { panel.show(); }
        function close(): void { panel.hide(); }
        // opens straight into a prefix mode (run, web, emoji, files, calc, windows; one Hyprland bind each);
        // closes it when that mode is already showing
        function mode(key: string): void {
            const m = Launcher.mode(key);
            if (!m)
                return;
            if (panel.isOpen && panel.item && panel.item.mode === key) {
                panel.hide();
                return;
            }
            panel.run(v => {
                v.resetLauncher();
                v.startMode(m);
            });
        }
        // SUPER+period
        function emoji(): void { mode("emoji"); }
    }
}
