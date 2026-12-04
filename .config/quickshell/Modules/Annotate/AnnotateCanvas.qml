pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import qs
import qs.Components
import qs.Services
import "../../Services/AnnotateGeom.js" as Geom
import "AnnotatePalette.js" as Pal

// Document-space rendering and interactive editing surface for Screen Annotate.
// Supports all 10 item kinds, live drawing, select/move/resize + contextual pill,
// in-place text editor, interactive crop overlay, eraser fade, and live fade-out ramp.
Item {
    id: canvas

    property real docW: Math.max(1, Annotate.w)
    property real docH: Math.max(1, Annotate.h)
    property real fitScale: 1
    property Item baseImage: null
    property bool textChip: true
    property bool interactive: true

    readonly property bool isLive: Annotate.mode === "live"
    readonly property bool isMarkup: Annotate.mode === "markup"
    readonly property string activeColor: Pal.resolveColor(Annotate.color, Colors.primary)
    readonly property bool textEditing: _editBox !== null

    // Live in-progress draft while dragging
    property var draft: null
    property real _lastEraseX: 0
    property real _lastEraseY: 0
    property bool _rightErasing: false

    // Select/move drag state
    property bool _movingSel: false
    property real _dragLastX: 0
    property real _dragLastY: 0

    // Crop draft state
    property var _cropDraft: null

    // In-place text edit state: { id: "" (new) | existingId, x, y, t, c, bg, size }
    property var _editBox: null

    // Smooth live fade clock (CPU-gated: runs ONLY in live mode when fadeSecs > 0 and items exist)
    property double nowMs: Date.now()
    Timer {
        interval: 50
        repeat: true
        running: canvas.isLive && Annotate.fadeSecs > 0 && Annotate.items.length > 0
        onTriggered: canvas.nowMs = Date.now()
    }

    function toDocX(vx) { return Math.max(0, Math.min(docW, vx / Math.max(0.01, fitScale))); }
    function toDocY(vy) { return Math.max(0, Math.min(docH, vy / Math.max(0.01, fitScale))); }

    function cancelDraft() {
        if (_rightErasing || Annotate.tool === "eraser")
            Annotate.finishErase();
        if (_movingSel) {
            Annotate.settle();
            _movingSel = false;
        }
        draft = null;
        _cropDraft = null;
        _rightErasing = false;
    }

    function startNewText(dx, dy) {
        commitText();
        const col = activeColor;
        const useBg = textChip;
        _editBox = {
            id: "",
            x: dx,
            y: dy,
            t: "",
            c: useBg ? Pal.contrastOn(Qt.color(col)) : col,
            bg: useBg ? col : "",
            size: Math.round(18 + Annotate.width * 1.2)
        };
        textInput.text = "";
        textInput.forceActiveFocus();
    }

    function startEditText(it) {
        commitText();
        _editBox = {
            id: it.id,
            x: it.x,
            y: it.y,
            t: it.t || "",
            c: it.c || activeColor,
            bg: it.bg || "",
            size: it.size || 24
        };
        textInput.text = it.t || "";
        textInput.cursorPosition = textInput.text.length;
        textInput.forceActiveFocus();
    }

    function commitText() {
        if (!_editBox)
            return;
        const eb = _editBox;
        const val = textInput.text.trim();
        _editBox = null;
        if (val.length === 0) {
            if (eb.id !== "")
                Annotate.remove(eb.id);
            return;
        }
        if (eb.id !== "") {
            Annotate.update(eb.id, { t: val });
        } else {
            const payload = { kind: "text", x: eb.x, y: eb.y, t: val, size: eb.size, c: eb.c };
            if (eb.bg !== "")
                payload.bg = eb.bg;
            Annotate.add(payload);
        }
    }

    function cancelText() {
        _editBox = null;
    }

    // Selected item bounds in document px (re-evaluates on Annotate.rev)
    readonly property var selBounds: {
        void Annotate.rev;
        return Annotate.selected !== "" ? Annotate.bounds(Annotate.selected) : null;
    }
    readonly property var selItem: {
        void Annotate.rev;
        return Annotate.selectedItem;
    }

    // ---- Rendered items layer (z-ordered) ----
    Item {
        id: itemsLayer
        anchors.fill: parent
        clip: !canvas.isLive

        Repeater {
            model: Annotate.items

            delegate: Item {
                id: itemHost
                required property var modelData
                required property int index

                readonly property var it: modelData
                readonly property string kind: it.kind || ""
                readonly property bool isDying: !!(Annotate.dying && Annotate.dying[it.id])
                readonly property bool isEditingThis: canvas._editBox !== null && canvas._editBox.id === it.id
                readonly property real s: canvas.fitScale
                readonly property color strokeCol: it.c ? Qt.color(it.c) : Colors.primary
                readonly property real sw: (it.w !== undefined ? it.w : 4) * s

                // Live fade-out opacity ramp in the final 1.2s before expiry
                readonly property real fadeAlpha: {
                    if (!canvas.isLive || Annotate.fadeSecs <= 0 || it.pin || it.id === Annotate.selected)
                        return 1.0;
                    const rem = (it.at + Annotate.fadeSecs * 1000) - canvas.nowMs;
                    if (rem >= 1200)
                        return 1.0;
                    return Math.max(0, Math.min(1, rem / 1200));
                }

                anchors.fill: parent
                visible: !isEditingThis
                opacity: (isDying ? 0.22 : 1.0) * fadeAlpha

                // ---- pen & highlight ----
                Loader {
                    active: itemHost.kind === "pen" || itemHost.kind === "highlight"
                    anchors.fill: parent
                    sourceComponent: Item {
                        anchors.fill: parent
                        readonly property bool isHi: itemHost.kind === "highlight"
                        opacity: isHi ? 0.4 : 1.0
                        layer.enabled: isHi
                        layer.smooth: true

                        Shape {
                            anchors.fill: parent
                            preferredRendererType: Shape.CurveRenderer
                            ShapePath {
                                strokeColor: itemHost.strokeCol
                                fillColor: "transparent"
                                strokeWidth: Math.max(1, itemHost.sw)
                                capStyle: itemHost.kind === "highlight" ? ShapePath.FlatCap : ShapePath.RoundCap
                                joinStyle: ShapePath.RoundJoin
                                PathPolyline {
                                    path: Pal.toPoints(itemHost.it.p, itemHost.s)
                                }
                            }
                        }
                    }
                }

                // ---- line & arrow ----
                Loader {
                    active: itemHost.kind === "line" || itemHost.kind === "arrow"
                    anchors.fill: parent
                    sourceComponent: Shape {
                        id: lineShape
                        anchors.fill: parent
                        preferredRendererType: Shape.CurveRenderer
                        readonly property real ax: itemHost.it.a[0] * itemHost.s
                        readonly property real ay: itemHost.it.a[1] * itemHost.s
                        readonly property real bx: itemHost.it.b[0] * itemHost.s
                        readonly property real by: itemHost.it.b[1] * itemHost.s
                        readonly property bool isArrow: itemHost.kind === "arrow"
                        readonly property var ag: isArrow ? Pal.arrowGeometry(ax, ay, bx, by, itemHost.sw) : null

                        ShapePath {
                            strokeColor: itemHost.strokeCol
                            fillColor: "transparent"
                            strokeWidth: Math.max(1, itemHost.sw)
                            capStyle: ShapePath.RoundCap
                            joinStyle: ShapePath.RoundJoin
                            startX: lineShape.ax
                            startY: lineShape.ay
                            PathLine {
                                x: lineShape.isArrow && lineShape.ag ? lineShape.ag.shaftEndX : lineShape.bx
                                y: lineShape.isArrow && lineShape.ag ? lineShape.ag.shaftEndY : lineShape.by
                            }
                        }
                        ShapePath {
                            strokeColor: lineShape.isArrow && lineShape.ag && lineShape.ag.hasHead ? itemHost.strokeCol : "transparent"
                            fillColor: lineShape.isArrow && lineShape.ag && lineShape.ag.hasHead ? itemHost.strokeCol : "transparent"
                            strokeWidth: Math.max(1, itemHost.sw * 0.5)
                            joinStyle: ShapePath.RoundJoin
                            fillRule: ShapePath.WindingFill
                            startX: lineShape.bx
                            startY: lineShape.by
                            PathLine { x: lineShape.ag ? lineShape.ag.p1x : lineShape.bx; y: lineShape.ag ? lineShape.ag.p1y : lineShape.by }
                            PathLine { x: lineShape.ag ? lineShape.ag.p2x : lineShape.bx; y: lineShape.ag ? lineShape.ag.p2y : lineShape.by }
                            PathLine { x: lineShape.bx; y: lineShape.by }
                        }
                    }
                }

                // ---- rect ----
                Loader {
                    active: itemHost.kind === "rect"
                    anchors.fill: parent
                    sourceComponent: Item {
                        anchors.fill: parent
                        readonly property var nr: Geom.norm(itemHost.it.r)
                        Rectangle {
                            x: parent.nr[0] * itemHost.s
                            y: parent.nr[1] * itemHost.s
                            width: Math.max(1, parent.nr[2] * itemHost.s)
                            height: Math.max(1, parent.nr[3] * itemHost.s)
                            radius: (itemHost.it.rad || 0) * itemHost.s
                            color: itemHost.it.fill ? Qt.color(itemHost.it.fill) : "transparent"
                            border.width: itemHost.sw > 0 ? Math.max(1, itemHost.sw) : 0
                            border.color: itemHost.sw > 0 ? itemHost.strokeCol : "transparent"
                        }
                    }
                }

                // ---- ellipse ----
                Loader {
                    active: itemHost.kind === "ellipse"
                    anchors.fill: parent
                    sourceComponent: Shape {
                        id: ellipseShape
                        anchors.fill: parent
                        preferredRendererType: Shape.CurveRenderer
                        readonly property var nr: Geom.norm(itemHost.it.r)
                        readonly property real rx: nr[0] * itemHost.s
                        readonly property real ry: nr[1] * itemHost.s
                        readonly property real rw: Math.max(1, nr[2] * itemHost.s)
                        readonly property real rh: Math.max(1, nr[3] * itemHost.s)

                        ShapePath {
                            strokeColor: itemHost.sw > 0 ? itemHost.strokeCol : "transparent"
                            strokeWidth: itemHost.sw > 0 ? Math.max(1, itemHost.sw) : 0
                            fillColor: itemHost.it.fill ? Qt.color(itemHost.it.fill) : "transparent"
                            joinStyle: ShapePath.RoundJoin
                            PathAngleArc {
                                centerX: ellipseShape.rx + ellipseShape.rw / 2
                                centerY: ellipseShape.ry + ellipseShape.rh / 2
                                radiusX: ellipseShape.rw / 2
                                radiusY: ellipseShape.rh / 2
                                startAngle: 0
                                sweepAngle: 360
                            }
                        }
                    }
                }

                // ---- blur & pixelate ----
                Loader {
                    active: itemHost.kind === "blur" || itemHost.kind === "pixelate"
                    anchors.fill: parent
                    sourceComponent: Item {
                        anchors.fill: parent
                        readonly property var nr: Geom.norm(itemHost.it.r)
                        readonly property bool isBlur: itemHost.kind === "blur"
                        readonly property real px: nr[0] * itemHost.s
                        readonly property real py: nr[1] * itemHost.s
                        readonly property real pw: Math.max(2, nr[2] * itemHost.s)
                        readonly property real ph: Math.max(2, nr[3] * itemHost.s)

                        Item {
                            x: parent.px
                            y: parent.py
                            width: parent.pw
                            height: parent.ph
                            clip: true

                            ShaderEffectSource {
                                id: blurSrc
                                visible: false
                                sourceItem: canvas.baseImage
                                sourceRect: Qt.rect(parent.x, parent.y, parent.width, parent.height)
                                live: true
                                hideSource: false
                            }
                            MultiEffect {
                                anchors.fill: parent
                                visible: parent.parent.isBlur && canvas.baseImage !== null
                                source: blurSrc
                                blurEnabled: true
                                blur: 1.0
                                blurMax: Math.max(16, Math.round((itemHost.it.k || 12) * 2.5 * itemHost.s))
                                autoPaddingEnabled: false
                            }

                            ShaderEffectSource {
                                anchors.fill: parent
                                visible: !parent.parent.isBlur && canvas.baseImage !== null
                                sourceItem: canvas.baseImage
                                sourceRect: Qt.rect(parent.x, parent.y, parent.width, parent.height)
                                readonly property real block: Math.max(4, (itemHost.it.k || 14) * itemHost.s)
                                textureSize: Qt.size(Math.max(1, Math.round(parent.width / block)), Math.max(1, Math.round(parent.height / block)))
                                smooth: false
                                live: true
                            }

                            Rectangle {
                                anchors.fill: parent
                                visible: canvas.baseImage === null
                                radius: Motion.shapeSmall
                                color: Qt.alpha(Colors.surface_container_highest, 0.72)
                                Icon {
                                    anchors.centerIn: parent
                                    name: parent.parent.parent.isBlur ? "blur_on" : "grid_on"
                                    size: Math.min(28, Math.max(16, Math.min(parent.width, parent.height) * 0.4))
                                    color: Colors.on_surface_variant
                                }
                            }
                        }
                    }
                }

                // ---- step badge ----
                Loader {
                    active: itemHost.kind === "step"
                    anchors.fill: parent
                    sourceComponent: Item {
                        anchors.fill: parent
                        Rectangle {
                            readonly property real d: (itemHost.it.size || 32) * itemHost.s
                            x: itemHost.it.x * itemHost.s - d / 2
                            y: itemHost.it.y * itemHost.s - d / 2
                            width: d
                            height: d
                            radius: d / 2
                            color: itemHost.strokeCol

                            Text {
                                anchors.centerIn: parent
                                text: String(itemHost.it.n !== undefined ? itemHost.it.n : "")
                                font.family: Typography.family
                                font.pixelSize: Math.max(10, Math.round(parent.d * 0.55))
                                font.weight: Font.Bold
                                color: itemHost.it.tc ? Qt.color(itemHost.it.tc) : Pal.contrastOn(itemHost.strokeCol)
                                renderType: Text.QtRendering
                            }
                        }
                    }
                }

                // ---- text ----
                Loader {
                    active: itemHost.kind === "text"
                    anchors.fill: parent
                    sourceComponent: Item {
                        anchors.fill: parent
                        Rectangle {
                            id: textBox
                            readonly property bool hasBg: !!itemHost.it.bg
                            readonly property real padX: hasBg ? 16 * itemHost.s : 0
                            readonly property real padY: hasBg ? 8 * itemHost.s : 0

                            x: itemHost.it.x * itemHost.s
                            y: itemHost.it.y * itemHost.s
                            width: txt.implicitWidth + padX * 2
                            height: txt.implicitHeight + padY * 2
                            radius: hasBg ? (itemHost.it.rad !== undefined ? itemHost.it.rad * itemHost.s : height / 2) : 0
                            color: hasBg ? Qt.color(itemHost.it.bg) : "transparent"

                            function reportSize() {
                                if (itemHost.s > 0 && width > 0 && height > 0)
                                    Annotate.measured(itemHost.it.id, width / itemHost.s, height / itemHost.s);
                            }
                            onWidthChanged: reportSize()
                            onHeightChanged: reportSize()
                            Component.onCompleted: reportSize()

                            Text {
                                id: txt
                                x: textBox.padX
                                y: textBox.padY
                                width: itemHost.it.width ? itemHost.it.width * itemHost.s : undefined
                                wrapMode: itemHost.it.width ? Text.Wrap : Text.NoWrap
                                text: itemHost.it.t || ""
                                font.family: Typography.family
                                font.pixelSize: Math.max(10, Math.round((itemHost.it.size || 24) * itemHost.s))
                                font.weight: itemHost.it.weight || Font.Medium
                                color: itemHost.strokeCol
                                renderType: Text.QtRendering
                            }
                        }
                    }
                }
            }
        }
    }

    // ---- Live draft preview while dragging ----
    Item {
        id: draftLayer
        anchors.fill: parent
        visible: canvas.draft !== null
        clip: !canvas.isLive

        Item {
            anchors.fill: parent
            visible: canvas.draft && (canvas.draft.kind === "pen" || canvas.draft.kind === "highlight")
            opacity: canvas.draft && canvas.draft.kind === "highlight" ? 0.4 : 1.0
            layer.enabled: canvas.draft !== null && canvas.draft.kind === "highlight"
            layer.smooth: true

            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: canvas.draft && canvas.draft.c ? Qt.color(canvas.draft.c) : Colors.primary
                    fillColor: "transparent"
                    strokeWidth: Math.max(1, ((canvas.draft && canvas.draft.w) || 4) * canvas.fitScale)
                    capStyle: canvas.draft && canvas.draft.kind === "highlight" ? ShapePath.FlatCap : ShapePath.RoundCap
                    joinStyle: ShapePath.RoundJoin
                    PathPolyline {
                        path: canvas.draft && canvas.draft.p ? Pal.toPoints(canvas.draft.p, canvas.fitScale) : []
                    }
                }
            }
        }

        Shape {
            id: draftLineShape
            anchors.fill: parent
            visible: canvas.draft !== null && (canvas.draft.kind === "line" || canvas.draft.kind === "arrow")
            preferredRendererType: Shape.CurveRenderer
            readonly property real ax: canvas.draft && canvas.draft.a ? canvas.draft.a[0] * canvas.fitScale : 0
            readonly property real ay: canvas.draft && canvas.draft.a ? canvas.draft.a[1] * canvas.fitScale : 0
            readonly property real bx: canvas.draft && canvas.draft.b ? canvas.draft.b[0] * canvas.fitScale : 0
            readonly property real by: canvas.draft && canvas.draft.b ? canvas.draft.b[1] * canvas.fitScale : 0
            readonly property real sw: Math.max(1, ((canvas.draft && canvas.draft.w) || 4) * canvas.fitScale)
            readonly property bool isArrow: canvas.draft !== null && canvas.draft.kind === "arrow"
            readonly property var ag: isArrow ? Pal.arrowGeometry(ax, ay, bx, by, sw) : null
            readonly property color col: canvas.draft && canvas.draft.c ? Qt.color(canvas.draft.c) : Colors.primary

            ShapePath {
                strokeColor: draftLineShape.col
                fillColor: "transparent"
                strokeWidth: draftLineShape.sw
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                startX: draftLineShape.ax
                startY: draftLineShape.ay
                PathLine {
                    x: draftLineShape.isArrow && draftLineShape.ag ? draftLineShape.ag.shaftEndX : draftLineShape.bx
                    y: draftLineShape.isArrow && draftLineShape.ag ? draftLineShape.ag.shaftEndY : draftLineShape.by
                }
            }
            ShapePath {
                strokeColor: draftLineShape.isArrow && draftLineShape.ag && draftLineShape.ag.hasHead ? draftLineShape.col : "transparent"
                fillColor: draftLineShape.isArrow && draftLineShape.ag && draftLineShape.ag.hasHead ? draftLineShape.col : "transparent"
                strokeWidth: Math.max(1, draftLineShape.sw * 0.5)
                joinStyle: ShapePath.RoundJoin
                fillRule: ShapePath.WindingFill
                startX: draftLineShape.bx
                startY: draftLineShape.by
                PathLine { x: draftLineShape.ag ? draftLineShape.ag.p1x : draftLineShape.bx; y: draftLineShape.ag ? draftLineShape.ag.p1y : draftLineShape.by }
                PathLine { x: draftLineShape.ag ? draftLineShape.ag.p2x : draftLineShape.bx; y: draftLineShape.ag ? draftLineShape.ag.p2y : draftLineShape.by }
                PathLine { x: draftLineShape.bx; y: draftLineShape.by }
            }
        }

        Rectangle {
            visible: canvas.draft !== null && (canvas.draft.kind === "rect" || canvas.draft.kind === "blur" || canvas.draft.kind === "pixelate")
            readonly property var nr: canvas.draft && canvas.draft.r ? Geom.norm(canvas.draft.r) : [0, 0, 0, 0]
            readonly property bool isRedact: canvas.draft !== null && (canvas.draft.kind === "blur" || canvas.draft.kind === "pixelate")
            x: nr[0] * canvas.fitScale
            y: nr[1] * canvas.fitScale
            width: Math.max(1, nr[2] * canvas.fitScale)
            height: Math.max(1, nr[3] * canvas.fitScale)
            radius: isRedact ? Motion.shapeSmall : 0
            color: isRedact ? Qt.alpha(Colors.primary_container, 0.42) : "transparent"
            border.width: isRedact ? 2 : Math.max(1, ((canvas.draft && canvas.draft.w) || 4) * canvas.fitScale)
            border.color: isRedact ? Colors.primary : (canvas.draft && canvas.draft.c ? Qt.color(canvas.draft.c) : Colors.primary)
        }

        Shape {
            id: draftEllipseShape
            anchors.fill: parent
            visible: canvas.draft !== null && canvas.draft.kind === "ellipse"
            preferredRendererType: Shape.CurveRenderer
            readonly property var nr: canvas.draft && canvas.draft.r ? Geom.norm(canvas.draft.r) : [0, 0, 0, 0]
            readonly property real rx: nr[0] * canvas.fitScale
            readonly property real ry: nr[1] * canvas.fitScale
            readonly property real rw: Math.max(1, nr[2] * canvas.fitScale)
            readonly property real rh: Math.max(1, nr[3] * canvas.fitScale)

            ShapePath {
                strokeColor: canvas.draft && canvas.draft.c ? Qt.color(canvas.draft.c) : Colors.primary
                strokeWidth: Math.max(1, ((canvas.draft && canvas.draft.w) || 4) * canvas.fitScale)
                fillColor: "transparent"
                joinStyle: ShapePath.RoundJoin
                PathAngleArc {
                    centerX: draftEllipseShape.rx + draftEllipseShape.rw / 2
                    centerY: draftEllipseShape.ry + draftEllipseShape.rh / 2
                    radiusX: draftEllipseShape.rw / 2
                    radiusY: draftEllipseShape.rh / 2
                    startAngle: 0
                    sweepAngle: 360
                }
            }
        }
    }

    // ---- Crop overlay (Markup only: dimmed exterior scrim + corner handles + reset pill) ----
    Item {
        id: cropOverlay
        anchors.fill: parent
        readonly property var activeCrop: canvas._cropDraft || Annotate.crop
        readonly property var nr: activeCrop ? Geom.norm(activeCrop) : null
        readonly property real cx: nr ? nr[0] * canvas.fitScale : 0
        readonly property real cy: nr ? nr[1] * canvas.fitScale : 0
        readonly property real cw: nr ? Math.max(4, nr[2] * canvas.fitScale) : 0
        readonly property real ch: nr ? Math.max(4, nr[3] * canvas.fitScale) : 0
        visible: canvas.isMarkup && nr !== null

        // Four exterior scrim bands (no gradient, pure flat tonal scrim)
        Rectangle { x: 0; y: 0; width: parent.width; height: Math.max(0, cropOverlay.cy); color: Qt.alpha(Colors.scrim, 0.58) }
        Rectangle { x: 0; y: cropOverlay.cy + cropOverlay.ch; width: parent.width; height: Math.max(0, parent.height - cropOverlay.cy - cropOverlay.ch); color: Qt.alpha(Colors.scrim, 0.58) }
        Rectangle { x: 0; y: cropOverlay.cy; width: Math.max(0, cropOverlay.cx); height: cropOverlay.ch; color: Qt.alpha(Colors.scrim, 0.58) }
        Rectangle { x: cropOverlay.cx + cropOverlay.cw; y: cropOverlay.cy; width: Math.max(0, parent.width - cropOverlay.cx - cropOverlay.cw); height: cropOverlay.ch; color: Qt.alpha(Colors.scrim, 0.58) }

        // Crisp crop frame + corner handles
        Rectangle {
            x: cropOverlay.cx
            y: cropOverlay.cy
            width: cropOverlay.cw
            height: cropOverlay.ch
            color: "transparent"
            border.width: 2
            border.color: Colors.primary

            // Subtle rule-of-thirds guides while crop tool is active
            Repeater {
                model: Annotate.tool === "crop" ? 2 : 0
                delegate: Rectangle {
                    required property int index
                    x: parent.width * (index + 1) / 3
                    y: 0; width: 1; height: parent.height
                    color: Qt.alpha(Colors.on_surface, 0.22)
                }
            }
            Repeater {
                model: Annotate.tool === "crop" ? 2 : 0
                delegate: Rectangle {
                    required property int index
                    x: 0; y: parent.height * (index + 1) / 3
                    width: parent.width; height: 1
                    color: Qt.alpha(Colors.on_surface, 0.22)
                }
            }
        }

        // Crop info & clear pill (when crop tool is active and crop is committed)
        Item {
            visible: Annotate.tool === "crop" && Annotate.crop !== null && canvas._cropDraft === null
            width: cropPillRow.implicitWidth + 20
            height: 36
            x: Math.max(8, Math.min(parent.width - width - 8, cropOverlay.cx + (cropOverlay.cw - width) / 2))
            y: cropOverlay.cy + cropOverlay.ch + 10 < parent.height - 44 ? cropOverlay.cy + cropOverlay.ch + 10 : Math.max(8, cropOverlay.cy - 46)

            Elevation { anchors.fill: cropPill; radius: cropPill.radius; level: 2 }
            Rectangle {
                id: cropPill
                anchors.fill: parent
                radius: height / 2
                color: Colors.surface_container_high

                Row {
                    id: cropPillRow
                    anchors.centerIn: parent
                    spacing: 8

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: cropOverlay.nr ? (Math.round(cropOverlay.nr[2] * Annotate.scale) + " × " + Math.round(cropOverlay.nr[3] * Annotate.scale)) : ""
                        font.family: Typography.family
                        font.pixelSize: Typography.labelMedium
                        font.weight: Font.Medium
                        color: Colors.on_surface
                        renderType: Text.QtRendering
                    }

                    IconButton {
                        icon: "close"
                        size: "xs"
                        onClicked: Annotate.setCrop(null)
                        Tooltip { text: "Clear crop" }
                    }
                }
            }
        }
    }

    // ---- Main canvas pointer interaction ----
    MouseArea {
        id: pointer
        anchors.fill: parent
        enabled: canvas.interactive
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: {
            const t = Annotate.tool;
            if (t === "select")
                return canvas._movingSel ? Qt.ClosedHandCursor : Qt.ArrowCursor;
            if (t === "text")
                return Qt.IBeamCursor;
            return Qt.CrossCursor;
        }

        onDoubleClicked: mouse => {
            if (mouse.button !== Qt.LeftButton)
                return;
            const dx = canvas.toDocX(mouse.x);
            const dy = canvas.toDocY(mouse.y);
            const hit = Annotate.hitTest(dx, dy, 8 / Math.max(0.25, canvas.fitScale));
            if (hit !== "") {
                const it = Annotate.items.find(x => x.id === hit);
                if (it && it.kind === "text") {
                    Annotate.select("");
                    canvas.startEditText(it);
                }
            }
        }

        onPressed: mouse => {
            if (canvas.textEditing) {
                canvas.commitText();
                return;
            }
            const dx = canvas.toDocX(mouse.x);
            const dy = canvas.toDocY(mouse.y);

            if (mouse.button === Qt.RightButton) {
                canvas._rightErasing = true;
                canvas._lastEraseX = dx;
                canvas._lastEraseY = dy;
                Annotate.eraseAt(dx, dy);
                return;
            }

            const t = Annotate.tool;
            const c = canvas.activeColor;
            const w = Annotate.width;

            if (t === "eraser") {
                canvas._lastEraseX = dx;
                canvas._lastEraseY = dy;
                Annotate.eraseAt(dx, dy);
            } else if (t === "step") {
                Annotate.add({ kind: "step", x: dx, y: dy, c: c, size: 32 });
            } else if (t === "text") {
                canvas.startNewText(dx, dy);
            } else if (t === "crop" && canvas.isMarkup) {
                canvas._cropDraft = [dx, dy, 0, 0];
            } else if (t === "pen" || t === "highlight") {
                const sw = t === "highlight" ? Math.max(16, w * 4) : w;
                canvas.draft = { kind: t, p: [dx, dy], w: sw, c: c };
            } else if (t === "line" || t === "arrow") {
                canvas.draft = { kind: t, a: [dx, dy], b: [dx, dy], w: w, c: c };
            } else if (t === "rect" || t === "ellipse") {
                canvas.draft = { kind: t, r: [dx, dy, 0, 0], w: w, c: c };
            } else if (t === "blur" || t === "pixelate") {
                canvas.draft = { kind: t, r: [dx, dy, 0, 0] };
            } else if (t === "select") {
                const hit = Annotate.hitTest(dx, dy, 8 / Math.max(0.25, canvas.fitScale));
                Annotate.select(hit);
                if (hit !== "") {
                    canvas._movingSel = true;
                    canvas._dragLastX = dx;
                    canvas._dragLastY = dy;
                }
            }
        }

        onPositionChanged: mouse => {
            const dx = canvas.toDocX(mouse.x);
            const dy = canvas.toDocY(mouse.y);

            if (canvas._rightErasing || (pressed && Annotate.tool === "eraser")) {
                Annotate.eraseAlong(canvas._lastEraseX, canvas._lastEraseY, dx, dy);
                canvas._lastEraseX = dx;
                canvas._lastEraseY = dy;
                return;
            }

            if (canvas._movingSel && Annotate.selected !== "") {
                const ddx = dx - canvas._dragLastX;
                const ddy = dy - canvas._dragLastY;
                if (Math.abs(ddx) > 0.1 || Math.abs(ddy) > 0.1) {
                    Annotate.move(Annotate.selected, ddx, ddy, true);
                    canvas._dragLastX = dx;
                    canvas._dragLastY = dy;
                }
                return;
            }

            if (canvas._cropDraft) {
                canvas._cropDraft = [canvas._cropDraft[0], canvas._cropDraft[1], dx - canvas._cropDraft[0], dy - canvas._cropDraft[1]];
                return;
            }

            if (!canvas.draft)
                return;

            const k = canvas.draft.kind;
            if (k === "pen" || k === "highlight") {
                const p = canvas.draft.p;
                const lx = p[p.length - 2], ly = p[p.length - 1];
                if (Math.hypot(dx - lx, dy - ly) >= 1.5) {
                    const nextP = p.concat([dx, dy]);
                    canvas.draft = Object.assign({}, canvas.draft, { p: nextP });
                }
            } else if (k === "line" || k === "arrow") {
                let tx = dx, ty = dy;
                if (mouse.modifiers & Qt.ShiftModifier) {
                    const ax = canvas.draft.a[0], ay = canvas.draft.a[1];
                    const ang = Math.atan2(ty - ay, tx - ax);
                    const snap = Math.round(ang / (Math.PI / 4)) * (Math.PI / 4);
                    const len = Math.hypot(tx - ax, ty - ay);
                    tx = ax + Math.cos(snap) * len;
                    ty = ay + Math.sin(snap) * len;
                }
                canvas.draft = Object.assign({}, canvas.draft, { b: [tx, ty] });
            } else if (k === "rect" || k === "ellipse" || k === "blur" || k === "pixelate") {
                let rw = dx - canvas.draft.r[0];
                let rh = dy - canvas.draft.r[1];
                if (mouse.modifiers & Qt.ShiftModifier) {
                    const side = Math.max(Math.abs(rw), Math.abs(rh));
                    rw = (rw < 0 ? -1 : 1) * side;
                    rh = (rh < 0 ? -1 : 1) * side;
                }
                canvas.draft = Object.assign({}, canvas.draft, { r: [canvas.draft.r[0], canvas.draft.r[1], rw, rh] });
            }
        }

        onReleased: mouse => {
            if (canvas._rightErasing || Annotate.tool === "eraser") {
                Annotate.finishErase();
                canvas._rightErasing = false;
                return;
            }
            if (canvas._movingSel) {
                Annotate.settle();
                canvas._movingSel = false;
                return;
            }
            if (canvas._cropDraft) {
                const nr = Geom.norm(canvas._cropDraft);
                canvas._cropDraft = null;
                if (nr[2] >= 12 && nr[3] >= 12)
                    Annotate.setCrop(nr);
                return;
            }
            if (!canvas.draft)
                return;

            const d = canvas.draft;
            canvas.draft = null;

            if (d.kind === "line" || d.kind === "arrow") {
                if (Math.hypot(d.b[0] - d.a[0], d.b[1] - d.a[1]) < 3)
                    return;
            } else if (d.kind === "rect" || d.kind === "ellipse" || d.kind === "blur" || d.kind === "pixelate") {
                const nr = Geom.norm(d.r);
                if (nr[2] < 4 || nr[3] < 4)
                    return;
                d.r = nr;
            }
            Annotate.add(d);
        }

        onCanceled: canvas.cancelDraft()
    }

    // ---- Selection overlay: bounding frame + resize handles + contextual action pill ----
    Item {
        id: selOverlay
        anchors.fill: parent
        visible: canvas.selBounds !== null && !canvas.textEditing
        readonly property var b: canvas.selBounds || [0, 0, 0, 0]
        readonly property real pad: 6
        readonly property real bx: b[0] * canvas.fitScale - pad
        readonly property real by: b[1] * canvas.fitScale - pad
        readonly property real bw: Math.max(16, b[2] * canvas.fitScale + pad * 2)
        readonly property real bh: Math.max(16, b[3] * canvas.fitScale + pad * 2)
        readonly property bool isRectLike: canvas.selItem && (canvas.selItem.kind === "rect" || canvas.selItem.kind === "ellipse" || canvas.selItem.kind === "blur" || canvas.selItem.kind === "pixelate")
        readonly property bool isLineLike: canvas.selItem && (canvas.selItem.kind === "line" || canvas.selItem.kind === "arrow")

        // Subtle tonal bounding frame
        Rectangle {
            x: selOverlay.bx
            y: selOverlay.by
            width: selOverlay.bw
            height: selOverlay.bh
            radius: Motion.shapeSmall
            color: Qt.alpha(Colors.primary, 0.06)
            border.width: 1.5
            border.color: Colors.primary
        }

        // Corner resize handles for rect/ellipse/blur/pixelate
        Repeater {
            model: selOverlay.isRectLike ? [
                { corner: "tl", cx: selOverlay.bx, cy: selOverlay.by },
                { corner: "tr", cx: selOverlay.bx + selOverlay.bw, cy: selOverlay.by },
                { corner: "bl", cx: selOverlay.bx, cy: selOverlay.by + selOverlay.bh },
                { corner: "br", cx: selOverlay.bx + selOverlay.bw, cy: selOverlay.by + selOverlay.bh }
            ] : []

            delegate: Rectangle {
                id: cornerHandle
                required property var modelData
                x: modelData.cx - 6
                y: modelData.cy - 6
                width: 12
                height: 12
                radius: 6
                color: Colors.primary
                border.width: 2
                border.color: Colors.surface

                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -6
                    cursorShape: (cornerHandle.modelData.corner === "tl" || cornerHandle.modelData.corner === "br") ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor
                    property var origR: null
                    onPressed: {
                        if (canvas.selItem && canvas.selItem.r)
                            origR = Geom.norm(canvas.selItem.r);
                    }
                    onPositionChanged: mouse => {
                        if (!origR || !canvas.selItem)
                            return;
                        const pt = mapToItem(canvas, mouse.x, mouse.y);
                        const dx = canvas.toDocX(pt.x);
                        const dy = canvas.toDocY(pt.y);
                        let x0 = origR[0], y0 = origR[1], x1 = origR[0] + origR[2], y1 = origR[1] + origR[3];
                        const c = cornerHandle.modelData.corner;
                        if (c === "tl" || c === "bl") x0 = dx;
                        if (c === "tr" || c === "br") x1 = dx;
                        if (c === "tl" || c === "tr") y0 = dy;
                        if (c === "bl" || c === "br") y1 = dy;
                        Annotate.update(canvas.selItem.id, { r: Geom.norm([x0, y0, x1 - x0, y1 - y0]) }, true);
                    }
                    onReleased: {
                        origR = null;
                        Annotate.settle();
                    }
                }
            }
        }

        // Endpoint handles for line/arrow
        Repeater {
            model: selOverlay.isLineLike ? ["a", "b"] : []
            delegate: Rectangle {
                id: endHandle
                required property string modelData
                readonly property var pt: canvas.selItem ? canvas.selItem[modelData] : [0, 0]
                x: pt[0] * canvas.fitScale - 6
                y: pt[1] * canvas.fitScale - 6
                width: 12
                height: 12
                radius: 6
                color: Colors.primary
                border.width: 2
                border.color: Colors.surface

                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -6
                    cursorShape: Qt.CrossCursor
                    onPositionChanged: mouse => {
                        if (!canvas.selItem)
                            return;
                        const p = mapToItem(canvas, mouse.x, mouse.y);
                        const patch = {};
                        patch[endHandle.modelData] = [canvas.toDocX(p.x), canvas.toDocY(p.y)];
                        Annotate.update(canvas.selItem.id, patch, true);
                    }
                    onReleased: Annotate.settle()
                }
            }
        }

        // Floating contextual action pill above selection (Pin in Live, Raise, Lower, Delete)
        Item {
            id: selMenu
            width: selMenuRow.implicitWidth + 12
            height: 40
            x: Math.max(8, Math.min(parent.width - width - 8, selOverlay.bx + (selOverlay.bw - width) / 2))
            y: selOverlay.by - height - 10 >= 8 ? selOverlay.by - height - 10 : Math.min(parent.height - height - 8, selOverlay.by + selOverlay.bh + 10)

            Elevation { anchors.fill: selPill; radius: selPill.radius; level: 2 }
            Rectangle {
                id: selPill
                anchors.fill: parent
                radius: height / 2
                color: Colors.surface_container_high

                MouseArea { anchors.fill: parent }

                Row {
                    id: selMenuRow
                    anchors.centerIn: parent
                    spacing: 2

                    IconButton {
                        visible: canvas.isLive
                        icon: "keep"
                        size: "xs"
                        checkable: true
                        checked: !!(canvas.selItem && canvas.selItem.pin)
                        style: checked ? "tonal" : "standard"
                        checkedRadius: height / 2
                        onClicked: if (canvas.selItem) Annotate.pin(canvas.selItem.id, !canvas.selItem.pin)
                        Tooltip { text: (canvas.selItem && canvas.selItem.pin) ? "Unpin (allow fade)" : "Pin (prevent fade)" }
                    }

                    IconButton {
                        icon: "flip_to_front"
                        size: "xs"
                        onClicked: if (canvas.selItem) Annotate.raise(canvas.selItem.id, true)
                        Tooltip { text: "Bring to front" }
                    }

                    IconButton {
                        icon: "flip_to_back"
                        size: "xs"
                        onClicked: if (canvas.selItem) Annotate.raise(canvas.selItem.id, false)
                        Tooltip { text: "Send to back" }
                    }

                    IconButton {
                        icon: "delete"
                        size: "xs"
                        onClicked: if (canvas.selItem) Annotate.remove(canvas.selItem.id)
                        Tooltip { text: "Delete"; keys: "Del" }
                    }
                }
            }
        }
    }

    // ---- In-place Text Editor (Enter commits, Shift+Enter newline, Esc cancels/commits) ----
    Rectangle {
        id: textEditorFrame
        visible: canvas.textEditing
        readonly property bool hasBg: canvas._editBox !== null && canvas._editBox.bg !== ""
        readonly property real padX: hasBg ? 16 * canvas.fitScale : 8
        readonly property real padY: hasBg ? 8 * canvas.fitScale : 4

        x: canvas._editBox ? Math.max(4, Math.min(parent.width - width - 4, canvas._editBox.x * canvas.fitScale)) : 0
        y: canvas._editBox ? Math.max(4, Math.min(parent.height - height - 4, canvas._editBox.y * canvas.fitScale)) : 0
        width: Math.max(84, textInput.implicitWidth + padX * 2)
        height: Math.max(36, textInput.implicitHeight + padY * 2)
        radius: hasBg ? height / 2 : Motion.shapeSmall
        color: hasBg ? Qt.color(canvas._editBox.bg) : Qt.alpha(Colors.surface_container_high, 0.85)

        TextEdit {
            id: textInput
            x: textEditorFrame.padX
            y: textEditorFrame.padY
            font.family: Typography.family
            font.pixelSize: canvas._editBox ? Math.max(12, Math.round(canvas._editBox.size * canvas.fitScale)) : 24
            font.weight: Font.Medium
            color: canvas._editBox ? Qt.color(canvas._editBox.c) : Colors.on_surface
            selectionColor: Colors.primary_container
            selectedTextColor: Colors.on_primary_container
            renderType: Text.QtRendering
            selectByMouse: true

            Keys.onPressed: event => {
                if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !(event.modifiers & Qt.ShiftModifier)) {
                    canvas.commitText();
                    event.accepted = true;
                } else if (event.key === Qt.Key_Escape) {
                    canvas.cancelText();
                    event.accepted = true;
                }
            }
        }
    }
}
