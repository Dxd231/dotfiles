pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// Editorial Home view for MangaLibrary:
//   1. Cinema Continue Reading Hero Card (blurred cover wash ONLY inside this card + flat tonal scrim)
//   2. "Reading now" responsive grid of active volumes
//   3. "Up next" responsive grid of the next unread volume in each started series
Item {
    id: home

    property var hero: null                // { series, vol, resume }
    property var readingList: []           // [{ v, s }]
    property var upNextList: []            // [{ v, s }]
    property int selVol: -1
    property int hoverVol: -1
    property bool shown: true

    signal pickVolume(int volId, rect coverRect, url coverSource)
    signal openSeries(var series)
    signal contextMenuRequested(var vol, var series, Item anchorItem, point localPos)
    signal volumeHoverChanged(int volId, bool hovered)

    function pct(v) {
        return !v ? 0 : v.finished ? 1 : v.started && v.pages > 0 ? Math.min(1, (v.max + 1) / v.pages) : 0;
    }

    function heroCoverRectIn(targetItem) {
        const p = heroCoverSlot.mapToItem(targetItem, 0, 0);
        return Qt.rect(p.x, p.y, heroCoverSlot.width, heroCoverSlot.height);
    }

    function resetScroll() {
        flick.contentY = 0;
    }

    Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: width
        contentHeight: contentCol.implicitHeight + 48
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: contentCol
            width: flick.width
            spacing: 28

            // ================================================================
            // 1. Cinema Continue Reading Hero Card
            // ================================================================
            Item {
                id: heroWrap
                visible: home.hero !== null
                width: parent.width
                height: visible ? 224 : 0

                Appear { shown: home.shown && heroWrap.visible; delay: 20; from: 0.97; frameSpring: true }

                SpringValue {
                    id: heroCoverScale
                    stiffness: 340
                    ratio: 0.80
                    epsilon: 0.001
                    target: heroMouse.containsMouse || heroContBtn.hovered ? 1.05 : 1.0
                    Component.onCompleted: value = 1.0
                }
                SpringValue {
                    id: heroCoverTilt
                    stiffness: 340
                    ratio: 0.80
                    epsilon: 0.05
                    target: heroMouse.containsMouse || heroContBtn.hovered ? 0 : -2.0
                    Component.onCompleted: value = -2.0
                }

                Elevation {
                    anchors.fill: heroCard
                    radius: heroCard.radius
                    level: heroMouse.containsMouse || heroContBtn.hovered ? 3 : 2
                }

                ClippingRectangle {
                    id: heroCard
                    anchors.fill: parent
                    radius: Motion.shapeExtraLargeIncreased
                    color: Colors.surface_container_high

                    // Blurred cover wash ONLY inside the hero card + flat tonal scrim (zero gradients)
                    Image {
                        id: heroBgImg
                        anchors.fill: parent
                        source: home.hero ? Manga.cover(home.hero.vol.cover) : ""
                        sourceSize.width: 360
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        visible: false
                    }
                    MultiEffect {
                        anchors.fill: parent
                        source: heroBgImg
                        visible: heroBgImg.status === Image.Ready
                        blurEnabled: true
                        blur: 0.78
                        blurMax: 52
                        autoPaddingEnabled: false
                    }
                    Rectangle {
                        anchors.fill: parent
                        color: Qt.alpha(Colors.surface_container, 0.74)
                    }

                    MouseArea {
                        id: heroMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: mouse => {
                            if (!home.hero) return;
                            if (mouse.button === Qt.RightButton)
                                home.contextMenuRequested(home.hero.vol, home.hero.series, heroCard, Qt.point(mouse.x, mouse.y));
                            else {
                                const p = heroCoverSlot.mapToItem(null, 0, 0);
                                home.pickVolume(home.hero.vol.id, Qt.rect(p.x, p.y, heroCoverSlot.width, heroCoverSlot.height), Manga.cover(home.hero.vol.cover));
                            }
                        }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 22
                        spacing: 26

                        // Elevated tilted portrait cover
                        Item {
                            id: heroCoverSlot
                            Layout.preferredWidth: 128
                            Layout.fillHeight: true

                            Item {
                                anchors.fill: parent
                                scale: heroCoverScale.value
                                rotation: heroCoverTilt.value

                                Elevation {
                                    anchors.fill: parent
                                    radius: Motion.shapeLarge
                                    level: 3
                                }
                                ClippingRectangle {
                                    anchors.fill: parent
                                    radius: Motion.shapeLarge
                                    color: Colors.surface_container_highest
                                    Image {
                                        anchors.fill: parent
                                        source: home.hero ? Manga.cover(home.hero.vol.cover) : ""
                                        sourceSize.width: 300
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                    }
                                }
                            }
                        }

                        // Editorial metadata + progress + actions
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 10

                            Row {
                                spacing: 8
                                ShapeBadge {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 28
                                    height: 28
                                    shapeRest: "cookie9"
                                    shapeActive: "sunny"
                                    calmRest: false
                                    active: heroMouse.containsMouse || heroContBtn.hovered
                                    spinning: home.shown && (heroMouse.containsMouse || heroContBtn.hovered)
                                    color: Colors.primary
                                    Icon {
                                        anchors.centerIn: parent
                                        name: "auto_stories"
                                        filled: true
                                        size: 15
                                        color: Colors.on_primary
                                    }
                                }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "labelMedium"
                                    emphasized: true
                                    preset: "eyebrow"
                                    color: Colors.primary
                                    text: home.hero && home.hero.resume ? "CONTINUE READING" : "START READING"
                                }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: !!(home.hero && home.hero.vol && home.hero.vol.title)
                                    role: "labelMedium"
                                    color: Colors.on_surface_variant
                                    text: "·"
                                }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: !!(home.hero && home.hero.vol && home.hero.vol.title)
                                    role: "labelMedium"
                                    emphasized: true
                                    jp: true
                                    color: Colors.on_surface_variant
                                    text: home.hero ? home.hero.vol.title : ""
                                }
                            }

                            StyledText {
                                Layout.fillWidth: true
                                role: "headlineMedium"
                                emphasized: true
                                jp: true
                                elide: Text.ElideRight
                                color: Colors.on_surface
                                text: home.hero ? home.hero.series.title : ""
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 14

                                WavyProgress {
                                    Layout.fillWidth: true
                                    Layout.maximumWidth: 360
                                    implicitHeight: 10
                                    thickness: 5
                                    amplitude: 1.8
                                    wavelength: 20
                                    value: home.hero ? home.pct(home.hero.vol) : 0
                                    activeColor: Colors.primary
                                    trackColor: Qt.alpha(Colors.on_surface, 0.18)
                                }
                                StyledText {
                                    role: "labelLarge"
                                    emphasized: true
                                    preset: "badge"
                                    color: Colors.on_surface_variant
                                    text: !home.hero ? ""
                                        : home.hero.vol.started
                                          ? ("Page " + (home.hero.vol.page + 1) + " of " + home.hero.vol.pages + " · " + Math.round(home.pct(home.hero.vol) * 100) + "%")
                                          : (home.hero.vol.pages + " pages")
                                }
                            }

                            Row {
                                Layout.topMargin: 4
                                spacing: 10

                                Button {
                                    id: heroContBtn
                                    text: home.hero && home.hero.resume ? "Continue" : "Start"
                                    icon: "play_arrow"
                                    onClicked: {
                                        if (!home.hero) return;
                                        const p = heroCoverSlot.mapToItem(null, 0, 0);
                                        home.pickVolume(home.hero.vol.id, Qt.rect(p.x, p.y, heroCoverSlot.width, heroCoverSlot.height), Manga.cover(home.hero.vol.cover));
                                    }
                                    Tooltip { text: home.hero && home.hero.resume ? "Continue reading" : "Start reading"; keys: "C" }
                                }
                                Button {
                                    style: "tonal"
                                    text: "View series"
                                    icon: "library_books"
                                    onClicked: if (home.hero) home.openSeries(home.hero.series)
                                }
                            }
                        }
                    }
                }
            }

            // ================================================================
            // 2. Reading Now Shelf
            // ================================================================
            Column {
                visible: home.readingList.length > 0
                width: parent.width
                spacing: 14

                RowLayout {
                    width: parent.width
                    StyledText {
                        role: "titleLarge"
                        emphasized: true
                        preset: "editorial"
                        color: Colors.on_surface
                        text: "In progress"
                        Layout.fillWidth: true
                    }
                    StyledText {
                        role: "labelLarge"
                        color: Colors.on_surface_variant
                        text: home.readingList.length + (home.readingList.length === 1 ? " volume" : " volumes")
                    }
                }

                Flow {
                    id: readingFlow
                    width: parent.width
                    spacing: 20
                    readonly property int cols: Math.max(3, Math.floor((width + spacing) / 210))
                    readonly property real cardW: Math.floor((width - spacing * (cols - 1)) / cols)

                    Repeater {
                        model: home.readingList
                        MangaCoverCard {
                            required property var modelData
                            required property int index
                            width: readingFlow.cardW
                            vol: modelData.v
                            series: modelData.s
                            showSeriesTitle: true
                            isNext: false
                            isCurrent: home.hero !== null && home.hero.vol.id === modelData.v.id
                            focused: home.selVol === modelData.v.id
                            dimSibling: home.hoverVol >= 0 || home.selVol >= 0
                            staggerIndex: index
                            shown: home.shown
                            onActivated: (vid, r, src) => home.pickVolume(vid, r, src)
                            onContextMenuRequested: (v, s, a, pt) => home.contextMenuRequested(v, s, a, pt)
                            onHoverChanged: (vid, h) => home.volumeHoverChanged(vid, h)
                        }
                    }
                }
            }

            // ================================================================
            // 3. Up Next Shelf
            // ================================================================
            Column {
                visible: home.upNextList.length > 0
                width: parent.width
                spacing: 14

                RowLayout {
                    width: parent.width
                    StyledText {
                        role: "titleLarge"
                        emphasized: true
                        preset: "editorial"
                        color: Colors.on_surface
                        text: "Up next"
                        Layout.fillWidth: true
                    }
                    StyledText {
                        role: "labelLarge"
                        color: Colors.on_surface_variant
                        text: home.upNextList.length + (home.upNextList.length === 1 ? " volume" : " volumes")
                    }
                }

                Flow {
                    id: nextFlow
                    width: parent.width
                    spacing: 20
                    readonly property int cols: Math.max(3, Math.floor((width + spacing) / 210))
                    readonly property real cardW: Math.floor((width - spacing * (cols - 1)) / cols)

                    Repeater {
                        model: home.upNextList
                        MangaCoverCard {
                            required property var modelData
                            required property int index
                            width: nextFlow.cardW
                            vol: modelData.v
                            series: modelData.s
                            showSeriesTitle: true
                            isNext: true
                            isCurrent: false
                            focused: home.selVol === modelData.v.id
                            dimSibling: home.hoverVol >= 0 || home.selVol >= 0
                            staggerIndex: index + 4
                            shown: home.shown
                            onActivated: (vid, r, src) => home.pickVolume(vid, r, src)
                            onContextMenuRequested: (v, s, a, pt) => home.contextMenuRequested(v, s, a, pt)
                            onHoverChanged: (vid, h) => home.volumeHoverChanged(vid, h)
                        }
                    }
                }
            }
        }
    }
}
