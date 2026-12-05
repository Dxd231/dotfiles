import QtQuick
import qs
import qs.Components
import qs.Services

// Centred M3E unlock card shown in place of the file grid when a tab is at/inside ~/Vault and the vault is
// not open. Handles three states:
//   - "none": offers to launch the Create Vault flow
//   - stray plain files in ~/Vault while locked: warns and offers "Show files" to reveal them in the grid
//   - "locked" / "unlocking": password field (IME/sensitive hints), Enter to unlock, 100 Hz error shake +
//     worded error keeping focus & selection, LoadingIndicator while unlocking, and "Forgot password?" link.
Item {
    id: root

    property bool shown: false
    signal createRequested()
    signal forgotRequested()
    signal showStrayRequested()

    readonly property bool isNone: Vault.state === "none"
    readonly property bool isStray: !isNone && Vault.stray
    readonly property bool unlocking: Vault.state === "unlocking"
    property string errorText: ""
    readonly property bool hasError: errorText !== ""

    function focusField() {
        if (shown && !isNone && !isStray && !unlocking)
            pwField.forceActiveFocus();
    }

    function clearSecret() {
        pwField.text = "";
        pwField.revealed = false;
        errorText = "";
    }

    function _errorWord(code) {
        if (code === "wrong-password")
            return "Wrong password";
        if (code === "empty-password")
            return "Enter your password";
        if (code === "not-empty")
            return "Plain files in ~/Vault keep it from opening";
        if (code === "not-created")
            return "Vault hasn't been created yet";
        return String(code || "").replace(/^failed:\s*/, "") || "Couldn't unlock Vault";
    }

    function submit() {
        if (Vault.busy || Vault.open || isNone || isStray)
            return;
        const pw = pwField.text;
        if (pw.length === 0) {
            errorText = "Enter your password";
            fieldShake.fling(0, 380);
            iconWiggle.kick();
            pwField.forceActiveFocus();
            return;
        }
        errorText = "";
        Vault.unlock(pw, ok => {
            if (ok) {
                root.clearSecret();
                return;
            }
            const code = Vault.error;
            if (code === "not-empty")
                Vault.refresh();
            root.errorText = root._errorWord(code);
            fieldShake.fling(0, 420);
            iconWiggle.kick();
            pwField.forceActiveFocus();
            pwField.input.selectAll();
        });
    }

    onShownChanged: {
        if (shown) {
            errorText = "";
            Qt.callLater(focusField);
        } else {
            clearSecret();
        }
    }

    Connections {
        target: Vault
        function onOpenChanged() {
            if (Vault.open)
                root.clearSecret();
        }
        function onStateChanged() {
            if (root.shown && Vault.state === "locked" && !Vault.stray)
                Qt.callLater(root.focusField);
        }
    }

    opacity: shown ? 1 : 0
    visible: opacity > 0.01
    Behavior on opacity { Fade { speed: "default" } }

    Item {
        id: cardWrap
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -20
        width: Math.min(420, Math.max(280, root.width - 32))
        height: cardCol.implicitHeight + 56

        Appear {
            shown: root.shown
            frameSpring: true
            lift: 14
            from: 0.96
        }

        // Elevation must be a sibling before the card Rectangle and never clipped
        Elevation {
            anchors.fill: cardBg
            level: 2
            radius: cardBg.radius
        }

        Rectangle {
            id: cardBg
            anchors.fill: parent
            radius: Motion.shapeExtraLarge
            color: Colors.surface_container_high

            // swallow pointer events so clicks on the card never leak to the empty grid below
            MouseArea { anchors.fill: parent }

            Column {
                id: cardCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 28
                spacing: 16

                // Expressive morphing hero badge (or M3E LoadingIndicator while unlocking)
                Item {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 96
                    height: 96

                    Wiggle {
                        id: iconWiggle
                        amplitude: 16
                    }

                    ShapeIcon {
                        anchors.fill: parent
                        rotation: iconWiggle.value
                        shape: root.isNone ? "clover4"
                             : root.isStray ? "square"
                             : root.hasError ? "burst"
                             : root.unlocking ? "arch"
                             : "cookie9"
                        color: root.isStray || root.hasError ? Colors.error_container : Colors.primary_container
                        icon: root.isNone ? "shield_lock" : root.isStray ? "warning" : "lock"
                        iconSize: 40
                        iconColor: root.isStray || root.hasError ? Colors.on_error_container : Colors.on_primary_container
                        opacity: root.unlocking ? 0 : 1
                        scale: heroSc.value
                        Behavior on opacity { Fade {} }
                        SpringValue {
                            id: heroSc
                            target: root.unlocking ? 0.8 : 1
                            stiffness: 600
                            ratio: 0.75
                            epsilon: 0.002
                        }
                    }

                    LoadingIndicator {
                        anchors.centerIn: parent
                        contained: true
                        width: 56
                        height: 56
                        running: root.unlocking && root.visible
                        opacity: root.unlocking ? 1 : 0
                        visible: opacity > 0.01
                        Behavior on opacity { Fade {} }
                    }
                }

                // Editorial title & subtitle
                Column {
                    width: parent.width
                    spacing: 6

                    StyledText {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        role: "headlineSmall"
                        preset: "editorial"
                        emphasized: true
                        text: root.isNone ? "Set up your Vault"
                            : root.isStray ? "Vault can't open yet"
                            : root.unlocking ? "Unlocking Vault…"
                            : "Vault is locked"
                    }

                    StyledText {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        role: "bodyMedium"
                        color: Colors.on_surface_variant
                        wrapMode: Text.WordWrap
                        text: root.isNone ? "Create an encrypted folder for private files."
                            : root.isStray ? "Plain files were placed in ~/Vault while locked. Move or delete them before unlocking."
                            : "Type your password to open ~/Vault."
                    }
                }

                // Branch 1: Vault not created yet
                Button {
                    visible: root.isNone
                    width: parent.width
                    size: "m"
                    style: "filled"
                    icon: "lock"
                    text: "Set up Vault"
                    onClicked: root.createRequested()
                }

                // Branch 2: Stray plain files blocking unlock
                Button {
                    visible: root.isStray
                    width: parent.width
                    size: "m"
                    style: "filled"
                    color: Colors.error_container
                    contentColor: Colors.on_error_container
                    icon: "folder_open"
                    text: "Show files"
                    onClicked: root.showStrayRequested()
                }

                // Branch 3: Locked / unlocking password entry
                Column {
                    visible: !root.isNone && !root.isStray
                    width: parent.width
                    spacing: 12

                    TextField {
                        id: pwField
                        width: parent.width
                        label: "Password"
                        leadingIcon: "password"
                        password: true
                        enabled: !root.unlocking
                        accentColor: root.hasError ? Colors.error : Colors.primary
                        Component.onCompleted: {
                            input.inputMethodHints = Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase;
                        }
                        SpringValue {
                            id: fieldShake
                            target: 0
                            stiffness: 1400
                            ratio: 0.16
                            epsilon: 0.2
                        }
                        transform: Translate { x: fieldShake.value }
                        onAccepted: root.submit()
                        onEdited: if (root.errorText !== "") root.errorText = ""
                    }

                    Collapse {
                        width: parent.width
                        open: root.hasError
                        frameSpring: true
                        Row {
                            width: parent.width
                            spacing: 8
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                name: "warning"
                                size: 16
                                filled: true
                                color: Colors.error
                            }
                            StyledText {
                                width: parent.width - 24
                                role: "bodySmall"
                                emphasized: true
                                color: Colors.error
                                wrapMode: Text.WordWrap
                                text: root.errorText
                            }
                        }
                    }

                    Button {
                        width: parent.width
                        size: "m"
                        style: "filled"
                        icon: "lock_open"
                        text: root.unlocking ? "Unlocking…" : "Unlock"
                        enabled: !root.unlocking && pwField.text.length > 0
                        onClicked: root.submit()
                    }

                    Button {
                        anchors.horizontalCenter: parent.horizontalCenter
                        size: "s"
                        style: "text"
                        text: "Forgot password?"
                        enabled: !root.unlocking
                        onClicked: root.forgotRequested()
                    }
                }
            }
        }
    }
}
