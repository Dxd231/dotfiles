pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components
import qs.Services

// Android 16 Grouped Action Menu (MenuGroup) for manga volumes.
// Mount full-size at z: 40 inside MangaLibrary so popovers clamp cleanly to window bounds.
Item {
    id: root

    property var vol: null
    property var series: null
    property bool inSeriesDetail: false
    property real menuX: 0
    property real menuY: 0

    readonly property bool open: vol !== null

    signal readRequested(var vol)
    signal viewSeriesRequested(var series)

    function openAt(v, s, anchorItem, localPos, isDetail) {
        if (!v) return;
        vol = v;
        series = s || null;
        inSeriesDetail = !!isDetail;
        const popupW = 240;
        const popupH = 220;
        if (anchorItem) {
            const pt = anchorItem.mapToItem(root, localPos ? localPos.x : 0, localPos ? localPos.y : anchorItem.height);
            menuX = Math.max(16, Math.min(width - popupW - 16, pt.x));
            let y = pt.y + 6;
            if (y + popupH > height - 20)
                y = Math.max(16, pt.y - popupH - 6);
            menuY = y;
        } else {
            menuX = Math.max(16, (width - popupW) / 2);
            menuY = Math.max(16, (height - popupH) / 2);
        }
    }

    function close() {
        vol = null;
        series = null;
    }

    SpringValue {
        id: openT
        target: root.open ? 1.0 : 0.0
        stiffness: 560
        ratio: 0.78
        epsilon: 0.004
        Component.onCompleted: value = 0
    }

    // Dismiss scrim
    MouseArea {
        anchors.fill: parent
        visible: root.open || openT.value > 0.01
        enabled: root.open
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: root.close()
        onWheel: w => w.accepted = true
    }

    Column {
        id: menuCol
        x: root.menuX
        y: root.menuY
        width: 240
        spacing: 2
        opacity: openT.value
        scale: 0.92 + openT.value * 0.08
        visible: openT.value > 0.01
        enabled: root.open
        transformOrigin: Item.TopLeft
        transform: Translate { y: (1.0 - openT.value) * -8 }

        readonly property bool canFinish: !!root.vol && !root.vol.finished
        readonly property bool canReset: !!root.vol && (root.vol.started || root.vol.finished)
        readonly property bool hasPath: !!(root.vol && root.vol.path)
        readonly property bool showViewSeries: !root.inSeriesDetail && root.series !== null

        // Group 1: Read & Navigate
        MenuGroup {
            width: parent.width
            position: (menuCol.canFinish || menuCol.canReset || menuCol.hasPath) ? "first" : "only"
            containerColor: Colors.surface_container_high

            MenuItem {
                width: parent.width
                grouped: true
                position: menuCol.showViewSeries ? "first" : "only"
                icon: root.vol && root.vol.started && !root.vol.finished ? "auto_stories" : "play_arrow"
                text: root.vol && root.vol.started && !root.vol.finished ? "Resume reading" : "Read volume"
                iconColor: Colors.primary
                onClicked: {
                    const v = root.vol;
                    root.close();
                    if (v) root.readRequested(v);
                }
            }

            MenuItem {
                visible: menuCol.showViewSeries
                width: parent.width
                grouped: true
                position: "last"
                icon: "library_books"
                text: "View series"
                iconColor: Colors.on_surface_variant
                onClicked: {
                    const s = root.series;
                    root.close();
                    if (s) root.viewSeriesRequested(s);
                }
            }
        }

        // Group 2: Progress & Files
        MenuGroup {
            visible: menuCol.canFinish || menuCol.canReset || menuCol.hasPath
            width: parent.width
            position: "last"
            containerColor: Colors.surface_container_high

            MenuItem {
                visible: menuCol.canFinish
                width: parent.width
                grouped: true
                position: (!menuCol.canReset && !menuCol.hasPath) ? "only" : "first"
                icon: "task_alt"
                text: "Mark as finished"
                iconColor: Colors.tertiary
                onClicked: {
                    const v = root.vol;
                    root.close();
                    if (v) Manga.markFinished(v.id, v.pages);
                }
            }

            MenuItem {
                visible: menuCol.canReset
                width: parent.width
                grouped: true
                position: (!menuCol.canFinish && !menuCol.hasPath) ? "only"
                        : !menuCol.canFinish ? "first"
                        : !menuCol.hasPath ? "last" : "middle"
                icon: "restart_alt"
                text: "Reset progress"
                iconColor: Colors.error
                onClicked: {
                    const v = root.vol;
                    root.close();
                    if (v) Manga.resetProgress(v.id);
                }
            }

            MenuItem {
                visible: menuCol.hasPath
                width: parent.width
                grouped: true
                position: (!menuCol.canFinish && !menuCol.canReset) ? "only" : "last"
                icon: "folder_open"
                text: "Open folder"
                iconColor: Colors.on_surface_variant
                onClicked: {
                    const p = root.vol ? root.vol.path : "";
                    root.close();
                    if (p) Manga.openFolder(p);
                }
            }
        }
    }
}
