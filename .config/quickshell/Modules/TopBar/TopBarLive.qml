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
        tip: Desk.blocked ? "Unblock desk" : "Block desk"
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
                color: Desk.blocked ? Colors.error : Qt.alpha(Colors.on_tertiary_container, 0.16)
                Icon {
                    anchors.centerIn: parent
                    size: 15
                    filled: true
                    color: Desk.blocked ? Colors.on_error : Colors.on_tertiary_container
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
        tip: Capture.recPaused ? "Recording paused" : "Stop recording"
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
        tip: "Save replay"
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
                color: Qt.alpha(Colors.on_tertiary_container, 0.16)
                Icon {
                    anchors.centerIn: parent
                    size: 15
                    filled: true
                    color: Colors.on_tertiary_container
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
    // moving downloads lead; once none move, paused/failed MDM ones keep it up (calm look, flat wave)
    TopBarPill {
        id: dlPill
        readonly property bool on: Downloads.active.length > 0
        // downloading | failed | paused
        readonly property string phase: Downloads.receiving ? "downloading"
            : Downloads.active.some(a => a.state === "failed") ? "failed" : "paused"
        readonly property bool stopped: dlPill.phase !== "downloading"
        // the downloads the chip speaks for: the moving ones, else the stopped ones of its phase
        readonly property var shown: Downloads.active.filter(a => dlPill.stopped ? a.state === dlPill.phase : (a.state === "downloading" || a.state === "queued"))
        readonly property real totalSpeed: {
            let s = 0;
            for (const a of dlPill.shown)
                s += (a.speed || 0);
            return s;
        }
        readonly property real totalBytes: {
            let b = 0;
            for (const a of dlPill.shown)
                b += (a.bytes || 0);
            return b;
        }
        // 0..1 when every shown download says its total, -1 otherwise
        readonly property real progress: {
            let t = 0;
            for (const a of dlPill.shown) {
                if (!(a.total > 0))
                    return -1;
                t += a.total;
            }
            return t > 0 ? Math.max(0, Math.min(1, dlPill.totalBytes / t)) : -1;
        }
        readonly property string pct: dlPill.progress >= 0 ? Math.floor(dlPill.progress * 100) + "%" : ""
        readonly property string primaryName: dlPill.shown.length > 0 ? dlPill.shown[0].name : ""
        readonly property string statLabel: dlPill.phase === "failed" ? "Failed" + (dlPill.pct !== "" ? " · " + dlPill.pct : "")
            : dlPill.phase === "paused" ? "Paused" + (dlPill.pct !== "" ? " · " + dlPill.pct : "")
            : dlPill.totalSpeed >= 1000 ? Downloads.bytesText(dlPill.totalSpeed) + "/s"
            : dlPill.pct !== "" ? dlPill.pct
            : (dlPill.totalBytes > 0 ? Downloads.bytesText(dlPill.totalBytes) : "Downloading")
        readonly property color accent: dlPill.phase === "failed" ? Colors.error : Colors.secondary
        readonly property color accentInk: dlPill.phase === "failed" ? Colors.on_error : Colors.on_secondary
        readonly property string shortName: primaryName.length > 26
            ? primaryName.slice(0, 14) + "…" + primaryName.slice(-11)
            : primaryName

        visible: implicitWidth > 0.5 || on
        checkable: false
        color: phase === "failed" ? Colors.error_container : phase === "paused" ? Colors.surface_container_highest : Colors.secondary_container
        contentColor: phase === "failed" ? Colors.on_error_container : phase === "paused" ? Colors.on_surface_variant : Colors.on_secondary_container
        tip: shown.length > 1
            ? shown.length + " " + (phase === "downloading" ? "downloads" : phase)
            : (shortName !== "" ? shortName : "Downloading")
        forceTip: true
        onClicked: Downloads.hasMdm ? Downloads.openMdm() : Downloads.openFolder()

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
                active: dlPill.on && !dlPill.stopped
                color: dlPill.accent
                Icon {
                    anchors.centerIn: parent
                    size: 15
                    filled: true
                    color: dlPill.accentInk
                    name: dlPill.phase === "failed" ? "error" : dlPill.phase === "paused" ? "pause" : "download"
                }
            }
            WavyProgress {
                anchors.verticalCenter: parent.verticalCenter
                width: 38
                thickness: 3.5
                wavelength: 14
                // flat once stopped (springs down inside WavyProgress)
                amplitude: dlPill.stopped ? 0 : 1.6
                indeterminate: dlPill.progress < 0 && !dlPill.stopped
                waving: dlPill.on && !dlPill.stopped
                value: Math.max(0, dlPill.progress)
                showStop: dlPill.progress >= 0 || dlPill.stopped
                activeColor: dlPill.accent
                trackColor: Qt.alpha(dlPill.contentColor, 0.22)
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
                visible: dlPill.shown.length > 1
                role: "labelMedium"
                preset: "badge"
                font.weight: Typography.weightBold
                color: dlPill.contentColor
                text: "×" + dlPill.shown.length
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
            ? "Receiving from " + sender
            : "Incoming from " + sender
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
                color: Qt.alpha(Colors.on_tertiary_container, 0.16)
                Icon {
                    anchors.centerIn: parent
                    size: 15
                    filled: true
                    color: Colors.on_tertiary_container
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
                activeColor: Colors.on_tertiary_container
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
        tip: Pomodoro.modeLabel + " " + Pomodoro.label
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
            ? "Stop alarm"
            : "Alarm in " + Alarm.label + (Alarm.atLabel !== "" ? " (" + Alarm.atLabel + ")" : "")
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
                color: Alarm.ringing ? Colors.error : Qt.alpha(Colors.on_tertiary_container, 0.16)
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
                    color: Alarm.ringing ? Colors.on_error : Colors.on_tertiary_container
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
                activeColor: Colors.on_tertiary_container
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
