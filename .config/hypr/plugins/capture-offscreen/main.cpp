// capture-offscreen: lets a window be captured (hyprland-toplevel-export / ext-image-copy-capture) while it lies
// wholly outside its monitor, e.g. a scrolling-layout column scrolled out of view.
//
// Hyprland's CScreenshareManager::onOutputCommit skips a window frame whose box doesn't touch the monitor, so
// Mission Control (quickshell Modules/MissionControl.qml) never got a picture of those columns. The frame
// itself renders the window on its own at 0,0, so the position check isn't needed for it to work.
//
// The hook runs upstream's function first, unchanged, then copies the window frames it left waiting only
// because of that check. If upstream ever drops the check, the second pass finds nothing to do.
// Built and loaded by load.sh (rebuilds after a Hyprland update).

#include <hyprland/src/includes.hpp>
#include <algorithm>
#include <string>

// everything ScreenshareManager.hpp pulls in goes first, with normal access (std headers break under the define)
#include <hyprland/src/helpers/memory/Memory.hpp>
#include <hyprland/src/protocols/types/Buffer.hpp>
#include <hyprland/src/render/Framebuffer.hpp>
#include <hyprland/src/managers/eventLoop/EventLoopTimer.hpp>
#include <hyprland/src/render/Renderer.hpp>
#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/output/Monitor.hpp>

#define private public
#include <hyprland/src/managers/screenshare/ScreenshareManager.hpp>
#undef private

#include <hyprland/src/plugins/PluginAPI.hpp>

using namespace Screenshare;

static HANDLE         PHANDLE      = nullptr;
static CFunctionHook* g_commitHook = nullptr;

typedef void (*origOnOutputCommit)(CScreenshareManager*, PHLMONITOR, bool);

// sessions are owned by a UP, so their WP can't be locked: use it directly, as upstream does
static bool offMonitor(const WP<CScreenshareSession>& session, const PHLMONITOR& monitor) {
    if (session->m_type != SHARE_WINDOW || session->m_window.expired())
        return false;
    const CBox box = session->m_window->geometricBox(Desktop::View::IGeometric::GEOMETRIC_CURRENT);
    return box.intersection({monitor->m_position, monitor->m_size}).empty();
}

static void hkOnOutputCommit(CScreenshareManager* self, PHLMONITOR monitor, bool copyFBPrepared) {
    ((origOnOutputCommit)g_commitHook->m_original)(self, monitor, copyFBPrepared);

    // same conditions upstream applies to a window frame, minus the on-monitor one
    if (!copyFBPrepared || !monitor || self->m_pendingFrames.empty())
        return;

    for (auto& frame : self->m_pendingFrames) {
        if (frame.expired() || !frame->m_shared || frame->done() || frame->m_session.expired())
            continue;
        if (frame->m_session->monitor() != monitor || !offMonitor(frame->m_session, monitor))
            continue;
        frame->copy();
    }

    std::erase_if(self->m_pendingFrames, [](const WP<CScreenshareFrame>& frame) { return frame.expired() || frame->done(); });
}

APICALL EXPORT std::string PLUGIN_API_VERSION() {
    return HYPRLAND_API_VERSION;
}

APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE handle) {
    PHANDLE = handle;

    const std::string HASH        = __hyprland_api_get_hash();
    const std::string CLIENT_HASH = __hyprland_api_get_client_hash();
    if (HASH != CLIENT_HASH)
        throw std::runtime_error("[capture-offscreen] built for another Hyprland version; run load.sh to rebuild");

    for (const auto& fn : HyprlandAPI::findFunctionsByName(PHANDLE, "onOutputCommit")) {
        if (!fn.demangled.contains("Screenshare::CScreenshareManager::onOutputCommit"))
            continue;
        g_commitHook = HyprlandAPI::createFunctionHook(PHANDLE, fn.address, (void*)&hkOnOutputCommit);
        break;
    }

    if (!g_commitHook || !g_commitHook->hook())
        throw std::runtime_error("[capture-offscreen] CScreenshareManager::onOutputCommit not found or not hookable");

    return {"capture-offscreen", "Capture windows that lie outside their monitor", "niconico", "1.0"};
}

APICALL EXPORT void PLUGIN_EXIT() {
    // Hyprland removes the plugin's hooks itself
    g_commitHook = nullptr;
}
