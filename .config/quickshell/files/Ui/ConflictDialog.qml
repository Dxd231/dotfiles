import QtQuick
import QtQuick.Layouts
import qs
import qs.Components
import qs.Services
import "Format.js" as Format

// "This name is taken" during a copy or move (Ops.conflict), as an M3 basic dialog (docs/m3e/components.md "Dialogs"):
// a 32 % scrim that blocks the window (a choice is needed, so a click on it does nothing), a
// surface_container_high container, 28 corners, 24 padding; the icon (24, secondary) heads a centred headline
// and supporting text, then both items as a connected pair of two-line rows (thumbnail, where it is, size and
// date, a "Newer" pill on the newer one), an "Apply to all" switch while the job has more items to go, and the
// actions as text buttons on the trailing edge: Skip, Keep both, Replace (the confirming one last).
// Replace never deletes: the helper sends the old item to the Trash, and Undo brings it back.
// Keys (the window owns them): Enter replaces, Esc skips. A second question swaps the body in place.
Item {
    id: dlg

    readonly property bool shown: Ops.conflict !== null
    // the question on screen; kept while the dialog folds away and swapped mid-fade for the next one
    property var c: null
    property bool all: false
    readonly property var job: c ? Ops.jobs[c.job] || null : null
    readonly property int remaining: c ? Math.max(0, c.count - c.index - 1) : 0
    readonly property var src: c ? c.source : null
    readonly property var dst: c ? c.target : null
    readonly property bool folder: !!dst && dst.dir === true
    readonly property string name: c ? c.to.slice(c.to.lastIndexOf("/") + 1) : ""

    function choose(choice) {
        Ops.answer(choice, all && remaining > 0);
    }

    function _parent(p) {
        const d = p.slice(0, p.lastIndexOf("/"));
        return d === "" ? "/" : d.slice(d.lastIndexOf("/") + 1) || "/";
    }
    function _facts(e) {
        if (!e)
            return "";
        const amount = e.dir ? (e.count === 1 ? "1 item" : (e.count || 0) + " items") : Format.size(e.size || 0);
        return amount + "  ·  " + Format.date(e.mtime);
    }

    Connections {
        target: Ops
        function onConflictChanged() {
            const n = Ops.conflict;
            if (!n)
                return;
            if (!dlg.c || openS.value < 0.5) {
                if (!dlg.c || dlg.c.job !== n.job)
                    dlg.all = false;
                dlg.c = n;
            } else if (n.seq !== dlg.c.seq) {
                swap.next = n;
                swap.restart();
            }
        }
    }
    // the next question: the body dips out, changes, and comes back up
    property real _k: 1
    SequentialAnimation {
        id: swap
        property var next: null
        NumberAnimation { target: dlg; property: "_k"; to: 0; duration: 90; easing.type: Easing.InQuad }
        ScriptAction {
            script: {
                if (dlg.c && swap.next && dlg.c.job !== swap.next.job)
                    dlg.all = false;
                dlg.c = swap.next;
            }
        }
        NumberAnimation { target: dlg; property: "_k"; to: 1; duration: 220; easing.type: Easing.OutQuad }
    }

    // open springs out, close folds back quicker without overshoot (as Quick Look)
    SpringValue {
        id: openS
        target: dlg.shown ? 1 : 0
        stiffness: dlg.shown ? 380 : 700
        ratio: dlg.shown ? 0.8 : 1
        epsilon: 0.002
    }
    visible: openS.value > 0.01

    Rectangle {
        anchors.fill: parent
        color: Colors.scrim
        opacity: 0.32 * Math.min(1, openS.value)
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onWheel: w => w.accepted = true
        }
    }

    // the height follows the body (the switch row folds in and out) on the spatial spring
    SpringValue {
        id: sizeH
        target: body.implicitHeight + 48
        stiffness: 500
        ratio: 1
        epsilon: 0.5
        instant: !dlg.shown
    }

    Item {
        anchors.centerIn: parent
        width: card.width
        height: card.height
        scale: 0.92 + 0.08 * openS.value
        opacity: Math.max(0, Math.min(1, openS.value / 0.5))

        Elevation {
            anchors.fill: card
            radius: card.radius
            level: 3
        }
        Rectangle {
            id: card
            width: Math.max(280, Math.min(480, dlg.width - 96))
            height: Math.round(sizeH.value)
            radius: Motion.shapeExtraLarge
            color: Colors.surface_container_high
            clip: true

            MouseArea {
                anchors.fill: parent
                onWheel: w => w.accepted = true
            }

            ColumnLayout {
                id: body
                x: 24
                y: 24
                width: parent.width - 48
                spacing: 0

                // ---- icon, headline, supporting text (centred under the badge)
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 12
                    opacity: dlg._k
                    transform: Translate { y: (1 - dlg._k) * 6 }
                    ShapeBadge {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.preferredWidth: 48
                        Layout.preferredHeight: 48
                        width: 48
                        height: 48
                        shapeRest: "cookie9"
                        shapeActive: "cookie9"
                        calmRest: false
                        ownHover: false
                        color: Colors.secondary_container
                        Icon {
                            anchors.centerIn: parent
                            name: dlg.folder ? "folder_copy" : "file_copy"
                            size: 24
                            color: Colors.on_secondary_container
                        }
                    }
                    StyledText {
                        Layout.fillWidth: true
                        role: "headlineSmall"
                        preset: "editorial"
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideMiddle
                        color: Colors.on_surface
                        text: "Replace “" + dlg.name + "”?"
                    }
                    StyledText {
                        Layout.fillWidth: true
                        role: "bodyMedium"
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        color: Colors.on_surface_variant
                        text: dlg.c ? (dlg.folder ? "A folder" : "An item") + " with this name is already in “" + dlg._parent(dlg.c.to) + "”. "
                                      + (dlg.folder ? "Replacing it moves that folder and everything in it to the Trash." : "Replacing it moves that one to the Trash.")
                                    : " "
                    }
                }

                // ---- the two items: a connected pair (2 apart, large outer and extra-small inner corners)
                ColumnLayout {
                    Layout.topMargin: 16
                    Layout.fillWidth: true
                    spacing: 2
                    opacity: dlg._k
                    Repeater {
                        model: 2
                        Rectangle {
                            id: row
                            required property int index
                            readonly property var e: index === 0 ? dlg.dst : dlg.src
                            readonly property var other: index === 0 ? dlg.src : dlg.dst
                            readonly property bool newer: !!e && !!other && e.mtime > other.mtime
                            Layout.fillWidth: true
                            implicitHeight: 72
                            topLeftRadius: index === 0 ? Motion.shapeLarge : Motion.shapeExtraSmall
                            topRightRadius: topLeftRadius
                            bottomLeftRadius: index === 1 ? Motion.shapeLarge : Motion.shapeExtraSmall
                            bottomRightRadius: bottomLeftRadius
                            color: Colors.surface

                            Thumb {
                                id: pic
                                x: 12
                                anchors.verticalCenter: parent.verticalCenter
                                width: 48
                                height: 48
                                radius: Motion.shapeMedium
                                glyphSize: 24
                                entry: row.e || ({ kind: "file", path: "", mtime: 0 })
                            }
                            ColumnLayout {
                                anchors.left: pic.right
                                anchors.leftMargin: 16
                                anchors.right: tag.visible ? tag.left : parent.right
                                anchors.rightMargin: 16
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 0
                                StyledText {
                                    Layout.fillWidth: true
                                    role: "bodyLarge"
                                    elide: Text.ElideMiddle
                                    color: Colors.on_surface
                                    text: !dlg.c ? "" : row.index === 0 ? "Already in “" + dlg._parent(dlg.c.to) + "”"
                                        : (dlg.job && dlg.job.mode === "move" ? "Moving from “" : "Copying from “") + dlg._parent(dlg.c.from) + "”"
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    role: "bodyMedium"
                                    elide: Text.ElideRight
                                    color: Colors.on_surface_variant
                                    text: dlg._facts(row.e)
                                }
                            }
                            InfoPill {
                                id: tag
                                anchors.right: parent.right
                                anchors.rightMargin: 16
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Newer"
                                container: Colors.tertiary
                                content: Colors.on_tertiary
                                opacity: row.newer ? 1 : 0
                                visible: opacity > 0.01
                                Behavior on opacity { Fade {} }
                            }
                        }
                    }
                }

                // ---- "Apply to all": only while the job has more items to go
                Collapse {
                    id: allRow
                    Layout.fillWidth: true
                    open: dlg.remaining > 0
                    frameSpring: true
                    gap: 10
                    Rectangle {
                        implicitHeight: 56
                        radius: Motion.shapeLarge
                        color: Colors.surface
                        StyledText {
                            anchors.left: parent.left
                            anchors.leftMargin: 16
                            anchors.right: sw.left
                            anchors.rightMargin: 16
                            anchors.verticalCenter: parent.verticalCenter
                            role: "bodyLarge"
                            elide: Text.ElideRight
                            color: Colors.on_surface
                            text: "Apply to all  ·  " + (dlg.remaining === 1 ? "1 more item" : dlg.remaining + " more items")
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: dlg.all = !dlg.all
                        }
                        Switch {
                            id: sw
                            anchors.right: parent.right
                            anchors.rightMargin: 14
                            anchors.verticalCenter: parent.verticalCenter
                            checked: dlg.all
                            onToggled: dlg.all = !dlg.all
                        }
                    }
                }

                // ---- actions: text Skip, tonal Keep both, filled Replace
                RowLayout {
                    // 24 to the actions, 14 under the switch row (it moves with the row's reveal)
                    Layout.topMargin: 24 - 10 * allRow.reveal
                    Layout.fillWidth: true
                    spacing: 8
                    Item { Layout.fillWidth: true }
                    Button {
                        style: "text"
                        text: "Skip"
                        onClicked: dlg.choose("skip")
                    }
                    Button {
                        style: "tonal"
                        text: "Keep both"
                        onClicked: dlg.choose("keep")
                    }
                    Button {
                        style: "filled"
                        icon: "swap_horiz"
                        text: "Replace"
                        onClicked: dlg.choose("replace")
                    }
                }
            }
        }
    }
}
