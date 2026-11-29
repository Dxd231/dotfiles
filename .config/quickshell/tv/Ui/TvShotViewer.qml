import QtQuick
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// G-D2 + S5: Full-screen M3E game screenshot lightbox over TvStage (under sheets).
// Left/Right or mouse wheel steps shots; click a filmstrip thumb to jump; OK / "Use as Backdrop"
// pins the current shot as the game's custom hero art; right-click or Back closes.
Item {
    id: root
    anchors.fill: parent
    readonly property var sv: TvState.shotViewer
    readonly property bool open: !!sv && sv.shots && sv.shots.length > 0
    readonly property string currentUrl: open ? (sv.shots[sv.index] || "") : ""

    SpringValue {
        id: showK
        target: root.open ? 1 : 0
        stiffness: root.open ? 380 : 620
        ratio: 0.88
        epsilon: 0.002
    }

    opacity: showK.value
    visible: showK.value > 0.002
    enabled: open

    // Swallow all pointer events below + right-click Back + wheel stepping
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: mouse => {
            if (mouse.button === Qt.RightButton)
                TvState.closeShotViewer();
        }
        onWheel: wheel => {
            TvState.keysDrive();
            if (wheel.angleDelta.y > 0) TvState.stepShot(-1);
            else if (wheel.angleDelta.y < 0) TvState.stepShot(1);
        }
    }

    // Cinema backdrop scrim
    Rectangle {
        anchors.fill: parent
        color: Qt.alpha(Colors.scrim, 0.92)
    }

    // Top bar: title + counter pill + "Use as Backdrop" pill + Close button
    Item {
        id: header
        x: TvMetrics.safeX
        y: TvMetrics.safeTop
        width: parent.width - 2 * TvMetrics.safeX
        height: 56

        Row {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: 14

            Rectangle {
                height: 40
                width: countTxt.implicitWidth + 32
                radius: height / 2
                color: TvState.accentContainer
                anchors.verticalCenter: parent.verticalCenter
                StyledText {
                    id: countTxt
                    anchors.centerIn: parent
                    role: "labelLarge"
                    preset: "clock"
                    emphasized: true
                    color: TvState.textOnAccentContainer
                    text: root.open ? ((root.sv.index + 1) + " / " + root.sv.shots.length) : ""
                }
            }

            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                role: "headlineSmall"
                preset: "editorial"
                emphasized: true
                color: Colors.on_surface
                text: root.open ? root.sv.title : ""
            }
        }

        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 12

            TvPill {
                id: pinBtn
                text: "Use as Backdrop"
                icon: "photo_library"
                filled: true
                focused: false
                onClicked: if (root.open) TvState.pinShotAsHero(root.sv.gid, root.currentUrl)
            }

            TvBarButton {
                icon: "close"
                onClicked: TvState.closeShotViewer()
            }
        }
    }

    // Main screenshot stage
    Item {
        id: stage
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: header.bottom
        anchors.bottom: stripBox.top
        anchors.leftMargin: TvMetrics.safeX + 64
        anchors.rightMargin: TvMetrics.safeX + 64
        anchors.topMargin: 20
        anchors.bottomMargin: 20

        Item {
            id: frame
            readonly property real imgAspect: mainImg.status === Image.Ready && mainImg.implicitHeight > 0
                ? (mainImg.implicitWidth / mainImg.implicitHeight)
                : (16 / 9)
            anchors.centerIn: parent
            width: Math.min(parent.width, parent.height * imgAspect)
            height: width / imgAspect
            scale: 0.95 + 0.05 * showK.value

            Elevation {
                anchors.fill: parent
                radius: Motion.shapeExtraLarge
                level: 3
            }

            ClippingRectangle {
                anchors.fill: parent
                radius: Motion.shapeExtraLarge
                color: Colors.surface_container_low

                Image {
                    id: mainImg
                    anchors.fill: parent
                    source: root.currentUrl
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    smooth: true
                }
            }
        }

        // Prev / Next arrow pills for mouse users
        TvBarButton {
            anchors.left: parent.left
            anchors.leftMargin: -48
            anchors.verticalCenter: parent.verticalCenter
            icon: "chevron_left"
            visible: root.open && root.sv.shots.length > 1
            onClicked: TvState.stepShot(-1)
        }
        TvBarButton {
            anchors.right: parent.right
            anchors.rightMargin: -48
            anchors.verticalCenter: parent.verticalCenter
            icon: "chevron_right"
            visible: root.open && root.sv.shots.length > 1
            onClicked: TvState.stepShot(1)
        }
    }

    // Bottom translucent filmstrip scrubber
    Rectangle {
        id: stripBox
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 44
        height: 100
        width: Math.min(parent.width - 2 * TvMetrics.safeX, stripRow.implicitWidth + 32)
        radius: Motion.shapeExtraLarge
        color: Qt.alpha(Colors.surface_container, 0.88)

        Row {
            id: stripRow
            anchors.centerIn: parent
            spacing: 12

            Repeater {
                model: root.open ? root.sv.shots : []
                delegate: Item {
                    id: th
                    required property string modelData
                    required property int index
                    readonly property bool active: root.open && root.sv.index === index
                    width: 136
                    height: 76

                    SpringValue {
                        id: sc
                        target: th.active ? 1.07 : 1.0
                        stiffness: 800
                        ratio: 0.65
                    }
                    SpringValue {
                        id: thRad
                        target: th.active ? Motion.shapeLarge : Motion.shapeMedium
                        stiffness: 800
                        ratio: 0.6
                        epsilon: 0.1
                    }

                    Item {
                        anchors.fill: parent
                        scale: sc.value

                        Elevation {
                            anchors.fill: parent
                            radius: thRad.value
                            level: th.active ? 2 : 0
                        }

                        ClippingRectangle {
                            anchors.fill: parent
                            radius: thRad.value
                            color: Colors.surface_container_high

                            Image {
                                anchors.fill: parent
                                source: th.modelData
                                fillMode: Image.PreserveAspectCrop
                                sourceSize.width: 280
                                asynchronous: true
                                smooth: true
                                opacity: th.active ? 1.0 : 0.55
                                Behavior on opacity { Fade {} }
                            }

                            Rectangle {
                                visible: th.active
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 6
                                width: 32
                                height: 4
                                radius: 2
                                color: TvState.accent
                            }

                            StateLayer {
                                tint: Colors.on_surface
                                hovered: thHover.hovered
                                radius: thRad.value
                            }
                        }
                    }

                    HoverHandler { id: thHover }
                    TapHandler {
                        gesturePolicy: TapHandler.WithinBounds
                        onTapped: if (root.open) TvState.shotViewer = Object.assign({}, root.sv, { index: th.index })
                    }
                }
            }
        }
    }
}
