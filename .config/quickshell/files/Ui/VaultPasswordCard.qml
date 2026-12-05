import QtQuick
import qs
import qs.Components
import qs.Services

// Modal M3E Vault password screens:
//   - mode === "change":  Change password (current password, new password twice) -> Vault.changePassword()
//   - mode === "recover": Forgot password (recovery key, new password twice) -> Vault.recover()
Item {
    id: dlg

    property bool open: false
    property string mode: "change" // "change" | "recover"
    property bool busy: false
    property string errorText: ""
    signal closed()

    readonly property bool isRecover: mode === "recover"

    function show(m) {
        mode = m === "recover" ? "recover" : "change";
        busy = false;
        errorText = "";
        _clearSecrets();
        open = true;
        Qt.callLater(() => {
            if (isRecover)
                keyField.forceActiveFocus();
            else
                oldField.forceActiveFocus();
        });
    }

    function close() {
        if (!open || busy)
            return;
        _clearSecrets();
        errorText = "";
        open = false;
        closed();
    }

    function _clearSecrets() {
        oldField.text = "";
        oldField.revealed = false;
        keyField.text = "";
        new1Field.text = "";
        new1Field.revealed = false;
        new2Field.text = "";
        new2Field.revealed = false;
    }

    function _shake(msg) {
        errorText = msg;
        shakeS.fling(0, 420);
        heroWiggle.kick();
    }

    function submit() {
        if (busy)
            return;
        const p1 = new1Field.text;
        const p2 = new2Field.text;

        if (isRecover) {
            const k = keyField.text.trim();
            if (k.length === 0) {
                _shake("Enter your recovery key");
                keyField.forceActiveFocus();
                return;
            }
            if (p1.length === 0) {
                _shake("Enter a new password");
                new1Field.forceActiveFocus();
                return;
            }
            if (p1 !== p2) {
                _shake("New passwords don't match");
                new2Field.forceActiveFocus();
                new2Field.input.selectAll();
                return;
            }
            errorText = "";
            busy = true;
            Vault.recover(k, p1, ok => {
                dlg.busy = false;
                if (ok) {
                    dlg._clearSecrets();
                    Ops.say("Vault password reset");
                    dlg.close();
                    return;
                }
                const code = Vault.error;
                if (code === "bad-key") {
                    dlg._shake("Recovery key isn't valid — check for typos");
                    keyField.forceActiveFocus();
                    keyField.input.selectAll();
                } else if (code === "empty-password") {
                    dlg._shake("Enter a new password");
                    new1Field.forceActiveFocus();
                } else {
                    dlg._shake(String(code || "").replace(/^failed:\s*/, "") || "Couldn't reset password");
                }
            });
            return;
        }

        const oldPw = oldField.text;
        if (oldPw.length === 0) {
            _shake("Enter your current password");
            oldField.forceActiveFocus();
            return;
        }
        if (p1.length === 0) {
            _shake("Enter a new password");
            new1Field.forceActiveFocus();
            return;
        }
        if (p1 !== p2) {
            _shake("New passwords don't match");
            new2Field.forceActiveFocus();
            new2Field.input.selectAll();
            return;
        }
        errorText = "";
        busy = true;
        Vault.changePassword(oldPw, p1, ok => {
            dlg.busy = false;
            if (ok) {
                dlg._clearSecrets();
                Ops.say("Vault password updated");
                dlg.close();
                return;
            }
            const code = Vault.error;
            if (code === "wrong-password") {
                dlg._shake("Current password is wrong");
                oldField.forceActiveFocus();
                oldField.input.selectAll();
            } else if (code === "empty-password") {
                dlg._shake("Enter a new password");
                new1Field.forceActiveFocus();
            } else {
                dlg._shake(String(code || "").replace(/^failed:\s*/, "") || "Couldn't change password");
            }
        });
    }

    SpringValue {
        id: openS
        target: dlg.open ? 1 : 0
        stiffness: dlg.open ? 500 : 800
        ratio: dlg.open ? 0.8 : 1
        epsilon: 0.002
    }

    visible: openS.value > 0.01

    Rectangle {
        anchors.fill: parent
        color: Qt.alpha(Colors.scrim, 0.36 * openS.value)
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onPressed: if (!dlg.busy) dlg.close()
        }
    }

    Item {
        id: cardWrap
        anchors.centerIn: parent
        width: Math.min(460, Math.max(320, dlg.width - 48))
        SpringValue {
            id: hSpring
            target: cardCol.implicitHeight + 56
            stiffness: 500
            ratio: 0.85
            epsilon: 0.5
            instant: !dlg.visible
        }
        height: hSpring.value
        opacity: Math.min(1, openS.value * 1.4)
        scale: 0.94 + 0.06 * openS.value

        Elevation {
            anchors.fill: cardBg
            level: 3
            radius: cardBg.radius
        }

        Rectangle {
            id: cardBg
            anchors.fill: parent
            radius: Motion.shapeExtraLarge
            color: Colors.surface_container_high

            MouseArea { anchors.fill: parent }

            Column {
                id: cardCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 28
                spacing: 16

                Item {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 84
                    height: 84

                    Wiggle {
                        id: heroWiggle
                        amplitude: 16
                    }

                    ShapeIcon {
                        anchors.fill: parent
                        rotation: heroWiggle.value
                        shape: dlg.errorText !== "" ? "burst" : dlg.isRecover ? "clover4" : "cookie9"
                        color: dlg.errorText !== "" ? Colors.error_container : dlg.isRecover ? Colors.tertiary_container : Colors.primary_container
                        icon: dlg.isRecover ? "key" : "password"
                        iconSize: 38
                        iconColor: dlg.errorText !== "" ? Colors.on_error_container : dlg.isRecover ? Colors.on_tertiary_container : Colors.on_primary_container
                        opacity: dlg.busy ? 0 : 1
                        Behavior on opacity { Fade {} }
                    }

                    LoadingIndicator {
                        anchors.centerIn: parent
                        contained: true
                        width: 56
                        height: 56
                        running: dlg.busy && dlg.visible
                        opacity: dlg.busy ? 1 : 0
                        visible: opacity > 0.01
                        Behavior on opacity { Fade {} }
                    }
                }

                Column {
                    width: parent.width
                    spacing: 6

                    StyledText {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        role: "headlineSmall"
                        preset: "editorial"
                        emphasized: true
                        text: dlg.isRecover ? "Reset Vault password" : "Change Vault password"
                    }

                    StyledText {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        role: "bodyMedium"
                        color: Colors.on_surface_variant
                        wrapMode: Text.WordWrap
                        text: dlg.isRecover
                            ? "Enter your recovery key and a new password. Dashes and case don't matter."
                            : "Enter your current password, then choose a new one."
                    }
                }

                Column {
                    width: parent.width
                    spacing: 12

                    SpringValue {
                        id: shakeS
                        target: 0
                        stiffness: 1400
                        ratio: 0.16
                        epsilon: 0.2
                    }
                    transform: Translate { x: shakeS.value }

                    TextField {
                        id: oldField
                        visible: !dlg.isRecover
                        width: parent.width
                        label: "Current password"
                        leadingIcon: "lock"
                        password: true
                        enabled: !dlg.busy
                        accentColor: dlg.errorText !== "" ? Colors.error : Colors.primary
                        Component.onCompleted: {
                            input.inputMethodHints = Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase;
                        }
                        onEdited: if (dlg.errorText !== "") dlg.errorText = ""
                        onAccepted: new1Field.forceActiveFocus()
                    }

                    TextField {
                        id: keyField
                        visible: dlg.isRecover
                        width: parent.width
                        label: "Recovery key"
                        leadingIcon: "key"
                        enabled: !dlg.busy
                        accentColor: dlg.errorText !== "" ? Colors.error : Colors.primary
                        Component.onCompleted: {
                            input.font.family = Typography.familyMono;
                            input.inputMethodHints = Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase;
                        }
                        onEdited: if (dlg.errorText !== "") dlg.errorText = ""
                        onAccepted: new1Field.forceActiveFocus()
                    }

                    TextField {
                        id: new1Field
                        width: parent.width
                        label: "New password"
                        leadingIcon: "password"
                        password: true
                        enabled: !dlg.busy
                        accentColor: dlg.errorText !== "" ? Colors.error : Colors.primary
                        Component.onCompleted: {
                            input.inputMethodHints = Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase;
                        }
                        onEdited: if (dlg.errorText !== "") dlg.errorText = ""
                        onAccepted: new2Field.forceActiveFocus()
                    }

                    TextField {
                        id: new2Field
                        width: parent.width
                        label: "Confirm new password"
                        leadingIcon: "password"
                        password: true
                        enabled: !dlg.busy
                        accentColor: dlg.errorText !== "" ? Colors.error : Colors.primary
                        Component.onCompleted: {
                            input.inputMethodHints = Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase;
                        }
                        onEdited: if (dlg.errorText !== "") dlg.errorText = ""
                        onAccepted: dlg.submit()
                    }
                }

                Collapse {
                    width: parent.width
                    open: dlg.errorText !== ""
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
                            text: dlg.errorText
                        }
                    }
                }

                Row {
                    anchors.right: parent.right
                    spacing: 8

                    Button {
                        size: "s"
                        style: "text"
                        text: "Cancel"
                        enabled: !dlg.busy
                        onClicked: dlg.close()
                    }
                    Button {
                        size: "s"
                        style: "filled"
                        icon: dlg.isRecover ? "key" : "check"
                        text: dlg.busy ? "Saving…" : (dlg.isRecover ? "Reset password" : "Update password")
                        enabled: !dlg.busy && new1Field.text.length > 0 && new2Field.text.length > 0 && (dlg.isRecover ? keyField.text.trim().length > 0 : oldField.text.length > 0)
                        onClicked: dlg.submit()
                    }
                }
            }
        }
    }
}
