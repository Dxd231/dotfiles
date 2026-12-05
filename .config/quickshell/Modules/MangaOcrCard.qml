pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs
import qs.Components
import qs.Services

// Refreshed Material 3 Expressive Text Recognition (OCR) popover card.
// Clean tonal container, paired color roles, ShapeMask cover, WavyProgress,
// and an inset tonal control row for idle background reading + pause/resume.
Rectangle {
    id: card

    property bool shown: true
    property int delay: 0

    readonly property var o: Manga.ocr
    readonly property string st: o.state
    readonly property bool working: st === "reading"
    readonly property bool starting: working && !o.worker.running
    readonly property bool problem: st === "error" || st === "missing"
    readonly property bool quiet: st === "off" || st === "idle"
    readonly property var vol: o.current ? o.current : o.focus ? o.focus : null
    readonly property int pages: vol ? vol.pages : 0
    readonly property int done: vol ? vol.done : 0
    readonly property real frac: pages > 0 ? Math.min(1, done / pages) : 0
    readonly property bool finished: pages > 0 && done >= pages
    readonly property real rate: o.rate_ppm > 0 ? o.rate_ppm : 0

    function coverOf(id) {
        for (const s of Manga.series)
            for (const v of s.volumes)
                if (v.id === id)
                    return v.cover;
        return "";
    }
    readonly property string coverPath: vol ? coverOf(vol.vol) : ""

    readonly property string stateLabel: {
        switch (st) {
        case "reading": return o.worker.running ? "Reading" : "Starting";
        case "waiting_idle": return "Waiting for idle";
        case "waiting_memory": return "Low memory";
        case "paused": return "Paused";
        case "missing": return "Not installed";
        case "error": return "Error";
        case "idle": return "All read";
        default: return "Off";
        }
    }
    readonly property string line: {
        if (st === "error" && o.error !== "")
            return o.error;
        if (finished)
            return "Ready for study";
        if (vol) {
            let t = (o.current ? "Page " + (o.current.idx + 1) + " · " : "") + done + " / " + pages;
            if (working && rate > 0)
                t += " · " + Math.round(rate) + "/min";
            return t;
        }
        switch (st) {
        case "waiting_idle": return "Other volumes wait until you step away";
        case "waiting_memory": return "Waiting for free memory";
        case "paused": return "Paused";
        case "missing": return "Text reader is not installed";
        default: return "Reads the volume you open";
        }
    }
    readonly property var shapes: ["cookie9", "sunny", "softBurst", "pentagon", "cookie4"]
    property int shapeAt: 0
    onDoneChanged: if (working) shapeAt = (shapeAt + 1) % shapes.length

    readonly property color fg: problem ? Colors.on_error_container
                              : (working || finished) ? Colors.on_tertiary_container
                              : Colors.on_surface
    readonly property color fgSub: problem ? Qt.alpha(Colors.on_error_container, 0.80)
                                 : (working || finished) ? Qt.alpha(Colors.on_tertiary_container, 0.80)
                                 : Colors.on_surface_variant

    implicitHeight: body.implicitHeight + 32
    radius: Motion.shapeExtraLarge
    color: problem ? Colors.error_container
         : (working || finished) ? Colors.tertiary_container
         : Colors.surface_container_high
    Behavior on color { ColorFade {} }

    Appear { shown: card.shown; delay: card.delay; from: 0.96; frameSpring: true }

    ColumnLayout {
        id: body
        anchors {
            left: parent.left
            right: parent.right
            verticalCenter: parent.verticalCenter
            leftMargin: 20
            rightMargin: 20
        }
        spacing: 14

        // ---- Header Row ----
        RowLayout {
            Layout.fillWidth: true
            spacing: 14

            SpringValue {
                id: coverW
                target: card.vol ? 52 : 0
                stiffness: 420
                ratio: 0.85
                epsilon: 0.2
                Component.onCompleted: value = target
            }
            ShapeMask {
                Layout.preferredWidth: coverW.value
                Layout.preferredHeight: 52
                Layout.alignment: Qt.AlignVCenter
                visible: coverW.value > 0.5
                source: card.coverPath !== "" ? Manga.cover(card.coverPath) : ""
                shape: card.working ? card.shapes[card.shapeAt] : "cookie4"
                opacity: card.vol ? 1 : 0
                Behavior on opacity { Fade {} }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                StyledText {
                    role: "labelSmall"
                    emphasized: true
                    preset: "eyebrow"
                    color: card.problem ? Colors.error : (card.working || card.finished) ? Colors.tertiary : Colors.primary
                    text: card.stateLabel.toUpperCase()
                }
                StyledText {
                    role: "titleLarge"
                    emphasized: true
                    preset: "editorial"
                    text: "Text recognition"
                    color: card.fg
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                }
                SwapText {
                    Layout.fillWidth: true
                    role: "bodyMedium"
                    jp: true
                    elide: Text.ElideRight
                    color: card.fgSub
                    value: card.vol ? (card.vol.series + " · " + (card.vol.title || "")) : card.line
                }
            }

            // Share or completed badge
            Item {
                visible: card.vol !== null
                Layout.preferredWidth: Math.max(44, pctRow.implicitWidth)
                Layout.preferredHeight: 44
                Layout.alignment: Qt.AlignVCenter

                RowLayout {
                    id: pctRow
                    anchors.centerIn: parent
                    spacing: 2
                    opacity: card.finished ? 0 : 1
                    Behavior on opacity { Fade {} }
                    RollingDigits {
                        text: Math.round(card.frac * 100).toString()
                        role: "headlineSmall"
                        preset: "hero"
                        color: card.fg
                    }
                    StyledText {
                        role: "labelLarge"
                        emphasized: true
                        text: "%"
                        color: card.fgSub
                        Layout.alignment: Qt.AlignBottom
                    }
                }
                ShapeBadge {
                    anchors.centerIn: parent
                    width: 40
                    height: 40
                    badgeScale: card.finished ? 1 : 0
                    visible: badgeScale > 0.02
                    shapeRest: "cookie9"
                    shapeActive: "sunny"
                    calmRest: false
                    color: Colors.tertiary
                    Icon {
                        anchors.centerIn: parent
                        name: "check"
                        size: 20
                        color: Colors.on_tertiary
                    }
                }
            }
        }

        // ---- Progress Bar (when a volume is active) ----
        ColumnLayout {
            Layout.fillWidth: true
            visible: card.vol !== null || card.starting
            spacing: 6

            WavyProgress {
                Layout.fillWidth: true
                implicitHeight: 12
                thickness: 6
                wavelength: 24
                amplitude: card.working && !card.finished ? 2 + Math.min(2, card.rate / 20) : 0
                value: card.frac
                indeterminate: card.starting && card.vol === null
                waving: card.working && !card.finished && card.shown
                activeColor: card.problem ? Colors.error : (card.working || card.finished) ? Colors.tertiary : Colors.primary
                trackColor: card.problem ? Qt.alpha(Colors.on_error_container, 0.20)
                          : (card.working || card.finished) ? Qt.alpha(Colors.on_tertiary_container, 0.20)
                          : Colors.surface_container_highest
                Behavior on activeColor { ColorFade {} }
                Behavior on trackColor { ColorFade {} }
            }

            SwapText {
                Layout.fillWidth: true
                role: "labelMedium"
                elide: Text.ElideRight
                color: card.fgSub
                value: card.line
            }
        }

        // ---- Inset Tonal Controls Row ----
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 52
            radius: Motion.shapeLarge
            color: card.problem ? Qt.alpha(Colors.on_error_container, 0.08)
                 : (card.working || card.finished) ? Qt.alpha(Colors.on_tertiary_container, 0.08)
                 : Colors.surface_container

            RowLayout {
                anchors { fill: parent; leftMargin: 14; rightMargin: 10 }
                spacing: 12

                Switch {
                    showIcons: false
                    checked: card.o.bg
                    onToggled: Manga.ocrBackground(!card.o.bg)
                }
                StyledText {
                    role: "bodyMedium"
                    emphasized: true
                    text: "Read other volumes while idle"
                    color: card.fg
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                }
                IconButton {
                    size: "s"
                    style: "tonal"
                    icon: card.o.paused ? "play_arrow" : "pause"
                    enabled: card.st !== "missing"
                    onClicked: card.o.paused ? Manga.ocrResume() : Manga.ocrPause()
                    Tooltip { text: card.o.paused ? "Resume OCR" : "Pause OCR" }
                }
            }
        }
    }
}
