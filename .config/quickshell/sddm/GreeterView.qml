pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

// Full-canvas Material 3 Expressive poster twin of Modules/LockView.qml for SDDM:
// Left hero column: Date pill, monumental morphing AnalogClock + docked digital HH:MM badge,
// editorial Japanese greeting pill.
// Right command deck: kinetic morphing password dock + trailing status/submit medallion,
// collapsible Caps Lock pill, and vivid color-blocked User & Session bento cards.
// Authentication goes through SDDM instead of PAM.
FocusScope {
    id: view

    property var date: new Date()
    property string buffer: ""
    property bool failed: false
    property bool busy: false
    property bool unlocking: false
    property int keyTick: 0
    readonly property bool capsOn: keyboard.capsLock

    // ---- users and sessions (SDDM models, mirrored into plain arrays for the cards) ----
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

    // ---- entrance and unlock (100 Hz SpringValue) ----
    property bool shown: false
    Component.onCompleted: {
        shown = true;
        forceActiveFocus();
    }
    readonly property real enter: enterSpring.value
    SpringValue {
        id: enterSpring
        target: view.shown ? 1 : 0
        stiffness: 220
        ratio: 0.78
        epsilon: 0.001
    }
    property real unlockT: unlocking ? 1 : 0
    Behavior on unlockT { NumberAnimation { duration: 640; easing.type: Easing.InOutQuad } }
    readonly property real unlockPop: popSpring.value
    SpringValue {
        id: popSpring
        target: view.unlocking ? 1 : 0
        stiffness: 180
        ratio: 0.52
        epsilon: 0.001
    }

    // ---- keystroke pulse ----
    readonly property real amp: ampSpring.value
    SpringValue {
        id: ampSpring
        target: 3
        stiffness: Motion.landingStiffness
        ratio: Motion.landingRatio
    }
    function kick(to) {
        ampSpring.jump(to);
        ampSpring.target = 3;
    }
    onKeyTickChanged: kick(9)
    onFailedChanged: if (failed) kick(14)

    readonly property bool typing: view.buffer.length > 0
    readonly property real stageOpacity: Math.min(1, view.enter) * (1 - Math.max(0, Math.min(1, (view.unlockT - 0.3) / 0.7)))

    Timer {
        interval: 250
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
            view.keyTick++;
        } else if (event.key === Qt.Key_Escape) {
            view.buffer = "";
            view.failed = false;
        } else if (event.text.length > 0 && event.text.charCodeAt(0) >= 32 && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier))) {
            if (view.failed)
                view.failed = false;
            view.buffer += event.text;
            view.keyTick++;
        }
    }

    ShapeField {
        anchors.fill: parent
        enter: view.enter
        keyTick: view.keyTick
        failed: view.failed
        unlockT: view.unlockT
    }

    // ---- asymmetric full-canvas poster stage ----
    RowLayout {
        id: stage
        width: Math.min(parent.width - 140, 1280)
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: -36
        spacing: 56
        opacity: view.stageOpacity
        scale: 0.92 + 0.08 * view.enter

        // ========= LEFT HERO COLUMN =========
        Column {
            id: heroCol
            Layout.preferredWidth: 500
            Layout.alignment: Qt.AlignVCenter
            spacing: 20

            // ---- date pill ----
            Item {
                anchors.horizontalCenter: parent.horizontalCenter
                height: 44
                width: datePill.width
                Elevation { anchors.fill: datePill; radius: datePill.height / 2; level: 2 }
                Rectangle {
                    id: datePill
                    height: 44
                    width: 18 + dateRow.implicitWidth + 18
                    radius: height / 2
                    color: Colors.secondary_container
                    Row {
                        id: dateRow
                        anchors.centerIn: parent
                        spacing: 8
                        Icon { anchors.verticalCenter: parent.verticalCenter; name: "lock"; size: 20; color: Colors.on_secondary_container }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "titleMedium"
                            emphasized: true
                            color: Colors.on_secondary_container
                            text: Qt.formatDateTime(view.date, "dddd, d MMMM")
                        }
                    }
                }
            }

            // ---- sculptural morphing AnalogClock + docked digital HH:MM badge ----
            Item {
                id: clockStage
                anchors.horizontalCenter: parent.horizontalCenter
                width: 432
                height: 432
                scale: 1 + 0.22 * view.unlockPop

                AnalogClock {
                    anchors.centerIn: parent
                    width: 420
                    height: 420
                    date: view.date
                    pulse: Math.max(0, Math.min(1, (view.amp - 3) / 11))
                    typing: view.typing
                    failed: view.failed
                    unlocking: view.unlocking
                    accent: view.unlocking ? Colors.on_tertiary_container : Colors.on_primary_container
                }

                Item {
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.rightMargin: -6
                    anchors.bottomMargin: 8
                    width: digitalBadge.width
                    height: digitalBadge.height
                    scale: 1 + 0.04 * Math.max(0, Math.min(1, (view.amp - 3) / 11))

                    Elevation { anchors.fill: digitalBadge; radius: digitalBadge.radius; level: 3 }
                    Rectangle {
                        id: digitalBadge
                        height: 76
                        width: 24 + digitalTimeText.implicitWidth + 24
                        radius: Motion.shapeExtraLarge
                        color: view.failed ? Colors.error
                            : view.unlocking ? Colors.tertiary
                            : Colors.primary
                        Behavior on color { ColorFade {} }

                        StyledText {
                            id: digitalTimeText
                            anchors.centerIn: parent
                            role: "displayMedium"
                            emphasized: true
                            color: view.failed ? Colors.on_error
                                : view.unlocking ? Colors.on_tertiary
                                : Colors.on_primary
                            font.features: ({ "tnum": 1 })
                            text: Qt.formatDateTime(view.date, "HH:mm")
                            Behavior on color { ColorFade {} }
                        }
                    }
                }
            }

            // ---- editorial Japanese greeting pill ----
            Item {
                anchors.horizontalCenter: parent.horizontalCenter
                width: greetPill.width
                height: greetPill.height
                Appear { delay: 80; lift: 14 }
                Elevation { anchors.fill: greetPill; radius: greetPill.radius; level: 2 }
                Rectangle {
                    id: greetPill
                    height: greetText.implicitHeight + 22
                    width: 28 + greetText.implicitWidth + 28
                    radius: Motion.shapeExtraLarge
                    color: Colors.surface_container_high

                    StyledText {
                        id: greetText
                        anchors.centerIn: parent
                        jp: true
                        role: "headlineMedium"
                        emphasized: true
                        color: Colors.on_surface
                        text: {
                            const h = view.date.getHours();
                            const hello = h >= 5 && h < 11 ? "おはよう" : h >= 11 && h < 18 ? "こんにちは" : "こんばんは";
                            return view.userLabel ? hello + "、" + view.userLabel : hello;
                        }
                    }
                }
            }
        }

        // ========= RIGHT COMMAND & BENTO DECK =========
        ColumnLayout {
            id: rightDeck
            Layout.fillWidth: true
            Layout.maximumWidth: 620
            Layout.alignment: Qt.AlignVCenter
            spacing: 0

            // ---- Kinetic Password Dock ----
            Item {
                id: pwDockHolder
                Layout.fillWidth: true
                Layout.preferredHeight: 76
                Appear { delay: 120; lift: 16 }

                readonly property color dockBg: view.failed ? Colors.error_container
                    : view.unlocking ? Colors.tertiary_container
                    : (view.typing || view.busy) ? Colors.primary_container
                    : Colors.surface_container_high
                readonly property color dockInk: view.failed ? Colors.on_error_container
                    : view.unlocking ? Colors.on_tertiary_container
                    : (view.typing || view.busy) ? Colors.on_primary_container
                    : Colors.on_surface_variant

                SpringValue {
                    id: pwRadiusSpring
                    target: (view.typing || view.busy || view.unlocking) ? Motion.shapeExtraLarge : 38
                    stiffness: 420
                    ratio: 0.72
                }

                Elevation { anchors.fill: pwBox; radius: pwBox.radius; level: 3 }
                Rectangle {
                    id: pwBox
                    anchors.fill: parent
                    radius: pwRadiusSpring.value
                    color: pwDockHolder.dockBg
                    Behavior on color { ColorFade {} }

                    transform: Translate { id: shake }
                    SequentialAnimation {
                        id: shakeAnim
                        NumberAnimation { target: shake; property: "x"; to: -16; duration: 45; easing.type: Easing.OutQuad }
                        NumberAnimation { target: shake; property: "x"; to: 16; duration: 55; easing.type: Easing.InOutQuad }
                        NumberAnimation { target: shake; property: "x"; to: -11; duration: 55; easing.type: Easing.InOutQuad }
                        NumberAnimation { target: shake; property: "x"; to: 11; duration: 55; easing.type: Easing.InOutQuad }
                        NumberAnimation { target: shake; property: "x"; to: 0; duration: 60; easing.type: Easing.OutQuad }
                    }
                    Connections {
                        target: view
                        function onFailedChanged() {
                            if (view.failed)
                                shakeAnim.restart();
                        }
                    }

                    Item {
                        anchors.left: parent.left
                        anchors.right: statusMedallion.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        anchors.leftMargin: 28
                        anchors.rightMargin: 16
                        clip: true

                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            visible: !view.busy && !view.unlocking
                            Repeater {
                                model: 20
                                delegate: Item {
                                    id: slot
                                    required property int index
                                    readonly property bool active: index < view.buffer.length
                                    property bool inRow: active
                                    onActiveChanged: {
                                        if (active) {
                                            collapse.stop();
                                            inRow = true;
                                        } else {
                                            collapse.restart();
                                        }
                                    }
                                    Timer {
                                        id: collapse
                                        interval: 150
                                        onTriggered: slot.inRow = false
                                    }
                                    SpringValue {
                                        id: wSpring
                                        target: slot.inRow ? 26 : 0
                                        stiffness: 500
                                        ratio: 0.78
                                    }
                                    SpringValue {
                                        id: sSpring
                                        target: slot.active ? 1 : 0.2
                                        stiffness: 520
                                        ratio: 0.52
                                    }
                                    SpringValue {
                                        id: rSpring
                                        target: slot.active ? 0 : -110
                                        stiffness: 420
                                        ratio: 0.65
                                    }
                                    width: wSpring.value
                                    height: 36

                                    MorphShape {
                                        anchors.centerIn: parent
                                        width: 22
                                        height: 22
                                        shape: ["cookie4", "flower", "clover4", "squircle", "softBurst", "cookie9", "clover8", "sunny"][slot.index % 8]
                                        fromShape: shape
                                        color: view.failed ? Colors.on_error_container
                                            : (slot.index % 2 === 0 ? Colors.on_primary_container : Colors.on_tertiary_container)
                                        opacity: slot.active ? 1 : 0
                                        scale: sSpring.value
                                        rotation: rSpring.value
                                        Behavior on opacity { Fade { speed: "fast" } }
                                    }
                                }
                            }
                        }

                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            spacing: 12
                            visible: (!view.typing && !view.busy) || view.unlocking
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                size: 22
                                name: view.unlocking ? "check" : view.failed ? "error" : "password"
                                color: pwDockHolder.dockInk
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "titleLarge"
                                emphasized: true
                                color: pwDockHolder.dockInk
                                text: view.unlocking ? "Signing in"
                                    : view.failed ? "Incorrect password"
                                    : "Enter password"
                            }
                        }

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            visible: view.busy && !view.unlocking
                            role: "titleLarge"
                            emphasized: true
                            color: pwDockHolder.dockInk
                            text: "Signing in…"
                        }
                    }

                    Item {
                        id: statusMedallion
                        anchors.right: parent.right
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        width: 52
                        height: 52

                        ShapeBadge {
                            anchors.fill: parent
                            shapeRest: view.failed ? "cookie4"
                                : view.unlocking ? "sunny"
                                : view.typing ? "cookie9"
                                : "squircle"
                            shapeActive: "flower"
                            active: view.busy
                            spinning: view.busy || view.unlocking
                            spinSpeed: 40
                            color: view.failed ? Colors.error
                                : view.unlocking ? Colors.tertiary
                                : view.typing ? Colors.primary
                                : Colors.secondary_container

                            Icon {
                                anchors.centerIn: parent
                                visible: !view.busy
                                size: 22
                                name: view.failed ? "error"
                                    : view.unlocking ? "check"
                                    : view.typing ? "arrow_forward"
                                    : "lock"
                                color: view.failed ? Colors.on_error
                                    : view.unlocking ? Colors.on_tertiary
                                    : view.typing ? Colors.on_primary
                                    : Colors.on_secondary_container
                            }
                            LoadingIndicator {
                                anchors.centerIn: parent
                                visible: view.busy
                                running: visible
                                implicitWidth: 28
                                implicitHeight: 28
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: view.typing && !view.busy ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: {
                                if (view.typing && !view.busy)
                                    view.submit();
                                view.forceActiveFocus();
                            }
                        }
                    }
                }
            }

            // ---- Collapsible high-chroma Caps Lock warning pill ----
            Collapse {
                Layout.fillWidth: true
                open: view.capsOn
                gap: 12
                frameSpring: true

                Item {
                    implicitWidth: capsPill.width
                    implicitHeight: 40
                    Rectangle {
                        id: capsPill
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        height: 40
                        width: 18 + capsRow.implicitWidth + 18
                        radius: height / 2
                        color: Colors.tertiary
                        Row {
                            id: capsRow
                            anchors.centerIn: parent
                            spacing: 8
                            Icon { anchors.verticalCenter: parent.verticalCenter; name: "keyboard_capslock"; size: 20; color: Colors.on_tertiary }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "labelLarge"
                                emphasized: true
                                color: Colors.on_tertiary
                                text: "Caps Lock is on"
                            }
                        }
                    }
                }
            }

            // ---- Vivid User & Session Bento Cards ----
            Item { Layout.preferredHeight: 16; Layout.fillWidth: true }

            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 96
                spacing: 14

                // User bento card (primary_container; tap to switch when >1 user)
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 96
                    Appear { delay: 200; lift: 14 }
                    Elevation { anchors.fill: userCard; radius: userCard.radius; level: 2 }
                    Rectangle {
                        id: userCard
                        anchors.fill: parent
                        radius: Motion.shapeExtraLarge
                        color: Colors.primary_container
                        clip: true

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 18
                            anchors.rightMargin: 18
                            spacing: 14

                            ShapeBadge {
                                Layout.alignment: Qt.AlignVCenter
                                width: 48
                                height: 48
                                shapeRest: "cookie4"
                                color: Colors.primary
                                StyledText {
                                    anchors.centerIn: parent
                                    role: "titleLarge"
                                    emphasized: true
                                    color: Colors.on_primary
                                    text: view.userLabel.length > 0 ? view.userLabel.charAt(0).toUpperCase() : "?"
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 2
                                SwapText {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    role: "titleLarge"
                                    emphasized: true
                                    jp: true
                                    color: Colors.on_primary_container
                                    value: view.userLabel || "User"
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    role: "labelLarge"
                                    color: Qt.alpha(Colors.on_primary_container, 0.78)
                                    text: view.users.length > 1 ? "Tap to switch user" : "Account"
                                }
                            }
                        }

                        StateLayer {
                            tint: Colors.on_primary_container
                            hovered: userMouse.containsMouse && view.users.length > 1
                            pressed: userMouse.pressed && view.users.length > 1
                        }
                        MouseArea {
                            id: userMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: view.users.length > 1 ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: {
                                if (view.users.length > 1)
                                    view.userIndex = (view.userIndex + 1) % view.users.length;
                                view.forceActiveFocus();
                            }
                        }
                    }
                }

                // Session bento card (tertiary_container; tap to cycle desktop session)
                Item {
                    visible: view.sessions.length > 0
                    Layout.fillWidth: true
                    Layout.preferredHeight: 96
                    Appear { delay: 270; lift: 14 }
                    Elevation { anchors.fill: sessionCard; radius: sessionCard.radius; level: 2 }
                    Rectangle {
                        id: sessionCard
                        anchors.fill: parent
                        radius: Motion.shapeExtraLarge
                        color: Colors.tertiary_container
                        clip: true

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 18
                            anchors.rightMargin: 18
                            spacing: 14

                            ShapeBadge {
                                Layout.alignment: Qt.AlignVCenter
                                width: 48
                                height: 48
                                shapeRest: "cookie9"
                                color: Colors.tertiary
                                Icon {
                                    anchors.centerIn: parent
                                    name: "desktop_windows"
                                    size: 22
                                    color: Colors.on_tertiary
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 2
                                SwapText {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    role: "titleLarge"
                                    emphasized: true
                                    color: Colors.on_tertiary_container
                                    value: view.sessionName
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    role: "labelLarge"
                                    color: Qt.alpha(Colors.on_tertiary_container, 0.78)
                                    text: view.sessions.length > 1 ? "Tap to switch session" : "Desktop"
                                }
                            }
                        }

                        StateLayer {
                            tint: Colors.on_tertiary_container
                            hovered: sessionMouse.containsMouse && view.sessions.length > 1
                            pressed: sessionMouse.pressed && view.sessions.length > 1
                        }
                        MouseArea {
                            id: sessionMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: view.sessions.length > 1 ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: {
                                if (view.sessions.length > 1)
                                    view.sessionIndex = (view.sessionIndex + 1) % view.sessions.length;
                                view.forceActiveFocus();
                            }
                        }
                    }
                }
            }
        }
    }

    // ---- power actions: floating toolbar ----
    Item {
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 36
        anchors.horizontalCenter: parent.horizontalCenter
        width: toolbar.width
        height: toolbar.height
        opacity: view.stageOpacity

        Elevation { anchors.fill: toolbar; radius: toolbar.radius; level: 3 }
        Rectangle {
            id: toolbar
            width: 8 + actions.implicitWidth + 8
            height: 64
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
                }
                IconButton {
                    icon: "restart_alt"
                    style: "tonal"
                    visible: sddm.canReboot
                    onClicked: sddm.reboot()
                }
                IconButton {
                    icon: "power_settings_new"
                    style: "tonal"
                    color: Colors.error_container
                    contentColor: Colors.on_error_container
                    visible: sddm.canPowerOff
                    onClicked: sddm.powerOff()
                }
            }
        }
    }
}
