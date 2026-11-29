pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Components
import qs.Services

// The task panel's handle, always built: the bar chip, IPC and the Undo toast use it. The panel itself
// (TaskPopupView) is built on first open and freed 2 min after it closes (Components/LazyPanel.qml).
Scope {
    id: root

    property Item anchorItem: null
    // the snackbar that offers Undo (shell.qml)
    property var copyToast: null
    property alias isOpen: panel.isOpen
    // builds the panel ahead of a likely open (the bar chip calls it on hover)
    function prewarm() { panel.prewarm(); }

    function toggle() { panel.toggle(); }
    function show() { panel.show(); }
    function hide() { panel.hide(); }
    function compose() {
        panel.run(v => {
            v.show();
            v.openNew();
        });
    }
    // open on the next task still to do today (middle-click on the bar chip)
    function openPending() { panel.run(v => v.openPending()); }

    LazyPanel {
        id: panel
        TaskPopupView {
            anchorItem: root.anchorItem
            onIsOpenChanged: panel.isOpen = isOpen
        }
    }

    Connections {
        target: Tasks
        function onUndoable(message) {
            if (root.copyToast)
                root.copyToast.showToast(message, "Undo", () => Tasks.undo());
        }
    }

    // ---- IPC (also how the panel is driven from scripts) ----
    IpcHandler {
        target: "tasks"
        function toggle(): void { root.toggle(); }
        function open(): void { root.show(); }
        function close(): void { root.hide(); }
        function add(name: string, time: string): string {
            return Tasks.addTask(name, [0, 1, 2, 3, 4, 5, 6], time ? [time] : [], false, 1);
        }
        function done(name: string): void {
            const t = Tasks.byName(name);
            if (t)
                Tasks.setDone(t.id, Tasks.todayKey, true);
        }
        function mark(name: string, date: string): void {
            const t = Tasks.byName(name);
            if (t)
                Tasks.tick(t.id, date, false);
        }
        function count(name: string, target: int): void {
            const t = Tasks.byName(name);
            if (t)
                Tasks.updateTask(t.id, { target: Math.max(1, target) });
        }
        function skip(name: string, date: string): void {
            const t = Tasks.byName(name);
            if (t)
                Tasks.setSkip(t.id, date, !Tasks.isSkipped(t, date));
        }
        function note(name: string, date: string, text: string): void {
            const t = Tasks.byName(name);
            if (t)
                Tasks.setNote(t.id, date, text);
        }
        function archive(name: string): void {
            const t = Tasks.byName(name);
            if (t)
                Tasks.archive(t.id, !t.archived);
        }
        function move(name: string, delta: int): void {
            const t = Tasks.byName(name);
            if (t)
                Tasks.move(t.id, delta);
        }
        function link(name: string): void {
            const t = Tasks.byName(name);
            Pomodoro.setTask(t && t.pomodoro ? t.id : "");
        }
        // show or hide the tips card
        function help(): void {
            panel.run(v => {
                v.show();
                v.toggleHelp();
            });
        }
        function undo(): void { Tasks.undo(); }
        function recap(): void { Tasks.sendRecap(); }
        function remove(name: string): void {
            const t = Tasks.byName(name);
            if (t)
                Tasks.removeTask(t.id);
        }
        function fire(name: string): void {
            const t = Tasks.byName(name);
            if (t)
                Tasks.fire(t.id, "remind");
        }
        // open the panel on the new-task form / on a task's edit form
        function compose(): void {
            panel.run(v => {
                v.show();
                v.openNew();
            });
        }
        function edit(name: string): void {
            const t = Tasks.byName(name);
            if (!t)
                return;
            panel.run(v => {
                v.selectedId = t.id;
                v.show();
                v.openEdit(t);
            });
        }
        // open the panel with a task selected
        function select(name: string): void {
            const t = Tasks.byName(name);
            if (!t)
                return;
            panel.run(v => {
                v.viewArchived = !!t.archived;
                v.selectedId = t.id;
                v.show();
            });
        }
    }
}
