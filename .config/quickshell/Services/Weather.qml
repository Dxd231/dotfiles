pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs

// Weather where the machine is: the forecast, air quality, UV, sun times, a rain heads-up and a daily
// temperature log. scripts/weather.py does the work and owns weather.json (location, pinned place, last
// forecast, the log); this side reads that file at start so the cards fill in at once, runs a refresh every
// 15 minutes and whenever NetworkManager reports a change, and sends the rain notification.
// Location: BeaconDB from the Wi-Fi scan (IP fallback); a pinned place (`pin`, or the calendar's location
// pill) wins over it. Health's check row is what loads this singleton at start.
Singleton {
    id: wx

    readonly property string script: Quickshell.shellDir + "/scripts/weather.py"

    property var data: ({})
    property double nowMs: Date.now()
    property bool busy: false
    property var searchResults: []
    property bool searching: false

    readonly property var forecast: data.forecast || null
    readonly property bool ready: forecast !== null && forecast.now !== undefined
    readonly property var location: data.location || null
    readonly property var pinned: data.pinned || null
    readonly property var now: ready ? forecast.now : null
    readonly property var aqi: ready ? forecast.aqi : null
    readonly property int utcOffset: ready ? forecast.utcOffset : 0
    readonly property string error: data.error || ""
    readonly property double updatedMs: (data.forecastAt || 0) * 1000
    readonly property int ageMin: updatedMs > 0 ? Math.floor((nowMs - updatedMs) / 60000) : -1
    // ok | stale | offline | locating
    readonly property string status: !ready ? (busy ? "locating" : "offline") : ageMin > 45 ? (error !== "" ? "offline" : "stale") : "ok"

    readonly property string placeName: pinned ? pinned.name : location ? (location.name || "Here") : ""
    readonly property string sourceIcon: pinned ? "keep" : "my_location"
    readonly property string accuracyLabel: pinned ? "Pinned"
        : !location ? "No fix"
        : (location.source === "wifi" ? "Wi-Fi" : location.source === "cell" ? "Cell" : "IP") + " ±" + distLabel(location.accuracy)

    // days and hours in the place's own time
    readonly property var daily: ready ? forecast.daily : []
    readonly property string todayKey: dateKey(nowMs / 1000)
    readonly property var today: daily.find(d => d.date === todayKey) || null
    readonly property var hourly: ready ? forecast.hourly : []
    // the hour we are in, then the rest of the next day; keyed to the hour, not the minute, so the strips that
    // show it are not rebuilt on every tick of the clock
    readonly property double hourMs: Math.floor(nowMs / 3600000) * 3600000
    readonly property var nextHours: {
        const t = hourMs / 1000;
        return hourly.filter(h => h.t > t - 3600 && h.t <= t + 23 * 3600);
    }
    readonly property var log: data.log || ({})
    readonly property var rainIn: data.rainIn === undefined ? null : data.rainIn

    // sunrise to sunset, 0..1 while the sun is up, -1 at night
    readonly property real sunProgress: {
        if (!today || !today.sunrise)
            return -1;
        const t = nowMs / 1000;
        return t < today.sunrise || t > today.sunset ? -1 : (t - today.sunrise) / (today.sunset - today.sunrise);
    }

    readonly property var aqiBand: aqi && aqi.us !== null ? band(aqi.us, [[50, "Good", "calm"], [100, "Moderate", "calm"], [150, "Unhealthy for some", "warn"],
                                                                        [200, "Unhealthy", "alert"], [300, "Very unhealthy", "alert"], [1e9, "Hazardous", "alert"]]) : null
    readonly property var uvBand: now && now.uv !== null ? uvBandOf(now.uv) : null

    function uvBandOf(v) {
        return band(v, [[3, "Low", "calm"], [6, "Moderate", "calm"], [8, "High", "warn"], [11, "Very high", "alert"], [1e9, "Extreme", "alert"]]);
    }
    // a band's label short enough for a pill
    function shortBand(b) {
        return b.label === "Unhealthy for some" ? "Sensitive" : b.label === "Very unhealthy" ? "Very bad" : b.label;
    }

    function band(v, table) {
        const row = table.find(r => v < r[0]) || table[table.length - 1];
        return { value: v, label: row[1], tone: row[2] };
    }
    function distLabel(m) {
        return m >= 1000 ? Math.round(m / 1000) + " km" : Math.round(m) + " m";
    }
    // "YYYY-MM-DD" in the place's time zone
    function dateKey(sec) {
        return new Date((sec + utcOffset) * 1000).toISOString().slice(0, 10);
    }
    // "HH:MM" in the place's time zone
    function timeLabel(sec) {
        return new Date((sec + utcOffset) * 1000).toISOString().slice(11, 16);
    }
    function dayFor(key) {
        return daily.find(d => d.date === key) || null;
    }
    function temp(v) {
        return v === null || v === undefined ? "–" : Math.round(v) + "°";
    }

    // WMO weather code -> words, a Material Symbol, an Android Weather v4 SVG name, a shape from Shapes.table and a colour `tone` (tintOf)
    function condition(code, isDay) {
        const day = isDay !== false;
        switch (code) {
        case 0: return { label: "Clear", icon: day ? "sunny" : "bedtime", svg: day ? "sunny" : "clear_night", shape: day ? "sunny" : "circle", tone: day ? "sun" : "night" };
        case 1: return { label: "Mostly clear", icon: day ? "sunny" : "bedtime", svg: day ? "mostly_sunny" : "clear_night", shape: day ? "sunny" : "circle", tone: day ? "sun" : "night" };
        case 2: return { label: "Partly cloudy", icon: day ? "partly_cloudy_day" : "partly_cloudy_night", svg: day ? "partly_cloudy" : "mostly_cloudy_night", shape: "cookie9", tone: day ? "sun" : "night" };
        case 3: return { label: "Overcast", icon: "cloud", svg: "cloudy", shape: "clover8", tone: "cloud" };
        case 45: case 48: return { label: "Fog", icon: "foggy", svg: "mist", shape: "pill", tone: "fog" };
        case 51: case 53: case 55: return { label: "Drizzle", icon: "rainy_light", svg: "drizzle", shape: "cookie4", tone: "rain" };
        case 56: case 57: return { label: "Freezing drizzle", icon: "rainy_snow", svg: "icy", shape: "cookie4", tone: "ice" };
        case 61: return { label: "Light rain", icon: "rainy_light", svg: "cloudy_with_rain", shape: "cookie4", tone: "rain" };
        case 63: return { label: "Rain", icon: "rainy", svg: "rain_with_cloudy", shape: "cookie4", tone: "rain" };
        case 65: return { label: "Heavy rain", icon: "rainy_heavy", svg: "heavy_rain", shape: "cookie4", tone: "rain" };
        case 66: case 67: return { label: "Freezing rain", icon: "rainy_snow", svg: "sleet_hail", shape: "cookie4", tone: "ice" };
        case 71: case 73: case 75: case 77: return { label: "Snow", icon: "weather_snowy", svg: "heavy_snow", shape: "flower", tone: "snow" };
        case 80: return { label: "Showers", icon: "rainy_light", svg: day ? "rain_with_sunny" : "cloudy_with_rain", shape: "cookie4", tone: "rain" };
        case 81: case 82: return { label: "Heavy showers", icon: "rainy_heavy", svg: "heavy_rain", shape: "cookie4", tone: "rain" };
        case 85: case 86: return { label: "Snow showers", icon: "weather_snowy", svg: day ? "snow_with_sunny" : "cloudy_with_snow", shape: "flower", tone: "snow" };
        case 95: return { label: "Thunderstorm", icon: "thunderstorm", svg: "thunderstorms", shape: "boom", tone: "storm" };
        case 96: case 99: return { label: "Storm with hail", icon: "weather_hail", svg: "strong_thunderstorms", shape: "boom", tone: "storm" };
        }
        return { label: "–", icon: "cloud", svg: "cloudy", shape: "circle", tone: "" };
    }
    // ---- the symbols' colours: a fixed hue per kind of weather, turned a little toward the wallpaper's source colour
    // (the same harmonize as Files' tags, HSL hue capped at 6°); bright on a dark scheme, deeper on a light one ----
    readonly property var _tintBase: ({ sun: "#ffc53d", night: "#a3acff", cloud: "#aebcd0", fog: "#b4b6bb", rain: "#5cabff", ice: "#8fd8ff", snow: "#c4e8ff", storm: "#b88cff" })
    readonly property bool _darkScheme: Colors.surface.hslLightness < 0.5
    readonly property real _srcHue: Colors.source_color.hslHue
    readonly property var tints: {
        const out = {};
        Object.keys(_tintBase).forEach(k => {
            const c = Qt.color(_tintBase[k]);
            let h = c.hslHue;
            if (_srcHue >= 0 && h >= 0) {
                let d = (_srcHue - h) * 360;
                d = ((d + 540) % 360) - 180;
                h = ((h * 360 + Math.min(Math.abs(d) * 0.5, 6) * Math.sign(d)) % 360 + 360) % 360 / 360;
            }
            out[k] = Qt.hsla(h, c.hslSaturation, _darkScheme ? c.hslLightness : c.hslLightness * 0.55, 1);
        });
        return out;
    }
    // a condition (from condition()) -> its symbol colour; unknown weather stays on_surface_variant
    function tintOf(cond) {
        return cond && tints[cond.tone] ? tints[cond.tone] : Colors.on_surface_variant;
    }

    readonly property var nowCondition: now ? condition(now.code, now.isDay) : condition(-1, true)

    function refresh(opts) {
        refreshProc.run(Object.assign({ dir: Paths.state }, opts || {}));
    }
    function locateNow() { refresh({ locate: true, fetch: true }); }
    function search(q) {
        searching = true;
        searchProc.run({ q: q }, "search");
    }
    function pin(place) {
        refreshProc.run({ dir: Paths.state, place: place }, "pin");
    }
    function unpin() { pin(null); }

    function _apply(text) {
        let r;
        try {
            r = JSON.parse(text);
        } catch (e) {
            console.warn("weather: bad reply", text.slice(0, 200));
            return;
        }
        if (r.error && !r.forecast)
            console.warn("weather:", r.error);
        data = r;
        if (r.rainAlert)
            _rainAlert();
    }
    function _rainAlert() {
        const m = rainIn === null ? 0 : rainIn;
        const body = (m < 5 ? "Rain is starting" : "Rain in about " + m + " min") + (placeName ? " at " + placeName : "") + ".";
        Quickshell.execDetached(["notify-send", "-a", "Weather", "-i", "weather-showers", "Rain soon", body]);
    }

    // one run of the script at a time; a request that arrives meanwhile replaces the queued one
    component Runner: Process {
        id: r
        property var queued: null
        property string sub: "refresh"
        property string payload: ""
        signal done(string text)
        command: ["python3", "-I", wx.script, sub]
        stdinEnabled: true
        stdout: StdioCollector {
            onStreamFinished: r.done(text)
        }
        stderr: StdioCollector {
            onStreamFinished: if (text.trim() !== "") console.warn("weather.py:", text.trim().slice(-400))
        }
        onStarted: {
            write(payload);
            stdinEnabled = false;
        }
        onRunningChanged: {
            if (!running) {
                stdinEnabled = true;
                if (queued !== null) {
                    const q = queued;
                    queued = null;
                    run(q.obj, q.sub);
                }
            }
        }
        function run(obj, which) {
            if (running) {
                queued = { obj: obj, sub: which || "refresh" };
                return;
            }
            sub = which || "refresh";
            payload = JSON.stringify(obj);
            running = true;
        }
    }

    Runner {
        id: refreshProc
        onRunningChanged: wx.busy = running
        onDone: text => wx._apply(text)
    }
    Runner {
        id: searchProc
        onDone: text => {
            wx.searching = false;
            try {
                wx.searchResults = JSON.parse(text).results || [];
            } catch (e) {
                wx.searchResults = [];
            }
        }
    }

    // the last state, so the cards show something before the first refresh comes back
    FileView {
        id: store
        path: Paths.state + "/weather.json"
        printErrors: false
        blockLoading: true
        watchChanges: false
        onLoaded: {
            try {
                const r = JSON.parse(text());
                delete r.places;
                r.rainAlert = false;
                wx.data = r;
            } catch (e) {}
            wx.refresh();
        }
        onLoadFailed: wx.refresh()
    }

    Timer {
        interval: 15 * 60 * 1000
        running: true
        repeat: true
        onTriggered: wx.refresh()
    }
    // the clock for "updated N min ago", the sun's progress and the hourly window
    Timer {
        interval: 60 * 1000
        running: true
        repeat: true
        onTriggered: wx.nowMs = Date.now()
    }

    // network changes (another Wi-Fi, back online): the script re-locates when the SSID differs
    Process {
        id: netWatch
        running: true
        command: ["nmcli", "monitor"]
        stdout: SplitParser {
            onRead: line => {
                if (/connected|connectivity/i.test(line))
                    netSettle.restart();
            }
        }
        onExited: netRetry.restart()
    }
    Timer {
        id: netSettle
        interval: 8000
        onTriggered: wx.refresh()
    }
    Timer {
        id: netRetry
        interval: 30000
        onTriggered: netWatch.running = true
    }

    IpcHandler {
        target: "weather"
        function refresh(): void { wx.refresh({ fetch: true }); }
        function locate(): void { wx.locateNow(); }
        function pin(query: string): void {
            const once = () => {
                wx.searchResultsChanged.disconnect(once);
                if (wx.searchResults.length > 0)
                    wx.pin(wx.searchResults[0]);
            };
            wx.searchResultsChanged.connect(once);
            wx.search(query);
        }
        function unpin(): void { wx.unpin(); }
        function state(): string {
            return JSON.stringify({
                status: wx.status, busy: wx.busy, error: wx.error, place: wx.placeName, accuracy: wx.accuracyLabel,
                ageMin: wx.ageMin, now: wx.now, condition: wx.nowCondition.label, today: wx.today,
                aqi: wx.aqiBand, uv: wx.uvBand, rainIn: wx.rainIn, sunProgress: wx.sunProgress,
                hours: wx.nextHours.length, days: wx.daily.length, logDays: Object.keys(wx.log).length
            });
        }
        // shows the rain notification once, to check how it looks
        function testRain(): void { wx._rainAlert(); }
    }
}
