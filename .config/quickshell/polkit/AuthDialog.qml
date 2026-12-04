import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.Components

// Expressive Material 3 Polkit Authentication Dialog on the focused screen:
// flat 42 % scrim that captures clicks/scrolls, a bold `shapeExtraExtraLarge` tonal card with
// a vivid `primary_container` (or `error_container` on failure) hero header featuring a morphing
// `ShapeBadge` shield medallion, an account pill, the kinetic `PasswordPill` + collapsible
// `tertiary` Caps Lock pill, an expandable Details drawer, and expressive action buttons.
PanelWindow {
    id: win

    property var flow: null
    readonly property bool shown: flow !== null

    // the request on screen (kept while the card folds away)
    property var f: null
    property bool busy: false
    property bool failed: false
    property bool capsOn: false
    property bool details: false

    readonly property var ids: f && f.identities ? f.identities : []
    readonly property int idCount: ids && ids.length !== undefined ? ids.length : 0
    readonly property var who: f ? f.selectedIdentity : null
    readonly property string whoLabel: who ? (who.displayName || who.name || "") : ""
    readonly property bool typing: field.text.length > 0
    readonly property string prompt: {
        const p = f ? (f.inputPrompt || "").trim().replace(/:$/, "") : "";
        return p === "" || /^password$/i.test(p) ? "Enter password" : p;
    }

    // Map freedesktop / polkit policy icon names to native Material Symbols Rounded glyphs
    // so system actions stay monochrome M3E inside the ShapeBadge instead of loading multi-color theme icons.
    function nativeIconFor(iconName) {
        if (!iconName)
            return "";
        const n = iconName.trim().toLowerCase();
        if (n.indexOf("drive-removable-media") === 0 || n.indexOf("usb") !== -1 || n === "rpi-imager")
            return "usb";
        if (n.indexOf("drive-harddisk") === 0 || n.indexOf("drive-optical") === 0 || n === "gparted" || n === "partitionmanager")
            return "hard_drive";
        if (n.indexOf("preferences-system") === 0 || n.indexOf("system-config") === 0)
            return "settings";
        if (n.indexOf("package-") === 0 || n.indexOf("system-software") === 0)
            return "inventory_2";
        if (n.indexOf("nm-") === 0 || n.indexOf("network-") === 0)
            return "wifi";
        if (n.indexOf("system-suspend") === 0 || n.indexOf("system-hibernate") === 0)
            return "bedtime";
        if (n.indexOf("system-reboot") === 0 || n.indexOf("system-shutdown") === 0)
            return "power_settings_new";
        if (n.indexOf("audio-") === 0 || n.indexOf("multimedia-") === 0)
            return "volume_up";
        if (n === "application-vnd.iccprofile" || n.indexOf("preferences-color") === 0)
            return "palette";
        if (n === "stock_person" || n === "system-users" || n.indexOf("user-") === 0)
            return "person";
        if (n === "smart-card")
            return "credit_card";
        if (n === "kdiskmark")
            return "speed";
        if (n === "org.gnome.systemmonitor")
            return "monitoring";
        if (n === "dialog-password" || n === "kwalletmanager" || n.indexOf("security-") === 0 || n.indexOf("auth-") === 0)
            return "shield_lock";
        return "";
    }
    readonly property string nativeIcon: win.f && win.f.iconName ? nativeIconFor(win.f.iconName) : ""

    function submit() {
        if (!f || busy || field.text.length === 0)
            return;
        busy = true;
        f.submit(field.text);
        field.text = "";
    }
    function cancel() {
        if (f && shown)
            f.cancelAuthenticationRequest();
    }
    function nextIdentity() {
        if (!f || idCount < 2)
            return;
        let i = 0;
        for (; i < idCount; i++)
            if (ids[i] === who)
                break;
        f.selectedIdentity = ids[(i + 1) % idCount];
    }
    function _take(n) {
        f = n;
        busy = false;
        failed = false;
        details = false;
        field.text = "";
    }

    onFlowChanged: {
        if (!flow)
            return;
        screen = Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0];
        if (!f || openS.value < 0.5) {
            _take(flow);
        } else if (flow !== f) {
            swap.next = flow;
            swap.restart();
        }
        field.forceActiveFocus();
        pollCaps();
    }

    Connections {
        target: win.f
        ignoreUnknownSignals: true
        function onAuthenticationFailed() {
            win.busy = false;
            win.failed = true;
            pill.shake();
        }
        function onIsResponseRequiredChanged() {
            if (win.f.isResponseRequired)
                win.busy = false;
        }
    }

    property real _k: 1
    SequentialAnimation {
        id: swap
        property var next: null
        NumberAnimation { target: win; property: "_k"; to: 0; duration: 90; easing.type: Easing.InQuad }
        ScriptAction { script: win._take(swap.next) }
        NumberAnimation { target: win; property: "_k"; to: 1; duration: 220; easing.type: Easing.OutQuad }
    }

    // ---- Caps Lock LED watcher ----
    Process {
        id: capsProc
        command: ["sh", "-c", "cat /sys/class/leds/*capslock/brightness 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: win.capsOn = text.split(/\s+/).some(v => v === "1")
        }
    }
    function pollCaps() {
        if (!capsProc.running)
            capsProc.running = true;
    }
    Timer {
        interval: 400
        repeat: true
        running: win.shown
        onTriggered: win.pollCaps()
    }
    Timer { id: capsSoon; interval: 60; onTriggered: win.pollCaps() }

    SpringValue {
        id: openS
        target: win.shown ? 1 : 0
        stiffness: win.shown ? 380 : 700
        ratio: win.shown ? 0.74 : 1
        epsilon: 0.002
    }

    visible: shown || openS.value > 0.01
    color: "transparent"
    anchors { left: true; right: true; top: true; bottom: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "quickshell:polkit"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    // ---- flat scrim: takes every click and scroll, answers none ----
    Rectangle {
        anchors.fill: parent
        color: Colors.scrim
        opacity: 0.42 * Math.min(1, openS.value)
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onPressed: field.forceActiveFocus()
            onWheel: w => w.accepted = true
        }
    }

    // invisible field that holds keyboard focus while the dialog is up
    TextInput {
        id: field
        width: 0
        height: 0
        opacity: 0
        echoMode: win.f && win.f.responseVisible ? TextInput.Normal : TextInput.Password
        enabled: win.shown && !win.busy
        onTextChanged: if (text.length > 0) win.failed = false
        Keys.onPressed: e => {
            if (e.key === Qt.Key_CapsLock)
                capsSoon.restart();
        }
        Keys.onReturnPressed: win.submit()
        Keys.onEnterPressed: win.submit()
        Keys.onEscapePressed: win.cancel()
    }

    SpringValue {
        id: sizeH
        target: body.implicitHeight + 40
        stiffness: 500
        ratio: 0.92
        epsilon: 0.5
        instant: !win.shown
    }

    Item {
        anchors.centerIn: parent
        width: card.width
        height: card.height
        scale: 0.9 + 0.1 * openS.value
        opacity: Math.max(0, Math.min(1, openS.value / 0.45))

        Elevation {
            anchors.fill: card
            radius: card.radius
            level: 3
        }
        Rectangle {
            id: card
            width: Math.max(340, Math.min(520, win.width - 96))
            height: Math.round(sizeH.value)
            radius: Motion.shapeExtraExtraLarge
            color: Colors.surface_container_high
            clip: true

            MouseArea {
                anchors.fill: parent
                onPressed: field.forceActiveFocus()
                onWheel: w => w.accepted = true
            }

            ColumnLayout {
                id: body
                x: 20
                y: 20
                width: parent.width - 40
                spacing: 0

                // ---- Vivid Color-Blocked Hero Header Band ----
                Rectangle {
                    id: heroBand
                    Layout.fillWidth: true
                    implicitHeight: heroRow.implicitHeight + 36
                    radius: Motion.shapeExtraLarge
                    color: win.failed ? Colors.error_container : Colors.primary_container
                    Behavior on color { ColorFade {} }

                    readonly property color fg: win.failed ? Colors.on_error_container : Colors.on_primary_container

                    RowLayout {
                        id: heroRow
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 20
                        anchors.rightMargin: 20
                        spacing: 18
                        opacity: win._k
                        transform: Translate { y: (1 - win._k) * 6 }

                        // Sculptural morphing shield medallion
                        ShapeBadge {
                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredWidth: 66
                            Layout.preferredHeight: 66
                            width: 66
                            height: 66
                            calmRest: false
                            shapeRest: win.failed ? "cookie4"
                                : win.typing ? "flower"
                                : "cookie9"
                            shapeActive: "sunny"
                            active: win.busy
                            spinning: win.busy
                            spinSpeed: 36
                            color: win.failed ? Colors.error : Colors.primary

                            Image {
                                id: appIcon
                                anchors.centerIn: parent
                                width: 28
                                height: 28
                                sourceSize: Qt.size(56, 56)
                                source: win.f && win.f.iconName && win.nativeIcon === "" ? "image://icon/" + win.f.iconName : ""
                                visible: !win.failed && win.nativeIcon === "" && status === Image.Ready
                            }
                            Icon {
                                anchors.centerIn: parent
                                visible: !appIcon.visible
                                name: win.failed ? "error" : (win.nativeIcon !== "" ? win.nativeIcon : "shield_lock")
                                size: 30
                                color: win.failed ? Colors.on_error : Colors.on_primary
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 6

                            // High-chroma eyebrow badge
                            Rectangle {
                                height: 24
                                width: 10 + eyebrowText.implicitWidth + 10
                                radius: height / 2
                                color: win.failed ? Colors.error : Colors.primary
                                Behavior on color { ColorFade {} }
                                StyledText {
                                    id: eyebrowText
                                    anchors.centerIn: parent
                                    role: "labelSmall"
                                    preset: "eyebrow"
                                    emphasized: true
                                    color: win.failed ? Colors.on_error : Colors.on_primary
                                    text: win.failed ? "TRY AGAIN" : "AUTHORIZATION"
                                }
                            }

                            StyledText {
                                Layout.fillWidth: true
                                role: "headlineSmall"
                                preset: "editorial"
                                emphasized: true
                                color: heroBand.fg
                                text: "Authentication required"
                            }

                            StyledText {
                                Layout.fillWidth: true
                                role: "bodyMedium"
                                wrapMode: Text.Wrap
                                color: Qt.alpha(heroBand.fg, 0.85)
                                text: win.f && win.f.message ? win.f.message : "An app wants to make a change that needs your password."
                            }
                        }
                    }
                }

                // ---- Account pill (shows active identity; tap to switch when >1) ----
                Collapse {
                    Layout.fillWidth: true
                    open: win.whoLabel !== ""
                    gap: 14
                    frameSpring: true

                    Item {
                        implicitWidth: body.width
                        implicitHeight: 44

                        Rectangle {
                            id: accountPill
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            height: 44
                            width: 10 + accRow.implicitWidth + 18
                            radius: height / 2
                            color: Colors.secondary_container
                            clip: true

                            Row {
                                id: accRow
                                anchors.verticalCenter: parent.verticalCenter
                                x: 8
                                spacing: 10

                                ShapeBadge {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 28
                                    height: 28
                                    shapeRest: "cookie4"
                                    color: Colors.secondary
                                    StyledText {
                                        anchors.centerIn: parent
                                        role: "labelLarge"
                                        emphasized: true
                                        color: Colors.on_secondary
                                        text: win.whoLabel.length > 0 ? win.whoLabel.charAt(0).toUpperCase() : "?"
                                    }
                                }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "titleSmall"
                                    emphasized: true
                                    color: Colors.on_secondary_container
                                    text: win.whoLabel
                                }
                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: win.idCount > 1
                                    name: "switch_account"
                                    size: 18
                                    color: Colors.on_secondary_container
                                }
                            }

                            StateLayer {
                                tint: Colors.on_secondary_container
                                hovered: accMouse.containsMouse && win.idCount > 1
                                pressed: accMouse.pressed && win.idCount > 1
                            }
                            MouseArea {
                                id: accMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: win.idCount > 1 ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: {
                                    if (win.idCount > 1)
                                        win.nextIdentity();
                                    field.forceActiveFocus();
                                }
                            }
                        }

                        // Details toggle pill on the trailing edge of the account row
                        Clickable {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            implicitWidth: 14 + detRow.implicitWidth + 12
                            implicitHeight: 36
                            color: win.details ? Colors.tertiary_container : Colors.surface_container_highest
                            contentColor: win.details ? Colors.on_tertiary_container : Colors.on_surface_variant
                            onClicked: {
                                win.details = !win.details;
                                field.forceActiveFocus();
                            }
                            Row {
                                id: detRow
                                anchors.centerIn: parent
                                spacing: 4
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "labelLarge"
                                    preset: "badge"
                                    emphasized: true
                                    active: win.details
                                    color: win.details ? Colors.on_tertiary_container : Colors.on_surface_variant
                                    text: "Details"
                                }
                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: "expand_more"
                                    size: 18
                                    color: win.details ? Colors.on_tertiary_container : Colors.on_surface_variant
                                    rotation: win.details ? 180 : 0
                                    Behavior on rotation { Spring {} }
                                }
                            }
                        }
                    }
                }

                // ---- Expandable Details drawer ----
                Collapse {
                    Layout.fillWidth: true
                    open: win.details
                    gap: 10
                    frameSpring: true
                    Rectangle {
                        implicitHeight: detCol.implicitHeight + 24
                        radius: Motion.shapeLarge
                        color: Colors.surface_container_highest
                        Column {
                            id: detCol
                            x: 16
                            y: 12
                            width: parent.width - 32
                            spacing: 8
                            Repeater {
                                model: [
                                    ["ACTION", win.f ? win.f.actionId || "" : ""],
                                    ["ACCOUNT", win.who ? (win.who.isGroup ? "group " : "") + (win.who.name || "") : ""]
                                ]
                                delegate: Column {
                                    required property var modelData
                                    width: detCol.width
                                    visible: modelData[1] !== ""
                                    spacing: 2
                                    StyledText {
                                        role: "labelSmall"
                                        emphasized: true
                                        color: Colors.primary
                                        text: modelData[0]
                                    }
                                    StyledText {
                                        width: parent.width
                                        role: "bodyMedium"
                                        wrapMode: Text.WrapAnywhere
                                        color: Colors.on_surface
                                        text: modelData[1]
                                    }
                                }
                            }
                        }
                    }
                }

                // ---- Kinetic Password Dock ----
                PasswordPill {
                    id: pill
                    Layout.topMargin: 16
                    Layout.fillWidth: true
                    implicitHeight: 64
                    text: field.text
                    busy: win.busy
                    failed: win.failed
                    reveal: !!win.f && win.f.responseVisible
                    placeholder: win.prompt
                    onSubmitted: win.submit()
                }

                // ---- High-chroma Caps Lock pill ----
                Collapse {
                    Layout.fillWidth: true
                    open: win.capsOn && win.shown
                    gap: 12
                    frameSpring: true
                    Item {
                        implicitHeight: 36
                        Rectangle {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            height: 36
                            width: 14 + capsRow.implicitWidth + 16
                            radius: height / 2
                            color: Colors.tertiary
                            Row {
                                id: capsRow
                                anchors.centerIn: parent
                                spacing: 8
                                Icon { anchors.verticalCenter: parent.verticalCenter; name: "keyboard_capslock"; size: 18; color: Colors.on_tertiary }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "labelLarge"
                                    preset: "badge"
                                    emphasized: true
                                    color: Colors.on_tertiary
                                    text: "Caps Lock is on"
                                }
                            }
                        }
                    }
                }

                // ---- Polkit supplementary line ----
                Collapse {
                    id: supp
                    Layout.fillWidth: true
                    readonly property string msg: win.f && win.f.supplementaryMessage ? win.f.supplementaryMessage : ""
                    open: msg !== "" && !win.failed
                    gap: 10
                    StyledText {
                        role: "bodySmall"
                        wrapMode: Text.Wrap
                        color: win.f && win.f.supplementaryIsError ? Colors.error : Colors.on_surface_variant
                        text: supp.msg
                    }
                }

                // ---- Action Footer ----
                RowLayout {
                    Layout.topMargin: 20
                    Layout.fillWidth: true
                    spacing: 10

                    Item { Layout.fillWidth: true }

                    Button {
                        style: "tonal"
                        text: "Cancel"
                        onClicked: win.cancel()
                    }
                    Button {
                        style: "filled"
                        icon: "check"
                        text: "Authenticate"
                        enabled: field.text.length > 0 && !win.busy
                        onClicked: win.submit()
                    }
                }
            }
        }
    }
}
