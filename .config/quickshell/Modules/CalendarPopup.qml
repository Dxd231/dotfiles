pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Components
import qs.Services

// The calendar panel's handle, always built: the bar's date button, IPC and a reminder's "Open" use it. The panel
// itself (CalendarPopupView) is built on first open and freed after it closes (Components/LazyPanel.qml).
Scope {
    id: root

    property Item anchorItem: null
    property alias isOpen: panel.isOpen
    // builds the panel ahead of a likely open (the bar's date button calls it on hover)
    function prewarm() { panel.prewarm(); }

    function toggle() { panel.toggle(); }
    function show() { panel.show(); }
    function hide() { panel.hide(); }
    // open the panel on a day ("yyyy-MM-dd")
    function showDay(key) {
        panel.run(v => {
            v.show();
            v.showDay(key);
        });
    }

    // open the panel on a day with a new event's form
    function newEvent(key) {
        panel.run(v => {
            v.show();
            v.newEvent(key);
        });
    }

    LazyPanel {
        id: panel
        CalendarPopupView {
            anchorItem: root.anchorItem
            onIsOpenChanged: panel.isOpen = isOpen
        }
    }

    // a reminder's "Open": show its day
    Connections {
        target: Calendar
        function onOpenRequested(key) { root.showDay(key); }
    }

    IpcHandler {
        target: "calendar"
        function toggle(): void { root.toggle(); }
        function show(): void { root.show(); }
        function open(): void { root.show(); }
        function hide(): void { root.hide(); }
        function close(): void { root.hide(); }
        // open on a day: "" is today
        function openDay(key: string): void { root.showDay(key || Calendar.todayKey); }
        // the new-event form on a day: "" is today
        function newEvent(key: string): void { root.newEvent(key || Calendar.todayKey); }
        // add <yyyy-MM-dd|""> <HH:mm|""> <title>: "" date is today, "" time is all day
        function add(date: string, time: string, title: string): string {
            return Calendar.addEvent({ title: title, date: date || Calendar.todayKey, start: time });
        }
        function remove(id: string): string { return Calendar.removeEvent(id) ? "removed" : "no such event"; }
        function refresh(): void { Calendar.refreshFeeds(true); }
        function day(key: string): string { return JSON.stringify(Calendar.eventsOn(key || Calendar.todayKey)); }
        // a bridge or swapped day off; an empty name clears it
        function holiday(key: string, name: string): void { Calendar.setHolidayExtra(key, name); }
        function state(): string {
            return JSON.stringify({ status: Calendar.status, detail: Calendar.statusDetail, events: Calendar.events, prefs: Calendar.prefs,
                subs: Calendar.subs.map(x => ({ id: x.id, name: x.name, color: x.color, notify: x.notify })), lunarToday: Calendar.lunarLabel(new Date()) });
        }
    }
}
