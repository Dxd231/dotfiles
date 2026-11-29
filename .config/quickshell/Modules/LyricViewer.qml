pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs
import qs.Components
import qs.Services

// Synced lyrics pane (the music popup's side panel). The lines come from Services/Lyrics; this only shows them:
// set in one bold size, the current line at full strength and the rest dimmed (past ones further), no container
// behind the current line, and an instrumental break as a wavy ring that fills until singing resumes. It follows
// the current line, pauses that while you scroll, and a tap on a line seeks there.
Item {
    id: root

    readonly property bool hasLyrics: Lyrics.hasLyrics
    readonly property bool loading: Lyrics.loading
    property bool userScrolling: false
    // the full-screen player sets these: a bigger line and the cover's colours
    property string lineRole: "headlineSmall"
    property color textColor: Colors.on_surface
    property color accent: Colors.primary
    property color track: Colors.secondary_container
    property color container: Colors.secondary_container
    property color textOnContainer: Colors.on_secondary_container
    property color textOnAccent: Colors.on_primary

    // true for a moment after new lyrics arrive, so their lines animate in
    property bool entering: false
    Connections {
        target: Lyrics
        function onLinesChanged() {
            root.entering = Lyrics.hasLyrics;
            enterTimer.restart();
        }
        function onActiveIndexChanged() {
            if (root.userScrolling)
                return;
            const i = Math.max(0, Lyrics.activeIndex);
            lyricListView.currentIndex = i;
            root.scrollToIndexSmoothly(i);
        }
    }
    Timer {
        id: enterTimer
        interval: 900
        onTriggered: root.entering = false
    }

    clip: true

    NumberAnimation {
        id: smoothLyricScroll
        target: lyricListView
        property: "contentY"
        duration: Motion.medium4
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Motion.emphasizedDecelerate
    }

    function scrollToIndexSmoothly(idx) {
        if (idx < 0 || !Lyrics.lines || idx >= Lyrics.lines.length) return;
        lyricListView.cancelFlick();

        const startY = lyricListView.contentY;
        lyricListView.positionViewAtIndex(idx, ListView.Center);
        const targetY = lyricListView.contentY;
        lyricListView.contentY = startY;

        if (Math.abs(targetY - startY) < 1) {
            lyricListView.contentY = targetY;
            return;
        }

        smoothLyricScroll.stop();
        smoothLyricScroll.from = startY;
        smoothLyricScroll.to = targetY;
        smoothLyricScroll.restart();
    }

    // Resume auto-scroll timer after user drags/scrolls
    Timer {
        id: scrollResumeTimer
        interval: 3000
        repeat: false
        onTriggered: root.resync()
    }
    function resync() {
        root.userScrolling = false;
        scrollResumeTimer.stop();
        if (Lyrics.activeIndex >= 0) {
            lyricListView.currentIndex = Lyrics.activeIndex;
            root.scrollToIndexSmoothly(Lyrics.activeIndex);
        }
    }

    // ---- header: timing offset + retime buttons ----
    RowLayout {
        id: header
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: 16
        height: 32
        z: 10
        spacing: 8

        // input chip showing the current offset; trailing ✕ resets it
        Chip {
            id: offsetChip
            readonly property bool hasOffset: Math.abs(Lyrics.timingOffset) >= 0.05
            kind: "input"
            selected: true
            color: root.container
            contentColor: root.textOnContainer
            icon: "schedule"
            trailingIcon: "close"
            text: (Lyrics.timingOffset > 0 ? "+" : "") + Lyrics.timingOffset.toFixed(1) + "s"
            opacity: hasOffset ? 1 : 0
            SpringValue {
                id: offsetScaleSv
                target: offsetChip.hasOffset ? 1 : 0.8
                stiffness: 450
                ratio: 0.78
                epsilon: 0.002
            }
            scale: offsetScaleSv.value
            visible: opacity > 0
            Behavior on opacity { Fade {} }
            onClicked: Lyrics.nudgeOffset(0)
            onTrailingClicked: Lyrics.nudgeOffset(0)
        }

        Item { Layout.fillWidth: true }

        // connected button group: earlier / later
        Row {
            opacity: Lyrics.synced && Lyrics.hasLyrics ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { Fade {} }
            spacing: 2
            ConnectedButton { color: root.container; contentColor: root.textOnContainer; position: "first"; icon: "remove"; text: "0.5s"; onClicked: Lyrics.nudgeOffset(-0.5) }
            ConnectedButton { color: root.container; contentColor: root.textOnContainer; position: "last"; icon: "add"; text: "0.5s"; onClicked: Lyrics.nudgeOffset(0.5) }
        }
    }

    // ---- lyric lines, faded at the top and bottom edges ----
    Item {
        id: listWrapper
        anchors.top: header.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 16
        anchors.rightMargin: 16
        clip: true

        readonly property real fadeAmount: 0.12

        opacity: !Lyrics.loading && Lyrics.hasLyrics ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { Fade { speed: "default" } }

        ListView {
            id: lyricListView
            anchors.fill: parent
            clip: true
            spacing: 4
            model: Lyrics.lines
            highlightRangeMode: ListView.NoHighlightRange
            boundsBehavior: Flickable.DragOverBounds

            // spacers let the first/last line reach the vertical centre
            header: Item { width: lyricListView.width; height: Math.max(0, Math.round(lyricListView.height / 2 - 24)) }
            footer: Item { width: lyricListView.width; height: Math.max(0, Math.round(lyricListView.height / 2 - 24)) }

            onMovingChanged: {
                if (moving) {
                    root.userScrolling = true;
                    scrollResumeTimer.restart();
                }
            }

            delegate: Item {
                id: lineDelegate
                required property var modelData
                required property int index
                readonly property bool isCurrent: index === Lyrics.activeIndex
                readonly property bool isPast: Lyrics.activeIndex >= 0 && index < Lyrics.activeIndex
                readonly property bool isGap: Lyrics.isGap(modelData)

                width: lyricListView.width
                // a break only takes room while it is the current line
                SpringValue {
                    id: gapSpring
                    target: lineDelegate.isCurrent ? 64 : 6
                    stiffness: 380
                    ratio: 0.85
                    epsilon: 0.2
                    instant: !lineDelegate.isGap
                }
                height: isGap ? Math.max(0, gapSpring.value) : lyricText.implicitHeight + 16

                // lines rise into place one after another when a song's lyrics first appear
                SpringValue {
                    id: appearSpring
                    target: 1
                    stiffness: 380
                    ratio: 0.8
                    epsilon: 0.002
                }
                readonly property real appear: appearSpring.value
                transform: Translate { y: (1 - lineDelegate.appear) * 26 }
                Timer {
                    id: enterDelay
                    interval: Math.max(1, Math.min(Math.abs(lineDelegate.index - Math.max(0, Lyrics.activeIndex)), 7) * 50)
                    onTriggered: appearSpring.target = 1
                }
                Component.onCompleted: {
                    if (root.entering) {
                        appearSpring.jump(0);
                        enterDelay.restart();
                    } else {
                        appearSpring.jump(1);
                    }
                }

                // Shader-free, gradient-free edge falloff: lines near top/bottom 16% gently recede
                readonly property real edgeFade: {
                    const vh = lyricListView.height;
                    if (vh <= 0)
                        return 1;
                    const vy = y - lyricListView.contentY + height / 2;
                    const band = vh * 0.16;
                    const d = Math.min(vy, vh - vy);
                    return Math.max(0.16, Math.min(1, d / band));
                }

                // 4 px pill accent bar beside the active lyric line
                Rectangle {
                    visible: !lineDelegate.isGap && activeBarSv.value > 0.02
                    anchors.left: parent.left
                    anchors.leftMargin: 2
                    anchors.verticalCenter: parent.verticalCenter
                    width: 4
                    radius: 2
                    color: root.accent
                    SpringValue {
                        id: activeBarSv
                        target: lineDelegate.isCurrent ? 1 : 0
                        stiffness: 520
                        ratio: 0.76
                        epsilon: 0.005
                    }
                    height: Math.max(4, Math.min(lyricText.implicitHeight, 44) * activeBarSv.value)
                    opacity: activeBarSv.value * lineDelegate.edgeFade
                }

                // every line in one bold size; the current one at full strength, upcoming dimmed, past dimmer
                StyledText {
                    id: lyricText
                    visible: !lineDelegate.isGap
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 14
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    transformOrigin: Item.Left
                    // landing on a line gives it a small pop (100 Hz SpringValue)
                    SpringValue {
                        id: lineScaleSpring
                        target: lineDelegate.isCurrent ? 1 : 0.96
                        stiffness: lineDelegate.isCurrent ? 800 : 380
                        ratio: lineDelegate.isCurrent ? 0.65 : 0.85
                        epsilon: 0.001
                    }
                    scale: lineScaleSpring.value
                    role: root.lineRole
                    emphasized: true
                    jp: true
                    wrapMode: Text.WordWrap
                    text: lineDelegate.isGap ? "" : lineDelegate.modelData.text
                    color: root.textColor
                    opacity: (lineDelegate.isCurrent ? 1 : lineMouse.containsMouse ? 0.84 : lineDelegate.isPast ? 0.30 : 0.48)
                        * Math.max(0, Math.min(1, lineDelegate.appear * 1.6))
                        * lineDelegate.edgeFade
                    Behavior on opacity { Fade { speed: "default" } }
                }

                // an instrumental break: a wavy ring that fills over the gap, shown only while it is current
                WavyRing {
                    visible: lineDelegate.isGap && opacity > 0.01
                    anchors.left: parent.left
                    anchors.leftMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    width: 44
                    height: 44
                    thickness: 5
                    amplitude: 2
                    waves: 10
                    value: lineDelegate.isCurrent ? Lyrics.gapProgress(lineDelegate.modelData) : 0
                    waving: lineDelegate.isCurrent && Lyrics.isPlaying
                    activeColor: root.accent
                    trackColor: root.track
                    opacity: lineDelegate.isCurrent ? 1 : 0
                    SpringValue {
                        id: ringScaleSpring
                        target: lineDelegate.isCurrent ? 1 : 0.6
                        stiffness: 380
                        ratio: 0.8
                        epsilon: 0.002
                    }
                    scale: ringScaleSpring.value
                    Behavior on opacity { Fade { speed: "default" } }
                }

                MouseArea {
                    id: lineMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: !lineDelegate.isGap
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        Lyrics.seekTo(lineDelegate.modelData);
                        root.userScrolling = false;
                        root.scrollToIndexSmoothly(lineDelegate.index);
                    }
                }
            }
        }
    }

    // ---- "back to current line" button, shown after manual scrolling ----
    Item {
        id: syncWrap
        readonly property bool shouldShow: root.userScrolling && Lyrics.activeIndex >= 0
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 16
        width: syncButton.width
        height: syncButton.height
        z: 20
        opacity: shouldShow ? 1 : 0
        SpringValue {
            id: syncScaleSv
            target: syncWrap.shouldShow ? 1 : 0.85
            stiffness: 450
            ratio: 0.78
            epsilon: 0.002
        }
        scale: syncScaleSv.value
        visible: opacity > 0.01
        Behavior on opacity { Fade {} }

        Elevation { anchors.fill: syncButton; radius: syncButton.radius; level: 3 }
        Button {
            id: syncButton
            icon: "sync"
            color: root.accent
            contentColor: root.textOnAccent
            text: "Sync"
            onClicked: root.resync()
        }
    }

    // ---- loading / empty states ----
    ColumnLayout {
        anchors.centerIn: parent
        spacing: 12
        opacity: Lyrics.loading ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { Fade { speed: "default" } }

        LoadingIndicator {
            Layout.alignment: Qt.AlignHCenter
            running: Lyrics.loading
            contained: true
            color: root.textOnContainer
            containerColor: root.container
        }
        StyledText {
            Layout.alignment: Qt.AlignHCenter
            role: "bodyMedium"
            color: Qt.alpha(root.textColor, 0.7)
            text: "Loading lyrics…"
        }
    }

    ColumnLayout {
        anchors.centerIn: parent
        spacing: 8
        opacity: !Lyrics.loading && !Lyrics.hasLyrics ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { Fade { speed: "default" } }

        Icon {
            Layout.alignment: Qt.AlignHCenter
            name: "lyrics"
            size: 32
            color: Qt.alpha(root.textColor, 0.5)
        }
        StyledText {
            Layout.alignment: Qt.AlignHCenter
            role: "bodyMedium"
            color: Qt.alpha(root.textColor, 0.7)
            text: "No lyrics found"
        }
    }
}
