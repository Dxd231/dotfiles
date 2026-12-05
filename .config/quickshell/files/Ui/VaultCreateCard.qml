import QtQuick
import qs
import qs.Components
import qs.Services

// Modal M3E Create Vault flow (state === "none"), stepped:
//   0: Password twice (match & non-empty) -> Vault.create()
//   1: Recovery key shown once in big mono groups, Copy (60s clipboard auto-clear), warning,
//      required "I saved it" tick -> Vault.forgetRecovery()
//   2: If Vault.legacy !== "", offer "Move .secrets into the Vault" (default on) + plain disk-recovery note,
//      then Vault.unlock() -> Vault.adopt(legacy) -> step 3 with moved count -> land in open Vault.
Item {
    id: dlg

    property bool open: false
    property var tab: null
    signal closed()
    signal finished()

    // 0 = password, 1 = recovery key, 2 = move legacy (.secrets), 3 = done (moved count)
    property int step: 0
    property bool busy: false
    property string errorText: ""
    property bool savedAck: false
    property bool copied: false
    property bool moveLegacy: true
    property int movedCount: 0

    readonly property var keyGroups: Vault.recovery ? Vault.recovery.split("-") : []
    readonly property bool canCancel: !busy && step === 0

    function show(t) {
        tab = t;
        step = 0;
        busy = false;
        errorText = "";
        savedAck = false;
        copied = false;
        moveLegacy = true;
        movedCount = 0;
        pw1.text = "";
        pw2.text = "";
        pw1.revealed = false;
        pw2.revealed = false;
        open = true;
        Qt.callLater(() => pw1.forceActiveFocus());
    }

    function close() {
        if (!open)
            return;
        _clearSecrets();
        Vault.forgetRecovery();
        open = false;
        closed();
    }

    function _clearSecrets() {
        pw1.text = "";
        pw2.text = "";
        pw1.revealed = false;
        pw2.revealed = false;
    }

    function _shake(msg) {
        errorText = msg;
        shakeS.fling(0, 420);
        heroWiggle.kick();
    }

    function submitPassword() {
        if (busy || step !== 0)
            return;
        const a = pw1.text;
        const b = pw2.text;
        if (a.length === 0) {
            _shake("Enter a password");
            pw1.forceActiveFocus();
            return;
        }
        if (a !== b) {
            _shake("Passwords don't match");
            pw2.forceActiveFocus();
            pw2.input.selectAll();
            return;
        }
        errorText = "";
        busy = true;
        Vault.create(a, ok => {
            dlg.busy = false;
            if (!ok) {
                dlg._shake(String(Vault.error || "").replace(/^failed:\s*/, "") || "Couldn't create Vault");
                return;
            }
            dlg.step = 1;
            dlg.savedAck = false;
            dlg.copied = false;
        });
    }

    function copyRecovery() {
        if (!Vault.recovery)
            return;
        Fs.copyText(Vault.recovery);
        copied = true;
        clipClearTimer.restart();
    }

    function continueFromRecovery() {
        if (busy || !savedAck)
            return;
        Vault.forgetRecovery();
        errorText = "";
        if (Vault.legacy !== "") {
            moveLegacy = true;
            step = 2;
        } else {
            _unlockAndFinish(false);
        }
    }

    function finishLegacy() {
        if (busy || step !== 2)
            return;
        _unlockAndFinish(moveLegacy && Vault.legacy !== "");
    }

    function _unlockAndFinish(doAdopt) {
        const pw = pw1.text;
        const fromPath = Vault.legacy;
        _clearSecrets();
        errorText = "";
        busy = true;
        Vault.unlock(pw, ok => {
            if (!ok) {
                dlg.busy = false;
                dlg._shake("Created Vault, but couldn't unlock it automatically");
                return;
            }
            if (!doAdopt) {
                dlg.busy = false;
                dlg._landAndClose();
                return;
            }
            Vault.adopt(fromPath, (ok2, moved) => {
                dlg.busy = false;
                if (!ok2) {
                    dlg._shake("Couldn't move .secrets: " + (Vault.error || "unknown error"));
                    return;
                }
                dlg.movedCount = moved;
                dlg.step = 3;
            });
        });
    }

    function _landAndClose() {
        if (tab)
            tab.go(Vault.root, "in");
        finished();
        close();
    }

    // auto-clear the recovery key from the Wayland clipboard after 60s
    Timer {
        id: clipClearTimer
        interval: 60000
        onTriggered: {
            Quickshell.execDetached(["wl-copy", "--clear"]);
            dlg.copied = false;
        }
    }

    SpringValue {
        id: openS
        target: dlg.open ? 1 : 0
        stiffness: dlg.open ? 500 : 800
        ratio: dlg.open ? 0.8 : 1
        epsilon: 0.002
    }

    visible: openS.value > 0.01

    // 32 % scrim blocking the window behind
    Rectangle {
        anchors.fill: parent
        color: Qt.alpha(Colors.scrim, 0.36 * openS.value)
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onPressed: if (dlg.canCancel) dlg.close()
        }
    }

    Item {
        id: cardWrap
        anchors.centerIn: parent
        width: Math.min(480, Math.max(320, dlg.width - 48))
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

                // Hero ShapeIcon / LoadingIndicator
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
                        shape: dlg.step === 0 ? "clover4"
                             : dlg.step === 1 ? "cookie9"
                             : dlg.step === 2 ? "arch"
                             : "clover4"
                        color: dlg.step === 1 ? Colors.tertiary_container : Colors.primary_container
                        icon: dlg.step === 0 ? "shield_lock"
                            : dlg.step === 1 ? "key"
                            : dlg.step === 2 ? "folder_open"
                            : "check"
                        iconSize: 38
                        iconColor: dlg.step === 1 ? Colors.on_tertiary_container : Colors.on_primary_container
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

                // Title + subtitle
                Column {
                    width: parent.width
                    spacing: 6

                    StyledText {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        role: "headlineSmall"
                        preset: "editorial"
                        emphasized: true
                        text: dlg.step === 0 ? "Create your Vault"
                            : dlg.step === 1 ? "Save your recovery key"
                            : dlg.step === 2 ? "Move .secrets into Vault?"
                            : "Vault is ready"
                    }

                    StyledText {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        role: "bodyMedium"
                        color: Colors.on_surface_variant
                        wrapMode: Text.WordWrap
                        text: dlg.step === 0 ? "Choose a password for ~/Vault. You'll type it each time — it is never stored."
                            : dlg.step === 1 ? "This key is the only way back in if you forget the password. Keep it somewhere safe."
                            : dlg.step === 2 ? "Your existing ~/.secrets folder can be moved into the encrypted Vault now."
                            : (dlg.movedCount === 1 ? "Moved 1 item into ~/Vault." : "Moved " + dlg.movedCount + " items into ~/Vault.")
                    }
                }

                // ---- STEP 0: Password twice
                Column {
                    visible: dlg.step === 0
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
                        id: pw1
                        width: parent.width
                        label: "Password"
                        leadingIcon: "password"
                        password: true
                        enabled: !dlg.busy
                        accentColor: dlg.errorText !== "" ? Colors.error : Colors.primary
                        Component.onCompleted: {
                            input.inputMethodHints = Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase;
                        }
                        onEdited: if (dlg.errorText !== "") dlg.errorText = ""
                        onAccepted: pw2.forceActiveFocus()
                    }

                    TextField {
                        id: pw2
                        width: parent.width
                        label: "Confirm password"
                        leadingIcon: "password"
                        password: true
                        enabled: !dlg.busy
                        accentColor: dlg.errorText !== "" ? Colors.error : Colors.primary
                        Component.onCompleted: {
                            input.inputMethodHints = Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase;
                        }
                        onEdited: if (dlg.errorText !== "") dlg.errorText = ""
                        onAccepted: dlg.submitPassword()
                    }
                }

                // ---- STEP 1: Recovery key (shown once)
                Column {
                    visible: dlg.step === 1
                    width: parent.width
                    spacing: 12

                    Rectangle {
                        width: parent.width
                        height: keyGrid.implicitHeight + 28
                        radius: Motion.shapeLarge
                        color: Colors.surface_container_highest

                        Grid {
                            id: keyGrid
                            anchors.centerIn: parent
                            columns: 2
                            columnSpacing: 20
                            rowSpacing: 8

                            Repeater {
                                model: dlg.keyGroups
                                delegate: StyledText {
                                    required property string modelData
                                    font.family: Typography.familyMono
                                    role: "titleMedium"
                                    emphasized: true
                                    color: Colors.on_surface
                                    text: modelData
                                }
                            }
                        }
                    }

                    Button {
                        width: parent.width
                        size: "s"
                        style: "tonal"
                        icon: dlg.copied ? "check" : "content_copy"
                        text: dlg.copied ? "Copied to clipboard (clears in 60s)" : "Copy recovery key"
                        onClicked: dlg.copyRecovery()
                    }

                    Clickable {
                        width: parent.width
                        height: 44
                        restRadius: Motion.shapeLarge
                        color: dlg.savedAck ? Colors.secondary_container : Colors.surface_container
                        contentColor: dlg.savedAck ? Colors.on_secondary_container : Colors.on_surface
                        onClicked: dlg.savedAck = !dlg.savedAck

                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            spacing: 12

                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                name: dlg.savedAck ? "check_box" : "check_box_outline_blank"
                                size: 20
                                filled: dlg.savedAck
                                color: dlg.savedAck ? Colors.on_secondary_container : Colors.on_surface_variant
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "labelLarge"
                                emphasized: dlg.savedAck
                                color: dlg.savedAck ? Colors.on_secondary_container : Colors.on_surface
                                text: "I saved this recovery key"
                            }
                        }
                    }
                }

                // ---- STEP 2: Offer to move .secrets into Vault
                Column {
                    visible: dlg.step === 2
                    width: parent.width
                    spacing: 12

                    Clickable {
                        width: parent.width
                        height: 60
                        restRadius: Motion.shapeLarge
                        color: Colors.surface_container
                        enabled: !dlg.busy
                        onClicked: dlg.moveLegacy = !dlg.moveLegacy

                        Row {
                            anchors.fill: parent
                            anchors.leftMargin: 16
                            anchors.rightMargin: 12
                            spacing: 12

                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - legacySw.implicitWidth - 12
                                spacing: 2
                                StyledText {
                                    role: "labelLarge"
                                    emphasized: true
                                    text: "Move .secrets into the Vault"
                                }
                                StyledText {
                                    role: "bodySmall"
                                    color: Colors.on_surface_variant
                                    text: "Deletes ~/.secrets and removes its sidebar pin"
                                }
                            }
                            Switch {
                                id: legacySw
                                anchors.verticalCenter: parent.verticalCenter
                                checked: dlg.moveLegacy
                                onToggled: dlg.moveLegacy = !dlg.moveLegacy
                            }
                        }
                    }

                    Row {
                        width: parent.width
                        spacing: 10
                        Icon {
                            y: 2
                            name: "warning"
                            size: 18
                            color: Colors.on_surface_variant
                        }
                        StyledText {
                            width: parent.width - 28
                            role: "bodySmall"
                            color: Colors.on_surface_variant
                            wrapMode: Text.WordWrap
                            text: "The old unencrypted copies may still be recoverable from the disk."
                        }
                    }
                }

                // Error line (shared across steps)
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

                // Footer action buttons
                Row {
                    anchors.right: parent.right
                    spacing: 8

                    Button {
                        visible: dlg.step === 0
                        size: "s"
                        style: "text"
                        text: "Cancel"
                        enabled: !dlg.busy
                        onClicked: dlg.close()
                    }
                    Button {
                        visible: dlg.step === 0
                        size: "s"
                        style: "filled"
                        icon: "lock"
                        text: dlg.busy ? "Creating…" : "Create Vault"
                        enabled: !dlg.busy && pw1.text.length > 0 && pw2.text.length > 0
                        onClicked: dlg.submitPassword()
                    }
                    Button {
                        visible: dlg.step === 1
                        size: "s"
                        style: "filled"
                        icon: "arrow_forward"
                        text: "Continue"
                        enabled: !dlg.busy && dlg.savedAck
                        onClicked: dlg.continueFromRecovery()
                    }
                    Button {
                        visible: dlg.step === 2
                        size: "s"
                        style: "filled"
                        icon: dlg.moveLegacy ? "drive_file_move" : "lock_open"
                        text: dlg.busy ? (dlg.moveLegacy ? "Moving…" : "Opening…") : (dlg.moveLegacy ? "Move & open Vault" : "Open Vault")
                        enabled: !dlg.busy
                        onClicked: dlg.finishLegacy()
                    }
                    Button {
                        visible: dlg.step === 3
                        size: "s"
                        style: "filled"
                        icon: "lock_open"
                        text: "Open Vault"
                        onClicked: dlg._landAndClose()
                    }
                }
            }
        }
    }
}
