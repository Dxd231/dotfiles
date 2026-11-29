import QtQuick
import qs

// The labelled mode / view switch for a floating Toolbar (docs/m3e/layout.md "Labels in a toolbar"; the M3E
// "Photos · Memories · Library" toolbar): every item shows its text; the selected one gains its leading icon
// inside a secondary_container pill that slides and stretches to it. Put it alone in a Toolbar:
//     Toolbar { ToolbarModes { modes: [{ key: "photo", text: "Photo", icon: "photo_camera" }, …]; current: … } }
// One spring drives everything: `f` is the selected index as a fraction. Each item's share of the selection
// (1 - |f - i|) sets its icon slot, icon opacity/scale and colour; item positions are summed from those widths
// and the pill is interpolated between its two neighbours, so pill, icon and labels move in the same frame.
// Hover never moves anything: only `current` changing does.
Item {
    id: modes

    property var modes: []
    property string current
    signal picked(string key)

    readonly property int _index: Math.max(0, (modes.modes || []).findIndex(m => m.key === current))
    readonly property int _n: (modes.modes || []).length
    // label widths, filled in by the delegates (the layout must not depend on the delegates' own x/width)
    property var _labels: []
    readonly property real _pad: 16
    readonly property real _slot: 20 + 8

    SpringValue {
        id: f
        target: modes._index
        stiffness: 500
        ratio: 0.8
        epsilon: 0.001
        Component.onCompleted: value = target
    }
    readonly property real _f: Math.max(0, Math.min(_n - 1, f.value))
    function share(i) { return Math.max(0, 1 - Math.abs(_f - i)); }
    function widthAt(i) { return _pad * 2 + (_labels[i] || 0) + _slot * share(i); }
    function xAt(i) {
        let x = 0;
        for (let j = 0; j < i; j++)
            x += widthAt(j);
        return x;
    }
    readonly property real _total: { let w = 0; for (let i = 0; i < _n; i++) w += widthAt(i); return w; }
    readonly property real _pillX: {
        const i = Math.floor(_f), a = _f - i, k = Math.min(_n - 1, i + 1);
        return xAt(i) + (xAt(k) - xAt(i)) * a;
    }
    readonly property real _pillW: {
        const i = Math.floor(_f), a = _f - i, k = Math.min(_n - 1, i + 1);
        return widthAt(i) + (widthAt(k) - widthAt(i)) * a;
    }

    implicitHeight: 48
    implicitWidth: _total

    Rectangle {
        x: modes._pillX
        width: modes._pillW
        height: parent.height
        radius: height / 2
        color: Colors.secondary_container
        visible: modes._n > 0
    }

    Repeater {
        id: rep
        model: modes.modes
        delegate: Clickable {
            id: item
            required property var modelData
            required property int index
            readonly property real s: modes.share(index)
            x: modes.xAt(index)
            width: modes.widthAt(index)
            height: modes.height
            animate: false
            restRadius: height / 2
            pressedRadius: height / 2
            contentColor: Qt.rgba(
                Colors.on_surface_variant.r + (Colors.on_secondary_container.r - Colors.on_surface_variant.r) * s,
                Colors.on_surface_variant.g + (Colors.on_secondary_container.g - Colors.on_surface_variant.g) * s,
                Colors.on_surface_variant.b + (Colors.on_secondary_container.b - Colors.on_surface_variant.b) * s, 1)
            onClicked: modes.picked(modelData.key)

            Icon {
                x: modes._pad + (20 - size) / 2
                anchors.verticalCenter: parent.verticalCenter
                name: item.modelData.icon || ""
                size: 20
                color: item.contentColor
                fadeColor: false
                kick: false
                opacity: item.s
                scale: 0.5 + 0.5 * item.s
                visible: item.s > 0.01
            }
            StyledText {
                id: label
                x: modes._pad + modes._slot * item.s
                anchors.verticalCenter: parent.verticalCenter
                role: "labelLarge"
                emphasized: true
                color: item.contentColor
                fadeColor: false
                text: item.modelData.text
                onImplicitWidthChanged: modes._setLabel(item.index, implicitWidth)
                Component.onCompleted: modes._setLabel(item.index, implicitWidth)
            }
        }
    }
    function _setLabel(i, w) {
        const l = _labels.slice();
        l[i] = w;
        _labels = l;
    }
}
