pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs
import qs.Components
import qs.Services

// Synced lyrics pane (the music popup's side panel). The lines come from Services/Lyrics; this only shows them:
// inactive lines sit slightly smaller and dimmed, the active line springs up in scale, weight and accent tint,
// and an instrumental break shows as a wavy ring that fills until singing resumes. It follows the current line
// near the upper third, pauses while you scroll, and a tap on a line seeks there.
Item {
    id: root

    readonly property bool hasLyrics: Lyrics.hasLyrics
    readonly property bool loading: Lyrics.loading
    property bool userScrolling: false
    // the full-screen player sets these: a bigger line and the cover's colours
    property string lineRole: "headlineSmall"
    property int lineSizeOffset: 0
    property real anchorRatio: 0.28
    property bool syncBarOpen: false
    // true when the parent header hosts the tune toggle (MusicSupportingPane)
    property bool externalSyncToggle: false
    property color textColor: Colors.on_surface
    property color accent: Colors.primary
    property color track: Colors.secondary_container
    property color container: Colors.secondary_container
    property color textOnContainer: Colors.on_secondary_container
    property color textOnAccent: Colors.on_primary

    readonly property bool hasOffset: Math.abs(Lyrics.timingOffset) >= 0.05

    // true for a moment after new lyrics arrive, so their lines animate in
    property bool entering: false
    Connections {
        target: Lyrics
        function onLinesChanged() {
            scrollSpring.jump(lyricListView.originY);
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

    SpringValue {
        id: scrollSpring
        stiffness: 240
        ratio: 0.96
        epsilon: 0.5
        onValueChanged: {
            if (moving && !root.userScrolling)
                lyricListView.contentY = value;
        }
    }

    function scrollToIndexSmoothly(idx) {
        if (idx < 0 || !Lyrics.lines || idx >= Lyrics.lines.length) return;
        lyricListView.cancelFlick();

        const startY = lyricListView.contentY;
        const vh = lyricListView.height;
        const origin = lyricListView.originY;
        const maxY = Math.max(origin, lyricListView.contentHeight - vh + origin);

        let item = lyricListView.itemAtIndex(idx);
        let targetY;
        if (item) {
            targetY = item.y + item.height / 2 - vh * root.anchorRatio;
        } else {
            lyricListView.positionViewAtIndex(idx, ListView.Beginning);
            item = lyricListView.itemAtIndex(idx);
            targetY = item
                ? (item.y + item.height / 2 - vh * root.anchorRatio)
                : (lyricListView.contentY - vh * root.anchorRatio);
            lyricListView.contentY = startY;
        }
        targetY = Math.max(origin, Math.min(maxY, targetY));

        if (Math.abs(targetY - startY) < 1) {
            scrollSpring.jump(targetY);
            lyricListView.contentY = targetY;
            return;
        }

        if (!scrollSpring.moving)
            scrollSpring.jump(startY);
        scrollSpring.target = targetY;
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

    // ---- lyric lines, faded at the top (once scrolled) and bottom edges ----
    Item {
        id: listWrapper
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 10
        anchors.rightMargin: 10
        clip: true

        opacity: !Lyrics.loading && Lyrics.hasLyrics ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { Fade { speed: "default" } }

        ListView {
            id: lyricListView
            anchors.fill: parent
            clip: true
            spacing: 10
            cacheBuffer: 1200
            model: Lyrics.lines
            highlightRangeMode: ListView.NoHighlightRange
            boundsBehavior: Flickable.DragOverBounds

            // small top breathing room (no void at start of track); generous footer so the last line reaches anchorRatio
            header: Item { width: lyricListView.width; height: 14 }
            footer: Item { width: lyricListView.width; height: Math.max(80, Math.round(lyricListView.height * (1 - root.anchorRatio) - 24)) }

            onMovingChanged: {
                if (moving) {
                    scrollSpring.jump(contentY);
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
                height: isGap ? Math.max(0, gapSpring.value) : lyricText.implicitHeight + 12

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

                // Instant shader-free edge falloff on the delegate itself (never fights Fade Behavior on lyricText)
                readonly property real edgeFade: {
                    const vh = lyricListView.height;
                    if (vh <= 0)
                        return 1;
                    const vy = y - lyricListView.contentY + height / 2;
                    const topBand = vh * 0.14;
                    const botBand = vh * 0.16;
                    const scrolled = Math.min(1, Math.max(0, (lyricListView.contentY - lyricListView.originY) / 48));
                    const topF = 1 - scrolled * (1 - Math.max(0.14, Math.min(1, vy / topBand)));
                    const botF = Math.max(0.14, Math.min(1, (vh - vy) / botBand));
                    return Math.min(topF, botF);
                }
                opacity: edgeFade * Math.max(0, Math.min(1, appear * 1.6))

                // Pure GPU scale + brightness + accent color (constant font axes = zero per-frame glyph re-rasterization)
                StyledText {
                    id: lyricText
                    visible: !lineDelegate.isGap
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 6
                    anchors.rightMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    transformOrigin: Item.Left
                    SpringValue {
                        id: lineScaleSpring
                        target: lineDelegate.isCurrent ? 1.0 : 0.90
                        stiffness: lineDelegate.isCurrent ? 580 : 380
                        ratio: lineDelegate.isCurrent ? 0.72 : 0.86
                        epsilon: 0.001
                        Component.onCompleted: value = target
                    }
                    scale: lineScaleSpring.value
                    role: root.lineRole
                    font.pixelSize: Math.max(14, Typography.size(root.lineRole) + root.lineSizeOffset)
                    emphasized: true
                    jp: true
                    wrapMode: Text.WordWrap
                    text: lineDelegate.isGap ? "" : lineDelegate.modelData.text
                    color: lineDelegate.isCurrent ? root.accent : root.textColor
                    opacity: lineDelegate.isCurrent ? 1.0 : lineMouse.containsMouse ? 0.86 : lineDelegate.isPast ? 0.34 : 0.52
                    Behavior on opacity { Fade { speed: "fast" } }
                }

                // an instrumental break: lazy-loaded wavy ring so text lines don't allocate it
                Loader {
                    active: lineDelegate.isGap
                    anchors.left: parent.left
                    anchors.leftMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    sourceComponent: WavyRing {
                        visible: opacity > 0.01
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
        SpringValue { id: syncBotS; target: syncBarWrap.shouldShow ? 58 : 16; stiffness: 800; ratio: 0.6; epsilon: 0.1 }
        anchors.bottomMargin: syncBotS.value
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

    // ---- collapsible compact bottom timing-offset pill (- 0.5s | +0.5s reset | + 0.5s) ----
    Item {
        id: syncBarWrap
        readonly property bool shouldShow: root.syncBarOpen && Lyrics.synced && Lyrics.hasLyrics
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 12
        width: syncBarRow.implicitWidth
        height: 32
        z: 22
        opacity: shouldShow ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { Fade { speed: "fast" } }

        SpringValue {
            id: syncBarScaleSv
            target: syncBarWrap.shouldShow ? 1 : 0.88
            stiffness: 520
            ratio: 0.78
            epsilon: 0.003
            Component.onCompleted: value = target
        }
        scale: syncBarScaleSv.value

        Elevation { anchors.fill: syncBarRow; radius: 16; level: 3 }
        Row {
            id: syncBarRow
            spacing: 2

            ConnectedButton {
                color: root.container
                contentColor: root.textOnContainer
                position: "first"
                icon: "remove"
                text: "0.5s"
                onClicked: Lyrics.nudgeOffset(-0.5)
            }
            ConnectedButton {
                position: "middle"
                showCheck: false
                selected: root.hasOffset
                color: root.hasOffset ? root.accent : root.container
                contentColor: root.hasOffset ? root.textOnAccent : root.textOnContainer
                text: root.hasOffset
                    ? ((Lyrics.timingOffset > 0 ? "+" : "") + Lyrics.timingOffset.toFixed(1) + "s")
                    : "0.0s"
                onClicked: Lyrics.nudgeOffset(0)
                Tooltip { text: root.hasOffset ? "Reset sync offset" : "Sync offset" }
            }
            ConnectedButton {
                color: root.container
                contentColor: root.textOnContainer
                position: "last"
                icon: "add"
                text: "0.5s"
                onClicked: Lyrics.nudgeOffset(0.5)
            }
        }
    }

    // Fallback floating tune toggle when embedded without a parent header (e.g. MprisPopupView)
    IconButton {
        visible: !root.externalSyncToggle && Lyrics.synced && Lyrics.hasLyrics
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 12
        z: 23
        size: "xs"
        checkable: true
        checked: root.syncBarOpen || root.hasOffset
        style: checked ? "tonal" : "standard"
        icon: "tune"
        color: root.container
        contentColor: checked ? root.textOnContainer : Qt.alpha(root.textColor, 0.7)
        onClicked: root.syncBarOpen = !root.syncBarOpen
        Tooltip {
            text: root.hasOffset
                ? ("Lyrics sync (" + (Lyrics.timingOffset > 0 ? "+" : "") + Lyrics.timingOffset.toFixed(1) + "s)")
                : "Adjust lyrics sync"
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
