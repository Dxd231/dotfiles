pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// Expressive M3E Series Poster Card for the Series library view.
// Displays the series' active/latest/first volume cover, a solid M3E volume-progress badge,
// bottom series-completion bar, and clean title + status subtitle.
Item {
    id: card

    required property var series
    property bool focused: false
    property bool dimSibling: false
    property int staggerIndex: 0
    property bool shown: true

    signal clicked(var series)
    signal hoverChanged(int seriesId, bool hovered)

    readonly property var volumes: series && series.volumes ? series.volumes : []
    readonly property int totalVols: volumes.length
    readonly property int finishedVols: {
        let c = 0;
        for (const v of volumes) if (v.finished) c++;
        return c;
    }
    readonly property bool allFinished: totalVols > 0 && finishedVols === totalVols
    // Pick the best cover: most recently read in-progress vol -> latest updated -> first vol
    readonly property var leadVol: {
        let best = null;
        for (const v of volumes) {
            if (v.started && !v.finished && (!best || v.updated > best.updated))
                best = v;
        }
        if (best) return best;
        for (const v of volumes) {
            if (v.updated > 0 && (!best || v.updated > best.updated))
                best = v;
        }
        return best || (volumes.length > 0 ? volumes[0] : null);
    }
    readonly property real completionPct: {
        if (totalVols === 0) return 0;
        let sum = 0;
        for (const v of volumes) {
            if (v.finished) sum += 1;
            else if (v.started && v.pages > 0) sum += Math.min(1, (v.max + 1) / v.pages);
        }
        return sum / totalVols;
    }
    readonly property bool hasStarted: completionPct > 0.001
    readonly property bool lit: hit.containsMouse
    readonly property real coverH: Math.round(width * 1.42)

    implicitHeight: coverH + 56
    z: lit || focused ? 2 : 0

    onLitChanged: if (series) hoverChanged(series.id, lit)
    Component.onDestruction: if (series) hoverChanged(series.id, false)

    Appear {
        shown: card.shown
        delay: Math.min(card.staggerIndex, 14) * 18
        lift: 10
        frameSpring: true
    }

    Item {
        anchors.fill: parent
        opacity: card.dimSibling && !card.lit && !card.focused ? 0.80 : 1.0
        Behavior on opacity { Fade { speed: "fast" } }

        Item {
            id: coverBox
            width: parent.width
            height: card.coverH

            SpringValue {
                id: pressS
                stiffness: 700
                ratio: 0.72
                epsilon: 0.0005
                target: hit.pressed ? 0.96 : 1.0
                Component.onCompleted: value = 1.0
            }
            SpringValue {
                id: artS
                stiffness: 360
                ratio: 0.82
                epsilon: 0.001
                target: card.lit || card.focused ? 1.07 : 1.0
                Component.onCompleted: value = 1.0
            }
            SpringValue {
                id: coverR
                stiffness: 460
                ratio: 0.82
                epsilon: 0.1
                target: hit.pressed ? Motion.shapeMedium
                      : (card.lit || card.focused) ? Motion.shapeExtraLargeIncreased
                      : Motion.shapeLargeIncreased
                Component.onCompleted: value = target
            }

            scale: pressS.value

            Elevation {
                anchors.fill: cover
                radius: coverR.value
                level: card.lit || card.focused ? 3 : 1
            }

            ClippingRectangle {
                id: cover
                anchors.fill: parent
                radius: coverR.value
                color: Colors.surface_container_high

                Image {
                    anchors.fill: parent
                    source: card.leadVol ? Manga.cover(card.leadVol.cover) : ""
                    sourceSize.width: 360
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    scale: artS.value
                }

                // Bottom series-completion bar (when partially read)
                Rectangle {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: 6
                    visible: card.hasStarted && !card.allFinished
                    color: Qt.alpha(Colors.scrim, 0.45)

                    Rectangle {
                        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                        width: Math.max(8, parent.width * card.completionPct)
                        color: Colors.primary
                    }
                }

                // State layer
                Rectangle {
                    anchors.fill: parent
                    color: Colors.on_surface
                    opacity: hit.pressed ? Motion.statePressed
                           : card.focused ? Motion.stateFocus
                           : card.lit ? Motion.stateHover : 0
                    visible: opacity > 0.001
                    Behavior on opacity { Fade { speed: "fast" } }
                }
            }

            // All finished: solid tertiary clover4 medallion
            ShapeBadge {
                anchors { top: parent.top; right: parent.right; margins: 8 }
                width: 34
                height: 34
                badgeScale: card.allFinished ? 1 : 0
                visible: badgeScale > 0.02
                shapeRest: "clover4"
                shapeActive: "sunny"
                calmRest: false
                active: card.lit || card.focused
                spinning: card.shown && (card.lit || card.focused)
                color: Colors.tertiary

                Icon {
                    anchors.centerIn: parent
                    name: "check"
                    size: 18
                    color: Colors.on_tertiary
                }
            }

            // Volume count / progress pill (top-right when not all finished)
            Rectangle {
                anchors { top: parent.top; right: parent.right; margins: 8 }
                visible: !card.allFinished && card.totalVols > 0
                height: 26
                width: countLbl.implicitWidth + 18
                radius: Motion.shapeFull
                color: card.hasStarted ? Colors.primary : Colors.secondary_container

                StyledText {
                    id: countLbl
                    anchors.centerIn: parent
                    role: "labelSmall"
                    emphasized: true
                    preset: "badge"
                    color: card.hasStarted ? Colors.on_primary : Colors.on_secondary_container
                    text: card.finishedVols > 0
                        ? (card.finishedVols + " / " + card.totalVols)
                        : (card.totalVols + (card.totalVols === 1 ? " vol" : " vols"))
                }
            }

            MouseArea {
                id: hit
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: card.clicked(card.series)
            }
        }

        // ---- Series Title + Status ----
        Column {
            anchors { top: coverBox.bottom; topMargin: 10; left: parent.left; right: parent.right }
            spacing: 2

            StyledText {
                width: parent.width
                role: "titleMedium"
                emphasized: true
                jp: true
                elide: Text.ElideRight
                color: Colors.on_surface
                text: card.series ? card.series.title : ""
            }

            StyledText {
                width: parent.width
                role: "bodyMedium"
                jp: true
                elide: Text.ElideRight
                color: Colors.on_surface_variant
                text: {
                    if (card.allFinished) return "All " + card.totalVols + " finished";
                    if (card.leadVol && card.leadVol.started && !card.leadVol.finished)
                        return "Reading " + card.leadVol.title;
                    return card.totalVols + (card.totalVols === 1 ? " volume" : " volumes");
                }
            }
        }
    }
}
