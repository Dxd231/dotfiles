pragma Singleton
import QtQuick
import Quickshell
import qs
import qs.Services

// File operations on top of Fs (trash, delete, new folder, duplicate, copy/move jobs) with an undo journal
// and the one message the window shows at a time (the snackbar). Each undoable step goes on `history`
// ({ kind, label, ... }); Ctrl+Z or the snackbar's Undo reverses the latest one. The helper never overwrites:
// a "replace" sends the old item to the trash, so undoing a move puts that back too.
Singleton {
    id: ops

    // the newest step last; kept short (a session's worth)
    property var history: []
    // the snackbar: { text, action ("Undo" or ""), entry (the step its Undo reverses), seq }; a new message
    // replaces the old one at once
    property var snack: null
    // asking before something that can't be undone (Shift+Delete): { paths, text }; the second Shift+Delete or
    // Enter goes ahead, Esc or a few seconds drop it
    property var confirm: null
    // running copy/move jobs: { job, mode, done, total, index, count, name }, by job id
    property var jobs: ({})
    // jobs waiting on "this name is taken", oldest first: { job, from, to, source, target } (source/target are
    // listing entries, plus `count` for folders); the dialog shows the first, answer() pops it
    property var conflicts: []
    readonly property var conflict: conflicts.length ? conflicts[0] : null
    // what the last Cut put on the clipboard ({ "<path>": true }): those items show dimmed until pasted
    property var cutPaths: ({})
    // last known file clipboard (refreshed on copy/cut/paste and window focus)
    property var clipPaths: []
    property string clipMode: "copy"
    readonly property int clipCount: clipPaths.length

    // an Undo changed permissions or a default app behind the info sheet's back: it reads them again
    signal permsChanged()
    signal defaultsChanged()

    property int _seq: 0
    property int _job: 0

    // `act`: a button other than Undo, { label, run, sticky } (sticky: stays until replaced)
    function say(text, entry, act) {
        snack = { text: text, action: entry ? "Undo" : act ? act.label : "", entry: entry || null, act: act || null, seq: ++_seq };
    }
    function dismiss() {
        snack = null;
    }
    function _push(entry) {
        const h = history.slice(-19);
        h.push(entry);
        history = h;
        return entry;
    }
    function _name(p) {
        return p.slice(p.lastIndexOf("/") + 1);
    }
    function _count(n, what) {
        return n === 1 ? what : n + " items";
    }
    function _errors(r) {
        if (r.error)
            return r.error;
        if (r.errors && r.errors.length)
            return "“" + _name(r.errors[0].path) + "”: " + r.errors[0].error.replace(/ \(os error \d+\)$/, "");
        return "";
    }

    // ---- trash: undo puts everything back where it was
    function trash(paths, tab) {
        if (!paths.length)
            return;
        Fs.request({ op: "trash", paths: paths }, r => {
            const items = r.items || [];
            if (tab)
                tab.reload(false);
            if (!items.length) {
                say(_errors(r) || "Nothing was moved to the Trash");
                return;
            }
            const e = _push({ kind: "trash", items: items, label: "Moved " + _count(items.length, "“" + _name(items[0].from) + "”") + " to the Trash" });
            const err = _errors(r);
            say(err ? e.label + ". " + err : e.label, e);
        });
    }

    // ---- gone for good, after the confirm
    function askDelete(paths) {
        if (!paths.length)
            return;
        confirm = { paths: paths, text: "Delete " + _count(paths.length, "“" + _name(paths[0]) + "”") + " for good?", seq: ++_seq };
    }
    function askEmptyTrash(paths) {
        if (!paths.length)
            return;
        confirm = { paths: paths, text: "Empty Trash (" + paths.length + (paths.length === 1 ? " item)?" : " items)?"), seq: ++_seq };
    }
    function confirmDelete(tab) {
        const c = confirm;
        confirm = null;
        if (!c)
            return;
        Fs.request({ op: "delete", paths: c.paths }, r => {
            if (tab)
                tab.reload(false);
            const err = _errors(r);
            say(err || "Deleted " + _count(r.deleted || 0, "“" + _name(c.paths[0]) + "”"));
        });
    }
    function cancelDelete() {
        confirm = null;
    }

    // ---- put back from the Trash (undo moves them back to the Trash)
    function restore(paths, tab) {
        if (!paths.length)
            return;
        Fs.request({ op: "restore", items: paths.map(p => ({ file: p })) }, r => {
            const restored = r.restored || [];
            if (tab)
                tab.reload(false);
            if (!restored.length) {
                say(_errors(r) || "Nothing could be put back");
                return;
            }
            const e = _push({ kind: "restore", paths: restored, label: "Put back " + _count(restored.length, "“" + _name(restored[0]) + "”") });
            const err = _errors(r);
            say(err ? e.label + ". " + err : e.label, e);
        });
    }

    // ---- a new folder; `done(path)` gets it (the window starts renaming it)
    function mkdir(dir, done) {
        Fs.request({ op: "mkdir", path: dir }, r => {
            if (r.error) {
                say(r.error.replace(/ \(os error \d+\)$/, ""));
                return;
            }
            _push({ kind: "mkdir", path: r.path, label: "New folder" });
            if (done)
                done(r.path);
        });
    }

    // ---- a new empty file; `done(path)` gets it (the window starts renaming it)
    function mkfile(dir, done) {
        Fs.request({ op: "mkfile", path: dir }, r => {
            if (r.error) {
                say(r.error.replace(/ \(os error \d+\)$/, ""));
                return;
            }
            _push({ kind: "mkfile", path: r.path, label: "New file" });
            if (done)
                done(r.path);
        });
    }

    // ---- a rename the window just made (undo renames it back)
    function renamed(from, to) {
        const e = _push({ kind: "rename", path: to, name: _name(from), label: "Renamed “" + _name(from) + "” to “" + _name(to) + "”" });
        say(e.label, e);
    }

    // ---- copy / move as a job. `items` [{from, to}] or `sources` + `dest`; `done(result)` when it ends.
    // Undo of a copy trashes the copies; of a move, moves them back (and restores what a replace trashed).
    // `opts`: { quiet (no snackbar, no undo step), verb ("Duplicated") }
    function transfer(mode, req, done, opts) {
        const quiet = opts && opts.quiet;
        const job = ++_job;
        const q = Object.assign({ op: "transfer", job: job, mode: mode }, req);
        const j = Object.assign({}, jobs);
        j[job] = { job: job, mode: mode, done: 0, total: 0, index: 0, count: 0, name: "" };
        jobs = j;
        Fs.request(q, r => {
            const left = Object.assign({}, jobs);
            delete left[job];
            jobs = left;
            if (conflicts.some(c => c.job === job))
                conflicts = conflicts.filter(c => c.job !== job);
            const moved = r.done || [];
            if (moved.length && !quiet) {
                const what = _count(moved.length, "“" + _name(moved[0].from) + "”");
                const label = (opts && opts.verb || (mode === "move" ? "Moved" : "Copied")) + " " + what;
                const e = _push({ kind: mode, done: moved, replaced: r.replaced || [], label: label });
                say(r.error ? label + ". " + _errors(r) : r.cancelled ? label + ", then stopped" : label, e);
            } else if (r.error && !quiet) {
                say(_errors(r));
            } else if (r.cancelled && !quiet) {
                say("Stopped " + (mode === "move" ? "moving" : "copying"));
            }
            if (done)
                done(r);
        });
        return job;
    }
    // ---- compress to .zip / extract archives, a job like a copy (helper archive.rs). `done(result)` gets
    // result.done [{from, to}]; undo moves what was made to the Trash
    function archive(kind, paths, done) {
        if (!paths.length)
            return;
        const job = ++_job;
        const j = Object.assign({}, jobs);
        j[job] = { job: job, mode: kind, done: 0, total: 0, index: 0, count: 0, name: "" };
        jobs = j;
        Fs.request({ op: "archive", job: job, kind: kind, paths: paths }, r => {
            const left = Object.assign({}, jobs);
            delete left[job];
            jobs = left;
            const made = r.done || [];
            if (made.length) {
                const to = made.map(d => _name(d.to));
                const label = kind === "compress" ? "Compressed to “" + to[0] + "”"
                            : "Extracted " + (made.length === 1 ? "“" + to[0] + "”" : made.length + " archives");
                const e = _push({ kind: "archive", done: made, label: label, undone: "Moved " + (made.length === 1 ? "“" + to[0] + "”" : "the results") + " to the Trash" });
                say(r.error ? label + ". " + _errors(r) : r.cancelled ? label + ", then stopped" : label, e);
            } else if (r.error) {
                say(_errors(r));
            } else if (r.cancelled) {
                say("Stopped " + (kind === "compress" ? "compressing" : "extracting"));
            }
            if (done)
                done(r);
        });
        return job;
    }
    function duplicate(paths, done) {
        transfer("copy", { items: paths.map(p => ({ from: p, to: p })) }, done, { verb: "Duplicated" });
    }
    // ---- media quick actions (helper tools.rs): image convert/rmbg/rotate/flip/optimize/pdf, video convert/audio/gif/trim.
    // Undo moves outputs to Trash and restores any replaced originals.
    function mediaTool(action, paths, opts, done) {
        if (!paths || !paths.length)
            return 0;
        const job = ++_job;
        const j = Object.assign({}, jobs);
        j[job] = { job: job, mode: action, done: 0, total: 0, index: 0, count: paths.length, name: _name(paths[0]) };
        jobs = j;
        Fs.request({ op: "tools", job: job, action: action, paths: paths, opts: opts || {} }, r => {
            const left = Object.assign({}, jobs);
            delete left[job];
            jobs = left;
            const made = r.done || [];
            const rep = r.replaced || [];
            if (made.length) {
                const to = made.map(d => _name(d.to));
                const one = "“" + to[0] + "”";
                const n = made.length;
                let label;
                if (action === "img_pdf")
                    label = "Created " + one;
                else if (action === "img_rmbg")
                    label = n === 1 ? "Removed background → " + one : "Removed background from " + n + " images";
                else if (action === "img_rotate")
                    label = "Rotated " + (n === 1 ? one : n + " images");
                else if (action === "img_flip")
                    label = "Flipped " + (n === 1 ? one : n + " images");
                else if (action === "img_optimize")
                    label = "Optimized " + (n === 1 ? one : n + " images");
                else if (action === "vid_audio")
                    label = n === 1 ? "Extracted " + one : "Extracted audio from " + n + " videos";
                else if (action === "vid_gif")
                    label = n === 1 ? "Created " + one : "Created " + n + " GIFs";
                else if (action === "vid_trim")
                    label = "Trimmed " + (n === 1 ? one : n + " videos");
                else
                    label = "Converted " + (n === 1 ? one : n + " items");
                const undone = rep.length
                    ? "Restored " + (rep.length === 1 ? "original" : rep.length + " originals")
                    : "Moved " + (n === 1 ? one : "the results") + " to the Trash";
                const e = _push({ kind: "tool", done: made, replaced: rep, label: label, undone: undone });
                say(r.error ? label + ". " + _errors(r) : r.cancelled ? label + ", then stopped" : label, e);
            } else if (r.error) {
                say(_errors(r));
            } else if (r.cancelled) {
                say("Cancelled");
            }
            if (done)
                done(r);
        });
        return job;
    }
    function cancel(job) {
        Fs.request({ op: "cancel", job: job });
    }
    // replace | skip | keep (both), for this item or every one left in the job
    function answer(choice, all) {
        const c = conflict;
        // a job asks one question at a time, so its job id names it (a var array hands out copies: no ===)
        if (c)
            conflicts = conflicts.filter(x => x.job !== c.job);
        if (c)
            Fs.request({ op: "answer", job: c.job, choice: choice, all: all === true });
    }

    // ---- the clipboard (Ctrl+C / Ctrl+X / Ctrl+V). The helper offers the paths as files
    // (x-special/gnome-copied-files + text/uri-list), so they paste into Nautilus or a browser too
    function clip(paths, cut) {
        if (!paths.length)
            return;
        Fs.request({ op: "clip_set", paths: paths, cut: cut === true }, r => {
            if (r.error) {
                say(r.error);
                return;
            }
            const c = {};
            if (cut)
                paths.forEach(p => c[p] = true);
            cutPaths = c;
            clipPaths = paths.slice();
            clipMode = cut ? "cut" : "copy";
            say(_count(paths.length, "“" + _name(paths[0]) + "”") + (cut ? " will move when you paste" : " copied"));
        });
    }
    // what a paste would bring: done({ mode: "copy"|"cut", paths })
    function clipboard(done) {
        Fs.request({ op: "clip_get" }, r => {
            const ps = r.paths || [];
            const mode = r.mode || "copy";
            clipPaths = ps;
            clipMode = mode;
            if (done)
                done({ mode: mode, paths: ps });
        });
    }
    function refreshClipboard() {
        clipboard(null);
    }
    // paste into `dest`: a cut moves (then empties the clipboard, as Nautilus does), a copy copies;
    // `done(result)` gets the job's result (its `done` list says where things landed)
    function paste(dest, done) {
        clipboard(c => {
            if (!c.paths.length) {
                say("There are no files to paste");
                return;
            }
            if (c.mode === "cut") {
                const here = c.paths.every(p => p.slice(0, p.lastIndexOf("/")) === dest || (dest === "/" && p.lastIndexOf("/") === 0));
                if (here) {
                    say("Already in this folder");
                    return;
                }
                transfer("move", { sources: c.paths, dest: dest }, r => {
                    if ((r.done || []).length) {
                        Fs.request({ op: "clip_clear" });
                        cutPaths = {};
                        clipPaths = [];
                        clipMode = "copy";
                    }
                    if (done)
                        done(r);
                });
            } else {
                transfer("copy", { sources: c.paths, dest: dest }, done);
            }
        });
    }

    // ---- drag and drop. Which disk a folder is on decides what a plain drop does (same disk: move, else copy),
    // so the window asks for the dragged items' folders and each target as the drag reaches them; until an
    // answer comes, a drop copies (the safe guess)
    property var devs: ({})
    function _dir(p) {
        return p.slice(0, p.lastIndexOf("/")) || "/";
    }
    function learnDevs(paths) {
        const want = paths.filter((p, i) => p && paths.indexOf(p) === i && devs[p] === undefined);
        if (!want.length)
            return;
        Fs.request({ op: "devs", paths: want }, r => {
            const d = Object.assign({}, devs);
            want.forEach(p => d[p] = (r.devs || {})[p] || "");
            devs = d;
        });
    }
    // which dragged paths are folders (only folders can be pinned in the Favorites)
    property var isDir: ({})
    function learnDirs(paths) {
        const want = paths.filter((p, i) => p && paths.indexOf(p) === i && isDir[p] === undefined);
        if (!want.length)
            return;
        Fs.request({ op: "dirs", paths: want }, r => {
            const d = Object.assign({}, isDir);
            want.forEach(p => d[p] = (r.dirs || {})[p] === true);
            isDir = d;
        });
    }
    // "move" or "copy" for dropping `paths` into `dest`; `forced` is what the keys asked for ("" for none)
    function dropMode(paths, dest, forced) {
        if (forced)
            return forced;
        const to = devs[dest];
        if (!to)
            return "copy";
        return paths.every(p => devs[_dir(p)] === to) ? "move" : "copy";
    }
    // drop `paths` into `dest` ("trash" for the Trash). A copy dropped back into its own folder duplicates.
    // `done(result)` gets the job's result (its `done` list says where things landed)
    function drop(paths, dest, mode, tab, done) {
        if (!paths.length)
            return;
        if (mode === "trash") {
            trash(paths, tab);
            return;
        }
        const here = paths.every(p => _dir(p) === dest);
        if (here) {
            if (mode === "copy")
                duplicate(paths, done);
            return;
        }
        transfer(mode, { sources: paths, dest: dest }, done);
    }

    // ---- Get Info: permissions (set/clear are rwx bit masks over all three classes) and the default app
    function chmod(paths, set, clear, label, done) {
        Fs.request({ op: "chmod", paths: paths, set: set, clear: clear }, r => {
            const err = _errors(r);
            if (Object.keys(r.before || {}).length)
                say(err || label, _push({ kind: "chmod", before: r.before, label: label }));
            else if (err)
                say(err);
            if (done)
                done(r);
        });
    }
    // the apps an `apps` reply lists as choices: the default first, then the recommended ones, then the other
    // registered ones; [{ id, name, icon, isDefault, recommended }]. Hidden entries only count as the default.
    function appChoices(r) {
        if (!r || !r.mime)
            return [];
        // the entries load after start-up: list again once they are in
        DesktopEntries.applications.values.length;
        const seen = {};
        const out = [];
        const rec = r.recommended || [];
        [r.default].concat(rec, r.apps || []).forEach(id => {
            if (!id || seen[id])
                return;
            seen[id] = true;
            const de = DesktopEntries.byId(id) ?? DesktopEntries.byId(id.replace(/\.desktop$/, ""));
            if (de && de.noDisplay && id !== r.default)
                return;
            out.push({ id: id, name: de ? de.name : id.replace(/\.desktop$/, ""), icon: de ? de.icon : "", isDefault: id === r.default, recommended: id === r.default || rec.indexOf(id) >= 0 });
        });
        return out;
    }
    // open `paths` with one app (a desktop entry id) and note them as recent
    function openWith(appId, paths) {
        Quickshell.execDetached(["gtk-launch", appId.replace(/\.desktop$/, "")].concat(paths));
        paths.forEach(p => Fs.request({ op: "recent_add", state: Paths.state, path: p }, () => {}));
    }
    // `was`: the default before ("" = none; then there is nothing to go back to)
    function setDefault(mime, app, was, label, done) {
        Fs.request({ op: "set_default", mime: mime, app: app }, r => {
            if (r.error)
                say(r.error);
            else
                say(label, was ? _push({ kind: "default", mime: mime, app: was, label: label }) : null);
            if (done)
                done(r);
        });
    }

    // ---- a Windows program's shortcut in the app launcher (a .desktop the helper writes); undo does the opposite
    // `type`: "game" (the default) or "app", the launcher section it lands in
    function shortcut(path, add, quiet, type) {
        Fs.request({ op: "shortcut", action: add ? "add" : "remove", path: path, kind: type || "game" }, r => {
            if (r.error) {
                say(r.error);
                return;
            }
            if (quiet)
                return;
            const e = _push({ kind: "shortcut", path: path, added: add, type: r.kind, undone: add ? "Removed from the launcher" : "Back in the launcher" });
            say(add ? "Added “" + r.name + "” to " + (r.kind === "app" ? "Apps" : "Games") : "Removed “" + r.name + "” from the launcher", e);
        });
    }
    // move a program's launcher entry between Games and Apps
    function shortcutKind(path, type, quiet) {
        Fs.request({ op: "shortcut", action: "kind", path: path, kind: type }, r => {
            if (r.error) {
                say(r.error);
                return;
            }
            if (quiet)
                return;
            const back = type === "app" ? "game" : "app";
            const e = _push({ kind: "shortcutkind", path: path, type: back, undone: "Back in " + (back === "app" ? "Apps" : "Games") });
            say("Moved “" + r.name + "” to " + (type === "app" ? "Apps" : "Games"), e);
        });
    }

    // ---- the runner a Windows program starts with ("" = the newest GE-Proton); undo puts the old picks back
    function alwaysRun(paths, runner) {
        const done = [];
        paths.forEach(p => Fs.request({ op: "winrunner", path: p, runner: runner }, r => {
            done.push(r.error ? null : { path: p, was: r.was || "" });
            if (done.length < paths.length)
                return;
            const ok = done.filter(d => d);
            if (ok.length < done.length)
                say(r.error || "Couldn't save the runner");
            if (!ok.length)
                return;
            const what = ok.length === 1 ? "“" + _name(ok[0].path) + "”" : ok.length + " programs";
            const e = _push({ kind: "runner", items: ok, undone: what + " runs as before" });
            say(what + (runner ? " now runs with " + runner.replace(/^proton:/, "").replace(/-x86_64$/, "") : " runs with the newest GE-Proton"), e);
        }));
    }

    // ---- undo: the latest step, or `entry` when it is still the latest
    function undo(entry) {
        const e = entry || history[history.length - 1];
        if (!e || history[history.length - 1] !== e) {
            if (!e)
                say("Nothing to undo");
            return;
        }
        history = history.slice(0, -1);
        if (snack && snack.entry === e)
            snack = null;
        const back = text => r => {
            const err = _errors(r);
            say(err || text);
        };
        if (e.kind === "trash") {
            Fs.request({ op: "restore", items: e.items }, back("Put back " + _count(e.items.length, "“" + _name(e.items[0].from) + "”")));
        } else if (e.kind === "restore") {
            Fs.request({ op: "trash", paths: e.paths }, back("Moved back to the Trash"));
        } else if (e.kind === "copy" || e.kind === "mkdir" || e.kind === "mkfile" || e.kind === "archive" || e.kind === "tool") {
            const paths = (e.kind === "mkdir" || e.kind === "mkfile") ? [e.path] : e.done.map(d => d.to);
            const said = back(e.kind === "mkdir" ? "Removed the new folder" : e.kind === "mkfile" ? "Removed the new file" : e.undone || "Moved the " + (paths.length === 1 ? "copy" : "copies") + " to the Trash");
            // what a replace sent to the Trash comes back once the copies are out of its way
            Fs.request({ op: "trash", paths: paths }, r => {
                if (e.replaced && e.replaced.length)
                    Fs.request({ op: "restore", items: e.replaced }, () => said(r));
                else
                    said(r);
            });
        } else if (e.kind === "move") {
            transfer("move", { items: e.done.map(d => ({ from: d.to, to: d.from })) }, r => {
                if (e.replaced.length)
                    Fs.request({ op: "restore", items: e.replaced }, () => {});
                say(_errors(r) || "Moved " + _count(e.done.length, "“" + _name(e.done[0].from) + "”") + " back");
            }, { quiet: true });
        } else if (e.kind === "pins") {
            Places.restorePins(e);
            say(e.undone);
        } else if (e.kind === "tags") {
            Tags.restore(e, back(e.undone));
        } else if (e.kind === "device") {
            Nearby.restore(e.fingerprint, e.entry);
            say(e.undone);
        } else if (e.kind === "chmod") {
            Fs.request({ op: "chmod_put", modes: e.before }, r => {
                back("Permissions put back")(r);
                ops.permsChanged();
            });
        } else if (e.kind === "default") {
            Fs.request({ op: "set_default", mime: e.mime, app: e.app }, r => {
                back("Default app put back")(r);
                ops.defaultsChanged();
            });
        } else if (e.kind === "shortcut") {
            shortcut(e.path, !e.added, true, e.type);
            say(e.undone);
        } else if (e.kind === "shortcutkind") {
            shortcutKind(e.path, e.type, true);
            say(e.undone);
        } else if (e.kind === "runner") {
            e.items.forEach(d => Fs.request({ op: "winrunner", path: d.path, runner: d.was }, () => {}));
            say(e.undone);
        } else if (e.kind === "rename") {
            Fs.request({ op: "rename", path: e.path, name: e.name }, back("Renamed back to “" + e.name + "”"));
        }
    }

    // job progress and conflicts from the helper
    Connections {
        target: Fs
        function onEvent(o) {
            if (o.event === "progress") {
                if (!ops.jobs[o.job])
                    return;
                const j = Object.assign({}, ops.jobs);
                j[o.job] = Object.assign({}, j[o.job], { done: o.done, total: o.total, index: o.index, count: o.count, name: o.name });
                ops.jobs = j;
            } else if (o.event === "conflict") {
                if (ops.jobs[o.job])
                    ops.conflicts = ops.conflicts.concat([Object.assign({ seq: ++ops._seq }, o)]);
            } else if (o.event === "winrun_waiting") {
                // Proton holds a new run until the last program in its prefix has quit (a launcher left behind)
                ops.say("Waiting on another Windows program", null, { label: "Force close", sticky: true, run: () => {
                    ops.say("Closing it…");
                    Fs.request({ op: "winkill", prefix: o.prefix || "", path: o.path || "" }, r => { if (r.error) ops.say(r.error); });
                } });
            } else if (o.event === "winrun_ready") {
                ops.say("Starting “" + o.name + "”…");
            } else if (o.event === "winrun_failed") {
                ops.say("“" + (o.path ? ops._name(o.path) : "Wine") + "” quit: " + String(o.error).replace(/^qs-winrun: /, ""));
            }
        }
        function onLaunching(name) {
            ops.say("Starting “" + name + "”…");
        }
    }
}
