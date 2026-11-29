pragma Singleton
import QtQuick
import Quickshell
import qs.Services

// Media Quick Actions service (images & videos): queries which external CLI backends are installed
// (`magick`, `ffmpeg`, `rembg`), classifies selections, remembers the last-used dialog options for the
// session, and runs jobs through Ops.mediaTool so they appear in the Snackbar progress pill with Cancel
// and push onto the Undo journal.
Singleton {
    id: mt

    property bool ready: false
    property bool hasMagick: false
    property bool hasFfmpeg: false
    property bool hasRembg: false
    property var rembgCached: []

    // Background removal defaults (model persisted in Places.prefs)
    readonly property var rmbgModels: [
        { id: "bria-rmbg",             label: "General (BRIA)",    note: "Best quality for photos & objects" },
        { id: "isnet-anime",           label: "Anime",             note: "Illustrations & anime characters" },
        { id: "birefnet-portrait",     label: "Portrait",          note: "People, hair & fine edges" },
        { id: "birefnet-general-lite", label: "Fast",              note: "Lighter & quicker general model" },
        { id: "u2net",                 label: "Classic (U²-Net)",  note: "Small general-purpose model" }
    ]
    property string rmbgModel: (Places.prefs && Places.prefs.rmbgModel) || "bria-rmbg"
    property bool rmbgDecontaminate: false
    property bool rmbgReplace: false
    function setRmbgModel(m) {
        rmbgModel = m;
        Places.set("rmbgModel", m);
    }
    function isModelCached(id) {
        return (rembgCached || []).indexOf(id) >= 0;
    }

    // Image Convert & Resize defaults (persisted for this session)
    property string imgFormat: "webp"      // png | jpg | webp | avif | heic | jxl
    property int imgQuality: 88            // 1..100
    property int imgMaxSide: 0             // 0 = Original, 1920, 1280, 640, or custom
    property bool imgStrip: false
    property bool imgReplace: false

    // Video Tools defaults (persisted for this session)
    property string vidMode: "convert"     // convert | audio | gif | trim
    property string vidFormat: "mp4"       // mp4 | webm | mkv
    property string vidPreset: "medium"    // high | medium | small
    property int vidMaxHeight: 0           // 0 = Original, 1080, 720, 480
    property bool vidMute: false
    property bool vidReplace: false
    property string audioFormat: "mp3"     // mp3 | m4a | flac | wav
    property int gifFps: 15
    property int gifWidth: 480

    function refreshCaps() {
        Fs.request({ op: "tools_caps" }, r => {
            if (!r || r.error)
                return;
            hasMagick = r.magick === true;
            hasFfmpeg = r.ffmpeg === true;
            hasRembg = r.rembg === true;
            rembgCached = r.rembgModels || [];
            ready = true;
        });
    }

    Connections {
        target: Fs
        function onReadyChanged() {
            if (Fs.ready)
                mt.refreshCaps();
        }
    }
    Component.onCompleted: {
        if (Fs.ready)
            refreshCaps();
    }

    // ---- selection classification
    function isImage(entry) {
        return !!entry && !entry.dir && entry.kind === "image";
    }
    function isVideo(entry) {
        return !!entry && !entry.dir && entry.kind === "video";
    }
    function allImages(entries) {
        return !!entries && entries.length > 0 && entries.every(isImage);
    }
    function allVideos(entries) {
        return !!entries && entries.length > 0 && entries.every(isVideo);
    }
    function imagePaths(entries) {
        return (entries || []).filter(isImage).map(e => e.path);
    }
    function videoPaths(entries) {
        return (entries || []).filter(isVideo).map(e => e.path);
    }
    function canQuickImage(entries) {
        return allImages(entries) && (hasMagick || hasRembg);
    }
    function canQuickVideo(entries) {
        return allVideos(entries) && hasFfmpeg;
    }

    // ---- run a tool job through Ops (progress pill + Cancel + Undo). `tab` optionally selects outputs.
    function run(action, paths, opts, tab) {
        if (!paths || !paths.length)
            return 0;
        return Ops.mediaTool(action, paths, opts || {}, r => {
            if (tab && typeof tab._made === "function")
                tab._made(r);
        });
    }

    // ---- human-readable progress verb for Snackbar
    function progressVerb(mode) {
        switch (mode) {
        case "img_convert":  return "Converting";
        case "img_rmbg":     return "Removing background";
        case "img_rotate":   return "Rotating";
        case "img_flip":     return "Flipping";
        case "img_optimize": return "Optimizing";
        case "img_pdf":      return "Creating PDF";
        case "vid_convert":  return "Converting video";
        case "vid_audio":    return "Extracting audio";
        case "vid_gif":      return "Making GIF";
        case "vid_trim":     return "Trimming video";
        default:             return "Processing";
        }
    }
    function isToolMode(mode) {
        return typeof mode === "string" && (mode.startsWith("img_") || mode.startsWith("vid_"));
    }
    function isVideoMode(mode) {
        return typeof mode === "string" && mode.startsWith("vid_");
    }
}
