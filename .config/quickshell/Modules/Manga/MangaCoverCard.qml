pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// Expressive M3E portrait Manga Volume Card.
// Full-bleed cover art with 100 Hz SpringValue zoom-on-focus, corner morph (shapeLargeIncreased -> shapeExtraLargeIncreased),
// level-3 Elevation, sibling dimming, vivid solid M3E status badges, and right-click context menu support.
Item {
    id: card

    required property var vol
    property var series: null
    property bool showSeriesTitle: true
    property bool isNext: false
    property bool isCurrent: false
    property bool focused: false
    property bool dimSibling: false
    property int staggerIndex: 0
    property bool shown: true

    signal activated(int volId, rect coverRect, url coverSource)
    signal contextMenuRequested(var vol, var series, Item anchorItem, point localPos)
    signal hoverChanged(int volId, bool hovered)

    readonly property bool fin: !!vol && vol.finished
    readonly property bool prog: !!vol && vol.started && !vol.finished
    readonly property real pct: !vol ? 0 : vol.finished ? 1 : vol.started && vol.pages > 0 ? Math.min(1, (vol.max + 1) / vol.pages) : 0
    readonly property bool lit: hit.containsMouse || openBtn.hovered || menuBtn.hovered
    readonly property real coverH: Math.round(width * 1.42)

    implicitHeight: coverH + 56
    z: lit || focused ? 2 : 0

    onLitChanged: if (vol) hoverChanged(vol.id, lit)
    Component.onDestruction: if (vol) hoverChanged(vol.id, false)

    function triggerActivate() {
        if (!vol) return;
        const p = cover.mapToItem(null, 0, 0);
        activated(vol.id, Qt.rect(p.x, p.y, cover.width, cover.height), coverImg.source);
    }

    function coverRectIn(targetItem) {
        const p = cover.mapToItem(targetItem, 0, 0);
        return Qt.rect(p.x, p.y, cover.width, cover.height);
    }
    readonly property url coverSource: coverImg.source

    Appear {
        shown: card.shown
        delay: Math.min(card.staggerIndex, 14) * 18
        lift: 10
        frameSpring: true
    }

    Item {
        id: cardBody
        anchors.fill: parent
        opacity: card.dimSibling && !card.lit && !card.focused ? 0.80 : 1.0
        Behavior on opacity { Fade { speed: "fast" } }

        // ---- Cover Container ----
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
                    id: coverImg
                    anchors.fill: parent
                    source: card.vol ? Manga.cover(card.vol.cover) : ""
                    sourceSize.width: 360
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    scale: artS.value
                    opacity: card.fin ? 0.76 : 1.0
                    Behavior on opacity { Fade {} }
                }

                // Bottom progress track + vivid primary fill (only while in progress)
                Rectangle {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: 6
                    visible: card.prog
                    color: Qt.alpha(Colors.scrim, 0.45)

                    SpringValue {
                        id: barW
                        stiffness: 380
                        ratio: 0.82
                        target: card.pct
                        Component.onCompleted: value = target
                    }
                    Rectangle {
                        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                        width: Math.max(8, parent.width * barW.value)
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

            // ---- Vivid Solid Status Medallions ----
            // Finished: solid tertiary clover4 badge
            ShapeBadge {
                anchors { top: parent.top; right: parent.right; margins: 8 }
                width: 34
                height: 34
                badgeScale: card.fin ? 1 : 0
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

            // In progress: crisp solid primary_container % pill (replaces muddy dark ring)
            Rectangle {
                anchors { top: parent.top; right: parent.right; margins: 8 }
                visible: card.prog
                height: 24
                width: pctLbl.implicitWidth + 16
                radius: Motion.shapeFull
                color: Colors.primary_container

                StyledText {
                    id: pctLbl
                    anchors.centerIn: parent
                    role: "labelSmall"
                    emphasized: true
                    preset: "badge"
                    color: Colors.on_primary_container
                    text: Math.max(1, Math.round(card.pct * 100)) + "%"
                }
            }

            // Next unread volume: solid primary cookie9 badge
            ShapeBadge {
                anchors { top: parent.top; left: parent.left; margins: 8 }
                width: 42
                height: 42
                badgeScale: card.isNext ? 1 : 0
                visible: badgeScale > 0.02
                shapeRest: "cookie9"
                shapeActive: "sunny"
                calmRest: false
                active: card.lit || card.focused
                spinning: card.shown && (card.lit || card.focused)
                color: Colors.primary

                StyledText {
                    anchors.centerIn: parent
                    role: "labelSmall"
                    emphasized: true
                    preset: "badge"
                    color: Colors.on_primary
                    text: "NEXT"
                }
            }

            // Pointer hit area (left click = read, right click = context menu)
            MouseArea {
                id: hit
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onClicked: mouse => {
                    if (mouse.button === Qt.RightButton)
                        card.contextMenuRequested(card.vol, card.series, coverBox, Qt.point(mouse.x, mouse.y));
                    else
                        card.triggerActivate();
                }
            }

            // Overflow menu trigger (hover/focus only)
            IconButton {
                id: menuBtn
                readonly property bool showing: card.lit || card.focused
                anchors { left: parent.left; bottom: parent.bottom; leftMargin: 8; bottomMargin: card.prog ? 14 : 8 }
                size: "xs"
                icon: "more_vert"
                color: Colors.surface_container_highest
                contentColor: Colors.on_surface
                opacity: showing ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { Fade { speed: "fast" } }
                onClicked: card.contextMenuRequested(card.vol, card.series, menuBtn, Qt.point(0, 0))
                Tooltip { text: "Volume actions" }
            }

            // Quick-read primary FAB (pops in on hover/focus or stays on active Continue volume)
            IconButton {
                id: openBtn
                readonly property bool showing: card.lit || card.focused || card.isCurrent
                anchors { right: parent.right; bottom: parent.bottom; rightMargin: 8; bottomMargin: card.prog ? 14 : 8 }
                size: "s"
                icon: card.isCurrent ? "auto_stories" : "play_arrow"
                color: Colors.primary
                contentColor: Colors.on_primary
                opacity: showing ? 1 : 0
                visible: opacity > 0.01
                SpringValue {
                    id: openS
                    stiffness: 700
                    ratio: 0.65
                    target: openBtn.showing ? 1.0 : 0.55
                    Component.onCompleted: value = target
                }
                scale: openS.value
                Behavior on opacity { Fade { speed: "fast" } }
                onClicked: card.triggerActivate()
                Tooltip { text: card.isCurrent ? "Resume reading" : "Read volume" }
            }
        }

        // ---- Clean Editorial Metadata ----
        Column {
            anchors { top: coverBox.bottom; topMargin: 10; left: parent.left; right: parent.right }
            spacing: 2

            StyledText {
                width: parent.width
                role: "titleMedium"
                emphasized: true
                jp: true
                elide: Text.ElideRight
                color: card.isCurrent ? Colors.primary : Colors.on_surface
                text: card.showSeriesTitle
                    ? (card.series ? card.series.title : "")
                    : (card.vol ? card.vol.title : "")
            }

            StyledText {
                width: parent.width
                role: "bodyMedium"
                jp: true
                elide: Text.ElideRight
                color: Colors.on_surface_variant
                text: {
                    if (!card.vol) return "";
                    const status = card.fin ? "Finished"
                                 : card.prog ? ("Page " + (card.vol.page + 1) + " of " + card.vol.pages)
                                 : (card.vol.pages + " pages");
                    return card.showSeriesTitle ? (card.vol.title + " · " + status) : status;
                }
            }
        }
    }
}
