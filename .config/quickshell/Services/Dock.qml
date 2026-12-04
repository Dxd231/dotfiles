pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs

// Dock state and Hyprland window/app-icon backend shared by Modules/Dock/*, AppSwitcher,
// MissionControl, SnapAssist, and Services/Launcher.
// Owns: toplevel tracking, DesktopEntry + game-map + AppRescue icon resolution, pin persistence
// ($XDG_STATE_HOME/quickshell/dock-pinned.json), launch-spinner tracking, frozen-model drag-reorder
// state, Desktop.dockReserve sync, and the `dock` IPC target.
Singleton {
    id: svc

    // Signals for the UI host (Modules/Dock/Dock.qml)
    signal closePopupRequested()

    // ---- layout metrics shared between drag math and Modules/Dock ----
    readonly property real dockHeight: 64
    readonly property real bottomMargin: 10
    readonly property real hoverHeadroom: 56
    readonly property real hoverRegionHeight: 2
    readonly property real cellWidth: 52
    readonly property real cellSpacing: 4
    readonly property real cellStep: cellWidth + cellSpacing // 56 px
    readonly property real sepWidth: 10

    // ---- visibility & desktop mode reserve ----
    property bool dockPinned: false
    property bool hoverToReveal: true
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

    // ---- workspace & toplevel tracking ----
    readonly property var activeWorkspace: Hyprland.focusedWorkspace ?? Hyprland.workspaces.values.find(w => w.active)

    // On an empty workspace Hyprland / wlr-foreign-toplevel can leave the previous workspace's
    // toplevel marked activated; require it to match Hyprland.activeToplevel and live on the active
    // workspace (unless pinned or on a special workspace).
    function isWindowFocused(w) {
        if (!w || !w.activated) return false
        const cur = Hyprland.activeToplevel
        if (!cur || (cur !== w && (!cur.address || cur.address !== w.address))) return false
        const active = svc.activeWorkspace
        if (active && w.workspace && !svc.isSpecial(w) && !(w.lastIpcObject?.pinned ?? false)
                && w.workspace.id !== active.id)
            return false
        return true
    }

    property int wsTick: 0
    property int itemsTick: 0

    ListModel {
        id: dockModel
    }
    readonly property alias model: dockModel
    readonly property bool hasWindows: dockModel.count > 0

    readonly property bool hasActiveWorkspaceWindows: {
        svc.wsTick
        if (!svc.activeWorkspace) return false
        for (let i = 0; i < dockModel.count; i++) {
            const item = dockModel.get(i)
            const t = item.toplevelRef
            if (t && t.workspace && t.workspace.id === svc.activeWorkspace.id)
                return true
        }
        return false
    }

    readonly property bool hasActiveWindow: hasActiveWorkspaceWindows && (ToplevelManager.activeToplevel?.activated ?? false)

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
        svc.wsTick++
        if (dockModel.count <= 1) return

        const list = []
        for (let i = 0; i < dockModel.count; i++) {
            const item = dockModel.get(i)
            list.push({
                address: item.address,
                toplevelRef: item.toplevelRef,
                wsId: svc.getWorkspaceId(item.toplevelRef),
                origIndex: i
            })
        }

        list.sort((a, b) => a.wsId !== b.wsId ? a.wsId - b.wsId : a.origIndex - b.origIndex)

        let changed = false
        for (let i = 0; i < list.length; i++) {
            if (dockModel.get(i).address !== list[i].address) {
                changed = true
                break
            }
        }
        if (!changed) return

        for (let i = 0; i < list.length; i++) {
            const currentIdx = svc.indexOfAddress(list[i].address)
            if (currentIdx !== i && currentIdx !== -1)
                dockModel.move(currentIdx, i, 1)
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
            svc.syncModel()
            svc.sortModelByWorkspace()
            svc.itemsTick++
            if (svc.hasUnresolvedWorkspace() && svc.sortRetries < 3) {
                svc.sortRetries++
                Hyprland.refreshToplevels()
                sortDebounce.restart()
            } else {
                svc.sortRetries = 0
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
            svc.syncModel()
            svc.startupSyncAttempts++
            if (svc.hasWindows || svc.startupSyncAttempts >= 10)
                stop()
        }
    }

    // Addresses whose toplevel signals are connected (plain map: never read by a binding)
    property var _hooked: ({})
    function syncModel() {
        const all = Hyprland.toplevels.values
        const live = all.filter(t => svc.isGenuineWindow(t))
        const liveAddrs = new Set(live.map(t => t.address))
        const existing = new Set(all.map(t => t.address))
        for (const a in svc._hooked) {
            if (!existing.has(a)) delete svc._hooked[a]
        }

        for (let i = dockModel.count - 1; i >= 0; i--) {
            if (!liveAddrs.has(dockModel.get(i).address))
                dockModel.remove(i)
        }

        let added = false
        for (const t of live) {
            if (svc.indexOfAddress(t.address) === -1) {
                dockModel.append({ address: t.address, toplevelRef: t })
                if (!svc._hooked[t.address]) {
                    svc._hooked[t.address] = true
                    if (t.workspaceChanged) t.workspaceChanged.connect(() => sortDebounce.restart())
                    if (t.titleChanged) t.titleChanged.connect(() => sortDebounce.restart())
                    if (t.lastIpcObjectChanged) t.lastIpcObjectChanged.connect(() => sortDebounce.restart())
                }
                added = true
            }
        }

        svc.sortModelByWorkspace()
        svc.itemsTick++
        if (added) sortDebounce.restart()
    }

    Connections {
        target: Hyprland.toplevels
        function onObjectInsertedPost() { svc.syncModel() }
        function onObjectRemovedPost() { svc.syncModel() }
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "openwindow"
                    || event.name === "closewindow"
                    || event.name.startsWith("windowtitle")
                    || event.name.startsWith("movewindow")
                    || event.name.startsWith("movetoworkspace")) {
                sortDebounce.restart()
            }
        }
    }

    Component.onCompleted: {
        svc.syncModel()
        startupSync.start()
        if (svc.desktopMode)
            svc.dockPinned = true
        Desktop.dockReserve = svc.reserve
    }

    // ---- DesktopEntry + game map + AppIcons + AppRescue resolution ----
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
                        svc.gameLauncherMap = obj
                        svc.desktopEntriesTick++
                    }
                } catch (e) {}
            }
        }
    }

    Timer {
        id: entriesChanged
        interval: 1500
        onTriggered: {
            svc.desktopEntriesTick++
            loadGameMapProc.running = false
            loadGameMapProc.running = true
        }
    }
    Connections {
        target: DesktopEntries.applications
        function onObjectInsertedPost() { entriesChanged.restart() }
        function onObjectRemovedPost() { entriesChanged.restart() }
    }
    Connections {
        target: AppIcons
        function onRevChanged() { svc.desktopEntriesTick++ }
    }
    Connections {
        target: AppRescue
        function onRevChanged() { svc.desktopEntriesTick++ }
    }

    function normalizeAddress(addr) {
        const s = String(addr || "")
        return s.startsWith("0x") ? s : "0x" + s
    }

    // Memoized desktop-entry and icon lookups (mutated in place so reading creates no binding dep)
    readonly property var _memo: ({ tick: -1, size: 0, map: {} })
    function memo(kind, key, compute) {
        const m = svc._memo
        if (m.tick !== svc.desktopEntriesTick || m.size > 2000) {
            m.map = {}
            m.size = 0
            m.tick = svc.desktopEntriesTick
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
        const title = windowTitle || svc.windowTitleOf(t)
        return svc.memo("de", String(rawAppId || "") + "\u0001" + title, () => svc._preferShown(svc._matchDesktopEntry(rawAppId, title, t)))
    }

    // Several entries can share one window class (Finder's hidden extract/mount handlers all say
    // StartupWMClass=qs-files). A hidden match gives way to the shown entry of the same app, so the
    // window groups under the pin instead of becoming a second icon.
    function _preferShown(de) {
        if (!de || !de.noDisplay) return de
        const cls = String(de.startupClass || "").toLowerCase()
        const name = String(de.name || "")
        for (const app of DesktopEntries.applications.values) {
            if (!app || app.noDisplay || app === de) continue
            if (cls ? String(app.startupClass || "").toLowerCase() === cls : (name && app.name === name))
                return app
        }
        return de
    }

    function _matchDesktopEntry(rawAppId, windowTitle, t) {
        if (!rawAppId && !windowTitle) return null

        const raw = String(rawAppId || "").trim()
        const rawLower = raw.toLowerCase()
        const cleanRaw = raw.replace(/\.(exe|bin|x86_64|x86|x64|elf)$/i, "").trim()
        const cleanRawLower = cleanRaw.toLowerCase()
        const wTitle = String(windowTitle || (t ? (t.title || t.lastIpcObject?.title || t.lastIpcObject?.initialTitle) : "") || "").trim()

        // 1. Pre-scanned gameLauncherMap (Lutris games, Steam manifests, custom .exe desktop files)
        const map = svc.gameLauncherMap || {}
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
                if (app && app.exec && (app.exec.includes("rungameid/" + sid) || app.exec.includes("rungameid%2F" + sid) || app.exec.includes(sid)))
                    return app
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

            if (normWTitle.length >= 3 && normWTitle === normName)
                return app
            if (cleanRawLower.length >= 3 && (appExec.includes(cleanRawLower + ".exe") || appExec.includes("/" + cleanRawLower)))
                return app
            if (normClean.length >= 3) {
                if (appId.includes("lutris." + normClean) || appIcon === "lutris_" + normClean || normName === normClean)
                    return app
            }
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

        // 5. Word-token overlap matching for titles with subtitles or Roman numerals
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
        svc.desktopEntriesTick
        const title = windowTitle || svc.windowTitleOf(t)
        return svc.memo("icon", String(rawAppId) + "\u0001" + title, () => svc._iconForApp(rawAppId, t, title))
    }

    function _iconForApp(rawAppId, t, windowTitle) {
        function resolveIcon(iconName) {
            if (!iconName || typeof iconName !== "string") return ""
            return AppIcons.url(iconName)
        }

        const raw = String(rawAppId).trim()
        const rawLower = raw.toLowerCase()
        const title = windowTitle || (t ? (t.title || t.lastIpcObject?.title || t.lastIpcObject?.initialTitle) : "")

        // 1. Pre-scanned game map
        const map = svc.gameLauncherMap || {}
        const cleanRaw = raw.replace(/\.(exe|bin|x86_64|x86|x64|elf)$/i, "").trim()
        const cleanRawLower = cleanRaw.toLowerCase()
        const mapped = map[rawLower] || map[cleanRawLower + ".exe"] || map[cleanRawLower] || (title ? map[String(title).toLowerCase().trim()] : null)
        if (mapped && mapped.icon) {
            const p = resolveIcon(mapped.icon)
            if (p !== "") return p
        }

        // 2. DesktopEntry icon
        const de = svc.matchDesktopEntry(raw, title, t)
        if (de && de.icon) {
            const p = resolveIcon(de.icon)
            if (p !== "") return p
        }

        // 3. Direct icon name lookups
        let p = resolveIcon(raw)
        if (p !== "") return p
        p = resolveIcon(rawLower)
        if (p !== "") return p

        // 4. Steam App ID icon lookups
        const steamMatch = raw.match(/^steam_app_(\d+)$/i)
        if (steamMatch) {
            const sid = steamMatch[1]
            p = resolveIcon("steam_icon_" + sid) || resolveIcon("steam")
            if (p !== "") return p
        }

        // 5. Clean .exe / binary extensions
        if (cleanRaw && cleanRaw !== raw) {
            p = resolveIcon(cleanRaw) || resolveIcon(cleanRawLower) || resolveIcon("lutris_" + cleanRawLower)
            if (p !== "") return p
        }

        // 6. Reverse-DNS segments (e.g. org.gnome.Nautilus -> Nautilus)
        const parts = raw.split(".")
        if (parts.length > 1) {
            const last = parts[parts.length - 1]
            p = resolveIcon(last) || resolveIcon(last.toLowerCase())
            if (p !== "") return p
        }

        // 7. Process-rescued apps without a desktop entry (AppRescue)
        const rescued = AppRescue.recordFor(raw, t)
        if (rescued) return AppRescue.iconFor(rescued)

        // 8. Fallback for Wine/Proton/Lutris game windows
        if (rawLower.endsWith(".exe") || rawLower === "wine") {
            p = resolveIcon("lutris") || resolveIcon("net.lutris.Lutris") || resolveIcon("wine")
            if (p !== "") return p
        }

        return ""
    }

    function hasProperIcon(rawAppId, t, windowTitle) {
        return svc.iconForApp(rawAppId, t, windowTitle) !== ""
    }

    function isGenuineWindow(t) {
        if (!t) return false

        const workspaceId = Number(t.workspace?.id)
        const workspaceName = String(t.workspace?.name ?? "")
        const inValidWorkspace = (workspaceId >= 1 && workspaceId <= 8)
            || workspaceName.startsWith("special:")
        if (!inValidWorkspace) return false

        const ipc = t.lastIpcObject || {}
        if (ipc.mapped === false) return false
        if (ipc.hidden === true) return false

        if (Array.isArray(ipc.size)) {
            const w = Number(ipc.size[0])
            const h = Number(ipc.size[1])
            if (!isNaN(w) && !isNaN(h) && (w <= 1 || h <= 1)) return false
        }

        if (t.wayland && t.wayland.parent != null) return false

        const rawAppId = String(t.wayland?.appId || ipc.class || ipc.initialClass || "").trim()
        if (!rawAppId) return false

        const lowerAppId = rawAppId.toLowerCase()
        if (lowerAppId === "xwaylandvideobridge"
                || lowerAppId === "steamwebhelper"
                || lowerAppId === "hyprland-share-picker")
            return false

        const title = String(t.title || t.wayland?.title || ipc.title || "").trim()
        const initialTitle = String(ipc.initialTitle || "").trim()
        const effectiveTitle = title || initialTitle
        if (!effectiveTitle) return false

        const lowerTitle = effectiveTitle.toLowerCase()
        if (lowerTitle.startsWith("notificationtoasts")
                || lowerTitle === "menu"
                || lowerTitle === "popup"
                || lowerTitle === "dropdown"
                || lowerTitle === "ilgwg_desktop_gremlins.py")
            return false

        if (!svc.hasProperIcon(rawAppId, t, effectiveTitle)) {
            AppRescue.request(t)
            return false
        }

        return true
    }

    // ---- pinned apps & grouping ----
    property var pinned: []

    function appKey(t) {
        if (!t) return ""
        const raw = String(t.wayland?.appId || t.lastIpcObject?.class || "").trim()
        const title = String(t.title || t.lastIpcObject?.title || t.lastIpcObject?.initialTitle || "").trim()

        const de = svc.matchDesktopEntry(raw, title, t)
        if (de && de.id)
            return String(de.id).toLowerCase().replace(/\.desktop$/, "")

        const rawLower = raw.toLowerCase()
        const cleanRaw = raw.replace(/\.(exe|bin|x86_64|x86|x64|elf)$/i, "").trim()
        const cleanRawLower = cleanRaw.toLowerCase()
        const map = svc.gameLauncherMap || {}
        const mapped = map[rawLower] || map[cleanRawLower + ".exe"] || map[cleanRawLower] || (title ? map[title.toLowerCase().trim()] : null)
        if (mapped && mapped.desktopId)
            return String(mapped.desktopId).toLowerCase().replace(/\.desktop$/, "")

        const rescued = AppRescue.keyFor(raw, t)
        if (rescued) return rescued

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
        return svc.pinned.some(p => {
            const pClean = String(p.id || "").toLowerCase().replace(/\.desktop$/, "")
            return pClean === clean || p.id === id
        })
    }

    function pin(id, raw) {
        if (!id) return
        const clean = String(id).toLowerCase().replace(/\.desktop$/, "")
        if (svc.isPinned(clean)) return
        let rawClean = raw ? String(raw).replace(/\.desktop$/, "") : clean
        if (!svc.hasProperIcon(rawClean) && svc.hasProperIcon(clean)) rawClean = clean
        if (!svc.hasProperIcon(rawClean) && !svc.hasProperIcon(raw || id)) return
        svc.pinned = svc.pinned.concat([{ id: clean, raw: rawClean }])
        svc.savePins()
    }

    function unpin(id) {
        if (!id) return
        const clean = String(id).toLowerCase().replace(/\.desktop$/, "")
        svc.pinned = svc.pinned.filter(p => {
            const pClean = String(p.id || "").toLowerCase().replace(/\.desktop$/, "")
            return pClean !== clean && p.id !== id
        })
        svc.savePins()
    }

    function visiblePins() {
        return svc.pinned.filter(p => p && svc.hasProperIcon(p.raw || p.id))
    }

    function savePins() {
        savePinsProc.payload = JSON.stringify(svc.pinned)
        savePinsProc.running = false
        savePinsProc.running = true
    }

    Process {
        id: loadPinsProc
        running: true
        command: ["sh", "-c", "cat \"${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/dock-pinned.json\" 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const arr = JSON.parse(text)
                    if (Array.isArray(arr))
                        svc.pinned = arr.filter(p => p && typeof p.id === "string" && p.id.length > 0)
                } catch (e) {}
            }
        }
    }

    Process {
        id: savePinsProc
        property string payload: "[]"
        command: ["sh", "-c", "d=\"${XDG_STATE_HOME:-$HOME/.local/state}/quickshell\"; mkdir -p \"$d\" && printf %s \"$1\" > \"$d/dock-pinned.json\"", "sh", payload]
    }

    // ---- frozen-model drag-to-reorder state ----
    property string dragKey: ""
    property string dragKind: ""
    property string dragId: ""
    property string dragRaw: ""
    property string dragIcon: ""
    property int dragIndex: -1
    property bool dragOut: false
    property bool dragCanCross: false
    property bool committing: false

    Timer {
        id: commitDone
        interval: 120
        onTriggered: svc.committing = false
    }

    function dragBegin(cell) {
        svc.closePopupRequested()
        svc.dragKind = cell.isPin ? "pin" : "app"
        svc.dragId = cell.appKey
        let raw = cell.isPin ? String(cell.modelData.raw || cell.appKey)
            : (cell.entry?.id ? String(cell.entry.id).replace(/\.desktop$/, "") : cell.rawAppId)
        if (!cell.isPin && !svc.hasProperIcon(raw))
            raw = svc.hasProperIcon(cell.appKey) ? cell.appKey : ""
        svc.dragRaw = raw
        svc.dragCanCross = cell.isPin ? cell.running : raw !== "" && !svc.isPinned(cell.appKey)
        svc.dragIcon = cell.iconSource
        svc.dragIndex = cell.isPin ? svc.visiblePins().findIndex(p => String(p.id).toLowerCase() === cell.appKey) : -1
        svc.dragOut = false
        svc.dragKey = String(cell.modelData.key)
    }

    // listX: pointer x in the app list's content coordinates; barY: pointer y relative to the app pill top
    function dragUpdate(listX, barY) {
        if (svc.dragKey === "") return
        const others = svc.visiblePins().filter(q => q.id !== svc.dragId).length
        const slot = Math.max(0, Math.min(others, Math.round((listX - svc.cellWidth / 2) / svc.cellStep)))
        if (svc.dragKind === "pin")
            svc.dragOut = barY < -40
        // Group edge with hysteresis: pin slots occupy [0, others * cellStep + cellWidth)
        const lastSlot = svc.cellStep * others
        const inPins = !svc.dragCanCross || listX < lastSlot + (svc.dragIndex >= 0 ? svc.cellWidth : svc.cellWidth / 2)
        svc.dragIndex = inPins ? slot : -1
    }

    function dragEnd(abort) {
        if (svc.dragKey === "") return
        svc.committing = true
        commitDone.restart()
        if (!abort)
            svc.dragCommit()
        svc.dragKey = ""
        svc.dragOut = false
        svc.dragIndex = -1
    }

    function dragCommit() {
        const kind = svc.dragKind, id = svc.dragId, raw = svc.dragRaw
        const idx = svc.dragIndex, out = svc.dragOut
        if (kind === "pin" && (out || idx < 0)) {
            svc.unpin(id)
            return
        }
        if (idx < 0) return
        const shown = svc.visiblePins()
        const hidden = svc.pinned.filter(p => !shown.includes(p))
        let order
        if (kind === "pin") {
            const me = shown.find(p => p.id === id)
            if (!me) return
            order = shown.filter(p => p !== me)
            order.splice(Math.min(idx, order.length), 0, me)
        } else {
            if (svc.isPinned(id) || (!svc.hasProperIcon(raw) && !svc.hasProperIcon(id))) return
            order = shown.slice()
            order.splice(Math.min(idx, order.length), 0, { id: id, raw: raw })
        }
        svc.pinned = order.concat(hidden)
        svc.savePins()
    }

    // ---- center app-pill item model (pinned | running unpinned | special workspace) ----
    function windowsFor(id) {
        svc.itemsTick
        svc.wsTick
        const out = []
        for (let i = 0; i < dockModel.count; i++) {
            const t = dockModel.get(i).toplevelRef
            if (t && (!svc.isSpecial(t) || svc.isMinimized(t)) && svc.isGenuineWindow(t) && svc.appKey(t) === id)
                out.push(t)
        }
        return out
    }

    function buildItems(preview) {
        svc.itemsTick
        svc.wsTick
        svc.desktopEntriesTick
        const unpinKey = preview && svc.dragKey !== "" && svc.dragKind === "pin" && svc.dragIndex < 0
            && !svc.dragOut ? svc.dragKey : ""
        const pins = svc.pinned.filter(p => "pin:" + p.id !== unpinKey)
        const pinIds = new Set(pins.map(p => p.id))

        const left = []
        for (let i = 0; i < pins.length; i++) {
            const p = pins[i]
            if (svc.hasProperIcon(p.raw || p.id))
                left.push({ key: "pin:" + p.id, kind: "pin", id: p.id, raw: p.raw })
        }

        const unpinnedMap = new Map()
        const unpinnedKeys = []
        const right = []

        for (let i = 0; i < dockModel.count; i++) {
            const t = dockModel.get(i).toplevelRef
            if (!t || !svc.isGenuineWindow(t)) continue
            const rawId = String(t.wayland?.appId || t.lastIpcObject?.class || "")
            const effectiveTitle = String(t.title || t.lastIpcObject?.title || t.lastIpcObject?.initialTitle || "").trim()
            if (!svc.hasProperIcon(rawId, t, effectiveTitle)) continue

            if (svc.isSpecial(t) && !svc.isMinimized(t)) {
                right.push({ key: "win:" + t.address, kind: "win", toplevel: t })
            } else {
                const key = svc.appKey(t)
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
            const me = svc.pinned.find(p => "pin:" + p.id === unpinKey)
            const item = me ? { key: unpinKey, kind: "pin", id: me.id, raw: me.raw } : null
            if (item)
                at !== -1 ? middle.splice(at, 1, item) : middle.unshift(item)
        }

        if (preview && svc.dragKey !== "") {
            const dk = svc.dragKey
            const li = left.findIndex(x => x.key === dk)
            if (li !== -1 && svc.dragIndex >= 0) {
                const moved = left.splice(li, 1)[0]
                left.splice(Math.min(svc.dragIndex, left.length), 0, moved)
            } else {
                const mi = middle.findIndex(x => x.key === dk)
                if (mi !== -1 && svc.dragIndex >= 0) {
                    const moved = middle.splice(mi, 1)[0]
                    left.splice(Math.min(svc.dragIndex, left.length), 0, moved)
                }
            }
        }

        const out = []
        for (const p of left) out.push(p)
        if (left.length > 0 && middle.length > 0)
            out.push({ key: "sep:1", kind: "sep" })
        for (const m of middle) out.push(m)
        if ((left.length > 0 || middle.length > 0) && right.length > 0)
            out.push({ key: "sep:2", kind: "sep" })
        for (const r of right) out.push(r)

        return preview ? out : svc.keepItems(out)
    }

    function itemWidth(it) {
        return it.kind === "sep" ? svc.sepWidth : svc.dragOut && it.key === svc.dragKey ? 0 : svc.cellWidth
    }

    function slotXs(arr) {
        const m = {}
        let x = 0
        for (const it of arr) {
            m[it.key] = x
            x += svc.itemWidth(it) + svc.cellSpacing
        }
        return m
    }

    readonly property var dragShifts: {
        if (svc.dragKey === "")
            return ({})
        const now = svc.slotXs(svc.items)
        const then = svc.slotXs(svc.buildItems(true))
        const out = {}
        for (const k in now)
            out[k] = k in then ? then[k] - now[k] : 0
        return out
    }

    // Object identity cache for Quickshell ScriptModel stability
    readonly property var _itemCache: ({})
    function sameItem(a, b) {
        for (const k of ["kind", "id", "raw", "toplevel"]) {
            if (a[k] !== b[k]) return false
        }
        const aw = a.wins ?? [], bw = b.wins ?? []
        return aw.length === bw.length && aw.every((w, i) => w === bw[i])
    }
    function keepItems(list) {
        const cache = svc._itemCache
        const seen = new Set()
        const out = list.map(it => {
            seen.add(it.key)
            const old = cache[it.key]
            if (old && svc.sameItem(old, it)) return old
            cache[it.key] = it
            return it
        })
        for (const k of Object.keys(cache)) {
            if (!seen.has(k)) delete cache[k]
        }
        return out
    }

    readonly property var items: {
        svc.itemsTick
        svc.wsTick
        svc.desktopEntriesTick
        svc.pinned
        return svc.buildItems(false)
    }

    readonly property bool hasContent: (svc.items?.length ?? 0) > 0

    // ---- window & app actions ----
    function focusToplevel(t) {
        if (!t) return
        if (svc.isMinimized(t)) {
            Desktop.restore(svc.normalizeAddress(String(t.address)))
            return
        }
        const active = svc.activeWorkspace
        if (t.workspace && active && t.workspace.id !== active.id)
            t.workspace.activate()
        t.wayland?.activate()
    }

    function targetFor(all) {
        if (all.length === 0) return null
        const wins = all.filter(w => !svc.isMinimized(w))
        if (wins.length === 0)
            return all.reduce((a, b) => Desktop.minimizedAt(b.address) > Desktop.minimizedAt(a.address) ? b : a)
        const ai = wins.findIndex(w => svc.isWindowFocused(w))
        if (ai !== -1) return wins[(ai + 1) % wins.length]
        const active = svc.activeWorkspace
        const here = active ? wins.find(w => w.workspace && w.workspace.id === active.id) : null
        return here ?? wins[0]
    }

    function closeToplevel(t) {
        if (!t) return
        Hyprland.dispatch('hl.dsp.window.close({ window = "address:' + svc.normalizeAddress(t.address) + '" })')
    }

    function launchApp(raw, id) {
        if (!raw && !id) return
        const targets = [raw, id].filter(x => !!x)
        for (const t of targets) {
            const clean = String(t).replace(/\.desktop$/, "")
            const e = DesktopEntries.byId(t) ?? DesktopEntries.byId(clean + ".desktop") ?? DesktopEntries.heuristicLookup(clean) ?? DesktopEntries.heuristicLookup(t)
            if (e) {
                if (!Launcher.launch(e))
                    e.execute()
                return
            }
        }
        for (const t of targets) {
            if (AppRescue.launch(AppRescue.recordFor(t))) return
        }
        if (raw) Quickshell.execDetached([String(raw).replace(/\.desktop$/, "")])
    }

    // ---- launch spinner tracking ----
    readonly property var launching: ({})
    property int launchTick: 0
    function markLaunching(key) {
        if (!key) return
        svc.launching[key] = Date.now()
        svc.launchTick++
        launchSweep.start()
    }
    function isLaunching(key) {
        svc.launchTick
        return !!key && svc.launching[key] !== undefined
    }
    function settleLaunching() {
        const now = Date.now()
        let changed = false
        for (const k of Object.keys(svc.launching)) {
            if (svc.windowsFor(k).length > 0 || now - svc.launching[k] > 10000) {
                delete svc.launching[k]
                changed = true
            }
        }
        if (changed) svc.launchTick++
        if (Object.keys(svc.launching).length === 0) launchSweep.stop()
    }
    onItemsTickChanged: settleLaunching()

    Timer {
        id: launchSweep
        interval: 1000
        repeat: true
        onTriggered: svc.settleLaunching()
    }

    property real lastPinOpenTime: 0
    property int lastPinOpenIndex: -1

    function openPin(index) {
        let pinIdx = 0
        if (typeof index === "number")
            pinIdx = index - 1
        else if (typeof index === "string" && index.toLowerCase() === "n")
            pinIdx = 0
        else
            pinIdx = parseInt(index, 10) - 1

        const pins = svc.visiblePins()
        if (isNaN(pinIdx) || pinIdx < 0 || pinIdx >= pins.length) return

        const now = Date.now()
        if (now - svc.lastPinOpenTime < 250 && svc.lastPinOpenIndex === pinIdx)
            return
        svc.lastPinOpenTime = now
        svc.lastPinOpenIndex = pinIdx

        const p = pins[pinIdx]
        if (!p) return

        svc.closePopupRequested()
        const wins = svc.windowsFor(p.id)
        if (wins.length === 0) {
            svc.markLaunching(p.id)
            svc.launchApp(p.raw, p.id)
        } else {
            svc.focusToplevel(svc.targetFor(wins))
        }
    }

    // ---- IPC target ----
    IpcHandler {
        target: "dock"
        function toggle(): void { svc.dockPinned = !svc.dockPinned }
        function pin(appId: string): void { svc.pin(appId.toLowerCase(), appId) }
        function unpin(appId: string): void { svc.unpin(appId.toLowerCase()) }
        function openPin(index: int): void { svc.openPin(index) }
        function state(): string {
            return JSON.stringify({
                pinned: svc.pinned.length,
                visiblePins: svc.visiblePins().length,
                items: svc.items.length,
                windows: dockModel.count,
                dockPinned: svc.dockPinned,
                desktopMode: svc.desktopMode,
                reserve: svc.reserve,
                hasActiveWindow: svc.hasActiveWindow,
                dragKey: svc.dragKey
            })
        }
    }
}
