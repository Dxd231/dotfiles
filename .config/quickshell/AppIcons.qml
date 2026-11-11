pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// App icon sources that follow changes on disk. Qt draws a theme icon once per name, so two cases need help:
// - icons matugen rewrites in place (its config's output_paths under an icons folder, e.g. m3e-mpv.svg):
//   served as their file with ?v=<rev>, and rev goes up when the palette or the file changes;
// - icons that land after an app's desktop entry: Qt keeps a failed lookup for the whole run, so after an
//   install the names that missed are looked for on disk once (hicolor folders and pixmaps).
// Read `rev` in a binding (url() does) to resolve again when either happens.
QtObject {
    id: icons

    property int rev: 0
    // name -> file
    property var generated: ({})
    property var found: ({})
    // names Qt could not find; mutated in place
    readonly property var _missed: ({})

    function url(name) {
        icons.rev;
        if (!name)
            return "";
        // a bare absolute path would resolve against qrc:
        if (name.startsWith("/"))
            return "file://" + name;
        // already a URL (file://, image://icon/...)
        if (name.includes("://"))
            return name;
        const gen = icons.generated[name];
        if (gen)
            return "file://" + gen + "?v=" + icons.rev;
        const late = icons.found[name];
        if (late)
            return "file://" + late;
        const p = Quickshell.iconPath(name, true) || "";
        if (!p)
            icons._missed[name] = true;
        return p;
    }

    readonly property string _home: Quickshell.env("HOME")
    readonly property string _dataHome: Quickshell.env("XDG_DATA_HOME") || _home + "/.local/share"

    readonly property FileView _matugen: FileView {
        path: icons._home + "/.config/matugen/config.toml"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: icons._parse(text())
    }
    function _parse(toml) {
        const out = {};
        const re = /output_path\s*=\s*["']([^"']+)["']/g;
        let m;
        while ((m = re.exec(toml)) !== null) {
            const p = m[1].replace(/^~(?=\/)/, icons._home);
            const hit = /\/icons\/(?:.*\/)?([^\/]+)\.(?:svg|png)$/.exec(p);
            if (hit)
                out[hit[1]] = p;
        }
        icons.generated = out;
    }

    // matugen writes the palette and the icons in one run; wait for the run to end
    property string _palette: ""
    readonly property Connections _colors: Connections {
        target: Colors
        function onPrimaryChanged() { icons._paletteMoved(); }
        function onSurfaceChanged() { icons._paletteMoved(); }
    }
    function _paletteMoved() {
        const k = String(Colors.primary) + String(Colors.surface);
        if (k === icons._palette)
            return;
        icons._palette = k;
        icons._bump.restart();
    }
    readonly property Timer _bump: Timer {
        interval: 1500
        onTriggered: icons.rev++
    }
    Component.onCompleted: icons._palette = String(Colors.primary) + String(Colors.surface)
    // anything else that rewrites one (an app's own install copying its stock icon over it)
    readonly property Instantiator _watch: Instantiator {
        model: Object.keys(icons.generated)
        delegate: FileView {
            required property string modelData
            path: icons.generated[modelData]
            watchChanges: true
            printErrors: false
            onFileChanged: {
                reload();
                icons._bump.restart();
            }
        }
    }

    // an install: its icons may have arrived after the entry did
    readonly property Connections _entries: Connections {
        target: DesktopEntries.applications
        function onObjectInsertedPost() { icons._seek.restart(); }
    }
    readonly property Timer _seek: Timer {
        interval: 3000
        onTriggered: icons._lookOnDisk()
    }
    function _lookOnDisk() {
        const names = Object.keys(icons._missed).filter(n => /^[\w.+-]+$/.test(n));
        if (names.length === 0 || icons._finder.running)
            return;
        const dirs = [icons._dataHome].concat((Quickshell.env("XDG_DATA_DIRS") || "/usr/local/share:/usr/share").split(":"))
            .map(d => d + "/icons/hicolor").concat(["/usr/share/pixmaps"]);
        const test = [];
        names.forEach((n, i) => test.push(...(i ? ["-o"] : []), "-name", n + ".svg", "-o", "-name", n + ".png"));
        icons._finder.command = ["find", "-L", ...dirs, "(", ...test, ")", "-type", "f"];
        icons._finder.running = true;
    }
    readonly property Process _finder: Process {
        stderr: StdioCollector {}
        stdout: StdioCollector {
            onStreamFinished: {
                // svg first, then the biggest NxN folder
                const rank = p => p.endsWith(".svg") ? 1e6 : parseInt((/\/(\d+)x\d+\//.exec(p) || [0, 1])[1]);
                const best = {};
                text.split("\n").filter(l => l).forEach(p => {
                    const n = p.replace(/^.*\//, "").replace(/\.(svg|png)$/, "");
                    if (!best[n] || rank(p) > rank(best[n]))
                        best[n] = p;
                });
                const names = Object.keys(best);
                if (names.length === 0)
                    return;
                const f = Object.assign({}, icons.found);
                names.forEach(n => {
                    f[n] = best[n];
                    delete icons._missed[n];
                });
                icons.found = f;
                icons.rev++;
            }
        }
    }
}
