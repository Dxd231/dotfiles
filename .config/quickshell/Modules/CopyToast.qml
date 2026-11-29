pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// M3 Expressive snackbar built on ExpressiveToast: inverse-surface full pill, level 3 elevation,
// morphing check ShapeBadge, optional inverse action button, swipe-to-dismiss, and UiCues feedback.
// Bottom-left so it never covers the dock.
Scope {
    id: toast

    property string message: "Copied to clipboard"
    property bool shown: false
    // flips on every copy so the badge morphs each time
    property bool tick: false
    // an optional action button on the right (e.g. Undo); `action` runs when pressed
    property string actionText: ""
    property var action: null

    function showToast(text, actionLabel, callback, holdMs) {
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

    PanelWindow {
        WlrLayershell.namespace: "quickshell:copy_toast"
        WlrLayershell.layer: WlrLayer.Overlay
        anchors.bottom: true
        anchors.left: true
        // above the pinned dock (it claims no exclusive zone)
        margins.bottom: 12 + Desktop.dockReserve
        margins.left: 8
        exclusiveZone: 0
        visible: et.visibleOnScreen
        implicitWidth: 560 + 48
        implicitHeight: 48 + 36
        color: "transparent"
        // click-through when bare; interactive (button + swipe-to-dismiss) when carrying an action
        mask: toast.actionText !== "" ? actionRegion : emptyRegion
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
            icon: "check"
            shapeRest: "cookie4"
            shapeActive: "clover4"
            badgeActive: toast.tick
            title: toast.message
            titleEmphasized: false
            actionLabel: toast.actionText
            actionStyle: "inverse"
            swipeable: toast.actionText !== ""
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
                toast.shown = false;
            }
        }
    }
}
