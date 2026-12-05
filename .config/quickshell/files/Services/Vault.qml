pragma Singleton
import QtQuick
import Quickshell
import qs
import qs.Services

// The Vault: one gocryptfs folder at ~/Vault (helper vault.rs). Locked, the folder is empty; the password is
// asked every time and is never stored, logged or put on a command line. It locks after `idle` without use
// (gocryptfs's own timer), when the Finder quits (the helper locks it as it exits) and when the screen locks
// (Modules/LockScreen.qml → IPC `vault lock`). Paths inside stay out of recents, search, the tags index, the
// shared thumbnail cache (helper), the saved sessions (Sessions) and the saved per-folder views (Places).
//
// state: "missing" (gocryptfs not installed) | "none" (not made yet) | "locked" | "unlocking" | "open" | "locking"
// error: the last failure as a code (wrong-password, empty-password, not-empty, bad-key, exists, not-created,
//        busy, failed: <text>); "" after a success
Singleton {
    id: vault

    readonly property string root: Quickshell.env("QS_FILES_VAULT") || Quickshell.env("HOME") + "/Vault"
    property string state: "locked"
    property string error: ""
    // programs that kept it open when a lock was asked: [{ pid, name }]
    property var holders: []
    // plain files left in ~/Vault while locked: not encrypted, and they keep it from opening
    property bool stray: false
    // the old plain folder to offer moving in at create time (~/.secrets), "" when it isn't there (any more)
    property string legacy: ""
    readonly property string _legacyPath: Quickshell.env("QS_FILES_VAULT_LEGACY") || Quickshell.env("HOME") + "/.secrets"
    // the recovery key right after `create`, for the one time it is shown; `forgetRecovery()` drops it
    property string recovery: ""
    // auto-lock after this long unused ("15m", "" = never), Places.prefs.vaultIdle
    readonly property string idle: Places.prefs.vaultIdle !== undefined ? Places.prefs.vaultIdle : "15m"
    readonly property bool open: state === "open" || state === "locking"
    readonly property bool busy: state === "unlocking" || state === "locking"

    function inside(p) {
        return !!p && (p === root || p.startsWith(root + "/"));
    }

    function refresh(done) {
        Fs.request({ op: "vault_status" }, r => {
            if (!r.error) {
                if (!vault.busy)
                    vault.state = !r.installed ? "missing" : !r.created ? "none" : r.open ? "open" : "locked";
                vault.stray = r.stray === true;
            }
            Fs.request({ op: "stat", path: vault._legacyPath }, s => vault.legacy = s.exists && s.dir ? vault._legacyPath : "");
            if (done)
                done(r);
        });
    }

    // done(ok) after each call; on failure `error` holds the code
    function _finish(r, okState, failState, done) {
        error = r.error || "";
        state = r.error ? failState : okState;
        if (done)
            done(!r.error);
    }

    function unlock(password, done) {
        if (busy || open)
            return;
        state = "unlocking";
        error = "";
        Fs.request({ op: "vault_unlock", password: password, idle: idle }, r => vault._finish(r, "open", "locked", done));
    }

    function lock(done) {
        if (!open || state === "locking") {
            if (done)
                done(!open);
            return;
        }
        state = "locking";
        Fs.request({ op: "vault_lock" }, r => {
            if (r.busy) {
                vault.holders = r.holders || [];
                vault._finish({ error: "busy" }, "open", "open", done);
                return;
            }
            vault.holders = [];
            vault._finish(r, r.open ? "open" : "locked", "open", done);
        });
    }

    // a new vault, left locked; `recovery` holds its key until forgetRecovery()
    function create(password, done) {
        if (state !== "none")
            return;
        state = "unlocking";
        Fs.request({ op: "vault_create", password: password }, r => {
            vault.recovery = r.recovery || "";
            vault._finish(r, "locked", "none", done);
        });
    }
    function forgetRecovery() {
        recovery = "";
    }

    function changePassword(old, password, done) {
        Fs.request({ op: "vault_passwd", old: old, password: password }, r => {
            vault.error = r.error || "";
            if (done)
                done(!r.error);
        });
    }

    // forgot the password: the recovery key sets a new one
    function recover(key, password, done) {
        Fs.request({ op: "vault_recover", key: key, password: password }, r => {
            vault.error = r.error || "";
            if (done)
                done(!r.error);
        });
    }

    // move a plain folder's files in (the open vault), then drop that folder's pin; done(ok, moved)
    function adopt(from, done) {
        if (!open)
            return done && done(false, 0);
        Fs.request({ op: "vault_adopt", from: from }, r => {
            vault.error = r.error || "";
            if (!r.error) {
                Places.forgetPin(from);
                if (from === vault.legacy)
                    vault.legacy = "";
            }
            if (done)
                done(!r.error, r.moved || 0);
        });
    }

    // the folder's contents come and go with the mount, and no folder-change event says so: tabs in the vault
    // reload; locked, they fall back to its root with nothing selected and forget the vault in their history
    onOpenChanged: {
        for (const set of Tabs.sets)
            for (const t of (set.open || [])) {
                if (inside(t.path)) {
                    t.selection = {};
                    t.current = "";
                    if (t.path === root)
                        t.reload(true);
                    else
                        t.go(root, "up");
                }
                // after the move above, which notes the folder it left
                if (!open) {
                    t.back = (t.back || []).filter(p => !inside(p));
                    t.forward = (t.forward || []).filter(p => !inside(p));
                }
            }
    }

    // the helper's own news: the vault opened or closed (also by its idle timer)
    Connections {
        target: Fs
        function onEvent(o) {
            if (o.event !== "vault")
                return;
            if (!vault.busy)
                vault.state = o.open ? "open" : "locked";
            if (!o.open)
                vault.holders = [];
        }
        function onReadyChanged() {
            if (Fs.ready)
                vault.refresh();
        }
    }
    Component.onCompleted: if (Fs.ready) refresh()
}
