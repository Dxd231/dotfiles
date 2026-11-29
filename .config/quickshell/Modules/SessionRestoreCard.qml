pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// "Restore last session?" card, bottom-right. While restoring, each row ticks as its window lands.
Scope {
    id: root

    readonly property bool shown: Session.offering || Session.restoring
    readonly property int maxRows: 6
    readonly property var kanji: ["一", "二", "三", "四", "五", "六", "七", "八", "九", "十", "十一", "十二", "十三", "十四", "十五"]

    function wsLabel(item) {
        if (!item)
            return "";
        if (item.wsName)
            return item.wsName.replace(/^special:/, "");
        if (item.ws >= 1 && item.ws <= kanji.length)
            return kanji[item.ws - 1];
        return String(item.ws);
    }
    function isKanjiWs(item) {
        return !!item && !item.wsName && item.ws >= 1 && item.ws <= kanji.length;
    }
    function appIconUrl(item) {
        if (!item)
            return "";
        const de = (item.desktopId ? DesktopEntries.byId(item.desktopId) : null)
            ?? (item.cls ? DesktopEntries.byId(item.cls) ?? DesktopEntries.heuristicLookup(item.cls) : null);
        return de && de.icon ? AppIcons.url(de.icon) : "";
    }

    function ago(ms) {
        const m = Math.round((Date.now() - ms) / 60000);
        if (m < 1)
            return "just now";
        if (m < 60)
            return m + " min ago";
        const h = Math.round(m / 60);
        if (h < 24)
            return h + (h === 1 ? " hour ago" : " hours ago");
        return Math.round(h / 24) + " days ago";
    }

    PanelWindow {
        WlrLayershell.namespace: "quickshell:session_restore"
        WlrLayershell.layer: WlrLayer.Overlay
        anchors.bottom: true
        anchors.right: true
        // above the pinned dock (it claims no exclusive zone)
        margins.bottom: 24 + Desktop.dockReserve
        margins.right: 24
        exclusiveZone: 0
        visible: root.shown || card.opacity > 0
        // fixed size: the card's height springs, and resizing the layer surface every frame is what jerks
        implicitWidth: card.width + 16
        implicitHeight: 540
        mask: Region { item: card }
        color: "transparent"

        Elevation {
            anchors.fill: card
            radius: card.radius
            level: 3
            opacity: card.opacity
            scale: card.scale
            transform: Translate { y: card.rise }
        }

        Rectangle {
            id: card
            x: 8
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 8
            width: 364
            SpringValue { id: hS; target: col.implicitHeight + 24; stiffness: 380; ratio: 0.85 }
            SpringValue { id: riseS; target: root.shown ? 0 : 28; stiffness: 380; ratio: 0.8 }
            SpringValue { id: scaleS; target: root.shown ? 1 : 0.9; stiffness: 380; ratio: 0.8 }
            height: Math.max(0, hS.value)
            radius: Motion.shapeExtraLarge
            color: Colors.surface_container_high
            clip: true
            readonly property real rise: riseS.value
            opacity: root.shown ? 1 : 0
            scale: scaleS.value
            transformOrigin: Item.BottomRight
            Behavior on opacity { Fade { speed: "default" } }
            transform: Translate { y: card.rise }

            ColumnLayout {
                id: col
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 12
                spacing: 10

                // vivid primary_container hero header slab with live app count pill
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: heroRow.implicitHeight + 24
                    radius: Motion.shapeLarge
                    color: Colors.primary_container

                    RowLayout {
                        id: heroRow
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 12

                        ShapeBadge {
                            Layout.preferredWidth: 44
                            Layout.preferredHeight: 44
                            shapeRest: "cookie9"
                            shapeActive: "clover4"
                            active: Session.restoring
                            spinning: root.shown && Session.restoring
                            color: Colors.primary
                            Icon {
                                anchors.centerIn: parent
                                name: "history"
                                size: 22
                                color: Colors.on_primary
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            StyledText {
                                Layout.fillWidth: true
                                role: "titleMedium"
                                emphasized: true
                                preset: "editorial"
                                color: Colors.on_primary_container
                                text: Session.restoring ? "Restoring apps…" : "Restore session?"
                            }
                            StyledText {
                                Layout.fillWidth: true
                                role: "bodySmall"
                                color: Colors.on_primary_container
                                opacity: 0.82
                                text: Session.restoring
                                    ? Session.placed + " of " + Session.items.length + " in place"
                                    : "Saved " + root.ago(Session.last.savedAt)
                            }
                        }
                        InfoPill {
                            Layout.alignment: Qt.AlignVCenter
                            container: Colors.primary
                            content: Colors.on_primary
                            text: Session.restoring
                                ? Session.placed + "/" + Session.items.length
                                : Session.items.length + (Session.items.length === 1 ? " app" : " apps")
                        }
                    }
                }

                // connected app rows with real AppIcons + kanji workspace pills
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Repeater {
                        id: appRep
                        model: ScriptModel { values: Session.items.slice(0, root.maxRows); objectProp: "key" }
                        delegate: Rectangle {
                            id: row
                            required property var modelData
                            required property int index
                            readonly property bool isFirst: index === 0
                            readonly property bool isLast: index === appRep.count - 1
                            readonly property string iconUrl: root.appIconUrl(modelData)

                            Layout.fillWidth: true
                            implicitHeight: 44
                            topLeftRadius: isFirst ? Motion.shapeLarge : Motion.shapeExtraSmall
                            topRightRadius: isFirst ? Motion.shapeLarge : Motion.shapeExtraSmall
                            bottomLeftRadius: isLast ? Motion.shapeLarge : Motion.shapeExtraSmall
                            bottomRightRadius: isLast ? Motion.shapeLarge : Motion.shapeExtraSmall
                            color: row.modelData.done ? Colors.primary_container : Colors.surface
                            Behavior on color { ColorFade {} }

                            Appear { delay: 40 + row.index * 30; lift: 6; frameSpring: true }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 10
                                spacing: 10

                                Item {
                                    Layout.preferredWidth: 24
                                    Layout.preferredHeight: 24
                                    Layout.alignment: Qt.AlignVCenter
                                    Image {
                                        anchors.fill: parent
                                        source: row.iconUrl
                                        sourceSize: Qt.size(24, 24)
                                        smooth: true
                                        visible: status === Image.Ready
                                    }
                                    Icon {
                                        anchors.centerIn: parent
                                        name: "apps"
                                        size: 20
                                        color: row.modelData.done ? Colors.on_primary_container : Colors.on_surface_variant
                                        visible: row.iconUrl === ""
                                    }
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    role: "bodyMedium"
                                    emphasized: row.modelData.done
                                    color: row.modelData.done ? Colors.on_primary_container : Colors.on_surface
                                    elide: Text.ElideRight
                                    text: row.modelData.media && row.modelData.media.title
                                        ? row.modelData.media.title.replace(/\.[A-Za-z0-9]{2,4}$/, "")
                                        : row.modelData.name
                                }
                                Icon {
                                    visible: row.modelData.done
                                    name: "check_circle"
                                    size: 18
                                    color: Colors.primary
                                }
                                InfoPill {
                                    Layout.alignment: Qt.AlignVCenter
                                    jp: root.isKanjiWs(row.modelData)
                                    container: row.modelData.done ? Colors.primary : Colors.secondary_container
                                    content: row.modelData.done ? Colors.on_primary : Colors.on_secondary_container
                                    text: root.wsLabel(row.modelData)
                                }
                            }
                        }
                    }
                    Collapse {
                        Layout.fillWidth: true
                        open: Session.items.length > root.maxRows
                        frameSpring: true
                        StyledText {
                            leftPadding: 12
                            topPadding: 4
                            role: "labelMedium"
                            color: Colors.on_surface_variant
                            text: "+" + Math.max(0, Session.items.length - root.maxRows) + " more"
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 2
                    Layout.leftMargin: 4
                    Layout.rightMargin: 4
                    spacing: 8
                    Item { Layout.fillWidth: true }
                    Button {
                        style: "text"
                        text: Session.restoring ? "Close" : "Not now"
                        onClicked: Session.restoring ? Session._finish() : Session.dismiss()
                    }
                    Collapse {
                        horizontal: true
                        open: !Session.restoring
                        frameSpring: true
                        Button {
                            icon: "history"
                            text: "Restore"
                            onClicked: Session.restore()
                        }
                    }
                }
            }
        }
    }
}
