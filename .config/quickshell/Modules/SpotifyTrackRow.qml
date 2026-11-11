import QtQuick
import qs
import qs.Components
import qs.Services

// One row of the Spotify player's track lists (library Liked / Recent, the side sheet, search results): a connected
// list item with a cover (or a number), title, subtitle and length. `view` is Modules/SpotifyView.qml, which
// supplies the cover palette. Inner corners follow the M3 Expressive list states (4 rest, 12 hovered, 16 focused,
// pressed or playing); the list's own outer corners stay 16.
Clickable {
    id: tr
    required property var view
    required property int index
    property int count: 0
    property string art: ""
    property bool numbered: false
    property string title: ""
    property string subtitle: ""
    property int duration: 0
    property string trackUri: ""
    property bool focused: false
    property color rowColor
    readonly property bool here: trackUri !== "" && trackUri === Soloist.trackUri
    signal play
    // right-click at (x, y) in the row: the track menu (queue / playlist)
    signal menu(real x, real y)

    height: 60
    readonly property bool first: index === 0
    readonly property bool last: index === count - 1
    restRadius: Motion.shapeSmall
    // M3 expressive list states: inner corners 4 at rest, 12 hovered, 16 focused / pressed / playing (all round);
    // the list's own outer corners stay 16
    readonly property real stateRadius: here || pressed || focused ? Motion.shapeLarge
        : hovered ? Motion.shapeMedium : Motion.shapeExtraSmall
    topLeftRadius: first ? Motion.shapeLarge : stateRadius
    topRightRadius: first ? Motion.shapeLarge : stateRadius
    bottomLeftRadius: last ? Motion.shapeLarge : stateRadius
    bottomRightRadius: last ? Motion.shapeLarge : stateRadius
    Behavior on topLeftRadius { Spring { speed: "fast" } }
    Behavior on topRightRadius { Spring { speed: "fast" } }
    Behavior on bottomLeftRadius { Spring { speed: "fast" } }
    Behavior on bottomRightRadius { Spring { speed: "fast" } }
    color: here ? Qt.alpha(view.accent, 0.22) : rowColor
    contentColor: view.textOnContainer
    highlighted: focused
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    onClicked: m => m.button === Qt.RightButton ? tr.menu(m.x, m.y) : tr.play()

    Item {
        id: lead
        anchors.left: parent.left
        anchors.leftMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        width: 44
        height: 44
        // no cover: a note on the same shape
        MorphShape {
            anchors.fill: parent
            visible: !tr.numbered && tr.art === ""
            shape: "circle"
            color: Qt.alpha(view.ink, 0.1)
            Icon {
                anchors.centerIn: parent
                name: tr.here ? "graphic_eq" : "music_note"
                size: 20
                color: tr.here ? view.accent : view.inkDim
            }
        }
        ShapeMask {
            anchors.fill: parent
            visible: !tr.numbered && tr.art !== ""
            source: tr.art
            sourceWidth: 88
            placeholder: view.container
            shape: "circle"
            activeShape: "cookie4"
            active: tr.hovered || tr.focused
        }
        StyledText {
            anchors.centerIn: parent
            visible: tr.numbered && !tr.here
            role: "titleMedium"
            emphasized: true
            color: view.inkDim
            text: tr.index + 1
        }
        Icon {
            anchors.centerIn: parent
            visible: tr.numbered && tr.here
            name: "graphic_eq"
            size: 22
            color: view.accent
        }
    }
    Column {
        anchors.left: lead.right
        anchors.leftMargin: 14
        anchors.right: dur.visible ? dur.left : parent.right
        anchors.rightMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        StyledText {
            width: parent.width
            role: "titleMedium"
            emphasized: true
            jp: true
            elide: Text.ElideRight
            color: tr.here ? view.accent : view.ink
            text: tr.title
        }
        StyledText {
            width: parent.width
            role: "bodyMedium"
            jp: true
            elide: Text.ElideRight
            color: view.inkDim
            text: tr.subtitle
        }
    }
    StyledText {
        id: dur
        anchors.right: parent.right
        anchors.rightMargin: 16
        anchors.verticalCenter: parent.verticalCenter
        visible: tr.duration > 0
        role: "labelMedium"
        color: view.inkDim
        text: view.formatTime(tr.duration / 1000)
    }
}
