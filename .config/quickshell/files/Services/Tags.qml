pragma Singleton
import QtQuick
import Quickshell
import qs
import qs.Services

// Finder-style tags. On the files they are the `user.xdg.tags` attribute (helper tags.rs; Dolphin and Baloo
// read the same one); here they are names with an optional colour, kept in Files' prefs (`prefs.tags`, in
// order). The seven colour tags come ready-made and can be renamed; a tag made in the tag card joins the list
// without a colour. Tags that other apps set show up too, after the user's list. Every edit goes on Ops'
// journal (kind "tags"), so Ctrl+Z / the snackbar's Undo puts the files' tags back as they were.
Singleton {
    id: tags

    // the colour keys, in Finder's order; "" = no colour
    readonly property var colorKeys: ["red", "orange", "yellow", "green", "blue", "purple", "grey"]
    readonly property var colorNames: ({ red: "Red", orange: "Orange", yellow: "Yellow", green: "Green", blue: "Blue", purple: "Purple", grey: "Grey" })
    readonly property var _defaults: colorKeys.map(k => ({ name: colorNames[k], color: k }))
    // the user's list: [{ name, color }]
    readonly property var defs: Places.prefs.tags || _defaults
    // files per tag (from the helper's index; trashed things not counted)
    property var counts: ({})
    // every tag to offer: the list, then tags only found on files
    readonly property var all: defs.concat(Object.keys(counts).filter(n => !defs.some(d => d.name === n)).sort().map(n => ({ name: n, color: "" })))
    // the colour tags, for the menu's dot row (renamed ones keep their colour)
    readonly property var colored: colorKeys.map(k => defs.find(d => d.color === k)).filter(d => !!d)
    // the pseudo folder of one tag's files: "tags:<name>"
    readonly property string prefix: "tags:"
    // after any edit (a tag view lists again)
    signal edited()
    // a tag just made (its sidebar row folds in), for a moment
    property string arrived: ""
    Timer {
        id: arrivedClear
        interval: 1000
        onTriggered: tags.arrived = ""
    }
    function _arrive(name) {
        arrived = name;
        arrivedClear.restart();
    }

    // Finder's dark-mode tag colours, each turned a little toward the wallpaper's source colour: M3's harmonize
    // (material-color-utilities blend.ts: rotation = min(difference × 0.5, 15°) on the HCT hue, chroma and tone
    // kept). Done here on the HSL hue, where 15° moves far more (red read as orange, blue as cyan, checked in a
    // render 2026-11-10), so the cap is 6°. Grey only takes the source hue as a faint tint.
    readonly property var _base: ({ red: "#ff453a", orange: "#ff9f0a", yellow: "#ffd60a", green: "#30d158", blue: "#0a84ff", purple: "#bf5af2", grey: "#98989d" })
    readonly property real _srcHue: Colors.source_color.hslHue
    function _harmonize(c) {
        if (_srcHue < 0 || c.hslHue < 0)
            return c;
        let d = (_srcHue - c.hslHue) * 360;
        d = ((d + 540) % 360) - 180;
        const rot = Math.min(Math.abs(d) * 0.5, 6) * Math.sign(d);
        return Qt.hsla((((c.hslHue * 360 + rot) % 360) + 360) % 360 / 360, c.hslSaturation, c.hslLightness, 1);
    }
    readonly property var palette: {
        const out = {};
        colorKeys.forEach(k => {
            const c = Qt.color(_base[k]);
            out[k] = k === "grey" ? (_srcHue < 0 ? c : Qt.hsla(_srcHue, 0.08, c.hslLightness, 1)) : _harmonize(c);
        });
        return out;
    }
    function keyOf(name) {
        const d = defs.find(x => x.name === name);
        return d ? d.color : "";
    }
    // the dot colour; a tag without one is drawn as a ring in on_surface_variant
    function colorOf(name) {
        const k = keyOf(name);
        return k ? palette[k] : "transparent";
    }
    function sortTags(list) {
        const order = all.map(d => d.name);
        return (list || []).slice().sort((a, b) => {
            const i = order.indexOf(a), j = order.indexOf(b);
            return (i < 0 ? 1e6 : i) - (j < 0 ? 1e6 : j) || a.localeCompare(b);
        });
    }
    function isTagPath(p) {
        return p.startsWith(prefix);
    }
    function nameOfPath(p) {
        return p.slice(prefix.length);
    }
    function pathOf(name) {
        return prefix + name;
    }
    // a name a tag can have (the attribute is a comma list); "" when it can't
    function clean(name) {
        const t = (name || "").trim();
        return t === "" || t.indexOf(",") >= 0 || t.length > 64 ? "" : t;
    }

    // ---- edits on files
    // `entries`: listing entries (they carry `tags`); "on" = every one has it
    function state(entries, name) {
        const n = entries.filter(e => (e.tags || []).indexOf(name) >= 0).length;
        return n === 0 ? "off" : n === entries.length ? "on" : "some";
    }
    // the menu's dot: on for all if not all have it, else off for all
    function toggle(entries, name) {
        const paths = entries.map(e => e.path);
        if (state(entries, name) === "on")
            edit(paths, [], [name]);
        else
            edit(paths, [name], []);
    }
    function edit(paths, add, remove) {
        add = add.map(clean).filter(n => n !== "");
        if (!paths.length || (!add.length && !remove.length))
            return;
        // a new name joins the list (no colour)
        const fresh = add.filter(n => !defs.some(d => d.name === n));
        const defsBefore = defs;
        if (fresh.length) {
            _arrive(fresh[0]);
            _setDefs(defs.concat(fresh.map(n => ({ name: n, color: "" }))));
        }
        Fs.request({ op: "tags_edit", paths: paths, add: add, remove: remove }, r => {
            if (r.error) {
                Ops.say(r.error);
                return;
            }
            _took(r);
            const err = Ops._errors(r);
            const n = Object.keys(r.before || {}).length;
            if (!n) {
                if (err)
                    Ops.say("Couldn't tag it: " + err);
                return;
            }
            const what = paths.length === 1 ? "“" + Ops._name(paths[0]) + "”" : n + " items";
            const text = add.length && !remove.length ? "Tagged " + what + " " + add.join(", ")
                       : !add.length ? "Took " + remove.join(", ") + " off " + what
                       : "Changed the tags of " + what;
            Ops.say(err ? text + " (" + err + ")" : text, Ops._push({ kind: "tags", before: r.before, defs: fresh.length ? defsBefore : null, undone: "Put the tags back" }));
        });
    }
    function _took(r) {
        if (r.counts)
            counts = r.counts;
        edited();
    }

    // ---- the list itself
    function _setDefs(list) {
        Places.set("tags", list);
    }
    function create(name, color) {
        name = clean(name);
        if (!name || defs.some(d => d.name === name))
            return name;
        _arrive(name);
        _setDefs(defs.concat([{ name: name, color: color || "" }]));
        return name;
    }
    function setColor(name, key) {
        const i = defs.findIndex(d => d.name === name);
        const list = defs.slice();
        if (i < 0)
            list.push({ name: name, color: key });
        else
            list[i] = { name: name, color: key };
        _setDefs(list);
    }
    // renaming onto a tag that exists merges the two
    function rename(from, to) {
        to = clean(to);
        if (!to) {
            Ops.say("A tag name can't be empty or hold a comma");
            return;
        }
        if (to === from)
            return;
        const defsBefore = defs;
        const into = defs.find(d => d.name === to);
        const mine = defs.find(d => d.name === from) || { name: from, color: "" };
        _setDefs(into ? defs.filter(d => d.name !== from) : defs.some(d => d.name === from) ? defs.map(d => d.name === from ? { name: to, color: d.color } : d)
                                                                                           : defs.concat([{ name: to, color: mine.color }]));
        Fs.request({ op: "tags_rename", from: from, to: to }, r => {
            if (r.error) {
                Ops.say(r.error);
                return;
            }
            _took(r);
            Ops.say((into ? "Merged “" + from + "” into “" + to + "”" : "Renamed “" + from + "” to “" + to + "”"),
                    Ops._push({ kind: "tags", before: r.before || {}, defs: defsBefore, undone: "Renamed it back to “" + from + "”" }));
        });
    }
    // off every file, and out of the list
    function remove(name) {
        const defsBefore = defs;
        _setDefs(defs.filter(d => d.name !== name));
        Fs.request({ op: "tags_delete", tag: name }, r => {
            if (r.error) {
                Ops.say(r.error);
                return;
            }
            _took(r);
            const n = Object.keys(r.before || {}).length;
            Ops.say("Deleted the tag “" + name + "”" + (n ? " from " + (n === 1 ? "1 item" : n + " items") : ""),
                    Ops._push({ kind: "tags", before: r.before || {}, defs: defsBefore, undone: "Brought “" + name + "” back" }));
        });
    }
    // reorder the list: `name` to slot `to`
    function move(name, to) {
        const d = defs.find(x => x.name === name);
        if (!d)
            return;
        const list = defs.filter(x => x !== d);
        list.splice(Math.max(0, Math.min(list.length, to)), 0, d);
        _setDefs(list);
    }

    // Undo of a tags step (Ops.undo)
    function restore(e, done) {
        if (e.defs)
            _setDefs(e.defs);
        if (!Object.keys(e.before).length) {
            done({});
            return;
        }
        Fs.request({ op: "tags_put", items: e.before }, r => {
            if (!r.error)
                _took(r);
            done(r);
        });
    }

    function refresh() {
        Fs.request({ op: "tags_counts" }, r => {
            if (!r.error)
                counts = r.counts;
        });
    }
    // the index loads (and $HOME is walked) each time the helper starts
    function _init() {
        if (Fs.ready)
            Fs.request({ op: "tags_init", state: Paths.state }, r => {
                if (!r.error)
                    counts = r.counts;
            });
    }
    Component.onCompleted: _init()
    // a trash, move or copy (or its Undo) changes how many files carry a tag
    Connections {
        target: Ops
        function onHistoryChanged() {
            countsSoon.restart();
        }
    }
    Timer {
        id: countsSoon
        interval: 300
        onTriggered: tags.refresh()
    }
    Connections {
        target: Fs
        function onReadyChanged() {
            tags._init();
        }
        function onEvent(o) {
            if (o.event === "tags") {
                tags.refresh();
                tags.edited();
            }
        }
    }
}
