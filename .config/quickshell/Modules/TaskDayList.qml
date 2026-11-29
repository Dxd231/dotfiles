pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs
import qs.Components
import qs.Services

// The days of a task, under its heatmap: the last two weeks newest first, or only the day picked
// on the heatmap. Connected M3E rows with a morphing ShapeBadge status indicator, solid state pill,
// and quick tick/undo toggle.
Item {
    id: root

    property var task: null
    property var heat: null                 // the HeatmapGrid, for its cells, state text and tickDay
    property string selectedKey: ""
    // by id: the task object itself is replaced on every change, a tick included
    readonly property string taskId: task ? task.id : ""

    function dayLabel(key) {
        if (key === Tasks.todayKey)
            return "Today";
        if (key === Tasks.keyOf(Tasks.addDays(Tasks.dateOf(Tasks.todayKey), -1)))
            return "Yesterday";
        return Qt.formatDate(Tasks.dateOf(key), "ddd d MMM");
    }
    readonly property var rows: {
        const cells = heat ? heat.cells : [];
        if (selectedKey !== "") {
            const c = cells.find(x => x.key === selectedKey);
            return c && c.state !== "future" ? [c] : [];
        }
        const out = [];
        for (let i = cells.length - 1; i >= 0 && out.length < 14; i--) {
            const c = cells[i];
            // days the task doesn't repeat on, and days before it existed, are not worth a row
            if (c.state === "future" || c.state === "off" || c.state === "before")
                continue;
            out.push(c);
        }
        return out;
    }

    ListView {
        id: list
        anchors.fill: parent
        clip: true
        spacing: 2
        boundsBehavior: Flickable.StopAtBounds
        // a row count, not the rows: delegates stay put while the days underneath change
        model: root.rows.length
        Connections {
            target: root
            function onSelectedKeyChanged() { list.positionViewAtBeginning(); }
            function onTaskIdChanged() { list.positionViewAtBeginning(); }
        }

        StyledText {
            parent: list
            anchors.centerIn: parent
            opacity: root.rows.length === 0 ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { Fade {} }
            horizontalAlignment: Text.AlignHCenter
            role: "bodyMedium"
            color: Colors.on_surface_variant
            text: root.selectedKey !== "" ? "Nothing to tick on that day." : "No days yet."
        }

        delegate: Item {
            id: row
            required property int index
            readonly property var c: root.rows[index]
            readonly property string st: c ? c.state : ""
            readonly property bool isToday: !!c && c.key === Tasks.todayKey
            readonly property bool isFirst: index === 0
            readonly property bool isLast: index === root.rows.length - 1
            readonly property color accent: root.task ? Tasks.accentFor(root.task) : Colors.primary
            readonly property color onAccent: root.task ? Tasks.onAccentFor(root.task) : Colors.on_primary
            readonly property string pillText: c && root.heat ? root.heat.stateText(c) : ""
            readonly property color pillBg: st === "done"
                ? (root.task ? Tasks.containerFor(root.task) : Colors.primary_container)
                : st === "partial" ? Colors.secondary_container
                : st === "skipped" ? Colors.tertiary_container
                : Colors.surface_container_low
            readonly property color pillFg: st === "done"
                ? (root.task ? Tasks.onContainerFor(root.task) : Colors.on_primary_container)
                : st === "partial" ? Colors.on_secondary_container
                : st === "skipped" ? Colors.on_tertiary_container
                : Colors.on_surface_variant

            width: list.width
            height: 50

            // the rows come in one after the other, again whenever the day or the task changes
            Appear { id: rowIn; delay: Math.min(row.index, 6) * 35; lift: 10; frameSpring: true }
            Connections {
                target: root
                function onSelectedKeyChanged() { rowIn.replay(); }
                function onTaskIdChanged() { rowIn.replay(); }
            }

            HoverHandler { id: hover }
            Rectangle {
                id: cardBg
                anchors.fill: parent
                topLeftRadius: row.isFirst ? Motion.shapeLarge : Motion.shapeExtraSmall
                topRightRadius: row.isFirst ? Motion.shapeLarge : Motion.shapeExtraSmall
                bottomLeftRadius: row.isLast ? Motion.shapeLarge : Motion.shapeExtraSmall
                bottomRightRadius: row.isLast ? Motion.shapeLarge : Motion.shapeExtraSmall
                color: Colors.surface_container_high
                StateLayer {
                    hovered: hover.hovered
                    radius: row.isFirst || row.isLast ? Motion.shapeLarge : Motion.shapeExtraSmall
                    color: Colors.on_surface
                }
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                spacing: 10

                // status medallion: morphs to cookie9 when done, calm circle otherwise
                ShapeBadge {
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 32
                    shapeRest: "circle"
                    shapeActive: "cookie9"
                    active: row.st === "done"
                    calmRest: true
                    color: row.st === "done" ? row.accent
                        : row.st === "partial" ? Colors.secondary_container
                        : row.st === "skipped" ? Colors.tertiary_container
                        : Colors.surface_container_highest
                    Icon {
                        anchors.centerIn: parent
                        size: 16
                        name: row.st === "done" ? "check"
                            : row.st === "partial" ? "timelapse"
                            : row.st === "skipped" ? "bedtime"
                            : row.st === "pending" ? "radio_button_unchecked"
                            : "close"
                        color: row.st === "done" ? row.onAccent
                            : row.st === "partial" ? Colors.on_secondary_container
                            : row.st === "skipped" ? Colors.on_tertiary_container
                            : Colors.on_surface_variant
                    }
                }

                // date label + solid "NOW" badge when applicable
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    StyledText {
                        role: "bodyLarge"
                        emphasized: true
                        elide: Text.ElideRight
                        text: row.c ? root.dayLabel(row.c.key) : ""
                    }
                    Rectangle {
                        visible: row.isToday
                        implicitWidth: todayTag.implicitWidth + 12
                        implicitHeight: 20
                        radius: height / 2
                        color: Colors.primary_container
                        StyledText {
                            id: todayTag
                            anchors.centerIn: parent
                            role: "labelSmall"
                            emphasized: true
                            color: Colors.on_primary_container
                            text: "NOW"
                        }
                    }
                    Item { Layout.fillWidth: true }
                }

                // solid state / count / note pill
                Rectangle {
                    visible: row.pillText !== ""
                    implicitWidth: Math.min(132, stateLabel.implicitWidth + 16)
                    implicitHeight: 24
                    radius: height / 2
                    color: row.pillBg
                    Behavior on color { ColorFade {} }
                    StyledText {
                        id: stateLabel
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        horizontalAlignment: Text.AlignHCenter
                        role: "labelSmall"
                        emphasized: true
                        elide: Text.ElideRight
                        color: row.pillFg
                        text: row.pillText
                    }
                }

                // tick or undo that day
                IconButton {
                    icon: "check"
                    size: "xs"
                    style: row.st === "done" ? "filled" : "tonal"
                    color: row.st === "done" ? row.accent : Colors.surface_container_highest
                    contentColor: row.st === "done" ? row.onAccent : Colors.on_surface_variant
                    enabled: row.st !== "future"
                    onClicked: if (row.c && root.heat) root.heat.tickDay(row.c.key)
                    Tooltip { text: row.st === "done" ? "Undo day" : "Mark done" }
                }
            }
        }
    }
}
