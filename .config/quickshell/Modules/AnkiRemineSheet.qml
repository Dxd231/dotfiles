pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components
import qs.Services

// Modal M3E Remine Sheet (`M` during review or "Remine" in the Note Editor):
//  1. Re-capture snapshot (480p animated AVIF / 720p still AVIF) & sentence audio with ±0.5 s time nudge
//  2. Re-span surrounding subtitle lines from the sidecar .srt/.ass (+ AJT furigana rebuild + media re-cut)
//  3. Re-fetch Yomitan / AJT furigana & pitch in place (preserving review history)
//  4. Batch upgrade existing low-res (200p) snapshots on disk to 480p with live WavyProgress & Cancel
Item {
    id: sheet

    property bool open: false
    property real noteId: 0
    signal closeRequested()

    readonly property var info: AnkiReview.remineData
    readonly property bool busy: AnkiReview.remineBusy
    readonly property bool hasVideo: !!info && !!info.videoPath && info.videoPath !== ""
    readonly property bool hasCues: !!info && !!info.cues && info.cues.length > 0
    readonly property bool lowRes: !!info && info.picHeight > 0 && info.picHeight < 600

    property double t0: 0
    property double t1: 0
    property bool animated: true
    property int spanStart: -1
    property int spanEnd: -1

    function fmtSec(s) {
        if (s < 0)
            return "--:--";
        const m = Math.floor(s / 60);
        const rem = (s % 60).toFixed(1).padStart(4, "0");
        return m + ":" + rem;
    }

    function toggleCue(cueIdx) {
        if (spanStart < 0 || spanEnd < 0) {
            spanStart = cueIdx;
            spanEnd = cueIdx;
            return;
        }
        if (cueIdx === spanStart && cueIdx === spanEnd)
            return;
        if (cueIdx < spanStart) {
            spanStart = cueIdx;
        } else if (cueIdx > spanEnd) {
            spanEnd = cueIdx;
        } else if (cueIdx === spanStart) {
            spanStart = cueIdx + 1;
        } else if (cueIdx === spanEnd) {
            spanEnd = cueIdx - 1;
        } else {
            spanStart = cueIdx;
            spanEnd = cueIdx;
        }
    }

    Connections {
        target: AnkiReview
        function onRemineDataChanged() {
            const d = AnkiReview.remineData;
            if (!d)
                return;
            sheet.t0 = d.t0 >= 0 ? d.t0 : 0;
            sheet.t1 = d.t1 >= 0 ? d.t1 : 0;
            if (d.span && d.span.length === 2) {
                sheet.spanStart = d.span[0];
                sheet.spanEnd = d.span[1];
            } else {
                sheet.spanStart = -1;
                sheet.spanEnd = -1;
            }
        }
    }

    SpringValue {
        id: anim
        target: sheet.open ? 1 : 0
        stiffness: sheet.open ? 440 : 720
        ratio: sheet.open ? 0.8 : 1
        epsilon: 0.002
        Component.onCompleted: value = target
    }

    implicitWidth: 640
    implicitHeight: Math.min(720, col.implicitHeight + 56)
    visible: anim.value > 0.005
    opacity: Math.min(1, anim.value * 1.4)
    scale: 0.94 + 0.06 * anim.value

    Elevation {
        anchors.fill: card
        radius: card.radius
        level: 3
    }

    Rectangle {
        id: card
        anchors.fill: parent
        radius: Motion.shapeExtraLarge
        color: Colors.surface_container
        clip: true

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onWheel: w => w.accepted = true
        }

        Flickable {
            anchors.fill: parent
            anchors.margins: 28
            contentWidth: width
            contentHeight: col.implicitHeight
            interactive: contentHeight > height
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            Column {
                id: col
                width: parent.width
                spacing: 16

                // ---- Header ----
                Item {
                    width: parent.width
                    height: headCol.implicitHeight
                    Column {
                        id: headCol
                        width: parent.width - 48
                        spacing: 6
                        Row {
                            spacing: 10
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "headlineSmall"
                                emphasized: true
                                jp: true
                                text: sheet.info ? sheet.info.expression : "Remine card"
                                color: Colors.on_surface
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: !!sheet.info && sheet.info.reading !== ""
                                role: "bodyLarge"
                                jp: true
                                text: sheet.info ? sheet.info.reading : ""
                                color: Colors.on_surface_variant
                            }
                        }
                        Flow {
                            width: parent.width
                            spacing: 6
                            InfoPill {
                                visible: !!sheet.info && sheet.info.picHeight > 0
                                text: sheet.info
                                    ? sheet.info.picWidth + "×" + sheet.info.picHeight + (sheet.lowRes ? " · low-res" : "")
                                    : ""
                                container: sheet.lowRes ? Colors.error_container : Colors.primary_container
                                content: sheet.lowRes ? Colors.on_error_container : Colors.on_primary_container
                            }
                            InfoPill {
                                visible: sheet.hasVideo
                                text: sheet.info ? sheet.info.videoName : ""
                                container: Colors.surface_container_high
                                content: Colors.on_surface_variant
                            }
                            InfoPill {
                                visible: !!sheet.info && !sheet.hasVideo
                                text: "Source video not found on disk"
                                container: Colors.surface_container_high
                                content: Colors.on_surface_variant
                            }
                        }
                    }
                    IconButton {
                        anchors.right: parent.right
                        anchors.top: parent.top
                        icon: "close"
                        size: "s"
                        onClicked: sheet.closeRequested()
                        Tooltip { text: "Close"; keys: "Esc" }
                    }
                }

                // Loading / error banner
                Row {
                    visible: sheet.busy && !sheet.info
                    spacing: 12
                    LoadingIndicator { width: 28; height: 28; contained: true }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "bodyMedium"
                        text: "Locating source video and subtitles…"
                        color: Colors.on_surface_variant
                    }
                }

                Rectangle {
                    visible: AnkiReview.remineError !== ""
                    width: parent.width
                    implicitHeight: errLbl.implicitHeight + 20
                    radius: Motion.shapeMedium
                    color: Colors.error_container
                    StyledText {
                        id: errLbl
                        x: 14
                        y: 10
                        width: parent.width - 28
                        wrapMode: Text.Wrap
                        role: "labelLarge"
                        text: AnkiReview.remineError
                        color: Colors.on_error_container
                    }
                }

                // ---- Section 1: Media Re-capture (480p / 720p + Time Nudge) ----
                Rectangle {
                    visible: sheet.hasVideo
                    width: parent.width
                    implicitHeight: mediaCol.implicitHeight + 32
                    radius: Motion.shapeLarge
                    color: Colors.surface_container_high

                    Column {
                        id: mediaCol
                        x: 16
                        y: 16
                        width: parent.width - 32
                        spacing: 12

                        Item {
                            width: parent.width
                            height: 36
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "titleSmall"
                                emphasized: true
                                text: "Snapshot & Audio"
                                color: Colors.on_surface
                            }
                            Row {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 2
                                ConnectedButton {
                                    position: "first"
                                    implicitHeight: 34
                                    text: "Animated 720p"
                                    selected: sheet.animated
                                    showCheck: false
                                    onClicked: sheet.animated = true
                                }
                                ConnectedButton {
                                    position: "last"
                                    implicitHeight: 34
                                    text: "Still 1080p"
                                    selected: !sheet.animated
                                    showCheck: false
                                    onClicked: sheet.animated = false
                                }
                            }
                        }

                        // Start / End timestamp nudge row
                        Row {
                            spacing: 12
                            // Start nudge
                            Rectangle {
                                height: 40
                                width: startRow.implicitWidth + 12
                                radius: height / 2
                                color: Colors.surface_container
                                Row {
                                    id: startRow
                                    anchors.centerIn: parent
                                    spacing: 4
                                    IconButton {
                                        size: "xs"
                                        icon: "remove"
                                        onClicked: sheet.t0 = Math.max(0, Math.round((sheet.t0 - 0.5) * 10) / 10)
                                        Tooltip { text: "Start −0.5s" }
                                    }
                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        role: "labelLarge"
                                        emphasized: true
                                        text: "Start " + sheet.fmtSec(sheet.t0)
                                        color: Colors.on_surface
                                    }
                                    IconButton {
                                        size: "xs"
                                        icon: "add"
                                        onClicked: sheet.t0 = Math.min(Math.max(0, sheet.t1 - 0.4), Math.round((sheet.t0 + 0.5) * 10) / 10)
                                        Tooltip { text: "Start +0.5s" }
                                    }
                                }
                            }
                            // End nudge
                            Rectangle {
                                height: 40
                                width: endRow.implicitWidth + 12
                                radius: height / 2
                                color: Colors.surface_container
                                Row {
                                    id: endRow
                                    anchors.centerIn: parent
                                    spacing: 4
                                    IconButton {
                                        size: "xs"
                                        icon: "remove"
                                        onClicked: sheet.t1 = Math.max(sheet.t0 + 0.4, Math.round((sheet.t1 - 0.5) * 10) / 10)
                                        Tooltip { text: "End −0.5s" }
                                    }
                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        role: "labelLarge"
                                        emphasized: true
                                        text: "End " + sheet.fmtSec(sheet.t1)
                                        color: Colors.on_surface
                                    }
                                    IconButton {
                                        size: "xs"
                                        icon: "add"
                                        onClicked: sheet.t1 = Math.round((sheet.t1 + 0.5) * 10) / 10
                                        Tooltip { text: "End +0.5s" }
                                    }
                                }
                            }
                        }

                        Row {
                            spacing: 8
                            Button {
                                size: "s"
                                style: "filled"
                                icon: "photo_camera"
                                text: sheet.busy ? "Capturing…" : "Re-capture Snapshot"
                                enabled: !sheet.busy
                                onClicked: AnkiReview.remineRecapture({
                                    noteId: sheet.info.noteId,
                                    videoPath: sheet.info.videoPath,
                                    t0: sheet.t0,
                                    t1: sheet.t1,
                                    animated: sheet.animated,
                                    capturePicture: true,
                                    captureAudio: false
                                }, () => AnkiReview.remineInspect(sheet.info.noteId))
                            }
                            Button {
                                size: "s"
                                style: "tonal"
                                icon: "movie_edit"
                                text: "Snapshot + Audio"
                                enabled: !sheet.busy
                                onClicked: AnkiReview.remineRecapture({
                                    noteId: sheet.info.noteId,
                                    videoPath: sheet.info.videoPath,
                                    t0: sheet.t0,
                                    t1: sheet.t1,
                                    animated: sheet.animated,
                                    capturePicture: true,
                                    captureAudio: true
                                }, () => AnkiReview.remineInspect(sheet.info.noteId))
                            }
                        }
                    }
                }

                // ---- Section 2: Subtitle Line Span ----
                Rectangle {
                    visible: sheet.hasCues
                    width: parent.width
                    implicitHeight: spanCol.implicitHeight + 32
                    radius: Motion.shapeLarge
                    color: Colors.surface_container_high

                    Column {
                        id: spanCol
                        x: 16
                        y: 16
                        width: parent.width - 32
                        spacing: 10

                        Item {
                            width: parent.width
                            height: 32
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "titleSmall"
                                emphasized: true
                                text: "Subtitle Span"
                                color: Colors.on_surface
                            }
                            Button {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                size: "xs"
                                style: "tonal"
                                icon: "content_cut"
                                text: "Apply Span & Re-cut"
                                enabled: !sheet.busy && sheet.spanStart >= 0
                                onClicked: AnkiReview.remineRespan({
                                    noteId: sheet.info.noteId,
                                    subPath: sheet.info.subPath,
                                    videoPath: sheet.info.videoPath,
                                    span: [sheet.spanStart, sheet.spanEnd],
                                    expression: sheet.info.expression,
                                    animated: sheet.animated,
                                    captureMedia: true
                                }, () => AnkiReview.remineInspect(sheet.info.noteId))
                            }
                        }

                        Column {
                            width: parent.width
                            spacing: 2
                            Repeater {
                                model: sheet.hasCues ? sheet.info.cues : []
                                Clickable {
                                    id: cueRow
                                    required property var modelData
                                    required property int index
                                    readonly property bool inSpan: modelData.i >= sheet.spanStart && modelData.i <= sheet.spanEnd
                                    readonly property bool first: index === 0
                                    readonly property bool last: index === (sheet.info.cues.length - 1)
                                    width: spanCol.width
                                    height: Math.max(36, cueTxt.implicitHeight + 14)
                                    topLeftRadius: first ? Motion.shapeMedium : Motion.shapeExtraSmall
                                    topRightRadius: topLeftRadius
                                    bottomLeftRadius: last ? Motion.shapeMedium : Motion.shapeExtraSmall
                                    bottomRightRadius: bottomLeftRadius
                                    color: inSpan ? Colors.secondary_container : Colors.surface_container
                                    contentColor: inSpan ? Colors.on_secondary_container : Colors.on_surface
                                    onClicked: sheet.toggleCue(modelData.i)

                                    Row {
                                        x: 12
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width - 24
                                        spacing: 10
                                        StyledText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            role: "labelSmall"
                                            text: sheet.fmtSec(cueRow.modelData.start)
                                            color: cueRow.inSpan ? Colors.on_secondary_container : Colors.on_surface_variant
                                        }
                                        StyledText {
                                            id: cueTxt
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: parent.width - 56
                                            wrapMode: Text.Wrap
                                            jp: true
                                            role: "bodyMedium"
                                            emphasized: cueRow.inSpan
                                            text: cueRow.modelData.text
                                            color: cueRow.contentColor
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ---- Section 3: Definition & AJT Rebuild ----
                Rectangle {
                    visible: !!sheet.info
                    width: parent.width
                    implicitHeight: ajtRow.height + 24
                    radius: Motion.shapeLarge
                    color: Colors.surface_container_high

                    Item {
                        id: ajtRow
                        x: 16
                        y: 12
                        width: parent.width - 32
                        height: Math.max(36, ajtTxtCol.implicitHeight)
                        Column {
                            id: ajtTxtCol
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2
                            StyledText {
                                role: "titleSmall"
                                emphasized: true
                                text: "Furigana, Pitch & Metadata"
                                color: Colors.on_surface
                            }
                            StyledText {
                                role: "labelMedium"
                                text: "Rebuilds in place — review history is preserved"
                                color: Colors.on_surface_variant
                            }
                        }
                        Button {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            size: "xs"
                            style: "tonal"
                            icon: "wand_stars"
                            text: "Rebuild AJT"
                            enabled: !sheet.busy
                            onClicked: AnkiReview.remineRefetch(sheet.info.noteId, sheet.info.expression, sheet.info.reading)
                        }
                    }
                }

                // ---- Section 4: Batch Upgrade Low-Res (200p -> 480p) ----
                Rectangle {
                    width: parent.width
                    implicitHeight: batchCol.implicitHeight + 28
                    radius: Motion.shapeLarge
                    color: Colors.surface_container_high

                    Column {
                        id: batchCol
                        x: 16
                        y: 14
                        width: parent.width - 32
                        spacing: 10

                        Item {
                            width: parent.width
                            height: 36
                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 2
                                StyledText {
                                    role: "titleSmall"
                                    emphasized: true
                                    text: "Batch Remine (→ 720p)"
                                    color: Colors.on_surface
                                }
                                StyledText {
                                    role: "labelMedium"
                                    color: Colors.on_surface_variant
                                    text: AnkiReview.batchRunning
                                        ? (AnkiReview.batchDone + " / " + AnkiReview.batchTotal
                                           + (AnkiReview.batchCurrent !== "" ? " · " + AnkiReview.batchCurrent : ""))
                                        : AnkiReview.batchUpgradeable >= 0
                                            ? (AnkiReview.batchUpgradeable === 0
                                               ? "All matched snapshots are already high-res"
                                               : AnkiReview.batchUpgradeable + " low-res snapshots matched on disk")
                                            : "Scan library for low-res (< 720p) snapshots"
                                }
                            }
                            Row {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 8
                                Button {
                                    visible: !AnkiReview.batchRunning
                                    size: "xs"
                                    style: "text"
                                    icon: "refresh"
                                    text: "Scan"
                                    enabled: !sheet.busy
                                    onClicked: AnkiReview.batchScanUpgrades()
                                }
                                Button {
                                    visible: !AnkiReview.batchRunning && AnkiReview.batchUpgradeable > 0
                                    size: "xs"
                                    style: "filled"
                                    icon: "upgrade"
                                    text: "Upgrade All (" + AnkiReview.batchUpgradeable + ")"
                                    onClicked: AnkiReview.batchStartUpgrade()
                                }
                                Button {
                                    visible: AnkiReview.batchRunning
                                    size: "xs"
                                    style: "tonal"
                                    icon: "close"
                                    text: "Cancel"
                                    onClicked: AnkiReview.batchCancelUpgrade()
                                }
                            }
                        }

                        WavyProgress {
                            visible: AnkiReview.batchRunning
                            width: parent.width
                            value: AnkiReview.batchTotal > 0 ? AnkiReview.batchDone / AnkiReview.batchTotal : 0
                            waving: AnkiReview.batchRunning
                            indeterminate: AnkiReview.batchRunning && AnkiReview.batchTotal === 0
                        }
                    }
                }
            }
        }
    }
}
