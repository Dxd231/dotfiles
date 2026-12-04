pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// M3 Expressive snackbar built on ExpressiveToast: inverse-surface full pill, level 3 elevation,
// morphing check ShapeBadge, optional inverse action button, swipe-to-dismiss, and UiCues feedback.
// Bottom-left so it never covers the dock. Also the launch snackbar (Launcher signals): "Opening X…" with the
// badge as the loader on a slow start, "X opened on N · Go" when the window landed on a workspace left behind.
Scope {
    id: toast

    property string message: "Copied to clipboard"
    property bool shown: false
    // flips on every copy so the badge morphs each time
    property bool tick: false
    // an optional action button on the right (e.g. Undo); `action` runs when pressed
    property string actionText: ""
    property var action: null
    property string badgeIcon: "check"
    // the launch this toast is about (Launcher.launch): 0 for any other toast
    property int launchKey: 0
    // takes the pointer (swipe away, the action button) when it has an action or is about a launch
    readonly property bool interactive: actionText !== "" || launchKey !== 0

    function showToast(text, actionLabel, callback, holdMs) {
        launchKey = 0;
        badgeIcon = "check";
        et.badgeBusy = false;
        message = text || "Copied to clipboard";
        actionText = actionLabel || "";
        action = callback || null;
        hideTimer.interval = holdMs > 0 ? holdMs : actionText !== "" ? 4500 : 2000;
        if (shown)
            et.pulse();
        shown = true;
        tick = !tick;
        hideTimer.restart();
    }

    Timer {
        id: hideTimer
        interval: 2000
        onTriggered: toast.shown = false
    }

    // launch feedback, only when it tells something: a slow start (the badge is the loader until the
    // window shows up) and a window that opened on a workspace the user has left (Go switches there)
    function _wsLabel(l) {
        return String(l.wsName).replace(/^special:/, "");
    }
    function _endLaunch(key, ok) {
        if (toast.launchKey === 0 || toast.launchKey !== key)
            return;
        toast.launchKey = 0;
        et.finishBadge(ok);
        et.badgeBusy = false;
        hideTimer.stop();
        toast.shown = false;
    }
    Connections {
        target: Launcher
        function onLaunchSlow(l) {
            toast.showToast("Opening " + l.name + "…", "", null, Launcher.giveUpAfter);
            toast.launchKey = l.key;
            toast.badgeIcon = "rocket_launch";
            et.badgeBusy = true;
        }
        function onLaunchOpened(l, address, elsewhere) {
            if (elsewhere && address !== "") {
                const wasLoading = toast.launchKey === l.key;
                toast.showToast(l.name + " opened on " + toast._wsLabel(l), "Go", () => Launcher.goToWindow(address), 5000);
                toast.badgeIcon = "open_in_new";
                if (wasLoading)
                    et.finishBadge(true);
            } else {
                toast._endLaunch(l.key, true);
            }
        }
        function onLaunchGaveUp(l) {
            toast._endLaunch(l.key, false);
        }
    }

    PanelWindow {
        WlrLayershell.namespace: "quickshell:copy_toast"
        WlrLayershell.layer: WlrLayer.Overlay
        anchors.bottom: true
        anchors.left: true
        // the centred dock never reaches the left corner, so no lift for a pinned dock
        margins.bottom: 12
        margins.left: 8
        exclusiveZone: 0
        visible: et.visibleOnScreen
        implicitWidth: 560 + 48
        implicitHeight: 48 + 36
        color: "transparent"
        // click-through when bare (a quick copy note); interactive (button + swipe-to-dismiss) otherwise
        mask: toast.interactive ? actionRegion : emptyRegion
        Region { id: emptyRegion }
        Region { id: actionRegion; item: et.surfaceItem }

        ExpressiveToast {
            id: et
            x: 16
            y: 12
            shown: toast.shown
            compact: true
            pillHeight: 48
            badgeSize: 32
            minCardWidth: 264
            maxCardWidth: 540
            containerColor: Colors.inverse_surface
            contentColor: Colors.inverse_on_surface
            badgeColor: Colors.inverse_primary
            badgeIconColor: Colors.inverse_surface
            icon: toast.badgeIcon
            shapeRest: "cookie4"
            shapeActive: "clover4"
            badgeActive: toast.tick
            title: toast.message
            titleEmphasized: false
            actionLabel: toast.actionText
            actionStyle: "inverse"
            swipeable: toast.interactive
            riseFrom: 20
            onActionClicked: {
                const cb = toast.action;
                toast.action = null;
                hideTimer.stop();
                toast.shown = false;
                if (cb)
                    cb();
            }
            onDismissed: {
                hideTimer.stop();
                toast.action = null;
                toast.launchKey = 0;
                et.badgeBusy = false;
                toast.shown = false;
            }
        }
    }
}
