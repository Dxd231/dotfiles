pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

// Minimal, mature Material 3 Expressive SDDM greeter (distinct from the lock screen):
// quiet top time/date pill, centered floating login card (tonal user header with cookie9
// badge, password pill + submit button, collapsible Caps Lock warning, compact session
// switcher), and a bottom floating power pill.
FocusScope {
    id: view

    property var date: new Date()
    property string buffer: ""
    property bool failed: false
    property bool busy: false
    property bool unlocking: false
    readonly property bool capsOn: keyboard.capsLock

    // ---- users and sessions (SDDM models mirrored into plain arrays) ----
    property var users: []
    property var sessions: []
    property int userIndex: Math.max(0, userModel.lastIndex)
    property int sessionIndex: Math.max(0, sessionModel.lastIndex)
    readonly property string userName: users[userIndex] ? users[userIndex].name : ""
    readonly property string userLabel: users[userIndex] ? (users[userIndex].real || users[userIndex].name) : ""
    readonly property string sessionName: sessions[sessionIndex] || ""

    Repeater {
        model: userModel
        delegate: Item {
            required property int index
            required property string name
            required property string realName
            Component.onCompleted: {
                const u = view.users.slice();
                u[index] = { name: name, real: realName };
                view.users = u;
            }
        }
    }
    Repeater {
        model: sessionModel
        delegate: Item {
            required property int index
            required property string name
            Component.onCompleted: {
                const s = view.sessions.slice();
                s[index] = name;
                view.sessions = s;
            }
        }
    }

    // ---- entrance, unlock, and error shake (100 Hz SpringValue) ----
    property bool shown: false
    Component.onCompleted: {
        shown = true;
        forceActiveFocus();
    }
    SpringValue {
        id: enterSpring
        target: view.shown ? 1 : 0
        stiffness: 380
        ratio: 0.8
        epsilon: 0.001
    }
    SpringValue {
        id: shakeSpring
        target: 0
        stiffness: 900
        ratio: 0.28
        epsilon: 0.1
    }
    property real unlockFade: view.unlocking ? 0 : 1
    Behavior on unlockFade { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }

    readonly property real stageOpacity: Math.min(1, enterSpring.value) * view.unlockFade

    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: view.date = new Date()
    }

    // ---- authentication ----
    function submit() {
        if (busy || unlocking || buffer.length === 0 || userName === "")
            return;
        busy = true;
        failed = false;
        sddm.login(userName, buffer, sessionIndex);
    }
    Connections {
        target: sddm
        function onLoginFailed() {
            view.busy = false;
            view.failed = true;
            view.buffer = "";
            shakeSpring.jump(16);
            shakeSpring.target = 0;
        }
        function onLoginSucceeded() {
            view.busy = false;
            view.unlocking = true;
        }
    }

    Keys.onPressed: event => {
        if (view.busy || view.unlocking)
            return;
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            view.submit();
        } else if (event.key === Qt.Key_Backspace) {
            view.buffer = event.modifiers & Qt.ControlModifier ? "" : view.buffer.slice(0, -1);
        } else if (event.key === Qt.Key_Escape) {
            view.buffer = "";
            view.failed = false;
        } else if (event.text.length > 0 && event.text.charCodeAt(0) >= 32 && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier))) {
            if (view.failed)
                view.failed = false;
            view.buffer += event.text;
        }
    }

    // Clicking anywhere on the canvas keeps keyboard focus on the greeter
    MouseArea {
        anchors.fill: parent
        onClicked: view.forceActiveFocus()
    }

    // ---- quiet top time & date pill ----
    Item {
        anchors.top: parent.top
        anchors.topMargin: 32
        anchors.horizontalCenter: parent.horizontalCenter
        width: clockPill.width
        height: clockPill.height
        opacity: view.stageOpacity

        Elevation { anchors.fill: clockPill; radius: clockPill.radius; level: 2 }
        Rectangle {
            id: clockPill
            height: 40
            width: 18 + clockRow.implicitWidth + 18
            radius: height / 2
            color: Colors.surface_container_high

            Row {
                id: clockRow
                anchors.centerIn: parent
                spacing: 8
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "titleMedium"
                    emphasized: true
                    color: Colors.on_surface
                    font.features: ({ "tnum": 1 })
                    text: Qt.formatDateTime(view.date, "HH:mm")
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "labelLarge"
                    color: Colors.on_surface_variant
                    text: "·"
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "labelLarge"
                    color: Colors.on_surface_variant
                    text: Qt.formatDateTime(view.date, "ddd, d MMM")
                }
            }
        }
    }

    // ---- centered floating M3E login card ----
    Item {
        id: cardWrap
        width: Math.min(parent.width - 48, 408)
        height: card.implicitHeight
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -12
        opacity: view.stageOpacity
        scale: 0.94 + 0.06 * enterSpring.value
        transform: Translate { x: shakeSpring.value }

        Elevation {
            anchors.fill: card
            radius: card.radius
            level: 3
        }
        Rectangle {
            id: card
            width: parent.width
            implicitHeight: cardCol.implicitHeight
            height: implicitHeight
            radius: Motion.shapeExtraLarge
            color: Colors.surface_container_low
            MouseArea {
                anchors.fill: parent
                onClicked: view.forceActiveFocus()
            }

            Column {
                id: cardCol
                width: parent.width
                spacing: 0

                // ---- full-bleed tonal user header ----
                Rectangle {
                    width: parent.width
                    height: headerRow.implicitHeight + 44
                    topLeftRadius: Motion.shapeExtraLarge
                    topRightRadius: Motion.shapeExtraLarge
                    bottomLeftRadius: 0
                    bottomRightRadius: 0
                    color: Colors.surface_container_high

                    RowLayout {
                        id: headerRow
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 24
                        anchors.rightMargin: 20
                        spacing: 16

                        ShapeBadge {
                            Layout.preferredWidth: 52
                            Layout.preferredHeight: 52
                            Layout.alignment: Qt.AlignVCenter
                            shapeRest: "cookie9"
                            shapeActive: "cookie9"
                            calmRest: false
                            ownHover: false
                            color: view.failed ? Colors.error_container
                                : view.unlocking ? Colors.tertiary_container
                                : Colors.primary_container
                            Icon {
                                anchors.centerIn: parent
                                size: 24
                                name: view.failed ? "error" : view.unlocking ? "check" : "person"
                                color: view.failed ? Colors.on_error_container
                                    : view.unlocking ? Colors.on_tertiary_container
                                    : Colors.on_primary_container
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 2
                            SwapText {
                                Layout.fillWidth: true
                                role: "headlineSmall"
                                preset: "editorial"
                                emphasized: true
                                jp: true
                                elide: Text.ElideRight
                                color: Colors.on_surface
                                value: view.userLabel || "Sign in"
                            }
                            StyledText {
                                Layout.fillWidth: true
                                role: "labelMedium"
                                emphasized: view.failed
                                color: view.failed ? Colors.error
                                    : view.unlocking ? Colors.tertiary
                                    : Colors.on_surface_variant
                                text: view.failed ? "Wrong password"
                                    : view.unlocking ? "Welcome back"
                                    : view.busy ? "Signing in…"
                                    : "Enter password"
                            }
                        }

                        IconButton {
                            visible: view.users.length > 1
                            Layout.alignment: Qt.AlignVCenter
                            icon: "swap_horiz"
                            style: "tonal"
                            onClicked: {
                                view.userIndex = (view.userIndex + 1) % view.users.length;
                                view.failed = false;
                                view.forceActiveFocus();
                            }
                            Tooltip { text: "Switch user" }
                        }
                    }
                }

                // ---- login body ----
                Column {
                    width: parent.width
                    padding: 24
                    topPadding: 20
                    bottomPadding: 22
                    spacing: 12

                    // Password pill + submit button
                    RowLayout {
                        width: parent.width - 48
                        spacing: 10

                        Rectangle {
                            id: pwPill
                            Layout.fillWidth: true
                            Layout.preferredHeight: 56
                            radius: height / 2
                            color: view.failed ? Colors.error_container : Colors.surface_container_highest
                            Behavior on color { ColorFade {} }
                            clip: true

                            StyledText {
                                anchors.left: parent.left
                                anchors.leftMargin: 20
                                anchors.verticalCenter: parent.verticalCenter
                                role: "bodyLarge"
                                color: view.failed ? Colors.on_error_container : Colors.on_surface_variant
                                opacity: view.buffer.length === 0 ? 0.8 : 0
                                Behavior on opacity { Fade {} }
                                text: "Password"
                            }

                            Row {
                                id: dotsRow
                                anchors.left: parent.left
                                anchors.leftMargin: 20
                                anchors.right: parent.right
                                anchors.rightMargin: 20
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 7
                                clip: true

                                Repeater {
                                    model: Math.min(view.buffer.length, 22)
                                    delegate: Item {
                                        width: 9
                                        height: 9
                                        property bool born: false
                                        Component.onCompleted: born = true
                                        SpringValue {
                                            id: dotPop
                                            target: parent.born ? 1 : 0
                                            stiffness: 800
                                            ratio: 0.6
                                            epsilon: 0.005
                                        }
                                        Rectangle {
                                            anchors.centerIn: parent
                                            width: 9
                                            height: 9
                                            radius: width / 2
                                            scale: dotPop.value
                                            color: view.failed ? Colors.on_error_container : Colors.on_surface
                                        }
                                    }
                                }
                            }
                        }

                        // Submit / loading / success button
                        Item {
                            Layout.preferredWidth: 56
                            Layout.preferredHeight: 56

                            IconButton {
                                anchors.fill: parent
                                size: "m"
                                visible: !view.busy
                                enabled: view.buffer.length > 0 && !view.unlocking
                                style: "filled"
                                icon: view.unlocking ? "check" : "arrow_forward"
                                color: view.unlocking ? Colors.tertiary
                                    : view.buffer.length > 0 ? Colors.primary
                                    : Colors.surface_container_highest
                                contentColor: view.unlocking ? Colors.on_tertiary
                                    : view.buffer.length > 0 ? Colors.on_primary
                                    : Colors.on_surface_variant
                                onClicked: view.submit()
                                Tooltip { text: "Sign in" }
                            }

                            Rectangle {
                                anchors.fill: parent
                                visible: view.busy
                                radius: height / 2
                                color: Colors.primary_container
                                LoadingIndicator {
                                    anchors.centerIn: parent
                                    width: 28
                                    height: 28
                                    running: view.busy
                                    contained: false
                                    color: Colors.on_primary_container
                                }
                            }
                        }
                    }

                    // Collapsible Caps Lock warning
                    Collapse {
                        width: parent.width - 48
                        open: view.capsOn
                        frameSpring: true

                        Rectangle {
                            width: parent.width
                            height: 36
                            radius: height / 2
                            color: Colors.error_container

                            Row {
                                anchors.centerIn: parent
                                spacing: 8
                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: "keyboard_capslock"
                                    size: 16
                                    color: Colors.on_error_container
                                }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "labelMedium"
                                    emphasized: true
                                    color: Colors.on_error_container
                                    text: "Caps Lock is on"
                                }
                            }
                        }
                    }

                    // Compact session selector row
                    Clickable {
                        visible: view.sessions.length > 0
                        width: parent.width - 48
                        height: 44
                        restRadius: Motion.shapeLarge
                        pressedRadius: Motion.shapeMedium
                        color: Colors.surface_container_high
                        contentColor: Colors.on_surface
                        enabled: view.sessions.length > 1
                        onClicked: {
                            view.sessionIndex = (view.sessionIndex + 1) % view.sessions.length;
                            view.forceActiveFocus();
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            spacing: 10

                            Icon {
                                Layout.alignment: Qt.AlignVCenter
                                name: "desktop_windows"
                                size: 18
                                color: Colors.primary
                            }
                            SwapText {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                role: "labelLarge"
                                emphasized: true
                                elide: Text.ElideRight
                                color: Colors.on_surface
                                value: view.sessionName
                            }
                            Icon {
                                visible: view.sessions.length > 1
                                Layout.alignment: Qt.AlignVCenter
                                name: "swap_horiz"
                                size: 18
                                color: Colors.on_surface_variant
                            }
                        }
                    }
                }
            }
        }
    }

    // ---- bottom floating power toolbar ----
    Item {
        visible: sddm.canSuspend || sddm.canReboot || sddm.canPowerOff
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 32
        anchors.horizontalCenter: parent.horizontalCenter
        width: toolbar.width
        height: toolbar.height
        opacity: view.stageOpacity

        Elevation { anchors.fill: toolbar; radius: toolbar.radius; level: 2 }
        Rectangle {
            id: toolbar
            width: 8 + actions.implicitWidth + 8
            height: 56
            radius: height / 2
            color: Colors.surface_container_high

            Row {
                id: actions
                anchors.centerIn: parent
                spacing: 4
                IconButton {
                    icon: "bedtime"
                    style: "tonal"
                    color: Colors.tertiary_container
                    contentColor: Colors.on_tertiary_container
                    visible: sddm.canSuspend
                    onClicked: sddm.suspend()
                    Tooltip { text: "Suspend" }
                }
                IconButton {
                    icon: "restart_alt"
                    style: "tonal"
                    visible: sddm.canReboot
                    onClicked: sddm.reboot()
                    Tooltip { text: "Restart" }
                }
                IconButton {
                    icon: "power_settings_new"
                    style: "tonal"
                    color: Colors.error_container
                    contentColor: Colors.on_error_container
                    visible: sddm.canPowerOff
                    onClicked: sddm.powerOff()
                    Tooltip { text: "Power off" }
                }
            }
        }
    }
}
