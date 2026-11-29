import QtQuick
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// One row of a video's comments on the details page (TvDetails), part of one connected group: corners 4 inside /
// 16 at the group's ends, the focused row 16 all round. A comment: avatar, name (the channel's own in the role
// colour), age, pin, the text (three lines; the focused one opens up to its whole text), likes, the channel's
// heart and, when it has replies, a "6 replies" toggle whose chevron turns as the thread opens. A reply ("r") sits
// one step in under its comment with a smaller avatar, hung on a thread line that runs down from the comment's
// avatar and ends at the last reply. Height and the focus corners spring; a row that comes in (a thread opening,
// Show more) rises into place.
Item {
    id: cm

    // { kind: "c" | "r", c: the comment, last (the thread's last reply) }
    property var row: ({})
    property bool focused: false
    property bool first: false
    property bool last: false
    // a comment's thread is open
    property bool open: false
    // place among the rows that came in together (the stagger)
    property int order: 0
    signal hovered
    signal clicked

    readonly property var _c: row.c || {}
    readonly property bool _reply: row.kind === "r"
    readonly property int _replies: (_c.replies || []).length
    readonly property real _avatar: _reply ? 32 : 44
    readonly property real _avatarX: _reply ? 84 : 20
    readonly property real _textX: _avatarX + _avatar + 20

    height: hs.value
    clip: true
    Appear {
        shown: true
        delay: 40 * Math.min(cm.order, 6)
        lift: 12
        from: 0.96
        frameSpring: true
    }
    SpringValue {
        id: hs
        target: body.height + (cm._reply ? 28 : 40)
        stiffness: 500
        ratio: 0.9
        epsilon: 0.3
    }
    SpringValue {
        id: rc
        target: cm.focused ? 1 : 0
        stiffness: 800
        ratio: 0.8
        epsilon: 0.002
    }
    readonly property real _in: Motion.shapeExtraSmall + (Motion.shapeLarge - Motion.shapeExtraSmall) * rc.value
    readonly property color _fg: cm.focused ? TvState.onAccentContainer : Colors.on_surface
    readonly property color _subFg: cm.focused ? Qt.alpha(TvState.onAccentContainer, 0.78) : Colors.on_surface_variant

    Rectangle {
        anchors.fill: parent
        topLeftRadius: cm.first ? Motion.shapeLarge : cm._in
        topRightRadius: cm.first ? Motion.shapeLarge : cm._in
        bottomLeftRadius: cm.last ? Motion.shapeLarge : cm._in
        bottomRightRadius: cm.last ? Motion.shapeLarge : cm._in
        // replies a shade deeper at rest; focused rows take accentContainer for crisp 10-foot visibility
        color: cm.focused ? TvState.accentContainer : Qt.alpha(cm._reply ? Colors.surface_container : Colors.surface_container_high, 0.84)
        Behavior on color { ColorFade {} }
        StateLayer {
            tint: cm._fg
            focused: cm.focused
        }
    }

    // the thread line: from under an open comment's avatar down through its replies (ends at the last one's avatar)
    Rectangle {
        visible: cm._reply || cm.open && cm._replies > 0
        x: 20 + 22 - 1
        y: cm._reply ? 0 : 20 + 44 + 6
        width: 2
        height: cm._reply ? (cm.row.last ? 14 + 16 : cm.height) : cm.height - y
        radius: 1
        color: Colors.outline_variant
    }
    // a reply's elbow off the line
    Rectangle {
        visible: cm._reply
        x: 20 + 22 - 1
        y: 14 + 16 - 1
        width: cm._avatarX - x - 6
        height: 2
        radius: 1
        color: Colors.outline_variant
    }

    // the author's avatar (a letter until it is in)
    ClippingRectangle {
        x: cm._avatarX
        y: cm._reply ? 14 : 20
        width: cm._avatar
        height: cm._avatar
        radius: width / 2
        color: TvState.accentContainer
        StyledText {
            anchors.centerIn: parent
            role: cm._reply ? "labelLarge" : "titleMedium"
            emphasized: true
            color: TvState.onAccentContainer
            text: (cm._c.author || "?").replace(/^@/, "").charAt(0).toUpperCase()
        }
        Image {
            anchors.fill: parent
            source: { TvYouTube.thumbsRev; return cm._c.thumb || TvYouTube.thumbOf(cm._c.thumbKey || ""); }
            sourceSize.width: 88
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            opacity: status === Image.Ready ? 1 : 0
            Behavior on opacity { Fade {} }
        }
    }

    Column {
        id: body
        x: cm._textX
        y: cm._reply ? 14 : 20
        width: cm.width - x - 24
        spacing: 6
        Row {
            spacing: 10
            // the channel's own comment: its name on a role-coloured pill
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: nameText.width + (cm._c.uploader ? 20 : 0)
                height: nameText.height + (cm._c.uploader ? 6 : 0)
                radius: height / 2
                color: cm.focused ? TvState.accent : cm._c.uploader ? TvState.accentContainer : "transparent"
                StyledText {
                    id: nameText
                    anchors.centerIn: parent
                    role: "labelLarge"
                    emphasized: true
                    color: cm.focused ? (cm._c.uploader ? TvState.onAccent : TvState.onAccentContainer) : (cm._c.uploader ? TvState.onAccentContainer : Colors.on_surface)
                    text: (cm._c.author || "").replace(/^@/, "")
                }
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                role: "labelLarge"
                color: cm._subFg
                text: cm._c.ago || ""
            }
            Icon {
                visible: !!cm._c.pinned
                anchors.verticalCenter: parent.verticalCenter
                name: "push_pin"
                size: 18
                color: cm._subFg
            }
        }
        StyledText {
            width: parent.width
            role: cm._reply ? "bodyMedium" : "bodyLarge"
            jp: !!cm._c.jp
            wrapMode: Text.Wrap
            maximumLineCount: cm.focused ? 14 : 3
            elide: Text.ElideRight
            color: cm._fg
            text: cm._c.text || ""
        }
        Row {
            spacing: 8
            topPadding: 2
            Icon {
                anchors.verticalCenter: parent.verticalCenter
                name: "thumb_up"
                size: 18
                color: cm._subFg
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                role: "labelLarge"
                color: cm._subFg
                text: cm._c.likesText || ""
            }
            Item { width: 6; height: 1 }
            // the channel's heart
            Icon {
                visible: !!cm._c.hearted
                anchors.verticalCenter: parent.verticalCenter
                name: "favorite"
                filled: true
                size: 18
                color: cm.focused ? TvState.onAccentContainer : TvState.accent
            }
            Item { visible: !!cm._c.hearted; width: 6; height: 1 }
            // the thread toggle (OK on the comment): its chevron turns over as the thread opens
            Row {
                visible: !cm._reply && cm._replies > 0
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                SpringValue {
                    id: turn
                    target: cm.open ? 180 : 0
                    stiffness: 600
                    ratio: 0.7
                    epsilon: 0.5
                }
                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "expand_more"
                    size: 20
                    rotation: turn.value
                    color: cm.focused ? TvState.onAccentContainer : TvState.accent
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "labelLarge"
                    emphasized: true
                    color: cm.focused ? TvState.onAccentContainer : TvState.accent
                    text: cm._replies + (cm._c.more ? "+" : "") + (cm._replies === 1 && !cm._c.more ? " reply" : " replies")
                }
            }
        }
    }

    HoverHandler {
        onPointChanged: if (hovered && !cm.focused) cm.hovered()
    }
    TapHandler {
        gesturePolicy: TapHandler.WithinBounds
        onTapped: cm.clicked()
    }
}
