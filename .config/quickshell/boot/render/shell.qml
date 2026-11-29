//@ pragma AppId qs-boot-render
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import qs
import qs.Components

// Offline renderer for the boot screen (boot/build.sh runs it headless, then it quits): every PNG the
// Plymouth splash and the rEFInd menu show, drawn with the shell's own shapes, palette and type so the
// boot path matches the lock screen and SDDM.
//   QS_BOOT_OUT   output folder (required)
//   QS_BOOT_WALL  wallpaper file (default: the shell's current-wallpaper)
// Plymouth: bg.png (SDDM's blurred backdrop), ind-NNNN.png (one seamless loop of the contained loading
// indicator), active.png + dot.png (flat active line + its round end), track.png + tdot.png, label-*.png,
// pill.png + bullet.png (password field). rEFInd: banner.png, os_*.png, func_*.png, selection_*.png, font.png.
ShellRoot {
    id: root

    readonly property string out: Quickshell.env("QS_BOOT_OUT") || ""
    readonly property string wall: Quickshell.env("QS_BOOT_WALL") || ""

    // splash geometry (keep in step with boot/plymouth/m3e.script)
    readonly property int indSize: 96
    readonly property int frames: 228
    readonly property int barW: 320
    readonly property real barThick: 8

    // The indicator loop: Compose's 7 morphs, 650 ms apart = 4550 ms. Each morph adds a quarter turn
    // (630° a cycle, 18° past a multiple of soft burst's 36° symmetry), so the global turn is 342° a cycle
    // (4789 ms per turn against the spec's 4666 ms) and the last frame runs into the first.
    readonly property var seq: ["softBurst", "cookie9", "pentagon", "pill", "sunny", "cookie4", "oval"]
    readonly property real cycleMs: 650 * 7
    readonly property real turnPerCycle: 342

    function springAt(t) {      // damping 0.6, stiffness 200, from 0 to 1, t in seconds
        const z = 0.6, w = Math.sqrt(200), wd = w * Math.sqrt(1 - z * z);
        return 1 - Math.exp(-z * w * t) * (Math.cos(wd * t) + z * w / wd * Math.sin(wd * t));
    }
    function indState(i) {
        const t = i * cycleMs / frames, step = Math.floor(t / 650);
        const p = springAt((t - step * 650) / 1000);
        return {
            from: seq[step % 7],
            to: seq[(step + 1) % 7],
            progress: p,
            spin: p * 90 + 90 + 90 * step + turnPerCycle * t / cycleMs
        };
    }

    // static Google Sans Bold, as SDDM sets it (offscreen, Flex's weight axis isn't applied)
    function boldFont(px) {
        return Qt.font({ family: "Google Sans", pixelSize: px, weight: Font.Bold });
    }

    function pad(n) { return ("000" + n).slice(-4); }

    // the job list: [file, width, height, view, setup]
    property var jobs: {
        const j = [["bg.png", 1920, 1080, "bg"], ["banner.png", 1920, 1080, "banner"]];
        for (let i = 0; i < frames; i++)
            j.push(["ind-" + pad(i) + ".png", indSize, indSize, "ind", i]);
        j.push(["active.png", barW, barThick, "active"], ["dot.png", barThick, barThick, "dot", "primary"],
               ["track.png", barW, barThick, "track"], ["tdot.png", barThick, barThick, "dot", "track"],
               ["label-boot.png", 0, 0, "label", "Starting up"], ["label-shutdown.png", 0, 0, "label", "Shutting down"],
               ["label-reboot.png", 0, 0, "label", "Restarting"], ["label-update.png", 0, 0, "label", "Installing updates"],
               ["pill.png", 360, 56, "pill"], ["bullet.png", 12, 12, "dot", "bullet"],
               ["os_arch.png", 256, 256, "os", "arch"], ["os_arch_text.png", 256, 256, "os", "text"],
               ["os_limine.png", 256, 256, "os", "limine"],
               ["func_reset.png", 48, 48, "tool", "restart_alt"], ["func_about.png", 48, 48, "tool", "info"], ["func_shutdown.png", 48, 48, "tool", "power_settings_new"],
               ["func_firmware.png", 48, 48, "tool", "memory"],
               ["selection_big.png", 288, 288, "sel", "big"], ["selection_small.png", 64, 64, "sel", "small"],
               ["font.png", 0, 0, "font"]);
        return j;
    }
    property int at: -1
    readonly property var job: at >= 0 && at < jobs.length ? jobs[at] : ["", 0, 0, ""]

    Component.onCompleted: {
        if (!out) {
            console.error("boot render: set QS_BOOT_OUT");
            Qt.quit();
            return;
        }
        start.start();
    }
    // let the palette file load before the first grab
    Timer {
        id: start
        interval: 600
        onTriggered: root.next()
    }
    function next() {
        at++;
        if (at >= jobs.length) {
            console.log("boot render: wrote " + jobs.length + " files to " + out);
            Qt.quit();
            return;
        }
        grabTimer.restart();
    }
    Timer {
        id: grabTimer
        // the backdrop waits for its image; everything else is drawn by the next frame
        // (entry tiles change colour per job: let MaterialShape's colour fade land)
        interval: root.job[3] === "bg" || root.job[3] === "banner" ? 50 : root.job[3] === "os" ? 800 : 16
        onTriggered: {
            if ((root.job[3] === "bg" || root.job[3] === "banner") && !backdrop.ready) {
                restart();
                return;
            }
            const w = box.width, h = box.height;
            box.grabToImage(r => {
                if (!r.saveToFile(root.out + "/" + root.job[0]))
                    console.error("boot render: could not write " + root.job[0]);
                root.next();
            }, Qt.size(Math.ceil(w), Math.ceil(h)));
        }
    }

    FloatingWindow {
        implicitWidth: 1920
        implicitHeight: 1080
        color: "transparent"

        Item {
            id: box
            // labels and the font take their drawn size
            width: root.job[1] || (root.job[3] === "label" ? label.implicitWidth : fontRow.implicitWidth)
            height: root.job[2] || (root.job[3] === "label" ? label.implicitHeight : fontRow.implicitHeight)

            // SDDM's backdrop (sddm/Main.qml): the wallpaper blurred at 64 under a 55 % surface scrim
            Item {
                id: backdrop
                readonly property bool ready: wallpaper.status === Image.Ready || wallpaper.status === Image.Error || !root.wall
                visible: root.job[3] === "bg" || root.job[3] === "banner"
                width: 1920
                height: 1080
                Backdrop {
                    anchors.fill: parent
                }
                Image {
                    id: wallpaper
                    anchors.fill: parent
                    source: root.wall ? "file://" + root.wall : ""
                    fillMode: Image.PreserveAspectCrop
                    sourceSize: Qt.size(1920, 1080)
                    visible: false
                }
                MultiEffect {
                    anchors.fill: parent
                    source: wallpaper
                    visible: wallpaper.status === Image.Ready
                    blurEnabled: true
                    blur: 1
                    blurMax: 64
                    autoPaddingEnabled: false
                }
                Rectangle {
                    anchors.fill: parent
                    color: Qt.alpha(Colors.surface, 0.55)
                    visible: wallpaper.status === Image.Ready
                }
                // rEFInd's banner is the poster around its icon row (the firmware menu can't draw our type):
                // two oversized shapes bleeding off opposite corners and a display headline. rEFInd centres
                // the 288 px tiles at y 396..684 and the tools at y 700..764 (menu.c MainMenuStyle), so the
                // headline stays above 396 and the shapes stay clear of x 520..1400 in that band.
                Item {
                    visible: root.job[3] === "banner"
                    anchors.fill: parent
                    MaterialShape {
                        x: 1340
                        y: -330
                        width: 860
                        height: 860
                        shape: "sunny"
                        spin: 12
                        color: Colors.primary_container
                        opacity: 0.92
                    }
                    MaterialShape {
                        x: -300
                        y: 640
                        width: 720
                        height: 720
                        shape: "cookie12"
                        spin: -8
                        color: Colors.tertiary_container
                        opacity: 0.92
                    }
                    Text {
                        id: headline
                        x: 136
                        y: 96
                        font: root.boldFont(132)
                        color: Colors.on_surface
                        text: "Arch Linux"
                    }
                    Text {
                        x: headline.x + 6
                        anchors.top: headline.bottom
                        font: root.boldFont(Typography.headlineSmall)
                        color: Colors.on_surface_variant
                        text: "linux-cachyos kernel"
                    }
                }
            }

            // the contained loading indicator (Components/LoadingIndicator.qml, contained, at 2×)
            Item {
                visible: root.job[3] === "ind"
                width: root.indSize
                height: root.indSize
                readonly property var st: root.job[3] === "ind" ? root.indState(root.job[4]) : root.indState(0)
                Rectangle {
                    anchors.fill: parent
                    radius: width / 2
                    color: Colors.primary_container
                }
                MaterialShape {
                    anchors.fill: parent
                    manual: true
                    fromShape: parent.st.from
                    shape: parent.st.to
                    progress: parent.st.progress
                    fit: Shapes.spinFit(root.seq) * 38 / 48
                    color: Colors.on_primary_container
                    spin: parent.st.spin
                }
            }

            // the flat active line, butt ends (dot.png rounds the crop's ends)
            Rectangle {
                visible: root.job[3] === "active"
                width: root.barW
                height: root.barThick
                color: Colors.primary
            }
            // the flat track with WavyProgress's stop dot at its end (tdot.png rounds the cut start)
            Item {
                visible: root.job[3] === "track"
                width: root.barW
                height: root.barThick
                Rectangle {
                    anchors.fill: parent
                    anchors.leftMargin: 0
                    radius: height / 2
                    color: Colors.secondary_container
                    // square left end: the script crops it and puts tdot.png on the cut
                    Rectangle {
                        width: parent.height
                        height: parent.height
                        color: parent.color
                    }
                }
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.right: parent.right
                    anchors.rightMargin: root.barThick / 2 - 2
                    width: 4
                    height: 4
                    radius: 2
                    color: Colors.primary
                }
            }
            Rectangle {
                visible: root.job[3] === "dot"
                width: root.job[1]
                height: width
                radius: width / 2
                color: root.job[4] === "track" ? Colors.secondary_container : root.job[4] === "bullet" ? Colors.on_surface : Colors.primary
            }

            Text {
                id: label
                visible: root.job[3] === "label"
                font: root.boldFont(Typography.headlineMedium)
                color: Colors.on_surface
                text: root.job[3] === "label" ? root.job[4] : ""
            }

            // password field: a surface-container pill with a lock; the script puts the bullets in it
            Rectangle {
                visible: root.job[3] === "pill"
                width: 360
                height: 56
                radius: height / 2
                color: Colors.surface_container_high
                Icon {
                    x: 20
                    anchors.verticalCenter: parent.verticalCenter
                    name: "lock"
                    size: 24
                    kick: false
                    fadeColor: false
                    color: Colors.on_surface_variant
                }
            }

            // rEFInd entries, 256 px tiles centred in its 288 px selection card: the shape on top (one shape
            // for every entry, siblings share a shape), our own name under it (rEFInd's label is hidden: it
            // can only show the selected one, in its fixed font). Arch in primary, text mode in secondary,
            // the Limine fallback in a neutral container.
            Item {
                id: os
                visible: root.job[3] === "os"
                width: 256
                height: 256
                readonly property string kind: root.job[3] === "os" ? root.job[4] : ""
                readonly property color fill: kind === "arch" ? Colors.primary_container : kind === "text" ? Colors.secondary_container : Colors.surface_container_highest
                readonly property color ink: kind === "arch" ? Colors.on_primary_container : kind === "text" ? Colors.on_secondary_container : Colors.on_surface_variant
                MaterialShape {
                    id: osShape
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 20
                    width: 164
                    height: 164
                    shape: "cookie9"
                    color: os.fill
                }
                // the Arch logo, recoloured: a solid fill masked by the SVG
                Item {
                    visible: os.kind !== "limine"
                    anchors.centerIn: osShape
                    width: 76
                    height: 76
                    Image {
                        id: logo
                        anchors.fill: parent
                        source: "file:///usr/share/pixmaps/archlinux-logo.svg"
                        sourceSize: Qt.size(152, 152)
                        fillMode: Image.PreserveAspectFit
                        visible: false
                        layer.enabled: true
                    }
                    Rectangle {
                        anchors.fill: parent
                        color: os.ink
                        layer.enabled: true
                        layer.effect: MultiEffect {
                            maskEnabled: true
                            maskSource: logo
                            maskThresholdMin: 0.5
                            maskSpreadAtMin: 1
                        }
                    }
                }
                Icon {
                    visible: os.kind === "limine"
                    anchors.centerIn: osShape
                    size: 72
                    kick: false
                    fadeColor: false
                    name: "history"
                    color: os.ink
                }
                // text mode: a small terminal badge on the shape's lower right
                Rectangle {
                    visible: os.kind === "text"
                    x: osShape.x + osShape.width - 52
                    y: osShape.y + osShape.height - 52
                    width: 52
                    height: 52
                    radius: 26
                    color: Colors.secondary
                    Icon {
                        anchors.centerIn: parent
                        size: 28
                        kick: false
                        fadeColor: false
                        name: "terminal"
                        color: Colors.on_secondary
                    }
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 200
                    font: root.boldFont(Typography.titleLarge)
                    color: Colors.on_surface
                    text: os.kind === "arch" ? "Arch Linux" : os.kind === "text" ? "Text mode" : "Limine"
                }
            }
            Item {
                visible: root.job[3] === "tool"
                width: 48
                height: 48
                Rectangle {
                    anchors.fill: parent
                    radius: width / 2
                    color: Colors.surface_container_high
                }
                Icon {
                    anchors.centerIn: parent
                    size: 24
                    kick: false
                    fadeColor: false
                    name: root.job[3] === "tool" ? root.job[4] : ""
                    color: Colors.on_surface
                }
            }
            // the selection card behind a selected entry (rEFInd: 9/8 of big_icon_size 256 = 288, 4/3 of the
            // 48 px tools = 64): an opaque raised surface, so the shape and its name sit on one card
            Rectangle {
                visible: root.job[3] === "sel"
                width: root.job[1]
                height: width
                radius: root.job[4] === "big" ? Motion.shapeExtraExtraLarge : width / 2
                color: root.job[4] === "big" ? Colors.surface_container_high : Colors.secondary_container
            }

            // rEFInd's font: ASCII 32..126 + a fallback glyph in 96 equal cells, white on alpha
            // (rEFInd picks black or white text from the background itself)
            Row {
                id: fontRow
                visible: root.job[3] === "font"
                FontMetrics {
                    id: fm
                    font.family: "Google Sans Code"
                    font.pixelSize: 24
                    font.weight: Font.Bold
                }
                Repeater {
                    model: 96
                    Item {
                        required property int index
                        width: Math.ceil(fm.advanceWidth("M"))
                        height: Math.ceil(fm.height)
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: parent.index < 95 ? String.fromCharCode(32 + parent.index) : "?"
                            font: fm.font
                            color: "white"
                        }
                    }
                }
            }
        }
    }
}
