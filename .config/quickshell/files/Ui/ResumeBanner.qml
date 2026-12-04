import QtQuick
import QtQuick.Layouts
import qs
import qs.Components
import qs.Services

// Smart Resume Banner (Phase U1): slides cleanly into the top of the content card on a bare fresh launch
// when a meaningful previous session exists. Never dumps stale tabs unasked; offers 1-click Restore all,
// Pick… (opens SessionHubCard on that session), or Dismiss.
Collapse {
    id: root

    property var session: Sessions.bannerSession
    open: Sessions.bannerVisible && session !== null
    frameSpring: true

    signal pickRequested(var session)

    readonly property int availCount: session ? Sessions.countAvailable(session) : 0
    readonly property int missingCount: session ? Sessions.countMissing(session) : 0
    readonly property int winCount: session && session.windows ? session.windows.length : 0
    readonly property string names: session ? Sessions.summaryNames(session, 3) : ""
    readonly property string age: session ? Sessions.relativeTime(session.savedAt) : ""

    readonly property string subtitle: {
        if (!session)
            return "";
        const lead = names || (availCount === 1 ? "1 tab" : availCount + " tabs");
        return age ? lead + "  ·  " + age : lead;
    }

    Item {
        width: root.width
        implicitHeight: card.implicitHeight + 12

        Elevation {
            anchors.fill: card
            radius: card.radius
            level: 1
        }

        Rectangle {
            id: card
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.topMargin: 10
            implicitHeight: row.implicitHeight + 20
            radius: Motion.shapeExtraLarge
            color: Colors.surface_container_high

            RowLayout {
                id: row
                anchors.fill: parent
                anchors.leftMargin: 14
                anchors.rightMargin: 10
                anchors.topMargin: 10
                anchors.bottomMargin: 10
                spacing: 10

                ShapeBadge {
                    Layout.alignment: Qt.AlignVCenter
                    shapeRest: "cookie9"
                    calmRest: false
                    implicitWidth: 38
                    implicitHeight: 38
                    color: Colors.primary_container

                    Icon {
                        anchors.centerIn: parent
                        name: "history"
                        size: 19
                        color: Colors.on_primary_container
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 2

                    StyledText {
                        Layout.fillWidth: true
                        role: "titleSmall"
                        emphasized: true
                        color: Colors.on_surface
                        text: "Resume last session"
                        elide: Text.ElideRight
                    }
                    StyledText {
                        Layout.fillWidth: true
                        role: "bodySmall"
                        color: Colors.on_surface_variant
                        text: root.subtitle
                        elide: Text.ElideRight
                    }
                }

                Button {
                    Layout.alignment: Qt.AlignVCenter
                    text: "Pick"
                    icon: "tabs"
                    style: "tonal"
                    size: "xs"
                    onClicked: root.pickRequested(root.session)
                }

                Button {
                    Layout.alignment: Qt.AlignVCenter
                    text: "Restore"
                    icon: "check"
                    style: "filled"
                    size: "xs"
                    onClicked: {
                        if (root.session)
                            Sessions.restoreSession(root.session, { mode: "replace", selected: null });
                    }
                }

                IconButton {
                    Layout.alignment: Qt.AlignVCenter
                    icon: "close"
                    size: "xs"
                    style: "standard"
                    onClicked: Sessions.dismissBanner()
                    Tooltip { text: "Dismiss" }
                }
            }
        }
    }
}
