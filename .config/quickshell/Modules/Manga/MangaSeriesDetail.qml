pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// Editorial Series Detail view:
// Shows a single series' hero banner (cover, title, overall completion, primary Resume/Start action,
// Open folder) and a clean grid of ONLY its volumes (no repeated truncated series titles).
Item {
    id: detail

    property var series: null
    property int currentHeroVolId: -1
    property int selVol: -1
    property int hoverVol: -1
    property bool shown: true

    signal backRequested()
    signal pickVolume(int volId, rect coverRect, url coverSource)
    signal contextMenuRequested(var vol, var series, Item anchorItem, point localPos)
    signal volumeHoverChanged(int volId, bool hovered)

    readonly property var volumes: series && series.volumes ? series.volumes : []
    readonly property int totalVols: volumes.length
    readonly property int finishedVols: {
        let c = 0;
        for (const v of volumes) if (v.finished) c++;
        return c;
    }
    readonly property int inProgressVols: {
        let c = 0;
        for (const v of volumes) if (v.started && !v.finished) c++;
        return c;
    }
    // Primary action volume: latest in-progress -> next unread after last finished -> first volume
    readonly property var resumeVol: {
        let best = null;
        for (const v of volumes) {
            if (v.started && !v.finished && (!best || v.updated > best.updated))
                best = v;
        }
        if (best) return best;
        let lastFin = -1;
        volumes.forEach((v, i) => { if (v.finished || v.started) lastFin = i; });
        for (let i = lastFin + 1; i < volumes.length; i++)
            if (!volumes[i].started)
                return volumes[i];
        return volumes.length > 0 ? volumes[0] : null;
    }
    readonly property int nextVolId: {
        let last = -1;
        volumes.forEach((v, i) => { if (v.finished || v.started) last = i; });
        for (let i = last + 1; i < volumes.length; i++)
            if (!volumes[i].started)
                return volumes[i].id;
        return -1;
    }
    readonly property real completionPct: {
        if (totalVols === 0) return 0;
        let sum = 0;
        for (const v of volumes) {
            if (v.finished) sum += 1;
            else if (v.started && v.pages > 0) sum += Math.min(1, (v.max + 1) / v.pages);
        }
        return sum / totalVols;
    }
    readonly property string seriesFolderPath: {
        const v = resumeVol || (volumes.length > 0 ? volumes[0] : null);
        return v && v.path ? v.path : "";
    }

    onSeriesChanged: flick.contentY = 0

    Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: width
        contentHeight: col.implicitHeight + 48
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: col
            width: flick.width
            spacing: 24

            // ---- Series Hero Banner (flat M3E surface_container, zero gradients) ----
            Rectangle {
                id: heroCard
                visible: detail.series !== null
                width: parent.width
                height: 204
                radius: Motion.shapeExtraLarge
                color: Colors.surface_container

                Appear { shown: detail.shown && detail.series !== null; from: 0.97; frameSpring: true }

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 20
                    spacing: 24

                    // Tall series cover
                    Item {
                        id: coverSlot
                        Layout.preferredWidth: 116
                        Layout.fillHeight: true

                        Elevation {
                            anchors.fill: coverRect
                            radius: coverRect.radius
                            level: 2
                        }
                        ClippingRectangle {
                            id: coverRect
                            anchors.fill: parent
                            radius: Motion.shapeLarge
                            color: Colors.surface_container_highest

                            Image {
                                anchors.fill: parent
                                source: detail.resumeVol ? Manga.cover(detail.resumeVol.cover) : ""
                                sourceSize.width: 280
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                            }
                        }
                    }

                    // Metadata + progress + primary actions
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 10

                        StyledText {
                            Layout.fillWidth: true
                            role: "headlineMedium"
                            emphasized: true
                            jp: true
                            elide: Text.ElideRight
                            color: Colors.on_surface
                            text: detail.series ? detail.series.title : ""
                        }

                        StyledText {
                            role: "bodyLarge"
                            color: Colors.on_surface_variant
                            text: {
                                if (detail.totalVols === 0) return "No volumes";
                                if (detail.finishedVols === detail.totalVols)
                                    return "All " + detail.totalVols + " volumes finished";
                                const parts = [detail.finishedVols + " of " + detail.totalVols + " finished"];
                                if (detail.inProgressVols > 0)
                                    parts.push(detail.inProgressVols + " in progress");
                                return parts.join(" · ");
                            }
                        }

                        WavyProgress {
                            Layout.fillWidth: true
                            Layout.maximumWidth: 360
                            implicitHeight: 10
                            thickness: 5
                            amplitude: 1.6
                            wavelength: 20
                            value: detail.completionPct
                            activeColor: detail.finishedVols === detail.totalVols && detail.totalVols > 0 ? Colors.tertiary : Colors.primary
                            trackColor: Qt.alpha(Colors.on_surface, 0.16)
                        }

                        Row {
                            Layout.topMargin: 4
                            spacing: 10

                            Button {
                                visible: detail.resumeVol !== null
                                icon: "play_arrow"
                                text: !detail.resumeVol ? "Read"
                                    : detail.resumeVol.started && !detail.resumeVol.finished
                                      ? ("Continue " + detail.resumeVol.title)
                                      : ("Start " + detail.resumeVol.title)
                                onClicked: {
                                    if (!detail.resumeVol) return;
                                    const p = coverSlot.mapToItem(null, 0, 0);
                                    detail.pickVolume(detail.resumeVol.id, Qt.rect(p.x, p.y, coverSlot.width, coverSlot.height), Manga.cover(detail.resumeVol.cover));
                                }
                            }
                            IconButton {
                                visible: detail.seriesFolderPath !== ""
                                style: "tonal"
                                icon: "folder_open"
                                onClicked: Manga.openFolder(detail.seriesFolderPath)
                                Tooltip { text: "Open in Files" }
                            }
                        }
                    }
                }
            }

            // ---- Clean Volume Grid (showSeriesTitle: false) ----
            Column {
                width: parent.width
                spacing: 14

                RowLayout {
                    width: parent.width
                    StyledText {
                        role: "titleLarge"
                        emphasized: true
                        preset: "editorial"
                        color: Colors.on_surface
                        text: "Volumes"
                        Layout.fillWidth: true
                    }
                    StyledText {
                        role: "labelLarge"
                        color: Colors.on_surface_variant
                        text: detail.totalVols + (detail.totalVols === 1 ? " volume" : " volumes")
                    }
                }

                Flow {
                    id: volFlow
                    width: parent.width
                    spacing: 20
                    readonly property int cols: Math.max(3, Math.floor((width + spacing) / 210))
                    readonly property real cardW: Math.floor((width - spacing * (cols - 1)) / cols)

                    Repeater {
                        model: detail.volumes
                        MangaCoverCard {
                            required property var modelData
                            required property int index
                            width: volFlow.cardW
                            vol: modelData
                            series: detail.series
                            showSeriesTitle: false
                            isNext: detail.nextVolId === modelData.id
                            isCurrent: detail.currentHeroVolId === modelData.id
                            focused: detail.selVol === modelData.id
                            dimSibling: detail.hoverVol >= 0 || detail.selVol >= 0
                            staggerIndex: index
                            shown: detail.shown
                            onActivated: (vid, r, src) => detail.pickVolume(vid, r, src)
                            onContextMenuRequested: (v, s, a, pt) => detail.contextMenuRequested(v, s, a, pt)
                            onHoverChanged: (vid, h) => detail.volumeHoverChanged(vid, h)
                        }
                    }
                }
            }
        }
    }
}
