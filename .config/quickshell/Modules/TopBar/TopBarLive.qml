pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components
import qs.Services

// Ephemeral Android 16 Live Updates row for the detached liveIsland:
// Hosts Claude Desk, Screen Recording, Replay Buffer, Active Downloads, LocalSend Transfer,
// Pomodoro Focus Countdown, and Alarm Final-5-Minute pills.
// Each pill springs its own width from 0; when none are active, implicitWidth is 0 and liveIsland hides.
GapRow {
    id: liveRow
    property var focusPopup: null
    property var alarmPopup: null

    spacing: 6
    visible: implicitWidth > 0.5

    // ---- Claude Desk ----
    TopBarPill {
        id: deskPill
        readonly property bool on: Desk.active || Desk.blocked
        visible: implicitWidth > 0.5 || on
        checkable: false
        color: Desk.blocked ? Colors.error_container : Colors.tertiary_container
        contentColor: Desk.blocked ? Colors.on_error_container : Colors.on_tertiary_container
        tip: Desk.blocked ? "Claude desk blocked · Click to unblock" : "Claude using desk · Click to block"
        tipKeys: "Super+Shift+Esc"
        forceTip: true
        onClicked: Desk.toggle()

        SpringValue {
            id: deskPresent
            target: deskPill.on ? 1 : 0
            stiffness: 380
            ratio: 0.8
        }
        SpringValue {
            id: deskW
            target: 5 + deskRow.implicitWidth + 14
            stiffness: 800
            ratio: 0.9
        }
        implicitWidth: Math.max(0, deskW.value * deskPresent.value)
        width: implicitWidth

        Row {
            id: deskRow
            x: 5
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6

            ShapeBadge {
                anchors.verticalCenter: parent.verticalCenter
                width: 26
                height: 26
                calmRest: false
                hovered: false
                ownHover: false
                shapeRest: "cookie9"
                shapeActive: "boom"
                active: Desk.blocked
                color: Desk.blocked ? Colors.error : Colors.tertiary
                Icon {
                    anchors.centerIn: parent
                    size: 15
                    filled: true
                    color: Desk.blocked ? Colors.on_error : Colors.on_tertiary
                    name: Desk.blocked ? "do_not_touch" : Desk.icon
                }
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                role: "labelLarge"
                preset: Desk.active ? "live" : "badge"
                font.weight: Desk.blocked ? Typography.weightBold : Typography.weightSemiBold
                color: deskPill.contentColor
                text: "Claude"
            }
            SwapText {
                anchors.verticalCenter: parent.verticalCenter
                role: "labelLarge"
                color: deskPill.contentColor
                value: Desk.blocked ? "blocked" : Desk.label.toLowerCase()
            }
        }
    }

    // ---- Screen Recording ----
    TopBarPill {
        id: recPill
        readonly property bool on: Capture.recording
        function fmtClock(s) {
            const m = Math.floor(s / 60), h = Math.floor(m / 60);
            const p = n => (n < 10 ? "0" : "") + n;
            return h > 0 ? h + ":" + p(m % 60) + ":" + p(s % 60) : m + ":" + p(s % 60);
        }

        visible: implicitWidth > 0.5 || on
        checkable: false
        color: Colors.error_container
        contentColor: Colors.on_error_container
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        tip: Capture.recPaused ? "Paused · Click stop · Right-click resume" : "Recording · Click stop · Right-click pause"
        forceTip: true
        onClicked: mouse => {
            if (mouse.button === Qt.RightButton)
                Capture.pauseRecording();
            else
                Capture.stopRecording();
        }

        SpringValue {
            id: recPresent
            target: recPill.on ? 1 : 0
            stiffness: 380
            ratio: 0.8
        }
        implicitWidth: Math.max(0, (5 + recRow.implicitWidth + 14) * recPresent.value)
        width: implicitWidth

        Row {
            id: recRow
            x: 5
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6

            ShapeBadge {
                anchors.verticalCenter: parent.verticalCenter
                width: 26
                height: 26
                calmRest: false
                hovered: false
                ownHover: false
                shapeRest: "boom"
                shapeActive: "circle"
                active: Capture.recPaused
                color: Colors.error
                Icon {
                    anchors.centerIn: parent
                    size: 15
                    filled: true
                    color: Colors.on_error
                    name: Capture.recPaused ? "pause" : "fiber_manual_record"
                }
            }
            RollingDigits {
                anchors.verticalCenter: parent.verticalCenter
                opacity: Capture.recStopping || !Capture.recReady ? 0 : 1
                visible: opacity > 0
                width: implicitWidth * Math.max(0, opacity)
                Behavior on opacity { Fade {} }
                role: "labelLarge"
                preset: "clock"
                weight: Typography.weightSemiBold
                color: recPill.contentColor
                text: recPill.fmtClock(Capture.elapsed)
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                opacity: Capture.recStopping || !Capture.recReady ? 1 : 0
                visible: opacity > 0
                width: implicitWidth * Math.max(0, opacity)
                clip: true
                Behavior on opacity { Fade {} }
                role: "labelLarge"
                preset: "live"
                font.weight: Typography.weightSemiBold
                color: recPill.contentColor
                text: Capture.recStopping ? "Saving…" : "Starting…"
            }
            Icon {
                anchors.verticalCenter: parent.verticalCenter
                size: 18
                color: recPill.contentColor
                name: Capture.recTarget === "window" ? "web_asset"
                    : Capture.recTarget === "workspace" ? "view_carousel"
                    : Capture.recTarget === "region" ? "crop_free"
                    : "desktop_windows"
            }
        }
    }

    // ---- Replay Buffer ----
    TopBarPill {
        id: replayPill
        readonly property bool on: Capture.replaying && !Capture.recording
        visible: implicitWidth > 0.5 || on
        checkable: false
        color: Colors.tertiary_container
        contentColor: Colors.on_tertiary_container
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        tip: "Replay buffer · Click save · Right-click stop"
        forceTip: true
        onClicked: mouse => {
            if (mouse.button === Qt.RightButton)
                Capture.stopReplay();
            else
                Capture.saveReplay();
        }

        SpringValue {
            id: replayW
            target: replayPill.on ? 5 + replayRow.implicitWidth + 14 : 0
            stiffness: 380
            ratio: 0.8
        }
        implicitWidth: Math.max(0, replayW.value)
        width: implicitWidth

        Row {
            id: replayRow
            x: 5
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6

            ShapeBadge {
                anchors.verticalCenter: parent.verticalCenter
                width: 26
                height: 26
                calmRest: false
                hovered: false
                ownHover: false
                shapeRest: "clover4"
                shapeActive: "cookie9"
                active: Capture.replaySaving
                color: Colors.tertiary
                Icon {
                    anchors.centerIn: parent
                    size: 15
                    filled: true
                    color: Colors.on_tertiary
                    name: Capture.replaySaving ? "save" : "history"
                }
            }
            SwapText {
                anchors.verticalCenter: parent.verticalCenter
                role: "labelLarge"
                color: replayPill.contentColor
                value: Capture.replaySaving ? "Saving…"
                    : Capture.replaySecs >= 60 ? (Capture.replaySecs / 60) + " min"
                    : Capture.replaySecs + " s"
            }
        }
    }

    // ---- Active Downloads (Live Update) ----
    TopBarPill {
        id: dlPill
        readonly property bool on: Downloads.receiving
        readonly property real totalSpeed: {
            let s = 0;
            for (const a of Downloads.active)
                s += (a.speed || 0);
            return s;
        }
        readonly property real totalBytes: {
            let b = 0;
            for (const a of Downloads.active)
                b += (a.bytes || 0);
            return b;
        }
        readonly property string primaryName: Downloads.active.length > 0 ? Downloads.active[0].name : ""
        readonly property string statLabel: totalSpeed >= 1000
            ? Downloads.bytesText(totalSpeed) + "/s"
            : (totalBytes > 0 ? Downloads.bytesText(totalBytes) : "Downloading")

        visible: implicitWidth > 0.5 || on
        checkable: false
        color: Colors.secondary_container
        contentColor: Colors.on_secondary_container
        tip: Downloads.active.length > 1
            ? Downloads.active.length + " downloads · " + primaryName + " · Click to open folder"
            : (primaryName !== "" ? primaryName + " · Click to open folder" : "Downloading · Click to open folder")
        forceTip: true
        onClicked: Downloads.openFolder()

        SpringValue {
            id: dlPresent
            target: dlPill.on ? 1 : 0
            stiffness: 380
            ratio: 0.8
        }
        SpringValue {
            id: dlW
            target: 5 + dlRow.implicitWidth + 14
            stiffness: 800
            ratio: 0.9
        }
        implicitWidth: Math.max(0, dlW.value * dlPresent.value)
        width: implicitWidth

        Row {
            id: dlRow
            x: 5
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6

            ShapeBadge {
                anchors.verticalCenter: parent.verticalCenter
                width: 26
                height: 26
                calmRest: false
                hovered: false
                ownHover: false
                shapeRest: "cookie9"
                shapeActive: "flower"
                active: dlPill.on
                color: Colors.secondary
                Icon {
                    anchors.centerIn: parent
                    size: 15
                    filled: true
                    color: Colors.on_secondary
                    name: "download"
                }
            }
            WavyProgress {
                anchors.verticalCenter: parent.verticalCenter
                width: 38
                thickness: 3.5
                amplitude: 1.6
                wavelength: 14
                indeterminate: true
                waving: dlPill.on
                showStop: false
                activeColor: Colors.secondary
                trackColor: Qt.alpha(Colors.on_secondary_container, 0.22)
            }
            RollingDigits {
                anchors.verticalCenter: parent.verticalCenter
                role: "labelLarge"
                preset: "live"
                weight: Typography.weightSemiBold
                color: dlPill.contentColor
                text: dlPill.statLabel
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                visible: Downloads.active.length > 1
                role: "labelMedium"
                preset: "badge"
                font.weight: Typography.weightBold
                color: dlPill.contentColor
                text: "×" + Downloads.active.length
            }
        }
    }

    // ---- LocalSend Transfer (Live Update) ----
    TopBarPill {
        id: lsPill
        readonly property bool on: LocalSend.recv !== null
            && (LocalSend.recv.state === "receiving" || LocalSend.recv.state === "asking")
        readonly property bool receiving: LocalSend.recv !== null && LocalSend.recv.state === "receiving"
        readonly property real total: LocalSend.recv && LocalSend.recv.total ? Number(LocalSend.recv.total) : 0
        readonly property real done: LocalSend.recv && LocalSend.recv.done ? Number(LocalSend.recv.done) : 0
        readonly property real progress: total > 0 ? Math.max(0, Math.min(1, done / total)) : 0
        readonly property string sender: LocalSend.recv && LocalSend.recv.from ? String(LocalSend.recv.from) : "LocalSend"

        visible: implicitWidth > 0.5 || on
        checkable: false
        color: Colors.tertiary_container
        contentColor: Colors.on_tertiary_container
        tip: receiving
            ? "Receiving from " + sender + " · Click to open folder"
            : "Incoming transfer from " + sender
        forceTip: true
        onClicked: {
            if (lsPill.receiving)
                Paths.showInFiles(LocalSend.dest || Paths.home + "/Downloads");
        }

        SpringValue {
            id: lsPresent
            target: lsPill.on ? 1 : 0
            stiffness: 380
            ratio: 0.8
        }
        SpringValue {
            id: lsW
            target: 5 + lsRow.implicitWidth + 14
            stiffness: 800
            ratio: 0.9
        }
        implicitWidth: Math.max(0, lsW.value * lsPresent.value)
        width: implicitWidth

        Row {
            id: lsRow
            x: 5
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6

            ShapeBadge {
                anchors.verticalCenter: parent.verticalCenter
                width: 26
                height: 26
                calmRest: false
                hovered: false
                ownHover: false
                shapeRest: "cookie9"
                shapeActive: "flower"
                active: lsPill.receiving
                color: Colors.tertiary
                Icon {
                    anchors.centerIn: parent
                    size: 15
                    filled: true
                    color: Colors.on_tertiary
                    name: "swap_horiz"
                }
            }
            WavyProgress {
                anchors.verticalCenter: parent.verticalCenter
                width: 38
                thickness: 3.5
                amplitude: 1.6
                wavelength: 14
                indeterminate: !lsPill.receiving || lsPill.total <= 0
                waving: lsPill.on
                value: lsPill.progress
                showStop: false
                activeColor: Colors.tertiary
                trackColor: Qt.alpha(Colors.on_tertiary_container, 0.22)
            }
            SwapText {
                anchors.verticalCenter: parent.verticalCenter
                role: "labelLarge"
                color: lsPill.contentColor
                value: lsPill.receiving
                    ? (lsPill.total > 0 ? Math.round(lsPill.progress * 100) + "%" : "Receiving")
                    : "Incoming"
            }
        }
    }

    // ---- Pomodoro Focus Countdown (Live Update) ----
    TopBarPill {
        id: pomoPill
        readonly property bool on: Pomodoro.running

        visible: implicitWidth > 0.5 || on
        checkable: false
        color: Colors.primary_container
        contentColor: Colors.on_primary_container
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        tip: Pomodoro.modeLabel + " · " + Pomodoro.label + " · Click details · Right-click pause"
        forceTip: true
        onClicked: mouse => {
            if (mouse.button === Qt.RightButton)
                Pomodoro.pause();
            else if (liveRow.focusPopup)
                liveRow.focusPopup.toggle();
        }

        SpringValue {
            id: pomoPresent
            target: pomoPill.on ? 1 : 0
            stiffness: 380
            ratio: 0.8
        }
        SpringValue {
            id: pomoW
            target: 5 + pomoRow.implicitWidth + 14
            stiffness: 800
            ratio: 0.9
        }
        implicitWidth: Math.max(0, pomoW.value * pomoPresent.value)
        width: implicitWidth

        Row {
            id: pomoRow
            x: 5
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6

            ShapeBadge {
                anchors.verticalCenter: parent.verticalCenter
                width: 26
                height: 26
                calmRest: false
                hovered: false
                ownHover: false
                shapeRest: "sunny"
                shapeActive: "flower"
                active: Pomodoro.onBreak
                color: Colors.primary
                Icon {
                    anchors.centerIn: parent
                    size: 15
                    filled: true
                    color: Colors.on_primary
                    name: Pomodoro.onBreak ? "coffee" : "timer"
                }
            }
            WavyProgress {
                anchors.verticalCenter: parent.verticalCenter
                width: 40
                thickness: 3.5
                amplitude: 1.6
                wavelength: 14
                waving: pomoPill.on
                value: 1 - Pomodoro.fraction
                showStop: false
                activeColor: Colors.primary
                trackColor: Qt.alpha(Colors.on_primary_container, 0.22)
            }
            RollingDigits {
                anchors.verticalCenter: parent.verticalCenter
                role: "labelLarge"
                preset: "live"
                weight: Typography.weightSemiBold
                color: pomoPill.contentColor
                text: Pomodoro.label
            }
        }
    }

    // ---- Alarm Final 5 Minutes / Ringing (Live Update) ----
    TopBarPill {
        id: alarmPill
        readonly property bool on: Alarm.ringing || (Alarm.active && Alarm.remaining > 0 && Alarm.remaining <= 300)

        visible: implicitWidth > 0.5 || on
        checkable: false
        color: Alarm.ringing ? Colors.error_container : Colors.tertiary_container
        contentColor: Alarm.ringing ? Colors.on_error_container : Colors.on_tertiary_container
        tip: Alarm.ringing
            ? "Alarm ringing · Click to stop"
            : "Alarm in " + Alarm.label + (Alarm.atLabel !== "" ? " (" + Alarm.atLabel + ")" : "") + " · Click details"
        forceTip: true
        onClicked: {
            if (Alarm.ringing)
                Alarm.stop();
            else if (liveRow.alarmPopup)
                liveRow.alarmPopup.toggle();
        }

        SpringValue {
            id: alarmPresent
            target: alarmPill.on ? 1 : 0
            stiffness: 380
            ratio: 0.8
        }
        SpringValue {
            id: alarmW
            target: 5 + alarmRow.implicitWidth + 14
            stiffness: 800
            ratio: 0.9
        }
        implicitWidth: Math.max(0, alarmW.value * alarmPresent.value)
        width: implicitWidth

        Row {
            id: alarmRow
            x: 5
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6

            ShapeBadge {
                anchors.verticalCenter: parent.verticalCenter
                width: 26
                height: 26
                calmRest: false
                hovered: false
                ownHover: false
                shapeRest: "cookie9"
                shapeActive: "boom"
                active: Alarm.ringing
                color: Alarm.ringing ? Colors.error : Colors.tertiary
                rotation: alarmLiveShake.value
                Wiggle {
                    id: alarmLiveShake
                    amplitude: 7
                    interval: 640
                    ringing: Alarm.ringing
                }
                Icon {
                    anchors.centerIn: parent
                    size: 15
                    filled: true
                    color: Alarm.ringing ? Colors.on_error : Colors.on_tertiary
                    name: Alarm.ringing ? "notifications_active" : "alarm"
                }
            }
            WavyProgress {
                anchors.verticalCenter: parent.verticalCenter
                visible: !Alarm.ringing
                width: visible ? 36 : 0
                thickness: 3.5
                amplitude: 1.6
                wavelength: 14
                waving: alarmPill.on && !Alarm.ringing
                value: 1 - Math.max(0, Math.min(1, Alarm.remaining / 300))
                showStop: false
                activeColor: Colors.tertiary
                trackColor: Qt.alpha(Colors.on_tertiary_container, 0.22)
            }
            RollingDigits {
                anchors.verticalCenter: parent.verticalCenter
                visible: !Alarm.ringing
                role: "labelLarge"
                preset: "live"
                weight: Typography.weightSemiBold
                color: alarmPill.contentColor
                text: Alarm.label
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                visible: Alarm.ringing
                role: "labelLarge"
                preset: "live"
                font.weight: Typography.weightBold
                color: alarmPill.contentColor
                text: "Ringing"
            }
        }
    }
}
