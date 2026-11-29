import QtQuick
import qs
import qs.Components
import qs.Services
import "Format.js" as Format

// Video Tools modal card (Quick Actions -> Convert video / Trim / Make GIF / Extract audio).
// M3E expressive dialog with a 4-mode connected switcher (Convert, Audio, GIF, Trim),
// connected preset groups, optional trim timestamps, and non-destructive outputs by default.
Item {
    id: card

    property bool open: false
    property var paths: []
    property var tab: null
    signal closed()

    property string mode: MediaTools.vidMode         // convert | audio | gif | trim
    property string vidFormat: MediaTools.vidFormat  // mp4 | webm | mkv
    property string vidPreset: MediaTools.vidPreset  // high | medium | small
    property int vidMaxHeight: MediaTools.vidMaxHeight
    property bool vidMute: MediaTools.vidMute
    property bool vidReplace: MediaTools.vidReplace
    property string audioFormat: MediaTools.audioFormat
    property int gifFps: MediaTools.gifFps
    property int gifWidth: MediaTools.gifWidth
    property string startTime: ""
    property string endTime: ""
    property bool reencode: false

    readonly property var modes: [
        { id: "convert", label: "Convert", icon: "movie" },
        { id: "audio",   label: "Audio",   icon: "music_note" },
        { id: "gif",     label: "GIF",     icon: "gif" },
        { id: "trim",    label: "Trim",    icon: "content_cut" }
    ]
    readonly property string itemsText: paths.length === 1 ? "“" + paths[0].split("/").pop() + "”" : paths.length + " videos"
    property string firstDurText: ""
    readonly property string heroIcon: mode === "audio" ? "music_note" : mode === "gif" ? "gif" : mode === "trim" ? "content_cut" : "movie"
    readonly property string ctaLabel: mode === "audio" ? "Extract audio" : mode === "gif" ? "Create GIF" : mode === "trim" ? "Trim video" : (paths.length > 1 ? "Convert " + paths.length : "Convert")

    function _fmtDur(secs) {
        if (!secs || secs <= 0)
            return "";
        const t = Math.round(secs), h = Math.floor(t / 3600), m = Math.floor(t % 3600 / 60), s = t % 60;
        const two = n => String(n).padStart(2, "0");
        return h > 0 ? h + ":" + two(m) + ":" + two(s) : m + ":" + two(s);
    }

    function show(ps, startMode, ownerTab) {
        paths = ps || [];
        tab = ownerTab || null;
        mode = startMode || MediaTools.vidMode || "convert";
        vidFormat = MediaTools.vidFormat;
        vidPreset = MediaTools.vidPreset;
        vidMaxHeight = MediaTools.vidMaxHeight;
        vidMute = MediaTools.vidMute;
        vidReplace = MediaTools.vidReplace;
        audioFormat = MediaTools.audioFormat;
        gifFps = MediaTools.gifFps;
        gifWidth = MediaTools.gifWidth;
        startTime = "";
        endTime = "";
        reencode = false;
        firstDurText = "";
        if (paths.length === 1) {
            const p = paths[0];
            const cached = Media.dur[p];
            if (cached && cached[0] > 0) {
                firstDurText = _fmtDur(cached[0]);
            } else {
                Fs.request({ op: "durations", paths: [p] }, r => {
                    const d = r && r.durations ? r.durations[p] : 0;
                    if (card.open && card.paths.length === 1 && card.paths[0] === p && d > 0)
                        card.firstDurText = card._fmtDur(d);
                });
            }
        }
        open = true;
        box.forceActiveFocus();
    }
    function close() {
        if (!open)
            return;
        open = false;
        closed();
    }
    function submit() {
        MediaTools.vidMode = mode;
        MediaTools.vidFormat = vidFormat;
        MediaTools.vidPreset = vidPreset;
        MediaTools.vidMaxHeight = vidMaxHeight;
        MediaTools.vidMute = vidMute;
        MediaTools.vidReplace = vidReplace;
        MediaTools.audioFormat = audioFormat;
        MediaTools.gifFps = gifFps;
        MediaTools.gifWidth = gifWidth;

        const ps = paths.slice();
        const t = tab;
        const m = mode;
        let action = "vid_convert";
        let opts = {};
        if (m === "convert") {
            action = "vid_convert";
            opts = { format: vidFormat, preset: vidPreset, maxHeight: vidMaxHeight, mute: vidMute, replace: vidReplace };
        } else if (m === "audio") {
            action = "vid_audio";
            opts = { format: audioFormat };
        } else if (m === "gif") {
            action = "vid_gif";
            opts = { fps: gifFps, width: gifWidth, start: startTime.trim(), end: endTime.trim() };
        } else if (m === "trim") {
            if (!startTime.trim() && !endTime.trim()) {
                Ops.say("Enter a start or end time to trim");
                return;
            }
            action = "vid_trim";
            opts = { start: startTime.trim(), end: endTime.trim(), reencode: reencode };
        }
        close();
        MediaTools.run(action, ps, opts, t);
    }

    visible: box.opacity > 0.01

    Rectangle {
        anchors.fill: parent
        color: Colors.scrim
        opacity: card.open ? 0.36 : 0
        Behavior on opacity { Fade {} }
    }
    MouseArea {
        anchors.fill: parent
        enabled: card.open
        acceptedButtons: Qt.AllButtons
        onPressed: card.close()
    }

    Rectangle {
        id: box
        width: Math.min(488, card.width - 32)
        height: Math.min(card.height - 32, hSpring.value)
        anchors.centerIn: parent
        radius: Motion.shapeExtraLarge
        color: Colors.surface_container
        clip: true
        opacity: card.open ? 1 : 0
        Behavior on opacity { Fade {} }
        scale: sc.value
        SpringValue {
            id: sc
            target: card.open ? 1 : 0.9
            stiffness: 750
            ratio: 0.78
            epsilon: 0.001
        }
        SpringValue {
            id: hSpring
            target: col.implicitHeight + 48
            stiffness: 420
            ratio: 0.82
        }
        Elevation {
            anchors.fill: parent
            z: -1
            level: 3
            radius: parent.radius
        }
        MouseArea { anchors.fill: parent }

        focus: card.open
        Keys.onPressed: e => {
            if (e.key === Qt.Key_Escape) {
                card.close();
                e.accepted = true;
            } else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                card.submit();
                e.accepted = true;
            }
        }

        Column {
            id: col
            x: 24
            y: 24
            width: parent.width - 48
            spacing: 16

            // Header
            Row {
                width: parent.width
                spacing: 14
                ShapeBadge {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 44
                    height: 44
                    shapeRest: "cookie9"
                    shapeActive: "cookie9"
                    calmRest: false
                    color: Colors.primary_container
                    Icon {
                        anchors.centerIn: parent
                        name: card.heroIcon
                        size: 22
                        color: Colors.on_primary_container
                    }
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 44 - 40 - 28
                    spacing: 2
                    StyledText {
                        width: parent.width
                        role: "headlineSmall"
                        emphasized: true
                        color: Colors.on_surface
                        text: "Video tools"
                    }
                    Row {
                        spacing: 8
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "bodyMedium"
                            color: Colors.on_surface_variant
                            elide: Text.ElideMiddle
                            width: Math.min(implicitWidth, col.width - 170)
                            text: card.itemsText
                        }
                        Rectangle {
                            visible: card.firstDurText !== ""
                            height: 22
                            width: durTxt.implicitWidth + 14
                            radius: height / 2
                            color: Colors.secondary_container
                            StyledText {
                                id: durTxt
                                anchors.centerIn: parent
                                role: "labelSmall"
                                emphasized: true
                                color: Colors.on_secondary_container
                                text: card.firstDurText
                            }
                        }
                    }
                }
                IconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "close"
                    onClicked: card.close()
                    Tooltip { text: "Close"; keys: "Esc" }
                }
            }

            // Mode connected switcher
            Row {
                spacing: 2
                Repeater {
                    model: card.modes
                    delegate: ConnectedButton {
                        required property var modelData
                        required property int index
                        text: modelData.label
                        icon: modelData.icon
                        showCheck: false
                        selected: card.mode === modelData.id
                        position: index === 0 ? "first" : index === card.modes.length - 1 ? "last" : "middle"
                        onClicked: card.mode = modelData.id
                    }
                }
            }

            // ---- Mode: Convert
            Column {
                width: parent.width
                visible: card.mode === "convert"
                spacing: 14

                Column {
                    width: parent.width
                    spacing: 6
                    StyledText { x: 4; role: "titleSmall"; emphasized: true; color: Colors.primary; text: "Container" }
                    Row {
                        spacing: 2
                        Repeater {
                            model: [{ id: "mp4", label: "MP4 (H.264)" }, { id: "webm", label: "WebM (VP9)" }, { id: "mkv", label: "MKV (HEVC)" }]
                            delegate: ConnectedButton {
                                required property var modelData
                                required property int index
                                text: modelData.label
                                showCheck: false
                                selected: card.vidFormat === modelData.id
                                position: index === 0 ? "first" : index === 2 ? "last" : "middle"
                                onClicked: card.vidFormat = modelData.id
                            }
                        }
                    }
                }

                Column {
                    width: parent.width
                    spacing: 6
                    StyledText { x: 4; role: "titleSmall"; emphasized: true; color: Colors.primary; text: "Quality" }
                    Row {
                        spacing: 2
                        Repeater {
                            model: [{ id: "high", label: "High" }, { id: "medium", label: "Balanced" }, { id: "small", label: "Small file" }]
                            delegate: ConnectedButton {
                                required property var modelData
                                required property int index
                                text: modelData.label
                                showCheck: false
                                selected: card.vidPreset === modelData.id
                                position: index === 0 ? "first" : index === 2 ? "last" : "middle"
                                onClicked: card.vidPreset = modelData.id
                            }
                        }
                    }
                }

                Column {
                    width: parent.width
                    spacing: 6
                    StyledText { x: 4; role: "titleSmall"; emphasized: true; color: Colors.primary; text: "Max resolution" }
                    Row {
                        spacing: 2
                        Repeater {
                            model: [{ h: 0, label: "Original" }, { h: 1080, label: "1080p" }, { h: 720, label: "720p" }, { h: 480, label: "480p" }]
                            delegate: ConnectedButton {
                                required property var modelData
                                required property int index
                                text: modelData.label
                                showCheck: false
                                selected: card.vidMaxHeight === modelData.h
                                position: index === 0 ? "first" : index === 3 ? "last" : "middle"
                                onClicked: card.vidMaxHeight = modelData.h
                            }
                        }
                    }
                }

                Column {
                    width: parent.width
                    spacing: 2
                    Rectangle {
                        width: parent.width; height: 54; color: Colors.surface_container_high
                        topLeftRadius: Motion.shapeLarge; topRightRadius: Motion.shapeLarge
                        bottomLeftRadius: Motion.shapeExtraSmall; bottomRightRadius: Motion.shapeExtraSmall
                        Row {
                            anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 14; spacing: 12
                            Column {
                                anchors.verticalCenter: parent.verticalCenter; width: parent.width - muteSw.width - 12
                                StyledText { role: "bodyLarge"; color: Colors.on_surface; text: "Remove audio" }
                                StyledText { role: "bodySmall"; color: Colors.on_surface_variant; text: "Strip audio tracks for silent clips" }
                            }
                            Switch { id: muteSw; anchors.verticalCenter: parent.verticalCenter; checked: card.vidMute; onToggled: card.vidMute = !card.vidMute }
                        }
                    }
                    Rectangle {
                        width: parent.width; height: 54; color: Colors.surface_container_high
                        topLeftRadius: Motion.shapeExtraSmall; topRightRadius: Motion.shapeExtraSmall
                        bottomLeftRadius: Motion.shapeLarge; bottomRightRadius: Motion.shapeLarge
                        Row {
                            anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 14; spacing: 12
                            Column {
                                anchors.verticalCenter: parent.verticalCenter; width: parent.width - vRepSw.width - 12
                                StyledText { role: "bodyLarge"; color: Colors.on_surface; text: "Replace original" }
                                StyledText { role: "bodySmall"; color: Colors.on_surface_variant; text: "Moves original to Trash (Undo restores it)" }
                            }
                            Switch { id: vRepSw; anchors.verticalCenter: parent.verticalCenter; checked: card.vidReplace; onToggled: card.vidReplace = !card.vidReplace }
                        }
                    }
                }
            }

            // ---- Mode: Extract Audio
            Column {
                width: parent.width
                visible: card.mode === "audio"
                spacing: 12
                StyledText { x: 4; role: "titleSmall"; emphasized: true; color: Colors.primary; text: "Audio format" }
                Row {
                    spacing: 2
                    Repeater {
                        model: [{ id: "mp3", label: "MP3" }, { id: "m4a", label: "M4A (AAC)" }, { id: "flac", label: "FLAC" }, { id: "wav", label: "WAV" }]
                        delegate: ConnectedButton {
                            required property var modelData
                            required property int index
                            text: modelData.label
                            showCheck: false
                            selected: card.audioFormat === modelData.id
                            position: index === 0 ? "first" : index === 3 ? "last" : "middle"
                            onClicked: card.audioFormat = modelData.id
                        }
                    }
                }
                Rectangle {
                    width: parent.width
                    height: 48
                    radius: Motion.shapeLarge
                    color: Colors.surface_container_high
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        x: 16
                        width: parent.width - 32
                        role: "bodySmall"
                        color: Colors.on_surface_variant
                        text: "Saves the extracted audio track beside the original video."
                    }
                }
            }

            // ---- Mode: Make GIF
            Column {
                width: parent.width
                visible: card.mode === "gif"
                spacing: 14
                Column {
                    width: parent.width; spacing: 6
                    StyledText { x: 4; role: "titleSmall"; emphasized: true; color: Colors.primary; text: "Frame rate" }
                    Row {
                        spacing: 2
                        Repeater {
                            model: [{ v: 10, label: "10 fps" }, { v: 15, label: "15 fps" }, { v: 20, label: "20 fps" }]
                            delegate: ConnectedButton {
                                required property var modelData
                                required property int index
                                text: modelData.label
                                showCheck: false
                                selected: card.gifFps === modelData.v
                                position: index === 0 ? "first" : index === 2 ? "last" : "middle"
                                onClicked: card.gifFps = modelData.v
                            }
                        }
                    }
                }
                Column {
                    width: parent.width; spacing: 6
                    StyledText { x: 4; role: "titleSmall"; emphasized: true; color: Colors.primary; text: "Width" }
                    Row {
                        spacing: 2
                        Repeater {
                            model: [{ v: 360, label: "360 px" }, { v: 480, label: "480 px" }, { v: 640, label: "640 px" }, { v: 800, label: "800 px" }]
                            delegate: ConnectedButton {
                                required property var modelData
                                required property int index
                                text: modelData.label
                                showCheck: false
                                selected: card.gifWidth === modelData.v
                                position: index === 0 ? "first" : index === 3 ? "last" : "middle"
                                onClicked: card.gifWidth = modelData.v
                            }
                        }
                    }
                }
                Row {
                    width: parent.width
                    spacing: 10
                    TextField {
                        width: (parent.width - 10) / 2
                        label: "Start (optional, 0:00)"
                        text: card.startTime
                        onEdited: t => card.startTime = t
                        onAccepted: card.submit()
                    }
                    TextField {
                        width: (parent.width - 10) / 2
                        label: "End (optional, 0:08)"
                        text: card.endTime
                        onEdited: t => card.endTime = t
                        onAccepted: card.submit()
                    }
                }
            }

            // ---- Mode: Trim
            Column {
                width: parent.width
                visible: card.mode === "trim"
                spacing: 14
                Row {
                    width: parent.width
                    spacing: 10
                    TextField {
                        width: (parent.width - 10) / 2
                        label: "Start (e.g. 0:05)"
                        text: card.startTime
                        onEdited: t => card.startTime = t
                        onAccepted: card.submit()
                    }
                    TextField {
                        width: (parent.width - 10) / 2
                        label: "End (e.g. 0:30)"
                        text: card.endTime
                        onEdited: t => card.endTime = t
                        onAccepted: card.submit()
                    }
                }
                Rectangle {
                    width: parent.width; height: 58; color: Colors.surface_container_high; radius: Motion.shapeLarge
                    Row {
                        anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 14; spacing: 12
                        Column {
                            anchors.verticalCenter: parent.verticalCenter; width: parent.width - reencSw.width - 12
                            StyledText { role: "bodyLarge"; color: Colors.on_surface; text: "Frame-exact re-encode" }
                            StyledText { role: "bodySmall"; color: Colors.on_surface_variant; text: "Off = instant lossless stream copy" }
                        }
                        Switch { id: reencSw; anchors.verticalCenter: parent.verticalCenter; checked: card.reencode; onToggled: card.reencode = !card.reencode }
                    }
                }
            }

            // Footer
            Row {
                anchors.right: parent.right
                spacing: 8
                Button {
                    style: "text"
                    text: "Cancel"
                    onClicked: card.close()
                }
                Button {
                    style: "filled"
                    icon: card.heroIcon
                    text: card.ctaLabel
                    onClicked: card.submit()
                }
            }
        }
    }
}
