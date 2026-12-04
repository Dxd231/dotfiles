pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs
import qs.Components
import qs.Services

// Cinema-grade synced lyrics stage designed exclusively for MusicNowStage's split-stage takeover.
// Lives directly inside the Now Playing card over its blurred cover backdrop (no panel chrome, no line boxes):
//   - Large bold left-aligned display type (headlineMedium) with generous vertical rhythm
//   - Pure GPU scale + distance-graded brightness contrast (constant font axes = zero glyph re-rasterization)
//   - 100 Hz SpringValue scroll with velocity-coupled elastic line cascade (zero extra per-line animations)
//   - Click any line to seek, Sync jump-back pill on manual scroll, and collapsible bottom ±0.5s offset pill
Item {
    id: root

    required property QtObject pal
    property bool syncBarOpen: false
    property real anchorRatio: 0.30
    property bool userScrolling: false

    readonly property bool hasLyrics: Lyrics.hasLyrics
    readonly property bool loading: Lyrics.loading
    readonly property bool hasOffset: Math.abs(Lyrics.timingOffset) >= 0.05

    property bool entering: false

    Connections {
        target: Lyrics
        function onLinesChanged() {
            scrollSpring.jump(lyricList.originY);
            root.entering = Lyrics.hasLyrics;
            enterTimer.restart();
        }
        function onActiveIndexChanged() {
            if (root.userScrolling)
                return;
            const i = Math.max(0, Lyrics.activeIndex);
            lyricList.currentIndex = i;
            root.scrollToIndex(i);
        }
    }

    onVisibleChanged: {
        if (visible && Lyrics.activeIndex >= 0 && !root.userScrolling)
            Qt.callLater(() => root.scrollToIndex(Lyrics.activeIndex, true));
    }

    Timer {
        id: enterTimer
        interval: 900
        onTriggered: root.entering = false
    }

    // 100 Hz elastic spring driving ListView.contentY; its live velocity also drives the line-by-line cascade
    SpringValue {
        id: scrollSpring
        stiffness: 200
        ratio: 0.92
        epsilon: 0.5
        onValueChanged: {
            if (moving && !root.userScrolling)
                lyricList.contentY = value;
        }
    }

    function scrollToIndex(idx, immediate) {
        if (idx < 0 || !Lyrics.lines || idx >= Lyrics.lines.length)
            return;
        lyricList.cancelFlick();

        const startY = lyricList.contentY;
        const vh = lyricList.height;
        if (vh <= 0)
            return;
        const origin = lyricList.originY;
        const maxY = Math.max(origin, lyricList.contentHeight - vh + origin);

        let item = lyricList.itemAtIndex(idx);
        let targetY;
        if (item) {
            targetY = item.y + item.height / 2 - vh * root.anchorRatio;
        } else {
            lyricList.positionViewAtIndex(idx, ListView.Beginning);
            item = lyricList.itemAtIndex(idx);
            targetY = item
                ? (item.y + item.height / 2 - vh * root.anchorRatio)
                : (lyricList.contentY - vh * root.anchorRatio);
            lyricList.contentY = startY;
        }
        targetY = Math.max(origin, Math.min(maxY, targetY));

        if (immediate || Math.abs(targetY - startY) < 1) {
            scrollSpring.jump(targetY);
            lyricList.contentY = targetY;
            return;
        }

        if (!scrollSpring.moving)
            scrollSpring.jump(startY);
        scrollSpring.target = targetY;
    }

    Timer {
        id: scrollResumeTimer
        interval: 3500
        repeat: false
        onTriggered: root.resync()
    }

    function resync() {
        root.userScrolling = false;
        scrollResumeTimer.stop();
        if (Lyrics.activeIndex >= 0) {
            lyricList.currentIndex = Lyrics.activeIndex;
            root.scrollToIndex(Lyrics.activeIndex, false);
        }
    }

    clip: true

    // ---- Main Cinema Lyrics List ----
    Item {
        id: listHost
        anchors.fill: parent
        opacity: !Lyrics.loading && Lyrics.hasLyrics ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { Fade { speed: "default" } }

        ListView {
            id: lyricList
            anchors.fill: parent
            clip: true
            spacing: 14
            cacheBuffer: 1600
            model: Lyrics.lines
            highlightRangeMode: ListView.NoHighlightRange
            boundsBehavior: Flickable.DragOverBounds

            header: Item { width: lyricList.width; height: 24 }
            footer: Item {
                width: lyricList.width
                height: Math.max(120, Math.round(lyricList.height * (1 - root.anchorRatio) - 24))
            }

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
                readonly property int relIndex: index - Math.max(0, Lyrics.activeIndex)

                width: lyricList.width

                SpringValue {
                    id: gapSpring
                    target: lineDelegate.isCurrent ? 72 : 8
                    stiffness: 360
                    ratio: 0.85
                    epsilon: 0.2
                    instant: !lineDelegate.isGap
                }
                height: isGap ? Math.max(0, gapSpring.value) : lyricText.implicitHeight + 10

                // Staggered entrance when new track lyrics arrive
                SpringValue {
                    id: appearSpring
                    target: 1
                    stiffness: 340
                    ratio: 0.82
                    epsilon: 0.002
                }
                readonly property real appear: appearSpring.value
                Timer {
                    id: enterDelay
                    interval: Math.max(1, Math.min(Math.abs(lineDelegate.relIndex), 8) * 45)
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

                // Velocity-coupled elastic cascade (pure GPU Translate, 0% CPU when settled)
                readonly property real cascadeY: root.userScrolling
                    ? 0
                    : Math.max(-20, Math.min(28, scrollSpring.velocity * 0.012 * Math.max(-3, Math.min(6, relIndex))))
                transform: Translate {
                    y: (1 - lineDelegate.appear) * 30 + lineDelegate.cascadeY
                }

                // Instant shader-free edge falloff on the delegate (never fights Fade Behavior on lyricText)
                readonly property real edgeFade: {
                    const vh = lyricList.height;
                    if (vh <= 0)
                        return 1;
                    const vy = y - lyricList.contentY + height / 2;
                    const topBand = vh * 0.16;
                    const botBand = vh * 0.20;
                    const scrolled = Math.min(1, Math.max(0, (lyricList.contentY - lyricList.originY) / 56));
                    const topF = 1 - scrolled * (1 - Math.max(0.08, Math.min(1, vy / topBand)));
                    const botF = Math.max(0.08, Math.min(1, (vh - vy) / botBand));
                    return Math.min(topF, botF);
                }
                opacity: edgeFade * Math.max(0, Math.min(1, appear * 1.6))

                // Distance-graded cinema opacity so the active line dominates cleanly
                readonly property real depthOpacity: {
                    if (isCurrent) return 1.0;
                    if (lineMouse.containsMouse) return 0.85;
                    if (isPast) return 0.20;
                    if (relIndex === 1) return 0.42;
                    if (relIndex === 2) return 0.30;
                    return 0.20;
                }

                // Pure GPU scale bloom (0.72 -> 1.0 of fat 36 px displaySmall) + brightness/accent pop
                // Constant font axes = zero per-frame glyph re-rasterization and zero relayout jitter
                StyledText {
                    id: lyricText
                    visible: !lineDelegate.isGap
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 4
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    transformOrigin: Item.Left

                    SpringValue {
                        id: scaleSv
                        target: lineDelegate.isCurrent ? 1.0 : 0.72
                        stiffness: lineDelegate.isCurrent ? 420 : 280
                        ratio: lineDelegate.isCurrent ? 0.74 : 0.88
                        epsilon: 0.001
                        Component.onCompleted: value = target
                    }
                    scale: scaleSv.value
                    role: "displaySmall"
                    preset: "editorial"
                    emphasized: true
                    jp: true
                    wrapMode: Text.WordWrap
                    text: lineDelegate.isGap ? "" : lineDelegate.modelData.text
                    color: lineDelegate.isCurrent ? root.pal.primary : root.pal.on_surface
                    colorSpeed: "default"
                    opacity: lineDelegate.depthOpacity
                    Behavior on opacity { Fade { speed: "default" } }
                }

                // Lazy-loaded instrumental break indicator
                Loader {
                    active: lineDelegate.isGap
                    anchors.left: parent.left
                    anchors.leftMargin: 4
                    anchors.verticalCenter: parent.verticalCenter
                    sourceComponent: WavyRing {
                        visible: opacity > 0.01
                        width: 52
                        height: 52
                        thickness: 5.5
                        amplitude: 2.2
                        waves: 10
                        value: lineDelegate.isCurrent ? Lyrics.gapProgress(lineDelegate.modelData) : 0
                        waving: lineDelegate.isCurrent && Lyrics.isPlaying
                        activeColor: root.pal.primary
                        trackColor: Qt.alpha(root.pal.on_surface, 0.22)
                        opacity: lineDelegate.isCurrent ? 1 : 0
                        SpringValue {
                            id: ringScaleSv
                            target: lineDelegate.isCurrent ? 1 : 0.6
                            stiffness: 380
                            ratio: 0.8
                            epsilon: 0.002
                        }
                        scale: ringScaleSv.value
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
                        root.scrollToIndex(lineDelegate.index, false);
                    }
                }
            }
        }
    }

    // ---- "Sync" jump-back pill after manual scrolling ----
    Item {
        id: syncWrap
        readonly property bool shouldShow: root.userScrolling && Lyrics.activeIndex >= 0
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        SpringValue { id: syncBotS; target: syncBarWrap.shouldShow ? 58 : 14; stiffness: 800; ratio: 0.6; epsilon: 0.1 }
        anchors.bottomMargin: syncBotS.value
        width: syncButton.width
        height: syncButton.height
        z: 20
        opacity: shouldShow ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { Fade {} }

        SpringValue {
            id: syncScaleSv
            target: syncWrap.shouldShow ? 1 : 0.85
            stiffness: 480
            ratio: 0.76
            epsilon: 0.002
        }
        scale: syncScaleSv.value

        Elevation { anchors.fill: syncButton; radius: syncButton.radius; level: 3 }
        Button {
            id: syncButton
            icon: "sync"
            color: root.pal.primary
            contentColor: root.pal.on_primary
            text: "Sync"
            onClicked: root.resync()
        }
    }

    // ---- Collapsible bottom timing-offset pill (- 0.5s | +0.5s reset | + 0.5s) ----
    Item {
        id: syncBarWrap
        readonly property bool shouldShow: root.syncBarOpen && Lyrics.synced && Lyrics.hasLyrics
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 10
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
                color: root.pal.surface_container_high
                contentColor: root.pal.on_surface
                position: "first"
                icon: "remove"
                text: "0.5s"
                onClicked: Lyrics.nudgeOffset(-0.5)
            }
            ConnectedButton {
                position: "middle"
                showCheck: false
                selected: root.hasOffset
                color: root.hasOffset ? root.pal.primary : root.pal.surface_container_high
                contentColor: root.hasOffset ? root.pal.on_primary : root.pal.on_surface
                text: root.hasOffset
                    ? ((Lyrics.timingOffset > 0 ? "+" : "") + Lyrics.timingOffset.toFixed(1) + "s")
                    : "0.0s"
                onClicked: Lyrics.nudgeOffset(0)
                Tooltip { text: root.hasOffset ? "Reset sync offset" : "Sync offset" }
            }
            ConnectedButton {
                color: root.pal.surface_container_high
                contentColor: root.pal.on_surface
                position: "last"
                icon: "add"
                text: "0.5s"
                onClicked: Lyrics.nudgeOffset(0.5)
            }
        }
    }

    // ---- Loading / Empty states ----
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
            color: root.pal.on_secondary_container
            containerColor: root.pal.secondary_container
        }
        StyledText {
            Layout.alignment: Qt.AlignHCenter
            role: "bodyMedium"
            color: Qt.alpha(root.pal.on_surface, 0.75)
            text: "Loading lyrics…"
        }
    }

    ColumnLayout {
        anchors.centerIn: parent
        spacing: 10
        opacity: !Lyrics.loading && !Lyrics.hasLyrics ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { Fade { speed: "default" } }

        Icon {
            Layout.alignment: Qt.AlignHCenter
            name: "lyrics"
            size: 36
            color: Qt.alpha(root.pal.on_surface, 0.5)
        }
        StyledText {
            Layout.alignment: Qt.AlignHCenter
            role: "titleMedium"
            color: Qt.alpha(root.pal.on_surface, 0.65)
            text: "No lyrics found"
        }
    }
}
