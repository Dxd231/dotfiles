pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Services.SystemTray
import Quickshell.Wayland
import Quickshell.Hyprland
import qs
import qs.Components
import qs.Services

// M3 Expressive Android 16 grouped tray menu (androidx DropdownMenuGroup + MenuDefaults):
// DBusMenu separators split into distinct elevated MenuGroup surfaces (2 px gap, no outer card),
// dynamic width (224..320 px), error-tinted Exit/Quit actions, disabled items kept muted,
// and in-place spring-sliding drill-down submenus with a Back header (unlimited depth, never clips right edge).
PanelWindow {
    id: root

    property SystemTrayItem forItem: null
    property Item anchorItem: null
    property bool isOpen: false

    // Navigation stack for unlimited in-place submenu drill-down: [{ handle, title }]
    property var navStack: []
    property int _slideDir: 0
    readonly property int depth: Math.max(0, navStack.length - 1)
    readonly property var currentMenu: navStack.length > 0 ? navStack[navStack.length - 1].handle : null
    readonly property string currentTitle: navStack.length > 0 ? (navStack[navStack.length - 1].title || "") : ""

    function cleanText(raw) {
        if (!raw)
            return "";
        return String(raw).replace(/&([^&])/g, "$1").replace(/&&/g, "&").trim();
    }

    function isDestructive(entry) {
        if (!entry || !entry.enabled || entry.hasChildren)
            return false;
        const t = cleanText(entry.text).toLowerCase();
        return /^(exit|quit|close|shut\s*down|terminate|log\s*out|sign\s*out)(\b|$)/.test(t);
    }

    function openFor(item, trigger) {
        if (!item || !item.hasMenu)
            return;
        forItem = item;
        anchorItem = trigger;
        _slideDir = 0;
        navStack = [{
            handle: item.menu,
            title: cleanText(item.tooltipTitle || item.title || item.id)
        }];
        slideSv.jump(0);
        slideAlphaSv.jump(1);
        reposition();
        isOpen = true;
    }

    function close() {
        if (!isOpen)
            return;
        isOpen = false;
    }

    function pushSubmenu(entry) {
        if (!entry || !entry.hasChildren)
            return;
        _slideDir = 1;
        UiCues.play("tap");
        navStack = navStack.concat([{
            handle: entry,
            title: cleanText(entry.text)
        }]);
        slideSv.jump(26);
        slideSv.target = 0;
        slideAlphaSv.jump(0.2);
        slideAlphaSv.target = 1;
    }

    function popSubmenu() {
        if (navStack.length <= 1) {
            close();
            return;
        }
        _slideDir = -1;
        UiCues.play("dismiss");
        navStack = navStack.slice(0, -1);
        slideSv.jump(-26);
        slideSv.target = 0;
        slideAlphaSv.jump(0.2);
        slideAlphaSv.target = 1;
    }

    function reposition() {
        if (!anchorItem) {
            anchorOriginX = menuWidth / 2;
            return;
        }
        const p = anchorItem.mapToItem(null, anchorItem.width / 2, 0);
        const sw = screen ? screen.width : 1920;
        const edgePad = 8;
        const winW = menuWidth + _shadowPad * 2;
        const targetLeft = Math.max(edgePad, Math.min(sw - winW - edgePad, Math.round(p.x - winW / 2)));
        margins.left = targetLeft;
        anchorOriginX = Math.max(24, Math.min(menuWidth - 24, p.x - targetLeft - _shadowPad));
    }

    onIsOpenChanged: {
        UiCues.play(isOpen ? "bloom" : "dismiss");
        if (isOpen) {
            reposition();
            keyScope.forceActiveFocus();
        }
    }

    // Close automatically if the tray item disappears while its menu is open
    onForItemChanged: {
        if (!forItem && isOpen)
            isOpen = false;
    }

    QsMenuOpener {
        id: opener
        menu: root.currentMenu
    }

    // Partition DBusMenu children into non-empty MenuGroup arrays on separators
    readonly property var groups: {
        const list = opener.children ? opener.children.values : [];
        const out = [];
        let cur = [];
        for (let i = 0; i < list.length; i++) {
            const e = list[i];
            if (!e)
                continue;
            if (e.isSeparator) {
                if (cur.length > 0) {
                    out.push(cur);
                    cur = [];
                }
            } else {
                cur.push(e);
            }
        }
        if (cur.length > 0)
            out.push(cur);
        return out;
    }

    // FontMetrics, not TextMetrics: measuring by method call keeps menuWidth from
    // writing a property it reads (that was a binding loop)
    FontMetrics {
        id: labelMeasure
        font.family: Typography.family
        font.pixelSize: Typography.size("labelLarge")
        font.weight: Typography.weight("labelLarge")
    }

    // Synchronous width estimate so the first bloom frame doesn't jump
    readonly property real menuWidth: {
        let widest = 0;
        if (depth > 0 && currentTitle !== "") {
            widest = Math.max(widest, labelMeasure.advanceWidth(currentTitle) + 32 + 40);
        }
        for (let g = 0; g < groups.length; g++) {
            const grp = groups[g];
            for (let i = 0; i < grp.length; i++) {
                const e = grp[i];
                const checked = e.buttonType !== QsMenuButtonType.None && e.checkState === Qt.Checked;
                const lead = (checked || (e.icon && e.icon !== "")) ? 32 : 0;
                const trail = e.hasChildren ? 32 : 0;
                // 32 px MenuItem padding + 8 px group inset + 12 px breathing room
                widest = Math.max(widest, labelMeasure.advanceWidth(cleanText(e.text)) + lead + trail + 52);
            }
        }
        return Math.max(224, Math.min(320, Math.ceil(widest)));
    }
    onMenuWidthChanged: if (isOpen) reposition()

    readonly property int _shadowPad: 18
    readonly property int _topGap: 6
    property real anchorOriginX: menuWidth / 2

    // Keep layer surface height headroom stable while visible so Wayland never resizes mid-spring
    readonly property real _contentH: Math.max(48, groupsCol.implicitHeight)
    property real _windowH: _contentH + _shadowPad * 2 + _topGap + 64
    on_ContentHChanged: {
        const needed = _contentH + _shadowPad * 2 + _topGap + 24;
        if (needed > _windowH)
            _windowH = needed + 64;
    }
    onVisibleChanged: {
        if (!visible) {
            _windowH = _contentH + _shadowPad * 2 + _topGap + 64;
            navStack = [];
            forItem = null;
        }
    }

    WlrLayershell.namespace: "quickshell:tray_menu"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: isOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    exclusiveZone: 0
    color: "transparent"
    visible: isOpen || _alpha > 0.01 || openSv.moving || alphaSv.moving
    anchors.top: true
    anchors.left: true
    margins.top: 0
    implicitWidth: menuWidth + _shadowPad * 2
    implicitHeight: _windowH
    mask: Region { item: hitArea }

    HyprlandFocusGrab {
        windows: [root]
        active: root.visible && root.isOpen
        onCleared: root.close()
    }

    // 100 Hz bloom springs (androidx FastSpatial / FastEffects)
    SpringValue {
        id: openSv
        target: root.isOpen ? 1 : 0
        stiffness: root.isOpen ? 560 : 950
        ratio: root.isOpen ? 0.72 : 1.0
        epsilon: 0.002
    }
    SpringValue {
        id: alphaSv
        target: root.isOpen ? 1 : 0
        stiffness: root.isOpen ? 2200 : 3200
        ratio: 1.0
        epsilon: 0.005
    }
    // 100 Hz submenu drill-down slide
    SpringValue {
        id: slideSv
        target: 0
        stiffness: 650
        ratio: 0.78
        epsilon: 0.25
    }
    SpringValue {
        id: slideAlphaSv
        target: 1
        stiffness: 2200
        ratio: 1.0
        epsilon: 0.01
    }

    readonly property real _alpha: Math.max(0, Math.min(1, alphaSv.value))
    readonly property real _scaleX: 0.86 + 0.14 * openSv.value
    readonly property real _scaleY: 0.80 + 0.20 * openSv.value
    readonly property real _dropY: (1 - openSv.value) * -12

    // Hit area tracks the live menu column bounds (unscaled) so clicks register on frame 1
    Item {
        id: hitArea
        x: root._shadowPad
        y: root._shadowPad + root._topGap
        width: root.menuWidth
        height: root._contentH
    }

    Item {
        id: keyScope
        anchors.fill: parent
        focus: root.isOpen
        Keys.onEscapePressed: root.popSubmenu()
        Keys.onPressed: ev => {
            if ((ev.key === Qt.Key_Backspace || ev.key === Qt.Key_Left) && root.depth > 0) {
                root.popSubmenu();
                ev.accepted = true;
            }
        }

        // Animated menu bloom container
        Item {
            id: menuStage
            x: root._shadowPad
            y: root._shadowPad + root._topGap + root._dropY
            width: root.menuWidth
            height: groupsCol.implicitHeight
            opacity: root._alpha * Math.max(0, Math.min(1, slideAlphaSv.value))

            transform: [
                Scale {
                    origin.x: root.anchorOriginX
                    origin.y: 0
                    xScale: root._scaleX
                    yScale: root._scaleY
                },
                Translate {
                    x: slideSv.value
                }
            ]

            // Pure M3E MenuGroup stack (2 px group gap, no outer card)
            Column {
                id: groupsCol
                width: root.menuWidth
                spacing: 2

                // Back header group when inside a submenu
                MenuGroup {
                    id: backGroup
                    visible: root.depth > 0
                    width: groupsCol.width
                    position: root.groups.length > 0 ? "first" : "only"
                    containerColor: Colors.surface_container_high

                    MenuItem {
                        x: 4
                        width: backGroup.width - 8
                        grouped: true
                        position: root.groups.length > 0 ? "first" : "only"
                        icon: "arrow_back"
                        iconColor: Colors.primary
                        text: root.currentTitle
                        elide: Text.ElideRight
                        onClicked: root.popSubmenu()
                    }
                }

                // Separator-split DBusMenu groups
                Repeater {
                    model: root.groups
                    delegate: MenuGroup {
                        id: grpCard
                        required property var modelData
                        required property int index

                        readonly property int absIdx: index + (root.depth > 0 ? 1 : 0)
                        readonly property int totalGroups: root.groups.length + (root.depth > 0 ? 1 : 0)
                        readonly property string grpPos: totalGroups === 1 ? "only"
                            : absIdx === 0 ? "first"
                            : absIdx === totalGroups - 1 ? "last"
                            : "middle"

                        width: groupsCol.width
                        position: grpPos

                        Appear {
                            shown: root.isOpen
                            delay: grpCard.absIdx * 20
                            lift: 6
                            from: 0.96
                            frameSpring: true
                        }

                        Repeater {
                            model: grpCard.modelData
                            delegate: MenuItem {
                                id: rowItem
                                required property QsMenuEntry modelData
                                required property int index

                                readonly property int count: grpCard.modelData.length
                                readonly property bool checkedEntry: modelData
                                    && modelData.buttonType !== QsMenuButtonType.None
                                    && modelData.checkState === Qt.Checked

                                x: 4
                                width: grpCard.width - 8
                                grouped: true
                                // Keep corners strictly concentric (one step down from MenuGroup)
                                position: count === 1
                                    ? grpCard.grpPos
                                    : (index === 0 ? "first" : index === count - 1 ? "last" : "middle")
                                text: root.cleanText(modelData ? modelData.text : "")
                                elide: Text.ElideRight
                                iconSource: modelData && modelData.icon ? modelData.icon : ""
                                selected: checkedEntry
                                submenu: modelData ? modelData.hasChildren : false
                                tone: root.isDestructive(modelData) ? "error" : "normal"
                                enabled: modelData ? modelData.enabled : false
                                opacity: rowItem.enabled ? 1 : Motion.disabledContent

                                onClicked: {
                                    if (!modelData || !modelData.enabled)
                                        return;
                                    if (modelData.hasChildren) {
                                        root.pushSubmenu(modelData);
                                    } else {
                                        UiCues.play("tap");
                                        modelData.triggered();
                                        root.close();
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
