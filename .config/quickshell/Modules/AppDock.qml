pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// Dock as an M3 Expressive floating toolbar with the launcher as its paired filled button.
// Layout: [launcher] [pinned apps] [other open apps] [special-workspace windows].
// Left click focuses/cycles/launches, middle click closes, right click opens the app menu (DockWindowPicker).
Scope {
    id: dockRoot

    property var launcher: null
    // the dock menu's "Show all windows" opens it in app mode
    property var missionControl: null

    property var activeWorkspace: Hyprland.workspaces.values.find(w => w.active)

    property int wsTick: 0
    property int itemsTick: 0      // bumped after the window model is (re)sorted, so the grouped list rebuilds

    ListModel {
        id: dockModel
    }

    property bool hasWindows: dockModel.count > 0

    function indexOfAddress(address) {
        for (let i = 0; i < dockModel.count; i++) {
            if (dockModel.get(i).address === address) return i
        }
        return -1
    }

    function getWorkspaceId(t) {
        if (!t || !t.workspace) return 9999
        const id = Number(t.workspace.id)
        if (isNaN(id)) return 9999
        return id > 0 ? id : 10000 + Math.abs(id)
    }

    function sortModelByWorkspace() {
        dockRoot.wsTick++
        if (dockModel.count <= 1) return

        let items = []
        for (let i = 0; i < dockModel.count; i++) {
            const item = dockModel.get(i)
            items.push({
                address: item.address,
                toplevelRef: item.toplevelRef,
                wsId: dockRoot.getWorkspaceId(item.toplevelRef),
                origIndex: i
            })
        }

        items.sort((a, b) => {
            if (a.wsId !== b.wsId) return a.wsId - b.wsId
            return a.origIndex - b.origIndex
        })

        let changed = false
        for (let i = 0; i < items.length; i++) {
            if (dockModel.get(i).address !== items[i].address) {
                changed = true
                break
            }
        }
        if (!changed) return

        for (let i = 0; i < items.length; i++) {
            const targetAddr = items[i].address
            const currentIdx = dockRoot.indexOfAddress(targetAddr)
            if (currentIdx !== i && currentIdx !== -1) {
                dockModel.move(currentIdx, i, 1)
            }
        }
    }

    function hasUnresolvedWorkspace() {
        for (let i = 0; i < dockModel.count; i++) {
            if (!dockModel.get(i).toplevelRef?.workspace) return true
        }
        return false
    }

    property int sortRetries: 0

    Timer {
        id: sortDebounce
        interval: 60
        onTriggered: {
            // openwindow can arrive before Quickshell has attached the new
            // toplevel's workspace. Reconcile again after that state settles.
            dockRoot.syncModel()
            dockRoot.sortModelByWorkspace()
            dockRoot.itemsTick++

            if (dockRoot.hasUnresolvedWorkspace() && dockRoot.sortRetries < 3) {
                dockRoot.sortRetries++
                Hyprland.refreshToplevels()
                sortDebounce.restart()
            } else {
                dockRoot.sortRetries = 0
            }
        }
    }

    property int startupSyncAttempts: 0

    Timer {
        id: startupSync
        interval: 200
        repeat: true
        onTriggered: {
            Hyprland.refreshToplevels()
            dockRoot.syncModel()
            dockRoot.startupSyncAttempts++
            if (dockRoot.hasWindows || dockRoot.startupSyncAttempts >= 10)
                stop()
        }
    }

    // addresses whose toplevel signals are connected (a plain map: never read by a binding)
    property var _hooked: ({})
    function syncModel() {
        const all = Hyprland.toplevels.values
        const live = all.filter(t => dockRoot.isGenuineWindow(t))
        const liveAddrs = new Set(live.map(t => t.address))
        // a closed window's address can come back on a new one, which must be hooked
        const existing = new Set(all.map(t => t.address))
        for (const a in dockRoot._hooked)
            if (!existing.has(a)) delete dockRoot._hooked[a]

        for (let i = dockModel.count - 1; i >= 0; i--) {
            if (!liveAddrs.has(dockModel.get(i).address)) {
                dockModel.remove(i)
            }
        }

        let added = false
        for (const t of live) {
            if (dockRoot.indexOfAddress(t.address) === -1) {
                dockModel.append({ address: t.address, toplevelRef: t })
                // once per window: one that leaves the dock (workspace 9+, unmapped) and comes back was hooked
                // again every time, and its signals restarted the sort once per hook
                if (!dockRoot._hooked[t.address]) {
                    dockRoot._hooked[t.address] = true
                    if (t.workspaceChanged) t.workspaceChanged.connect(() => sortDebounce.restart())
                    if (t.titleChanged) t.titleChanged.connect(() => sortDebounce.restart())
                    if (t.lastIpcObjectChanged) t.lastIpcObjectChanged.connect(() => sortDebounce.restart())
                }
                added = true
            }
        }

        dockRoot.sortModelByWorkspace()
        dockRoot.itemsTick++
        if (added) sortDebounce.restart()
    }

    Connections {
        target: Hyprland.toplevels
        function onObjectInsertedPost() { dockRoot.syncModel() }
        function onObjectRemovedPost() { dockRoot.syncModel() }
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "openwindow"
                    || event.name === "closewindow"
                    || event.name.startsWith("windowtitle")
                    || event.name.startsWith("movewindow")
                    || event.name.startsWith("movetoworkspace")) {
                // debounced: at event time Quickshell's copy of the window's
                // workspace may not have caught up yet
                sortDebounce.restart()
            }
        }
    }

    Component.onCompleted: {
        dockRoot.syncModel()
        startupSync.start()
        if (dockRoot.desktopMode)
            dockRoot.dockPinned = true
        Desktop.dockReserve = dockRoot.reserve
    }

    // Bumped whenever the desktop-entry database changes underneath us.
    // cell.entry below only reads rawAppId/isSep, so without this, a
    // heuristicLookup() that happens to land during a filesystem rescan
    // (package update, icon-cache rebuild, etc.) and comes back null has
    // nothing to ever trigger a re-check -- the fallback icon sticks
    // permanently until that window closes and reopens. Reading this tick
    // inside cell.entry's binding gives a bad lookup a real chance to
    // self-correct the next time the index changes.
    property int desktopEntriesTick: 0
    property var gameLauncherMap: ({})

    Process {
        id: loadGameMapProc
        running: true
        command: ["python3", Qt.resolvedUrl("../scripts/scan_games.py").toString().replace(/^file:\/\//, "")]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const obj = JSON.parse(text)
                    if (obj && typeof obj === "object") {
                        dockRoot.gameLauncherMap = obj
                        dockRoot.desktopEntriesTick++
                    }
                } catch (e) {}
            }
        }
    }

    // A desktop-entry rescan emits one signal per entry; coalesce them into a single
    // index bump and a single game-map rescan.
    Timer {
        id: entriesChanged
        interval: 1500
        onTriggered: {
            dockRoot.desktopEntriesTick++
            loadGameMapProc.running = false
            loadGameMapProc.running = true
        }
    }
    Connections {
        target: DesktopEntries.applications
        function onObjectInsertedPost() { entriesChanged.restart() }
        function onObjectRemovedPost() { entriesChanged.restart() }
    }
    // a palette change rewrote a generated icon, or a late install's icon turned up
    Connections {
        target: AppIcons
        function onRevChanged() { dockRoot.desktopEntriesTick++ }
    }

    function normalizeAddress(addr) {
        return addr.startsWith("0x") ? addr : "0x" + addr
    }

    // Desktop-entry matching and icon resolution scan every desktop entry and run from many
    // bindings per window, so results are memoized until the entry index changes. The store
    // is mutated in place (never reassigned) so reading it creates no binding dependencies.
    readonly property var _memo: ({ tick: -1, size: 0, map: {} })
    function memo(kind, key, compute) {
        const m = dockRoot._memo
        if (m.tick !== dockRoot.desktopEntriesTick || m.size > 2000) {
            m.map = {}
            m.size = 0
            m.tick = dockRoot.desktopEntriesTick
        }
        const k = kind + "\u0001" + key
        if (k in m.map) return m.map[k]
        const v = compute()
        m.map[k] = v
        m.size++
        return v
    }

    function windowTitleOf(t) {
        return t ? String(t.title || t.lastIpcObject?.title || t.lastIpcObject?.initialTitle || "") : ""
    }

    function matchDesktopEntry(rawAppId, windowTitle, t) {
        const title = windowTitle || dockRoot.windowTitleOf(t)
        return dockRoot.memo("de", String(rawAppId || "") + "\u0001" + title, () => dockRoot._matchDesktopEntry(rawAppId, title, t))
    }

    function _matchDesktopEntry(rawAppId, windowTitle, t) {
        if (!rawAppId && !windowTitle) return null

        const raw = String(rawAppId || "").trim()
        const rawLower = raw.toLowerCase()
        const cleanRaw = raw.replace(/\.(exe|bin|x86_64|x86|x64|elf)$/i, "").trim()
        const cleanRawLower = cleanRaw.toLowerCase()
        const wTitle = String(windowTitle || (t ? (t.title || t.lastIpcObject?.title || t.lastIpcObject?.initialTitle) : "") || "").trim()

        // 1. Check pre-scanned gameLauncherMap (Lutris games, Steam manifests, custom .exe desktop files)
        const map = dockRoot.gameLauncherMap || {}
        const mapped = map[rawLower] || map[cleanRawLower + ".exe"] || map[cleanRawLower] || (wTitle ? map[wTitle.toLowerCase()] : null)
        if (mapped && mapped.desktopId) {
            const de = DesktopEntries.byId(mapped.desktopId) ?? DesktopEntries.byId(mapped.desktopId + ".desktop") ?? DesktopEntries.heuristicLookup(mapped.desktopId)
            if (de) return de
        }

        // 2. Direct DesktopEntry lookup
        let de = DesktopEntries.byId(raw) ?? DesktopEntries.byId(raw + ".desktop") ?? DesktopEntries.heuristicLookup(raw)
        if (de) return de
        if (cleanRaw && cleanRaw !== raw) {
            de = DesktopEntries.byId(cleanRaw) ?? DesktopEntries.byId(cleanRaw + ".desktop") ?? DesktopEntries.heuristicLookup(cleanRaw)
            if (de) return de
        }

        // 3. Steam App ID matching: steam_app_123456
        const steamMatch = raw.match(/^steam_app_(\d+)$/i)
        if (steamMatch) {
            const sid = steamMatch[1]
            de = DesktopEntries.byId("steam_app_" + sid) ?? DesktopEntries.byId("steam_app_" + sid + ".desktop") ?? DesktopEntries.heuristicLookup("steam_app_" + sid)
            if (de) return de

            const allApps = DesktopEntries.applications.values
            for (const app of allApps) {
                if (app && app.exec && (app.exec.includes("rungameid/" + sid) || app.exec.includes("rungameid%2F" + sid) || app.exec.includes(sid))) {
                    return app
                }
            }
        }

        // 4. Scan DesktopEntries for title / name / exec / icon matches
        const norm = s => String(s || "").toLowerCase().replace(/[\s\-_:～~!?()\[\]'"+.,/\\|]+/g, "")
        const normWTitle = norm(wTitle)
        const normClean = norm(cleanRaw)

        const allApps = DesktopEntries.applications.values
        let bestMatch = null
        let bestScore = 0

        for (const app of allApps) {
            if (!app || !app.name) continue
            const appId = String(app.id || "").toLowerCase()
            const appName = String(app.name || "")
            const normName = norm(appName)
            const appExec = String(app.exec || "").toLowerCase()
            const appIcon = String(app.icon || "").toLowerCase()

            // A) Exact normalized name match with window title
            if (normWTitle.length >= 3 && normWTitle === normName) {
                return app
            }

            // B) Executable match in desktop Exec line
            if (cleanRawLower.length >= 3 && (appExec.includes(cleanRawLower + ".exe") || appExec.includes("/" + cleanRawLower))) {
                return app
            }

            // C) Lutris slug / icon matching:
            if (normClean.length >= 3) {
                if (appId.includes("lutris." + normClean) || appIcon === "lutris_" + normClean || normName === normClean) {
                    return app
                }
            }

            // D) Prefix / Substring title matches
            if (normWTitle.length >= 4 && normName.length >= 4) {
                if (normWTitle.startsWith(normName) || normName.startsWith(normWTitle)) {
                    const score = Math.min(normWTitle.length, normName.length)
                    if (score > bestScore) {
                        bestScore = score
                        bestMatch = app
                    }
                }
            }
        }

        if (bestMatch && bestScore >= 4) return bestMatch

        // 5. Word-token overlap matching for titles with subtitles or numerals (e.g. "BUNNY GARDEN 2" vs "Bunny Garden II")
        if (normWTitle.length >= 4) {
            const tokenize = s => s.toLowerCase().replace(/\b(ii)\b/g, "2").replace(/\b(iii)\b/g, "3").replace(/\b(iv)\b/g, "4").replace(/[^a-z0-9]/g, " ").split(/\s+/).filter(w => w.length >= 2)
            const wTokens = new Set(tokenize(wTitle))
            if (wTokens.size > 0) {
                let maxOverlap = 0
                let tokenMatch = null
                for (const app of allApps) {
                    if (!app || !app.name) continue
                    const appTokens = tokenize(app.name)
                    let overlap = 0
                    for (const tok of appTokens) {
                        if (wTokens.has(tok)) overlap++
                    }
                    if (overlap >= 2 && overlap > maxOverlap) {
                        maxOverlap = overlap
                        tokenMatch = app
                    }
                }
                if (tokenMatch && maxOverlap >= 2) return tokenMatch
            }
        }

        return null
    }

    function iconForApp(rawAppId, t, windowTitle) {
        if (!rawAppId || rawAppId === "") return ""
        dockRoot.desktopEntriesTick
        const title = windowTitle || dockRoot.windowTitleOf(t)
        return dockRoot.memo("icon", String(rawAppId) + "\u0001" + title, () => dockRoot._iconForApp(rawAppId, t, title))
    }

    function _iconForApp(rawAppId, t, windowTitle) {

        function resolveIcon(iconName) {
            if (!iconName || typeof iconName !== "string") return ""
            return AppIcons.url(iconName)
        }

        const raw = String(rawAppId).trim()
        const rawLower = raw.toLowerCase()
        const title = windowTitle || (t ? (t.title || t.lastIpcObject?.title || t.lastIpcObject?.initialTitle) : "")

        // 1. Check pre-scanned game map directly
        const map = dockRoot.gameLauncherMap || {}
        const cleanRaw = raw.replace(/\.(exe|bin|x86_64|x86|x64|elf)$/i, "").trim()
        const cleanRawLower = cleanRaw.toLowerCase()
        const mapped = map[rawLower] || map[cleanRawLower + ".exe"] || map[cleanRawLower] || (title ? map[String(title).toLowerCase().trim()] : null)
        if (mapped && mapped.icon) {
            const p = resolveIcon(mapped.icon)
            if (p !== "") return p
        }

        // 2. Try matching a DesktopEntry
        const de = dockRoot.matchDesktopEntry(raw, title, t)
        if (de && de.icon) {
            const p = resolveIcon(de.icon)
            if (p !== "") return p
        }

        // 3. Direct icon name lookups
        let p = resolveIcon(raw)
        if (p !== "") return p
        p = resolveIcon(rawLower)
        if (p !== "") return p

        // 4. Steam App ID icon lookups: steam_app_123456 -> steam_icon_123456
        const steamMatch = raw.match(/^steam_app_(\d+)$/i)
        if (steamMatch) {
            const sid = steamMatch[1]
            p = resolveIcon("steam_icon_" + sid)
            if (p !== "") return p
            p = resolveIcon("steam")
            if (p !== "") return p
        }

        // 5. Clean .exe / binary extensions
        if (cleanRaw && cleanRaw !== raw) {
            p = resolveIcon(cleanRaw) || resolveIcon(cleanRawLower)
            if (p !== "") return p
            p = resolveIcon("lutris_" + cleanRawLower)
            if (p !== "") return p
        }

        // 6. Reverse-DNS segments (e.g. org.gnome.Nautilus -> Nautilus)
        const parts = raw.split(".")
        if (parts.length > 1) {
            const last = parts[parts.length - 1]
            p = resolveIcon(last) || resolveIcon(last.toLowerCase())
            if (p !== "") return p
        }

        // 7. Fallback for genuine game windows running under Wine/Proton/Lutris:
        // Ensures game windows never get discarded by isGenuineWindow()
        if (rawLower.endsWith(".exe") || rawLower === "wine") {
            p = resolveIcon("lutris") || resolveIcon("net.lutris.Lutris") || resolveIcon("wine")
            if (p !== "") return p
        }

        return ""
    }

    function hasProperIcon(rawAppId, t, windowTitle) {
        return dockRoot.iconForApp(rawAppId, t, windowTitle) !== ""
    }

    function isGenuineWindow(t) {
        if (!t) return false

        // 1. Must be in a valid workspace (1-8 or special:*)
        const workspaceId = Number(t.workspace?.id)
        const workspaceName = String(t.workspace?.name ?? "")
        const inValidWorkspace = (workspaceId >= 1 && workspaceId <= 8)
            || workspaceName.startsWith("special:")
        if (!inValidWorkspace) return false

        // 2. Hyprland IPC client data
        const ipc = t.lastIpcObject || {}

        // 3. Mapping & visibility in compositor
        if (ipc.mapped === false) return false
        if (ipc.hidden === true) return false

        // 4. Geometry / Size: Filter out 0x0, 1x1, or tiny helper dummy windows
        if (Array.isArray(ipc.size)) {
            const w = Number(ipc.size[0])
            const h = Number(ipc.size[1])
            if (!isNaN(w) && !isNaN(h) && (w <= 1 || h <= 1)) return false
        }

        // 5. Wayland parent / transient hierarchy
        // Child surfaces/dialogs attached to a parent window belong to that parent
        if (t.wayland && t.wayland.parent != null) return false

        // 6. Application class / ID
        const rawAppId = String(t.wayland?.appId || ipc.class || ipc.initialClass || "").trim()
        if (!rawAppId) return false

        const lowerAppId = rawAppId.toLowerCase()
        const ignoredAppIds = [
            "xwaylandvideobridge",
            "steamwebhelper",
            "hyprland-share-picker"
        ]
        if (ignoredAppIds.includes(lowerAppId)) return false

        // 7. Window title validation
        // Genuine windows must have a non-empty title.
        // Stray windows, dropdowns, popup menus, and tooltips have empty titles.
        const title = String(t.title || t.wayland?.title || ipc.title || "").trim()
        const initialTitle = String(ipc.initialTitle || "").trim()
        const effectiveTitle = title || initialTitle

        if (!effectiveTitle) return false

        const lowerTitle = effectiveTitle.toLowerCase()

        // Steam notification toasts are transient notification popups, not genuine windows
        if (lowerTitle.startsWith("notificationtoasts")) return false

        // Generic popup/menu titles
        if (lowerTitle === "menu" || lowerTitle === "popup" || lowerTitle === "dropdown") return false

        // Desktop overlay scripts
        if (lowerTitle === "ilgwg_desktop_gremlins.py") return false

        // 8. Proper icon existence check
        if (!dockRoot.hasProperIcon(rawAppId, t, effectiveTitle)) return false

        return true
    }

    // ------------------------------------------------------------------ pinned apps
    //
    // Dock layout, like macOS:   [ pinned apps ] | [ open windows ] | [ special workspace ]
    //   - pinned: one icon per app, always there, stable order (right-click any icon to pin / unpin)
    //   - open windows: every window of an app that isn't pinned, sorted by workspace as before
    //   - special workspace: windows living in special:* workspaces (scratchpads); minimized windows are parked
    //     on special:min too, but they stay on their app's icon
    // A separator is only drawn between two groups that both have something in them.
    //
    // Pins are saved as [{ id: "firefox", raw: "firefox" }]: `id` is the lower-cased window class
    // used for matching windows, `raw` is the original class used for icon lookup and launching.

    property var pinned: []

    function appKey(t) {
        if (!t) return ""
        const raw = String(t.wayland?.appId || t.lastIpcObject?.class || "").trim()
        const title = String(t.title || t.lastIpcObject?.title || t.lastIpcObject?.initialTitle || "").trim()

        // Match against known DesktopEntries (Steam / Lutris / Proton / native)
        const de = dockRoot.matchDesktopEntry(raw, title, t)
        if (de && de.id) {
            return String(de.id).toLowerCase().replace(/\.desktop$/, "")
        }

        // Check pre-scanned game map
        const rawLower = raw.toLowerCase()
        const cleanRaw = raw.replace(/\.(exe|bin|x86_64|x86|x64|elf)$/i, "").trim()
        const cleanRawLower = cleanRaw.toLowerCase()
        const map = dockRoot.gameLauncherMap || {}
        const mapped = map[rawLower] || map[cleanRawLower + ".exe"] || map[cleanRawLower] || (title ? map[title.toLowerCase().trim()] : null)
        if (mapped && mapped.desktopId) {
            return String(mapped.desktopId).toLowerCase().replace(/\.desktop$/, "")
        }

        return (cleanRaw || raw).toLowerCase()
    }

    function isSpecial(t) {
        return String(t?.workspace?.name ?? "").startsWith("special:")
    }

    function isMinimized(t) {
        return !!t && Desktop.isMinimized(t.address)
    }

    function isPinned(id) {
        if (!id) return false
        const clean = String(id).toLowerCase().replace(/\.desktop$/, "")
        return dockRoot.pinned.some(p => {
            const pClean = String(p.id || "").toLowerCase().replace(/\.desktop$/, "")
            return pClean === clean || p.id === id
        })
    }

    function pin(id, raw) {
        if (!id) return
        const clean = String(id).toLowerCase().replace(/\.desktop$/, "")
        if (dockRoot.isPinned(clean)) return
        const rawClean = raw ? String(raw).replace(/\.desktop$/, "") : clean
        if (!dockRoot.hasProperIcon(rawClean) && !dockRoot.hasProperIcon(raw || id)) return
        dockRoot.pinned = dockRoot.pinned.concat([{ id: clean, raw: rawClean }])
        dockRoot.savePins()
    }

    function unpin(id) {
        if (!id) return
        const clean = String(id).toLowerCase().replace(/\.desktop$/, "")
        dockRoot.pinned = dockRoot.pinned.filter(p => {
            const pClean = String(p.id || "").toLowerCase().replace(/\.desktop$/, "")
            return pClean !== clean && p.id !== id
        })
        dockRoot.savePins()
    }

    // ---- drag to reorder: a pin or an open app is picked up and shown as a ghost under the pointer; buildItems()
    // previews the drop by moving the dragged item (never removing it, so its handler keeps the grab).
    // A pin dragged up off the dock is removed on release. Pins and open apps cross the group edge both ways:
    // an open app dropped among the pins is pinned there, a running pin dropped among the open apps is unpinned
    // (previewed where its windows will sit). The edge has hysteresis so the item doesn't flip back and forth.
    property string dragKey: ""
    property string dragKind: ""
    property string dragId: ""
    property string dragRaw: ""
    property string dragIcon: ""
    property int dragIndex: -1
    property bool dragOut: false
    // the dragged item can change group: a pin needs a window to live among the open apps, an app needs an icon
    // that resolves without its window (what a pin is drawn from)
    property bool dragCanCross: false
    property real ghostX: 0
    property real ghostY: 0
    readonly property real cellStep: 60 // 56 px cell + 4 px spacing

    function visiblePins() {
        return dockRoot.pinned.filter(p => p && dockRoot.hasProperIcon(p.raw || p.id))
    }

    function dragBegin(cell) {
        dockWindowPicker.cancelPeek()
        dockWindowPicker.close()
        dockRoot.dragKind = cell.isPin ? "pin" : "app"
        dockRoot.dragId = cell.appKey
        let raw = cell.isPin ? String(cell.modelData.raw || cell.appKey)
            : (cell.entry?.id ? String(cell.entry.id).replace(/\.desktop$/, "") : cell.rawAppId)
        if (!cell.isPin && !dockRoot.hasProperIcon(raw))
            raw = dockRoot.hasProperIcon(cell.appKey) ? cell.appKey : ""
        dockRoot.dragRaw = raw
        dockRoot.dragCanCross = cell.isPin ? cell.running : raw !== "" && !dockRoot.isPinned(cell.appKey)
        dockRoot.dragIcon = cell.iconSource
        dockRoot.dragIndex = cell.isPin ? dockRoot.visiblePins().findIndex(p => String(p.id).toLowerCase() === cell.appKey) : -1
        dockRoot.dragOut = false
        dockRoot.dragKey = String(cell.modelData.key)
    }

    function dragMove(scenePos) {
        if (dockRoot.dragKey === "") return
        const g = dockMouseArea.mapFromItem(null, scenePos.x, scenePos.y)
        dockRoot.ghostX = g.x
        // the ghost stays inside the layer window (toolbar + margin + headroom)
        dockRoot.ghostY = Math.max(-dockMouseArea.y + 24, Math.min(dockMouseArea._visibleH - 28, g.y))
        const p = list.contentItem.mapFromItem(null, scenePos.x, scenePos.y)
        const t = toolbar.mapFromItem(null, scenePos.x, scenePos.y)
        const others = dockRoot.visiblePins().filter(q => q.id !== dockRoot.dragId).length
        // pin slots start after the launcher cell; slot i is centred at step * (i + 1) + 28
        const slot = Math.max(0, Math.min(others, Math.round((p.x - dockRoot.cellStep - 28) / dockRoot.cellStep)))
        if (dockRoot.dragKind === "pin")
            dockRoot.dragOut = t.y < -40
        // group edge: the last pin slot (others) spans [step * (others + 1), + 56). Outside the pins, the item
        // joins them once the pointer passes that slot's centre; inside, it leaves past the slot's right edge
        const lastSlot = dockRoot.cellStep * (others + 1)
        const inPins = !dockRoot.dragCanCross || p.x < lastSlot + (dockRoot.dragIndex >= 0 ? 56 : 28)
        dockRoot.dragIndex = inPins ? slot : -1
    }

    // abort: the grab was canceled (the button may still be down), so nothing is committed
    function dragEnd(abort) {
        if (dockRoot.dragKey === "") return
        // the order changes before the drag state clears, so the cells' offsets drop to 0 in the same frame as the
        // rows jump to their new places, with the view transitions off
        dockRoot.committing = true
        commitDone.restart()
        if (!abort)
            dockRoot.dragCommit()
        dockRoot.dragKey = ""
        dockRoot.dragOut = false
        dockRoot.dragIndex = -1
    }
    function dragCommit() {
        const kind = dockRoot.dragKind, id = dockRoot.dragId, raw = dockRoot.dragRaw
        const idx = dockRoot.dragIndex, out = dockRoot.dragOut
        if (kind === "pin" && (out || idx < 0)) {
            dockRoot.unpin(id)
            return
        }
        if (idx < 0) return
        const shown = dockRoot.visiblePins()
        const hidden = dockRoot.pinned.filter(p => !shown.includes(p))
        let order
        if (kind === "pin") {
            const me = shown.find(p => p.id === id)
            if (!me) return
            order = shown.filter(p => p !== me)
            order.splice(Math.min(idx, order.length), 0, me)
        } else {
            if (dockRoot.isPinned(id) || (!dockRoot.hasProperIcon(raw) && !dockRoot.hasProperIcon(id))) return
            order = shown.slice()
            order.splice(Math.min(idx, order.length), 0, { id: id, raw: raw })
        }
        dockRoot.pinned = order.concat(hidden)
        dockRoot.savePins()
    }

    function savePins() {
        savePinsProc.payload = JSON.stringify(dockRoot.pinned)
        savePinsProc.running = false
        savePinsProc.running = true
    }

    // $XDG_STATE_HOME/quickshell/dock-pinned.json (falls back to ~/.local/state/quickshell/).
    // Plain Processes on purpose: writing next to your shell files could trigger a hot reload.
    Process {
        id: loadPinsProc
        running: true
        command: ["sh", "-c", "cat \"${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/dock-pinned.json\" 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const arr = JSON.parse(text)
                    if (Array.isArray(arr))
                        dockRoot.pinned = arr.filter(p => p && typeof p.id === "string" && p.id.length > 0)
                } catch (e) {
                    // no file yet (first run) or unreadable: start with no pins
                }
            }
        }
    }

    Process {
        id: savePinsProc
        property string payload: "[]"
        command: ["sh", "-c", "d=\"${XDG_STATE_HOME:-$HOME/.local/state}/quickshell\"; mkdir -p \"$d\" && printf %s \"$1\" > \"$d/dock-pinned.json\"", "sh", payload]
    }

    // all non-special windows of an app (used by pinned icons); minimized ones count too, so an app whose
    // only window is parked keeps its running dot
    function windowsFor(id) {
        dockRoot.itemsTick
        dockRoot.wsTick
        const out = []
        for (let i = 0; i < dockModel.count; i++) {
            const t = dockModel.get(i).toplevelRef
            if (t && (!dockRoot.isSpecial(t) || dockRoot.isMinimized(t)) && dockRoot.isGenuineWindow(t) && dockRoot.appKey(t) === id)
                out.push(t)
        }
        return out
    }

    // preview: the order the dock would have if the held item were dropped now (only for dragShifts; the model
    // itself never changes during a drag)
    function buildItems(preview) {
        dockRoot.itemsTick
        dockRoot.wsTick
        dockRoot.desktopEntriesTick
        // a running pin dragged among the open apps is laid out as unpinned (its own item, keyed as a pin, takes
        // the app's place)
        const unpinKey = preview && dockRoot.dragKey !== "" && dockRoot.dragKind === "pin" && dockRoot.dragIndex < 0
            && !dockRoot.dragOut ? dockRoot.dragKey : ""
        const pins = dockRoot.pinned.filter(p => "pin:" + p.id !== unpinKey)
        const pinIds = new Set(pins.map(p => p.id))

        const left = []
        for (let i = 0; i < pins.length; i++) {
            const p = pins[i]
            if (dockRoot.hasProperIcon(p.raw || p.id)) {
                left.push({ key: "pin:" + p.id, kind: "pin", id: p.id, raw: p.raw })
            }
        }

        const unpinnedMap = new Map()
        const unpinnedKeys = []
        const right = []

        for (let i = 0; i < dockModel.count; i++) {
            const t = dockModel.get(i).toplevelRef
            if (!t || !dockRoot.isGenuineWindow(t)) continue
            const rawId = String(t.wayland?.appId || t.lastIpcObject?.class || "")
            const effectiveTitle = String(t.title || t.lastIpcObject?.title || t.lastIpcObject?.initialTitle || "").trim()
            if (!dockRoot.hasProperIcon(rawId, t, effectiveTitle)) continue

            if (dockRoot.isSpecial(t) && !dockRoot.isMinimized(t)) {
                right.push({ key: "win:" + t.address, kind: "win", toplevel: t })
            } else {
                const key = dockRoot.appKey(t)
                if (!pinIds.has(key)) {
                    if (unpinnedMap.has(key)) {
                        unpinnedMap.get(key).wins.push(t)
                    } else {
                        const item = {
                            key: "app:" + key,
                            kind: "app",
                            id: key,
                            raw: rawId,
                            toplevel: t,
                            wins: [t]
                        }
                        unpinnedMap.set(key, item)
                        unpinnedKeys.push(key)
                    }
                }
            }
        }

        const middle = unpinnedKeys.map(k => unpinnedMap.get(k))
        if (unpinKey !== "") {
            const at = middle.findIndex(x => "pin:" + x.id === unpinKey)
            const me = dockRoot.pinned.find(p => "pin:" + p.id === unpinKey)
            const item = me ? { key: unpinKey, kind: "pin", id: me.id, raw: me.raw } : null
            // its windows didn't make an open-app item: keep it in the list anyway, it holds the pointer grab
            if (item)
                at !== -1 ? middle.splice(at, 1, item) : middle.unshift(item)
        }

        // drag preview: move the dragged item to where it would land
        if (preview && dockRoot.dragKey !== "") {
            const dk = dockRoot.dragKey
            const li = left.findIndex(x => x.key === dk)
            if (li !== -1 && dockRoot.dragIndex >= 0) {
                const moved = left.splice(li, 1)[0]
                left.splice(Math.min(dockRoot.dragIndex, left.length), 0, moved)
            } else {
                const mi = middle.findIndex(x => x.key === dk)
                if (mi !== -1 && dockRoot.dragIndex >= 0) {
                    const moved = middle.splice(mi, 1)[0]
                    left.splice(Math.min(dockRoot.dragIndex, left.length), 0, moved)
                }
            }
        }

        const out = []
        // App Launcher anchor at far left
        out.push({ key: "launcher", kind: "launcher" })

        for (const p of left) out.push(p)

        if (left.length > 0 && middle.length > 0)
            out.push({ key: "sep:1", kind: "sep" })

        for (const m of middle) out.push(m)

        if ((left.length > 0 || middle.length > 0) && right.length > 0)
            out.push({ key: "sep:2", kind: "sep" })

        for (const r of right) out.push(r)

        // Downloads stack (macOS-like), always last
        if (Downloads.dir !== "") {
            if (out.length > 1)
                out.push({ key: "sep:3", kind: "sep" })
            out.push({ key: "stack", kind: "stack" })
        }

        return preview ? out : dockRoot.keepItems(out)
    }

    // ---- drag preview without touching the model: reordering ListView rows on every slot change stacked
    // interrupted move/displaced transitions (cells stranded on top of each other, Qt docs "Handling Interrupted
    // Animations") and made ScriptModel rewrite rows in place. Each cell slides by its offset to the previewed
    // slot instead; the drop commits the order once with the view transitions off (`committing`).
    property bool committing: false
    Timer {
        id: commitDone
        interval: 120
        onTriggered: dockRoot.committing = false
    }
    function itemWidth(it) {
        return it.kind === "sep" ? 8 : dockRoot.dragOut && it.key === dockRoot.dragKey ? 0 : 56
    }
    function slotXs(arr) {
        const m = {}
        let x = 0
        for (const it of arr) {
            m[it.key] = x
            x += dockRoot.itemWidth(it) + 4
        }
        return m
    }
    readonly property var dragShifts: {
        if (dockRoot.dragKey === "")
            return ({})
        const now = dockRoot.slotXs(dockRoot.items), then = dockRoot.slotXs(dockRoot.buildItems(true))
        const out = {}
        for (const k in now)
            out[k] = k in then ? then[k] - now[k] : 0
        return out
    }

    // Quickshell 0.3.2's ScriptModel only matches rows by `key` while the objects are identical; a fresh object
    // makes it overwrite every following row's modelData in place, so a held icon turned into a separator or
    // another app mid-drag and lost its press. Items that didn't change are handed back as the same object, so
    // the model moves rows instead. Mutated in place (like _memo), so reading it creates no binding dependency.
    readonly property var _itemCache: ({})
    function sameItem(a, b) {
        for (const k of ["kind", "id", "raw", "toplevel"])
            if (a[k] !== b[k]) return false
        const aw = a.wins ?? [], bw = b.wins ?? []
        return aw.length === bw.length && aw.every((w, i) => w === bw[i])
    }
    function keepItems(list) {
        const cache = dockRoot._itemCache
        const seen = new Set()
        const out = list.map(it => {
            seen.add(it.key)
            const old = cache[it.key]
            if (old && dockRoot.sameItem(old, it)) return old
            cache[it.key] = it
            return it
        })
        for (const k of Object.keys(cache))
            if (!seen.has(k)) delete cache[k]
        return out
    }

    readonly property var items: {
        dockRoot.itemsTick
        dockRoot.wsTick
        dockRoot.desktopEntriesTick
        dockRoot.pinned
        return dockRoot.buildItems()
    }

    property bool hasContent: dockRoot.items.length > 0

    // ---- actions
    function focusToplevel(t) {
        if (!t) return
        // a minimized window goes back to where it came from instead of showing its parking workspace
        if (dockRoot.isMinimized(t)) {
            Desktop.restore(dockRoot.normalizeAddress(String(t.address)))
            return
        }
        const active = dockRoot.activeWorkspace
        if (t.workspace && active && t.workspace.id !== active.id)
            t.workspace.activate()
        t.wayland?.activate()
    }

    // clicking a pinned app that's already focused cycles through its visible windows; when every window
    // is minimized, the one minimized last comes back
    function targetFor(all) {
        if (all.length === 0) return null
        const wins = all.filter(w => !dockRoot.isMinimized(w))
        if (wins.length === 0)
            return all.reduce((a, b) => Desktop.minimizedAt(b.address) > Desktop.minimizedAt(a.address) ? b : a)
        const ai = wins.findIndex(w => w.activated)
        if (ai !== -1) return wins[(ai + 1) % wins.length]
        const active = dockRoot.activeWorkspace
        const here = active ? wins.find(w => w.workspace && w.workspace.id === active.id) : null
        return here ?? wins[0]
    }

    function closeToplevel(t) {
        if (!t) return
        Hyprland.dispatch('hl.dsp.window.close({ window = "address:' + dockRoot.normalizeAddress(t.address) + '" })')
    }

    function launchApp(raw, id) {
        if (!raw && !id) return
        const targets = [raw, id].filter(x => !!x)
        for (const t of targets) {
            const clean = String(t).replace(/\.desktop$/, "")
            const e = DesktopEntries.byId(t) ?? DesktopEntries.byId(clean + ".desktop") ?? DesktopEntries.heuristicLookup(clean) ?? DesktopEntries.heuristicLookup(t)
            if (e) {
                e.execute()
                return
            }
        }
        if (raw) Quickshell.execDetached([String(raw).replace(/\.desktop$/, "")])
    }

    // ---- launch feedback: a pinned app that was started shows a loading shape until its first window maps
    // (or 10 s pass). Mutated in place, read through launchTick.
    readonly property var launching: ({})
    property int launchTick: 0
    function markLaunching(key) {
        if (!key) return
        dockRoot.launching[key] = Date.now()
        dockRoot.launchTick++
        launchSweep.start()
    }
    function isLaunching(key) {
        dockRoot.launchTick
        return !!key && dockRoot.launching[key] !== undefined
    }
    function settleLaunching() {
        const now = Date.now()
        let changed = false
        for (const k of Object.keys(dockRoot.launching)) {
            if (dockRoot.windowsFor(k).length > 0 || now - dockRoot.launching[k] > 10000) {
                delete dockRoot.launching[k]
                changed = true
            }
        }
        if (changed) dockRoot.launchTick++
        if (Object.keys(dockRoot.launching).length === 0) launchSweep.stop()
    }
    onItemsTickChanged: settleLaunching()
    Timer {
        id: launchSweep
        interval: 1000
        repeat: true
        onTriggered: dockRoot.settleLaunching()
    }

    function toggleLauncher() {
        if (dockRoot.launcher) {
            dockRoot.launcher.isOpenLauncher = !dockRoot.launcher.isOpenLauncher
        } else {
            Quickshell.execDetached(["qs", "ipc", "launcher", "toggle"])
        }
    }

    property real lastPinOpenTime: 0
    property int lastPinOpenIndex: -1
    property double lastAppPinActionTime: 0

    function openPin(index) {
        let pinIdx = 0
        if (typeof index === "number") {
            pinIdx = index - 1
        } else if (typeof index === "string" && index.toLowerCase() === "n") {
            pinIdx = 0
        } else {
            pinIdx = parseInt(index, 10) - 1
        }
        const pins = dockRoot.pinned.filter(p => p && dockRoot.hasProperIcon(p.raw || p.id))
        if (isNaN(pinIdx) || pinIdx < 0 || pinIdx >= pins.length) return

        const now = Date.now()
        if (now - dockRoot.lastPinOpenTime < 250 && dockRoot.lastPinOpenIndex === pinIdx) {
            return
        }
        dockRoot.lastPinOpenTime = now
        dockRoot.lastPinOpenIndex = pinIdx

        const p = pins[pinIdx]
        if (!p) return

        dockWindowPicker.close()
        const wins = dockRoot.windowsFor(p.id)
        if (wins.length === 0) {
            dockRoot.markLaunching(p.id)
            dockRoot.launchApp(p.raw, p.id)
        } else {
            dockRoot.focusToplevel(dockRoot.targetFor(wins))
        }
    }

    property real dockHeight: 64
    property real bottomMargin: 8
    property real hoverHeadroom: 56 // room above the toolbar for tooltips; input is limited by the mask, not this
    property real hoverRegionHeight: 2
    property bool dockPinned: false
    property bool hoverToReveal: true

    // desktop mode keeps the dock up (it holds the minimized windows), then the old choice comes back
    property bool pinnedBeforeDesktop: false
    readonly property bool desktopMode: Desktop.active
    readonly property real reserve: dockPinned ? dockHeight + bottomMargin : 0
    onReserveChanged: Desktop.dockReserve = reserve
    onDesktopModeChanged: {
        if (desktopMode) {
            pinnedBeforeDesktop = dockPinned
            dockPinned = true
        } else {
            dockPinned = pinnedBeforeDesktop
        }
    }
    readonly property bool hasActiveWorkspaceWindows: {
        dockRoot.wsTick
        if (!dockRoot.activeWorkspace) return false
        for (let i = 0; i < dockModel.count; i++) {
            const item = dockModel.get(i)
            const t = item.toplevelRef
            if (t && t.workspace && t.workspace.id === dockRoot.activeWorkspace.id) {
                return true
            }
        }
        return false
    }

    readonly property bool hasActiveWindow: hasActiveWorkspaceWindows && (ToplevelManager.activeToplevel?.activated ?? false)

    onHasActiveWindowChanged: {
        if (!hasActiveWindow) {
            dockKeyHandler.forceActiveFocus()
        }
    }

    readonly property bool isHovered: (dockMouseArea && dockMouseArea.containsMouse) || (dockHover && dockHover.hovered)

    // files dragged in from another app (a file manager): the hidden dock comes up while they hover its strip,
    // and the icon under them lifts if its app opens files (Exec has %f/%F/%u/%U, which gtk-launch fills in)
    // Qt's own state, so the dock can't stay up after a drag that ended without a leave
    readonly property bool dropHover: dockDrop.containsDrag
    property string dropKey: ""
    function dropTarget(area, x, y) {
        const p = area.mapToItem(list, x, y)
        const c = list.itemAt(p.x + list.contentX, p.y + list.contentY)
        return c && c.takesFiles ? c : null
    }
    function dropUrlsOk(c, urls) {
        return urls.length > 0 && urls.every(u => String(u).startsWith("file://") || c.takesUrls)
    }
    function dropTrack(area, drag) {
        const c = dockRoot.dropTarget(area, drag.x, drag.y)
        const ok = !!c && dockRoot.dropUrlsOk(c, Array.from(drag.urls))
        dockRoot.dropKey = ok ? String(c.modelData.key) : ""
        list.hoverIndex = ok ? c.index : -1
    }
    function dropEnd() {
        dockRoot.dropKey = ""
        list.hoverIndex = -1
    }
    function dropOpen(area, drop) {
        const c = dockRoot.dropTarget(area, drop.x, drop.y)
        const urls = Array.from(drop.urls).map(u => String(u))
        dockRoot.dropEnd()
        if (!c || !dockRoot.dropUrlsOk(c, urls))
            return
        // always a copy: a file manager offering "move" must never delete the source
        drop.dropAction = Qt.CopyAction
        drop.accept()
        if (c.isPin && !c.running)
            dockRoot.markLaunching(c.appKey)
        Quickshell.execDetached(["gtk-launch", String(c.entry.id).replace(/\.desktop$/, "")].concat(urls))
    }

    readonly property bool shouldReveal: dockRoot.dockPinned
        || (dockRoot.hoverToReveal && dockRoot.isHovered)
        || dockWindowPicker.isOpen
        || dockRoot.dragKey !== ""
        || dockRoot.dropHover
        || (dockRoot.launcher && dockRoot.launcher.isOpenLauncher)
        || !dockRoot.hasActiveWindow

    property bool expanded: shouldReveal

    onShouldRevealChanged: {
        if (!shouldReveal) dockWindowPicker.close()
    }

    DockWindowPicker {
        id: dockWindowPicker
        dockRoot: dockRoot
        lookWindow: quickLookWin
    }

    // Quick Look for the Downloads stack (Space on a tile): a card left of the stack, bottom-aligned with it,
    // growing out of the side that faces it. Keys stay with the stack; this window only takes the pointer.
    PanelWindow {
        id: quickLookWin
        readonly property var file: dockWindowPicker.lookFile
        WlrLayershell.namespace: "quickshell:quicklook"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        visible: stackLook.active
        mask: Region { item: stackLook }

        QuickLook {
            id: stackLook
            readonly property real stackLeft: dockWindowPicker.margins.left + 16
            readonly property bool roomLeft: stackLeft - 12 - width >= 16
            width: 560
            height: Math.min(520, quickLookWin.height - 160)
            // beside the stack; when there is no room on its left it goes to the right
            x: roomLeft ? stackLeft - 12 - width : stackLeft + dockWindowPicker.implicitWidth - 32 + 12
            y: quickLookWin.height - dockRoot.dockHeight - dockRoot.bottomMargin - 4 - height
            from: roomLeft ? 1 : -1
            shown: quickLookWin.file !== null
            // the last file stays while the card folds away
            Binding on path { when: quickLookWin.file !== null; value: quickLookWin.file?.path ?? ""; restoreMode: Binding.RestoreNone }
            Binding on isDir { when: quickLookWin.file !== null; value: !!quickLookWin.file?.isDir; restoreMode: Binding.RestoreNone }
            revealKeys: ""
            closeKeys: "Space"
            onOpenRequested: dockWindowPicker.openDownload(quickLookWin.file)
            onRevealRequested: {
                dockWindowPicker.close();
                if (quickLookWin.file && quickLookWin.file.path)
                    Paths.showInFiles(quickLookWin.file.path);
                else
                    Downloads.openFolder();
            }
            onCloseRequested: dockWindowPicker.looking = false
        }
    }

    PanelWindow {
        id: realDock
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "quickshell:dock"
        // away on a TV game's workspace (Modules/TvGameUnderlay)
        visible: !Tv.gameWs
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
        implicitHeight: dockRoot.dockHeight + dockRoot.bottomMargin + dockRoot.hoverHeadroom
        // no exclusive zone: one would also push every other layer surface (the desktop widgets) out of the
        // dock's strip. The pinned dock's height goes to Desktop instead, which keeps windows clear of it.
        exclusiveZone: 0
        color: "transparent"
        anchors { bottom: true; left: true; right: true }
        mask: Region { item: dockMouseArea }

        IpcHandler {
            target: "dock"
            function toggle(): void { dockRoot.dockPinned = !dockRoot.dockPinned; }
            function pin(appId: string): void { dockRoot.pin(appId.toLowerCase(), appId); }
            function unpin(appId: string): void { dockRoot.unpin(appId.toLowerCase()); }
            function openPin(index: int): void { dockRoot.openPin(index); }
        }

        Item {
            id: dockKeyHandler
            anchors.fill: parent
            focus: true
            Keys.onPressed: event => {
                if (!(event.modifiers & Qt.AltModifier))
                    return;
                const n = event.key >= Qt.Key_1 && event.key <= Qt.Key_9 ? event.key - Qt.Key_1 + 1 : event.key === Qt.Key_0 ? 10 : event.key === Qt.Key_N ? 1 : -1;
                if (n > 0) {
                    dockRoot.openPin(n);
                    event.accepted = true;
                }
            }
        }

        // Alt+1…9, Alt+0, Alt+N open pinned apps while the desktop is focused
        Repeater {
            model: ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "N"]
            delegate: Item {
                required property string modelData
                Shortcut {
                    sequence: "Alt+" + parent.modelData
                    enabled: !dockRoot.hasActiveWindow || dockKeyHandler.activeFocus
                    onActivated: dockRoot.openPin(parent.modelData === "0" ? 10 : parent.modelData === "N" ? 1 : Number(parent.modelData))
                }
            }
        }

        MouseArea {
            id: dockMouseArea
            // Extra bottom skirt so expressive upward overshoot never lifts the input mask off the bottom
            // screen edge (which would otherwise drop containsMouse and bounce the dock in a loop).
            readonly property real _skirt: 16
            readonly property real _visibleH: dockRoot.dockHeight + dockRoot.bottomMargin
            height: _visibleH + _skirt
            width: Math.max(toolbar.width + 48, 360)
            anchors.horizontalCenter: parent.horizontalCenter
            // slides down out of the window when hidden, leaving a thin hover strip (100 Hz SpringValue)
            readonly property real targetY: realDock.implicitHeight - _visibleH + (dockRoot.shouldReveal ? 0 : dockRoot.hoverToReveal ? _visibleH - dockRoot.hoverRegionHeight : _visibleH + 1)
            SpringValue {
                id: dockYSpring
                target: dockMouseArea.targetY
                stiffness: dockRoot.shouldReveal ? 380 : 700
                ratio: dockRoot.shouldReveal ? 0.8 : 0.9
            }
            y: dockYSpring.value
            hoverEnabled: true
            onPressed: mouse => {
                dockKeyHandler.forceActiveFocus();
                mouse.accepted = false;
            }

            // one drop area for the whole dock (nested ones hand the drag back and forth, which would flicker
            // the reveal); the cell under the drag is looked up instead. The drag is always accepted while over the
            // dock: it enters through the strip below the icons, and refusing it there stops every later
            // move/leave/drop. Whether anything opens is decided on drop
            DropArea {
                id: dockDrop
                anchors.fill: parent
                keys: ["text/uri-list"]
                onEntered: drag => dockRoot.dropTrack(this, drag)
                onPositionChanged: drag => dockRoot.dropTrack(this, drag)
                onExited: dockRoot.dropEnd()
                onDropped: drop => dockRoot.dropOpen(this, drop)
            }

            // drag ghost: the picked-up icon under the pointer; held up off the dock it shrinks and shows a remove badge
            Item {
                id: dragGhost
                z: 10
                width: 48
                height: 48
                x: dockRoot.ghostX - width / 2
                y: dockRoot.ghostY - height / 2
                readonly property bool shown: dockRoot.dragKey !== ""
                opacity: shown ? (dockRoot.dragOut ? 0.7 : 1) : 0
                visible: opacity > 0
                SpringValue {
                    id: ghostScaleSpring
                    target: !dragGhost.shown ? 0.8 : dockRoot.dragOut ? 0.7 : 1.15
                    stiffness: 800
                    ratio: 0.6
                }
                scale: ghostScaleSpring.value
                Behavior on opacity { Fade {} }
                Image {
                    anchors.fill: parent
                    sourceSize: Qt.size(96, 96)
                    fillMode: Image.PreserveAspectFit
                    source: dockRoot.dragIcon
                }
                Rectangle {
                    x: parent.width - 14
                    y: -4
                    width: 20
                    height: 20
                    radius: Motion.shapeFull
                    color: Colors.error
                    SpringValue {
                        id: ghostRmSpring
                        target: dockRoot.dragOut ? 1 : 0
                        stiffness: 800
                        ratio: 0.6
                    }
                    scale: ghostRmSpring.value
                    Icon {
                        anchors.centerIn: parent
                        name: "remove"
                        size: 16
                        color: Colors.on_error
                    }
                }
            }

            Elevation {
                anchors.fill: toolbar
                radius: toolbar.radius
                level: 3
                visible: toolbar.visible
            }

            // M3 Expressive floating toolbar: 64px, full corners, surface-container
            Rectangle {
                id: toolbar
                opacity: dockRoot.hasContent ? 1 : 0
                visible: opacity > 0
                Behavior on opacity { Fade {} }
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: dockRoot.bottomMargin + dockMouseArea._skirt
                readonly property real targetW: Math.min(list.contentWidth + 16, 1880)
                property bool _wSeeded: false
                SpringValue {
                    id: toolbarWSpring
                    stiffness: 380
                    ratio: 0.8
                }
                onTargetWChanged: {
                    if (!_wSeeded && targetW > 16) {
                        _wSeeded = true
                        toolbarWSpring.jump(targetW)
                    } else {
                        toolbarWSpring.target = targetW
                    }
                }
                width: Math.max(0, toolbarWSpring.value)
                height: dockRoot.dockHeight
                radius: height / 2
                color: Colors.surface_container

                HoverHandler { id: dockHover }

                // right-click on empty toolbar space toggles pinning the dock open
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: point => {
                        if (Date.now() - dockRoot.lastAppPinActionTime < 300)
                            return;
                        const p = toolbar.mapToItem(list, point.position.x, point.position.y);
                        if (!list.itemAt(p.x + list.contentX, p.y + list.contentY))
                            dockRoot.dockPinned = !dockRoot.dockPinned;
                    }
                }

                ListView {
                    id: list
                    anchors.centerIn: parent
                    width: Math.min(contentWidth, toolbar.width - 16)
                    height: parent.height
                    orientation: ListView.Horizontal
                    spacing: 4
                    interactive: contentWidth > width && dockRoot.dragKey === ""
                    boundsBehavior: Flickable.StopAtBounds
                    model: ScriptModel {
                        values: dockRoot.items
                        objectProp: "key"
                        comparisonMode: ObjectComparison.Identity
                    }
                    // ---- gliding focus dot (macOS-like): a small primary dot under the focused app that springs
                    // along the dock when focus moves, its two edges on different springs so it stretches as it travels
                    property string focusKey: ""
                    property real focusX: 0
                    property int hoverIndex: -1
                    property bool blobReady: false
                    // focus is "gone" only after a short grace: switching apps can drop the old cell's focus a moment
                    // before the new one takes it, and that blink must not reset the glide into a jump
                    property bool focusShown: false
                    readonly property real dotSize: 5
                    // dots' centre line: 5 px above the toolbar's bottom, clear of the 40 px icon (bottom at 52)
                    readonly property real dotLine: height - 5

                    function glideTo(x) {
                        const l = x + 28 - dotSize / 2;
                        focusGone.stop();
                        focusShown = true;
                        if (!blobReady) {
                            leftE.jump(l);
                            rightE.jump(l + dotSize);
                            blobReady = true;
                            return;
                        }
                        // the leading edge runs ahead on the fast spring, the trailing one follows: the dot stretches
                        const right = l > leftE.target;
                        leftE.stiffness = right ? 380 : 800;
                        rightE.stiffness = right ? 800 : 380;
                        leftE.target = l;
                        rightE.target = l + dotSize;
                    }
                    onFocusXChanged: if (focusKey !== "") glideTo(focusX)
                    onFocusKeyChanged: {
                        if (focusKey === "")
                            focusGone.restart();
                        else
                            glideTo(focusX);
                    }
                    Timer {
                        id: focusGone
                        interval: 250
                        onTriggered: {
                            list.focusShown = false;
                            list.blobReady = false;
                        }
                    }
                    SpringValue { id: leftE; ratio: 0.8 }
                    SpringValue { id: rightE; ratio: 0.8 }
                    Rectangle {
                        id: blob
                        parent: list.contentItem
                        x: leftE.value
                        width: Math.max(list.dotSize, rightE.value - leftE.value)
                        height: list.dotSize
                        y: list.dotLine - height / 2
                        radius: height / 2
                        color: Colors.primary
                        SpringValue {
                            id: blobScaleSpring
                            target: list.focusShown ? 1 : 0
                            stiffness: 380
                            ratio: 0.8
                        }
                        scale: blobScaleSpring.value
                        opacity: list.focusShown ? 1 : 0
                        Behavior on opacity { Fade {} }
                    }

                    // off for a drop: the cells already sit where the drop puts them (dragShifts)
                    move: Transition {
                        enabled: !dockRoot.committing
                        NumberAnimation { properties: "x"; duration: Motion.expressiveDefaultSpatialDuration; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.expressiveDefaultSpatial }
                    }
                    displaced: Transition {
                        enabled: !dockRoot.committing
                        NumberAnimation { properties: "x"; duration: Motion.expressiveDefaultSpatialDuration; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.expressiveDefaultSpatial }
                    }
                    add: Transition {
                        NumberAnimation { property: "scale"; from: 0.5; to: 1; duration: Motion.expressiveDefaultSpatialDuration; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.expressiveDefaultSpatial }
                        Fade { property: "opacity"; from: 0; to: 1 }
                    }

                    delegate: Item {
                        id: cell
                        required property var modelData
                        required property int index

                        readonly property bool isLauncher: modelData.kind === "launcher"
                        readonly property bool isSep: modelData.kind === "sep"
                        readonly property bool isPin: modelData.kind === "pin"
                        readonly property bool isApp: modelData.kind === "app"
                        readonly property bool isWin: modelData.kind === "win"
                        readonly property bool isStack: modelData.kind === "stack"
                        readonly property var tl: isWin || isApp ? modelData.toplevel : null

                        readonly property string rawAppId: {
                            if (isLauncher) return "";
                            if (isPin || isApp) return String(modelData.raw || modelData.id || "");
                            return String(tl?.wayland?.appId || tl?.lastIpcObject?.class || "");
                        }
                        readonly property string appKey: {
                            if (isLauncher) return "";
                            if (isStack) return "downloads-stack";
                            if (isPin || isApp) return String(modelData.id || "").toLowerCase();
                            return tl ? dockRoot.appKey(tl) : rawAppId.toLowerCase();
                        }
                        readonly property string iconSource: {
                            if (isLauncher || isSep || isStack) return "";
                            if (isPin) return dockRoot.iconForApp(modelData.raw || appKey);
                            return dockRoot.iconForApp(rawAppId, tl, tl?.title);
                        }
                        readonly property bool hasIcon: isLauncher || isSep || isStack || iconSource !== ""
                        readonly property var entry: {
                            dockRoot.desktopEntriesTick;
                            if (isLauncher || isSep || isStack) return null;
                            if (isPin) {
                                const raw = modelData.raw || appKey;
                                return DesktopEntries.byId(raw) ?? DesktopEntries.byId(raw + ".desktop") ?? DesktopEntries.byId(appKey) ?? DesktopEntries.byId(appKey + ".desktop") ?? DesktopEntries.heuristicLookup(raw) ?? DesktopEntries.heuristicLookup(appKey);
                            }
                            return dockRoot.matchDesktopEntry(rawAppId, tl?.title, tl);
                        }

                        // windows this icon stands for (all of the app's windows for pinned / grouped apps)
                        readonly property var wins: isPin || isApp ? dockRoot.windowsFor(appKey) : (tl ? [tl] : [])
                        readonly property bool running: wins.length > 0
                        readonly property bool activated: wins.some(w => w.activated)
                        readonly property bool urgent: wins.some(w => w.urgent)
                        // the app's own count / progress (LauncherEntry), else its unread notifications; pins too,
                        // since chat apps keep counting from the tray with no window open
                        readonly property var badgeKeys: [entry?.id ?? "", appKey, rawAppId, entry?.name ?? ""]
                        readonly property var badge: isLauncher || isSep || isStack ? ({ count: 0, progress: -1 }) : AppBadges.forKeys(badgeKeys)
                        readonly property bool launching: isPin && !running && dockRoot.isLaunching(appKey)
                        // dropped files: the app opens local files (%f %F %u %U), web links only with %u %U
                        readonly property bool takesFiles: !!entry && /%[fFuU]/.test(String(entry.execString ?? ""))
                        readonly property bool takesUrls: !!entry && /%[uU]/.test(String(entry.execString ?? ""))
                        readonly property bool dropping: dockRoot.dropKey !== "" && dockRoot.dropKey === String(modelData.key)
                        readonly property bool canPin: !isSep && !isPin && !isLauncher && !isStack && rawAppId !== "" && !dockRoot.isSpecial(tl) && hasIcon
                        readonly property var activeWin: wins.find(w => w.activated) ?? null
                        readonly property string appName: {
                            if (isLauncher) return "Apps";
                            if (isStack) return "Downloads";
                            const name = entry?.name;
                            if (name) return name;
                            const clean = rawAppId.replace(/\.(exe|bin|x86_64|x86|x64|elf)$/i, "");
                            return clean ? clean.charAt(0).toUpperCase() + clean.slice(1) : "Application";
                        }
                        readonly property string title: activated && activeWin && activeWin.title ? activeWin.title : appName
                        // every window on another workspace: shown dimmed
                        readonly property bool ghost: {
                            dockRoot.wsTick;
                            if (isLauncher || !running || activated) return false;
                            const active = dockRoot.activeWorkspace;
                            return !!active && wins.every(w => w.workspace && w.workspace.id !== active.id);
                        }

                        // the focused cell tells the list where the blob should be
                        function publish() {
                            if (activated) {
                                list.focusX = x;
                                list.focusKey = String(modelData.key);
                            } else if (list.focusKey === String(modelData.key)) {
                                list.focusKey = "";
                            }
                        }
                        onActivatedChanged: {
                            publish();
                            if (activated)
                                AppBadges.clearNotes(badgeKeys);
                        }
                        onXChanged: if (activated) publish()
                        Component.onCompleted: if (activated) publish()

                        // drag preview: slide to the slot this item would take if the held one were dropped now;
                        // a drop snaps it back to 0 in the frame the rows take their new places (dragEnd)
                        readonly property real dragShift: dockRoot.dragShifts[modelData.key] ?? 0
                        onDragShiftChanged: {
                            if (dockRoot.dragKey === "")
                                shiftSpring.jump(0);
                            else
                                shiftSpring.target = dragShift;
                        }
                        SpringValue {
                            id: shiftSpring
                            stiffness: 700
                            ratio: 0.85
                        }
                        transform: Translate { x: shiftSpring.value }

                        // groups sit 16 px apart (4 + 8 + 4), no divider (m3e/layout.md toolbar rule)
                        readonly property bool dragged: dockRoot.dragKey !== "" && dockRoot.dragKey === String(modelData.key)
                        // a pin dragged up off the dock gives its slot back while it is held there
                        readonly property real targetCellW: isSep ? 8 : !visible || (dragged && dockRoot.dragOut) ? 0 : 56
                        SpringValue {
                            id: cellWSpring
                            stiffness: 800
                            ratio: 0.6
                            Component.onCompleted: jump(cell.targetCellW)
                        }
                        onTargetCellWChanged: {
                            if (cell.dragged)
                                cellWSpring.target = targetCellW
                            else
                                cellWSpring.jump(targetCellW)
                        }
                        width: Math.max(0, cellWSpring.value)
                        height: list.height
                        visible: isLauncher || isSep || isStack || (hasIcon && (isPin || isApp || dockRoot.isGenuineWindow(tl)))

                        // launcher: the toolbar's paired filled button; square while the launcher is open
                        IconButton {
                            opacity: cell.isLauncher ? 1 : 0
                            visible: opacity > 0
                            Behavior on opacity { Fade {} }
                            anchors.centerIn: parent
                            size: "m"
                            style: "filled"
                            icon: "apps"
                            checkable: true
                            checked: !!dockRoot.launcher && dockRoot.launcher.isOpenLauncher
                            // filled toggle would drop to surface-container when unchecked; keep primary
                            color: Colors.primary
                            contentColor: Colors.on_primary
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onHoveredChanged: {
                                if (hovered)
                                    list.hoverIndex = cell.index;
                                else if (list.hoverIndex === cell.index)
                                    list.hoverIndex = -1;
                                // the launcher builds while the pointer rests here, so the click opens it without a hitch
                                if (hovered && cell.isLauncher && dockRoot.launcher && dockRoot.launcher.prewarm)
                                    dockRoot.launcher.prewarm();
                            }
                            onClicked: mouse => {
                                if (mouse.button === Qt.RightButton) {
                                    dockRoot.lastAppPinActionTime = Date.now();
                                    dockRoot.dockPinned = !dockRoot.dockPinned;
                                } else {
                                    dockWindowPicker.close();
                                    dockRoot.toggleLauncher();
                                }
                            }
                            Tooltip { text: "App launcher"; keys: "Super" }
                        }

                        // app: focused app sits in a secondary-container (selected) shape
                        Clickable {
                            id: appButton
                            visible: !cell.isLauncher && !cell.isSep
                            anchors.centerIn: parent
                            width: 56
                            height: 56
                            restRadius: height / 2
                            pressedRadius: Motion.shapeMedium
                            color: "transparent"
                            contentColor: Colors.on_surface
                            // the picked-up icon travels as the ghost; its slot stays as the gap it will drop into
                            opacity: cell.dragged ? 0 : cell.ghost && !hovered ? 0.6 : 1
                            Behavior on opacity { Fade {} }
                            acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                            // during a drag the icons slide under the held one and Qt still hovers them: no feedback
                            // on any of them, the ghost is the only thing that reacts
                            tactile: dockRoot.dragKey === ""
                            hoverPlate: !cell.isStack
                            onClicked: mouse => {
                                if (appButton.dragMoved)
                                    return;
                                if (cell.isStack) {
                                    if (mouse.button !== Qt.MiddleButton)
                                        dockWindowPicker.stackFor(cell);
                                } else if (mouse.button === Qt.MiddleButton) {
                                    dockRoot.closeToplevel(cell.isWin ? cell.tl : (cell.activeWin ?? cell.wins.find(w => !dockRoot.isMinimized(w)) ?? cell.wins[0]));
                                } else if (mouse.button === Qt.RightButton) {
                                    dockRoot.lastAppPinActionTime = Date.now();
                                    dockWindowPicker.menuFor(cell);
                                } else if (cell.isPin && !cell.running) {
                                    dockWindowPicker.close();
                                    if (cell.launching)
                                        return;
                                    dockRoot.markLaunching(cell.appKey);
                                    dockRoot.launchApp(cell.rawAppId, cell.appKey);
                                } else if ((cell.isPin || cell.isApp) && cell.wins.length > 1) {
                                    dockWindowPicker.toggleFor(cell);
                                } else {
                                    dockWindowPicker.close();
                                    dockRoot.focusToplevel(cell.isWin ? cell.tl : cell.wins[0]);
                                }
                            }

                            // drag to reorder, tracked in Clickable's own MouseArea (a DragHandler stacked on top of it
                            // ate plain left clicks): past the threshold the press becomes a drag and its click is dropped
                            property point pressPos
                            property bool dragArmed: false
                            property bool dragMoved: false
                            Connections {
                                target: appButton.mouseArea
                                function onPressed(mouse) {
                                    appButton.dragMoved = false;
                                    appButton.dragArmed = mouse.button === Qt.LeftButton && (cell.isPin || cell.isApp);
                                    appButton.pressPos = Qt.point(mouse.x, mouse.y);
                                }
                                function onPositionChanged(mouse) {
                                    if (!appButton.dragArmed)
                                        return;
                                    const scene = appButton.mouseArea.mapToItem(null, mouse.x, mouse.y);                                    if (!appButton.dragMoved) {
                                        if (Math.hypot(mouse.x - appButton.pressPos.x, mouse.y - appButton.pressPos.y) < Qt.styleHints.startDragDistance)
                                            return;
                                        appButton.dragMoved = true;
                                        appButton.mouseArea.preventStealing = true;
                                        dockRoot.dragBegin(cell);
                                    }
                                    dockRoot.dragMove(scene);
                                }
                                function onReleased(mouse) {
                                    appButton.dragArmed = false;
                                    appButton.mouseArea.preventStealing = false;
                                    if (appButton.dragMoved)
                                        dockRoot.dragEnd(false);
                                }
                                // a stolen grab is not a drop: put everything back
                                function onCanceled() {
                                    appButton.dragArmed = false;
                                    appButton.mouseArea.preventStealing = false;
                                    if (appButton.dragMoved)
                                        dockRoot.dragEnd(true);
                                    appButton.dragMoved = false;
                                }
                            }
                            // the held icon stays hovered through the drag while the others' leaves clear
                            // hoverIndex, so after a drop the icon under the pointer would get no wave until it moved
                            onTactileChanged: if (tactile && hovered) list.hoverIndex = cell.index

                            // hover: a wave through the neighbours; the hovered icon grows and lifts most, and press
                            // squishes it flat before the overshooting spring throws it back
                            onHoveredChanged: {
                                if (hovered)
                                    list.hoverIndex = cell.index;
                                else if (list.hoverIndex === cell.index)
                                    list.hoverIndex = -1;
                                // a single-window icon peeks its window after a short rest
                                if (hovered && cell.wins.length === 1 && dockRoot.dragKey === "")
                                    dockWindowPicker.peekSoon(cell);
                                else if (!hovered)
                                    dockWindowPicker.peekLeave(cell);
                            }
                            onPressedChanged: if (pressed) dockWindowPicker.cancelPeek()
                            readonly property int hoverDist: list.hoverIndex < 0 || !tactile ? 99 : Math.abs(cell.index - list.hoverIndex)
                            SpringValue {
                                id: iconScaleSpring
                                target: (appButton.pressed && appButton.tactile ? 0.8 : appButton.hoverDist === 0 ? 1.25 : appButton.hoverDist === 1 ? 1.1 : appButton.hoverDist === 2 ? 1.03 : 1) * (cell.launching ? 0.75 : 1)
                                stiffness: 800
                                ratio: 0.6
                            }
                            SpringValue {
                                id: liftSpring
                                target: appButton.pressed && appButton.tactile ? 0 : appButton.hoverDist === 0 ? -8 : appButton.hoverDist === 1 ? -3 : 0
                                stiffness: 800
                                ratio: 0.6
                            }
                            readonly property real iconScale: iconScaleSpring.value
                            readonly property real lift: liftSpring.value

                            // urgent: gentle spring bounce + error badge (CPU-gated on visible window)
                            property real bounce: 0
                            SequentialAnimation on bounce {
                                running: cell.urgent && realDock.visible
                                loops: Animation.Infinite
                                // the window was focused mid-hop: it lands instead of snapping down
                                onRunningChanged: {
                                    if (running)
                                        bounceRest.stop();
                                    else if (appButton.bounce !== 0 && !arriveHop.running)
                                        bounceRest.restart();
                                }
                                NumberAnimation { to: -6; duration: Motion.expressiveFastSpatialDuration; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.expressiveFastSpatial }
                                NumberAnimation { to: 0; duration: Motion.expressiveDefaultSpatialDuration; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.expressiveDefaultSpatial }
                                PauseAnimation { duration: 600 }
                            }

                            NumberAnimation {
                                id: bounceRest
                                target: appButton
                                property: "bounce"
                                to: 0
                                duration: Motion.expressiveDefaultSpatialDuration
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: Motion.expressiveDefaultSpatial
                            }
                            // a new download hops the stack once, like the macOS Downloads stack
                            SequentialAnimation {
                                id: arriveHop
                                onStarted: bounceRest.stop()
                                NumberAnimation { target: appButton; property: "bounce"; to: -10; duration: Motion.expressiveFastSpatialDuration; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.expressiveFastSpatial }
                                NumberAnimation { target: appButton; property: "bounce"; to: 0; duration: Motion.expressiveDefaultSpatialDuration; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.expressiveDefaultSpatial }
                            }
                            Connections {
                                target: cell.isStack ? Downloads : null
                                function onNewestChanged() {
                                    if (Downloads.unseen)
                                        arriveHop.restart();
                                }
                            }

                            // launching: the expressive loading shape turns behind the shrunken icon until the window maps
                            LoadingIndicator {
                                anchors.centerIn: parent
                                anchors.verticalCenterOffset: appButton.lift
                                width: 48
                                height: 48
                                color: Colors.primary_container
                                opacity: cell.launching ? 1 : 0
                                visible: opacity > 0
                                SpringValue {
                                    id: launchScaleSpring
                                    target: cell.launching ? 1 : 0.5
                                    stiffness: 380
                                    ratio: 0.8
                                }
                                scale: launchScaleSpring.value
                                Behavior on opacity { Fade {} }
                            }

                            Image {
                                id: appIcon
                                anchors.centerIn: parent
                                anchors.verticalCenterOffset: appButton.bounce + appButton.lift
                                width: 40
                                height: 40
                                scale: appButton.iconScale
                                transformOrigin: Item.Bottom
                                sourceSize: Qt.size(80, 80)
                                fillMode: Image.PreserveAspectFit
                                source: cell.iconSource

                                // Downloads stack: a tonal circle with the download glyph; the newest file shows through when it
                                // is a picture, cross-fading as new ones land
                                ShapeIcon {
                                    id: stackFan
                                    visible: cell.isStack
                                    anchors.fill: parent
                                    // shape = state, never hover (docs/m3e/components.md, cards): open = a fan whose square corner
                                    // (bottom-right at -90) is where the grid grows from; unseen arrivals = a still soft burst
                                    shape: dockWindowPicker.isOpen && dockWindowPicker.mode === "stack" ? "fan" : Downloads.unseen ? "softBurst" : "circle"
                                    turn: -90
                                    color: Downloads.unseen ? Colors.primary_container : Colors.secondary_container
                                    Behavior on color { ColorFade {} }
                                    Icon {
                                        x: stackFan.middle.x - size / 2
                                        y: stackFan.middle.y - size / 2
                                        name: "download"
                                        size: 24
                                        color: Downloads.unseen ? Colors.on_primary_container : Colors.on_secondary_container
                                        Behavior on color { ColorFade {} }
                                    }
                                    Image {
                                        id: stackPic
                                        anchors.fill: parent
                                        readonly property var f: Downloads.newest
                                        source: cell.isStack && f && f.kind === "image" ? f.url : ""
                                        sourceSize: Qt.size(80, 80)
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                        opacity: status === Image.Ready ? 1 : 0
                                        Behavior on opacity { Fade {} }
                                    }
                                    // hover: the plain state layer, cropped to the shape (the cell's own plate is off)
                                    StateLayer {
                                        tint: Downloads.unseen ? Colors.on_primary_container : Colors.on_secondary_container
                                        hovered: appButton.hovered && appButton.tactile
                                    }
                                }
                                // child of the icon so it grows and lifts with it
                                Badge {
                                    opacity: cell.urgent && cell.badge.count === 0 ? 1 : 0
                                    visible: opacity > 0
                                    Behavior on opacity { Fade {} }
                                    x: appIcon.width - 6
                                    y: -2
                                }
                                // unread count: springs in from half size, the pill widens as the digits grow
                                Badge {
                                    id: unreadBadge
                                    readonly property int n: cell.badge.count
                                    property int shown: 0
                                    onNChanged: if (n > 0) shown = n
                                    Component.onCompleted: shown = n
                                    text: shown > 99 ? "99+" : String(shown)
                                    opacity: n > 0 ? 1 : 0
                                    visible: opacity > 0
                                    SpringValue {
                                        id: unreadScaleSpring
                                        target: unreadBadge.n > 0 ? 1 : 0.5
                                        stiffness: 800
                                        ratio: 0.6
                                    }
                                    scale: unreadScaleSpring.value
                                    Behavior on opacity { Fade {} }
                                    x: appIcon.width - width / 2 - 4
                                    y: -5
                                }
                                // progress the app reports (a download, a transfer), on a small pill across the icon's foot;
                                // on the Downloads stack, a stepping strip while a download arrives (browsers report no total)
                                Rectangle {
                                    id: progressPill
                                    readonly property bool arriving: cell.isStack && Downloads.receiving
                                    readonly property real p: arriving ? 0 : cell.badge.progress
                                    property real shownP: 0
                                    onPChanged: if (p >= 0) shownP = p
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: parent.height - height / 2
                                    width: 34
                                    height: 10
                                    radius: Motion.shapeFull
                                    color: Colors.surface_container_high
                                    opacity: p >= 0 ? 1 : 0
                                    visible: opacity > 0
                                    SpringValue {
                                        id: progressScaleSpring
                                        target: progressPill.p >= 0 ? 1 : 0.6
                                        stiffness: 800
                                        ratio: 0.6
                                    }
                                    scale: progressScaleSpring.value
                                    Behavior on opacity { Fade {} }
                                    LinearProgress {
                                        anchors.centerIn: parent
                                        width: parent.width - 6
                                        value: parent.shownP
                                        showStop: false
                                        stepping: parent.arriving
                                        tick: Downloads.tick
                                    }
                                }
                            }

                            // running indicator (macOS-like): one small dot per running app, springing in when it starts;
                            // the focused app's own dot gives way to the gliding focus dot; faint when every window is minimized
                            Rectangle {
                                anchors.horizontalCenter: parent.horizontalCenter
                                // on the focus dot's line (list.dotLine), mapped into this centred 56 px button
                                y: list.dotLine - (list.height - 56) / 2 - height / 2
                                width: 4
                                height: 4
                                radius: Motion.shapeFull
                                color: Colors.on_surface_variant
                                readonly property bool allMinimized: cell.running && cell.wins.every(w => Desktop.isMinimized(w?.address))
                                opacity: !cell.running || cell.activated ? 0 : allMinimized ? 0.38 : 1
                                SpringValue {
                                    id: runDotSpring
                                    target: cell.running && !cell.activated ? 1 : 0
                                    stiffness: 800
                                    ratio: 0.6
                                }
                                scale: runDotSpring.value
                                Behavior on opacity { Fade {} }
                            }

                            // M3 plain tooltip; single-window icons peek instead (the peek card carries the title)
                            Rectangle {
                                // the label is picked as the tip comes up, so it doesn't change while fading out
                                property bool dropTip: false
                                onShownChanged: if (shown) dropTip = cell.dropping
                                readonly property bool shown: cell.dropping || (appButton.hovered && cell.wins.length !== 1 && !(dockWindowPicker.isOpen && dockWindowPicker.targetAppKey === cell.appKey))
                                anchors.bottom: parent.top
                                anchors.bottomMargin: 22
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: Math.min(tipText.implicitWidth + 16, 360)
                                height: Math.max(24, tipText.implicitHeight + 8)
                                radius: Motion.shapeExtraSmall
                                color: Colors.inverse_surface
                                opacity: shown ? 1 : 0
                                visible: opacity > 0
                                Behavior on opacity { Fade {} }
                                StyledText {
                                    id: tipText
                                    anchors.centerIn: parent
                                    width: Math.min(implicitWidth, 344)
                                    role: "bodySmall"
                                    color: Colors.inverse_on_surface
                                    elide: Text.ElideRight
                                    text: parent.dropTip ? "Open in " + cell.appName : cell.title
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
