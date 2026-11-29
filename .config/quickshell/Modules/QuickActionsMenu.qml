pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// M3 Expressive FloatingActionButtonMenu (Speed Dial) anchored beneath TopBarPowerFab.
// Triggered by right-clicking TopBarPowerFab or `qs ipc call quickactions toggle`.
// Left-click on TopBarPowerFab stays PowerMenu. Keys: 1–6 run directly, Esc closes.
Scope {
    id: root

    property var copyToast: null
    property var taskPopup: null
    property var alarmPopup: null
    property var calendarPopup: null
    property var blackboard: null

    property bool expanded: false

    function open() { expanded = true; }
    function close() { expanded = false; }
    function toggle() { expanded = !expanded; }

    function _run(key) {
        close();
        Qt.callLater(() => {
            switch (key) {
            case "screenshot":
                Capture.toast = root.copyToast;
                Capture.open("photo", null);
                break;
            case "ocr":
                Ocr.toast = root.copyToast;
                Ocr.snip();
                break;
            case "task":
                if (root.taskPopup)
                    root.taskPopup.compose();
                break;
            case "alarm":
                if (root.alarmPopup)
                    root.alarmPopup.show();
                break;
            case "blackboard":
                if (root.blackboard)
                    root.blackboard.open();
                break;
            case "event":
                if (root.calendarPopup)
                    root.calendarPopup.newEvent(Calendar.todayKey);
                break;
            }
        });
    }

    IpcHandler {
        target: "quickactions"
        function toggle(): void { root.toggle(); }
        function open(): void { root.open(); }
        function close(): void { root.close(); }
    }

    PanelWindow {
        id: win
        WlrLayershell.namespace: "quickshell:quick_actions"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.expanded ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        visible: root.expanded || fabMenu.showing || scrimS.value > 0.01

        SpringValue {
            id: scrimS
            target: root.expanded ? 1 : 0
            stiffness: root.expanded ? 360 : 720
            ratio: 0.96
        }

        // Flat tonal scrim + click-outside dismissal
        Rectangle {
            anchors.fill: parent
            color: Qt.alpha(Colors.scrim, 0.16 * Math.max(0, Math.min(1, scrimS.value)))

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                onClicked: root.close()
            }
        }

        FocusScope {
            anchors.fill: parent
            focus: root.expanded

            Keys.onEscapePressed: root.close()
            Keys.onPressed: ev => {
                if (ev.key >= Qt.Key_1 && ev.key <= Qt.Key_6) {
                    const idx = ev.key - Qt.Key_1;
                    if (idx < fabMenu.items.length) {
                        UiCues.play("tap");
                        root._run(fabMenu.items[idx].key);
                        ev.accepted = true;
                    }
                }
            }

            // Matching circular M3E ToggleFloatingActionButton close control aligned directly over TopBarPowerFab
            Item {
                id: closeFabWrap
                anchors.top: parent.top
                anchors.topMargin: 8
                anchors.right: parent.right
                anchors.rightMargin: 8
                width: 46
                height: 46
                opacity: Math.max(0, Math.min(1, scrimS.value * 1.4))
                scale: 0.86 + 0.14 * scrimS.value

                Elevation {
                    anchors.fill: closeFab
                    radius: closeFab.radius
                    level: closeFab.hovered ? 4 : 3
                }

                Clickable {
                    id: closeFab
                    anchors.fill: parent
                    color: Colors.primary
                    contentColor: Colors.on_primary
                    restRadius: height / 2
                    pressedRadius: Motion.shapeMedium
                    onClicked: root.close()

                    Tooltip {
                        below: true
                        hovered: closeFab.hovered
                        text: "Close quick actions"
                    }

                    Icon {
                        anchors.centerIn: parent
                        name: "close"
                        size: 22
                        filled: true
                        color: closeFab.contentColor
                        rotation: -45 * (1 - scrimS.value)
                    }
                }
            }

            // M3E FloatingActionButtonMenu stack (8 px below the 46 px FAB per FabMenuBaselineTokens)
            FabMenu {
                id: fabMenu
                anchors.top: closeFabWrap.bottom
                anchors.topMargin: 8
                anchors.right: parent.right
                anchors.rightMargin: 8
                expanded: root.expanded
                direction: "down"
                alignment: "right"
                items: [
                    {
                        key: "screenshot",
                        icon: "screenshot_region",
                        label: "Screenshot",
                        containerColor: Colors.primary_container,
                        contentColor: Colors.on_primary_container
                    },
                    {
                        key: "ocr",
                        icon: "document_scanner",
                        label: "OCR Snip",
                        containerColor: Colors.secondary_container,
                        contentColor: Colors.on_secondary_container
                    },
                    {
                        key: "task",
                        icon: "add_task",
                        label: "New Task",
                        containerColor: Colors.tertiary_container,
                        contentColor: Colors.on_tertiary_container
                    },
                    {
                        key: "alarm",
                        icon: "alarm",
                        label: "Quick Alarm",
                        containerColor: Colors.primary_container,
                        contentColor: Colors.on_primary_container
                    },
                    {
                        key: "blackboard",
                        icon: "draw",
                        label: "Blackboard",
                        containerColor: Colors.secondary_container,
                        contentColor: Colors.on_secondary_container
                    },
                    {
                        key: "event",
                        icon: "event",
                        label: "New Event",
                        containerColor: Colors.tertiary_container,
                        contentColor: Colors.on_tertiary_container
                    }
                ]
                onTriggered: key => root._run(key)
            }
        }
    }
}
