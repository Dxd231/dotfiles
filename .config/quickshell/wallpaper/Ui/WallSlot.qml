import QtQuick

// One of WallLayer's two picture slots. The picture is decoded at the screen's size × `zoom` (15 MB originals
// would otherwise decode at full size) and drawn that much larger than the screen, centred across and panned
// down by `pan` (0 = its top edge, 1 = its bottom edge) for workspace parallax.
// Transitions may change the slot's own opacity, scale, z and layer.*; WallLayer calls rest() once one is
// finished, so whatever they set must look the same at rest.
Item {
    id: slot

    property string path: ""
    property real zoom: 1
    property real pan: 0.5
    property real dpr: 1
    property real depthScale: 1
    readonly property int status: img.status
    readonly property bool loaded: img.status === Image.Ready
    // the picture item itself, for transitions that need the drawn rect (it overhangs the slot when zoomed)
    readonly property alias picture: img

    // Ready (true) or Error (false) for the current path
    signal settled(bool ok)

    visible: false

    function load(p) {
        slot.path = "";
        slot.path = p;
    }
    function clear() {
        slot.path = "";
    }
    // back to plain: what a transition may have changed
    function rest() {
        slot.opacity = 1;
        slot.scale = 1;
        slot.depthScale = 1;
        slot.rotation = 0;
        slot.layer.enabled = false;
        slot.layer.effect = null;
    }

    transform: Scale {
        xScale: slot.depthScale
        yScale: slot.depthScale
        origin.x: slot.width / 2
        origin.y: slot.height * slot.pan
    }

    Image {
        id: img
        width: slot.width * slot.zoom
        height: slot.height * slot.zoom
        x: -(width - slot.width) / 2
        y: -(height - slot.height) * slot.pan
        // each segment encoded, so '#', '?', '%' and spaces in a file name stay part of the path
        source: slot.path !== "" ? "file://" + slot.path.split("/").map(encodeURIComponent).join("/") : ""
        sourceSize: Qt.size(Math.ceil(slot.width * slot.zoom * slot.dpr), Math.ceil(slot.height * slot.zoom * slot.dpr))
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
        smooth: true
        // a new decode size (zoom pref) re-decodes the picture on screen: keep the old frame meanwhile
        retainWhileLoading: true
        onStatusChanged: {
            if (slot.path === "")
                return;
            if (status === Image.Ready)
                slot.settled(true);
            else if (status === Image.Error)
                slot.settled(false);
        }
    }
}
