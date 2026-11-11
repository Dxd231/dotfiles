"""Weather for the shell: where the machine is, the forecast there, and a daily temperature log.

One run per call: `python3 -I weather.py <command>`, with a JSON object on stdin and one JSON object on stdout.
Services/Weather.qml is the only caller. The script owns `<dir>/weather.json` (dir comes on stdin), so the
QML side never writes it.

  refresh  {dir, locate?, fetch?}  locate when due, fetch when due, update the log; prints the state
  search   {q}                     places for the pin picker (Open-Meteo geocoding)
  pin      {dir, place|null}       pin a place (null goes back to the machine's location), then refresh

Location: the Wi-Fi networks NetworkManager already sees (BSSID + signal) go to BeaconDB, the open Ichnaea
service geoclue uses, which falls back to the IP address when the networks are unknown. It runs again when
the connected network changes, the fix is 3 h old, or `locate` is set. A pinned place skips all of it.
Weather: Open-Meteo forecast + air quality (no key). Place names: Nominatim reverse lookup, cached.
"""

import json
import math
import os
import re
import subprocess
import sys
import time
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor

UA = "quickshell-weather/1 (personal desktop shell)"
BEACONDB = "https://api.beacondb.net/v1/geolocate"
FORECAST = "https://api.open-meteo.com/v1/forecast"
AIR = "https://air-quality-api.open-meteo.com/v1/air-quality"
GEOCODE = "https://geocoding-api.open-meteo.com/v1/search"
NOMINATIM = "https://nominatim.openstreetmap.org/reverse"

LOCATE_EVERY = 3 * 3600
FETCH_EVERY = 10 * 60          # a refresh sooner than this reuses the last forecast
RAIN_COOLDOWN = 3 * 3600
LOG_DAYS = 400
PLACE_CACHE = 64


def http_json(url, params=None, body=None, timeout=12):
    if params:
        url += "?" + urllib.parse.urlencode(params)
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, headers={"User-Agent": UA, "Accept": "application/json"})
    if data is not None:
        req.add_header("Content-Type", "application/json")
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.loads(r.read().decode())


# ---------------------------------------------------------------- state

def load_state(path):
    try:
        with open(path) as f:
            s = json.load(f)
            return s if isinstance(s, dict) else {}
    except (OSError, ValueError):
        return {}


def save_state(path, s):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        json.dump(s, f, ensure_ascii=False, separators=(",", ":"))
    os.replace(tmp, path)


# ---------------------------------------------------------------- location

def _split_terse(line):
    # nmcli -t escapes ':' and '\' inside values with a backslash
    out, cur, esc = [], [], False
    for ch in line:
        if esc:
            cur.append(ch)
            esc = False
        elif ch == "\\":
            esc = True
        elif ch == ":":
            out.append("".join(cur))
            cur = []
        else:
            cur.append(ch)
    out.append("".join(cur))
    return out


def wifi_scan():
    """The networks NetworkManager has in its scan list, and the SSID we are connected to."""
    try:
        text = subprocess.run(["nmcli", "-t", "-f", "ACTIVE,BSSID,SIGNAL,FREQ,SSID", "dev", "wifi", "list"],
                              capture_output=True, text=True, timeout=15).stdout
    except (OSError, subprocess.SubprocessError):
        return [], ""
    aps, ssid = [], ""
    for line in text.splitlines():
        f = _split_terse(line)
        if len(f) < 5:
            continue
        active, bssid, signal, freq, name = f[0], f[1], f[2], f[3], ":".join(f[4:])
        if active == "yes":
            ssid = name
        if name.endswith("_nomap") or not re.fullmatch(r"[0-9A-Fa-f]{2}(:[0-9A-Fa-f]{2}){5}", bssid):
            continue
        ap = {"macAddress": bssid.lower()}
        try:
            # nmcli reports quality in percent; Ichnaea wants dBm (NetworkManager maps -100..-50 dBm to 0..100)
            ap["signalStrength"] = int(int(signal) / 2 - 100)
        except ValueError:
            pass
        m = re.match(r"(\d+)", freq)
        if m:
            ap["frequency"] = int(m.group(1))
        aps.append(ap)
    return aps, ssid


def locate(aps):
    body = {"considerIp": True, "fallbacks": {"ipf": True, "lacf": True}}
    if len(aps) >= 2:
        body["wifiAccessPoints"] = aps
    r = http_json(BEACONDB, body=body)
    loc = r.get("location") or {}
    fb = r.get("fallback")
    return {"lat": loc["lat"], "lon": loc["lng"], "accuracy": round(r.get("accuracy") or 0),
            "source": "ip" if fb == "ipf" else "cell" if fb == "lacf" else "wifi" if len(aps) >= 2 else "ip"}


def place_name(s, lat, lon):
    key = f"{lat:.2f},{lon:.2f}"
    cache = s.setdefault("places", {})
    if key in cache:
        return cache[key]
    try:
        r = http_json(NOMINATIM, {"format": "jsonv2", "lat": lat, "lon": lon, "zoom": 14, "accept-language": "en"})
    except Exception:
        return ""
    a = r.get("address") or {}
    near = a.get("neighbourhood") or a.get("suburb") or a.get("village") or a.get("quarter") or a.get("city_district") or ""
    town = a.get("city") or a.get("town") or a.get("municipality") or a.get("county") or a.get("state") or ""
    name = ", ".join(x for x in (near, town) if x) or r.get("name") or ""
    cache[key] = name
    while len(cache) > PLACE_CACHE:
        cache.pop(next(iter(cache)))
    return name


def distance_km(a, b):
    la1, lo1, la2, lo2 = map(math.radians, (a["lat"], a["lon"], b["lat"], b["lon"]))
    h = math.sin((la2 - la1) / 2) ** 2 + math.cos(la1) * math.cos(la2) * math.sin((lo2 - lo1) / 2) ** 2
    return 12742 * math.asin(math.sqrt(h))


# ---------------------------------------------------------------- weather

def fetch(lat, lon):
    common = {"latitude": f"{lat:.4f}", "longitude": f"{lon:.4f}", "timezone": "auto", "timeformat": "unixtime"}
    fc = dict(common,
              current="temperature_2m,apparent_temperature,weather_code,is_day,relative_humidity_2m,"
                      "wind_speed_10m,wind_direction_10m,precipitation,uv_index",
              hourly="temperature_2m,weather_code,is_day,precipitation_probability,precipitation,uv_index",
              daily="weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,uv_index_max,"
                    "precipitation_probability_max,precipitation_sum",
              minutely_15="precipitation", forecast_minutely_15=12,
              past_days=7, forecast_days=16, wind_speed_unit="kmh")
    aq = dict(common, current="us_aqi,pm2_5,pm10", hourly="us_aqi", forecast_days=2)
    with ThreadPoolExecutor(2) as ex:
        f1 = ex.submit(http_json, FORECAST, fc)
        f2 = ex.submit(http_json, AIR, aq)
        w = f1.result()
        try:
            a = f2.result()
        except Exception:
            a = {}
    return w, a


def _local(t, off):
    return time.gmtime(t + off)


def _hm(t, off):
    return time.strftime("%H:%M", _local(t, off))


def _date(t, off):
    return time.strftime("%Y-%m-%d", _local(t, off))


def normalize(w, a):
    off = w.get("utc_offset_seconds") or 0
    c = w.get("current") or {}
    now = {"t": c.get("time"), "temp": c.get("temperature_2m"), "feels": c.get("apparent_temperature"),
           "code": c.get("weather_code"), "isDay": bool(c.get("is_day")), "humidity": c.get("relative_humidity_2m"),
           "wind": c.get("wind_speed_10m"), "windDir": c.get("wind_direction_10m"),
           "precip": c.get("precipitation"), "uv": c.get("uv_index")}
    h = w.get("hourly") or {}
    hourly = [{"t": t, "h": _local(t, off).tm_hour, "temp": h["temperature_2m"][i], "code": h["weather_code"][i],
               "isDay": bool(h["is_day"][i]), "pop": h["precipitation_probability"][i],
               "precip": h["precipitation"][i], "uv": h["uv_index"][i]}
              for i, t in enumerate(h.get("time") or [])]
    d = w.get("daily") or {}
    daily = [{"date": _date(t, off), "t": t, "code": d["weather_code"][i], "max": d["temperature_2m_max"][i],
              "min": d["temperature_2m_min"][i], "sunrise": d["sunrise"][i], "sunset": d["sunset"][i],
              "sunriseLabel": _hm(d["sunrise"][i], off) if d["sunrise"][i] else "",
              "sunsetLabel": _hm(d["sunset"][i], off) if d["sunset"][i] else "",
              "uvMax": d["uv_index_max"][i], "popMax": d["precipitation_probability_max"][i],
              "precipSum": d["precipitation_sum"][i]}
             for i, t in enumerate(d.get("time") or [])]
    m = w.get("minutely_15") or {}
    rain15 = [{"t": t, "precip": m["precipitation"][i]} for i, t in enumerate(m.get("time") or [])]
    ac = (a or {}).get("current") or {}
    aqi = {"us": ac.get("us_aqi"), "pm25": ac.get("pm2_5"), "pm10": ac.get("pm10")} if ac else None
    return {"utcOffset": off, "timezone": w.get("timezone", ""), "now": now, "hourly": hourly, "daily": daily,
            "rain15": rain15, "aqi": aqi}


def rain_soon(fc, now_t):
    """Minutes until rain within the next hour, or None."""
    for r in fc.get("rain15") or []:
        if now_t - 900 <= r["t"] <= now_t + 3600 and (r["precip"] or 0) >= 0.2:
            return max(0, round((r["t"] - now_t) / 60))
    for x in fc.get("hourly") or []:
        if now_t - 3600 < x["t"] <= now_t + 3600 and (x["pop"] or 0) >= 60 and (x["precip"] or 0) >= 0.2:
            return max(0, round((x["t"] - now_t) / 60))
    return None


def update_log(s, fc, now_t):
    """One row per local day at the machine's own location: min/max from the hourly temperatures so far."""
    log = s.setdefault("log", {})
    off = fc["utcOffset"]
    days = {}
    for x in fc["hourly"]:
        if x["t"] > now_t or x["temp"] is None:
            continue
        r = days.setdefault(_date(x["t"], off), {"min": x["temp"], "max": x["temp"]})
        r["min"] = min(r["min"], x["temp"])
        r["max"] = max(r["max"], x["temp"])
    codes = {d["date"]: d["code"] for d in fc["daily"]}
    for date, r in days.items():
        row = log.get(date, {})
        row.update({"min": round(r["min"], 1), "max": round(r["max"], 1), "code": codes.get(date, row.get("code"))})
        log[date] = row
    us = (fc.get("aqi") or {}).get("us")
    if us is not None:
        row = log.setdefault(_date(now_t, off), {})
        row["aqiMax"] = max(row.get("aqiMax") or 0, us)
    for k in sorted(log)[:-LOG_DAYS]:
        del log[k]


# ---------------------------------------------------------------- commands

def refresh(req, s):
    now_t = int(time.time())
    pinned = s.get("pinned")
    s.pop("error", None)
    moved = False
    if pinned:
        target = {"lat": pinned["lat"], "lon": pinned["lon"]}
    else:
        loc = s.get("location") or {}
        aps, ssid = wifi_scan()
        due = req.get("locate") or not loc.get("lat") or ssid != loc.get("ssid", "") or now_t - (loc.get("at") or 0) > LOCATE_EVERY
        if due:
            try:
                fix = locate(aps)
                fix.update(ssid=ssid, at=now_t)
                moved = not loc.get("lat") or distance_km(loc, fix) > 2
                fix["name"] = place_name(s, fix["lat"], fix["lon"]) or (loc.get("name", "") if not moved else "")
                s["location"] = loc = fix
            except Exception as e:
                s["error"] = f"locate: {e}"
        if not loc.get("lat"):
            return s
        target = loc
    last = s.get("forecastAt") or 0
    if req.get("fetch") or moved or not s.get("forecast") or now_t - last >= FETCH_EVERY \
            or s.get("forecastFor") != [round(target["lat"], 2), round(target["lon"], 2)]:
        try:
            w, a = fetch(target["lat"], target["lon"])
            s["forecast"] = normalize(w, a)
            s["forecastAt"] = now_t
            s["forecastFor"] = [round(target["lat"], 2), round(target["lon"], 2)]
        except Exception as e:
            s["error"] = f"forecast: {e}"
            return s
        if not pinned:
            update_log(s, s["forecast"], now_t)
    fc = s.get("forecast") or {}
    soon = rain_soon(fc, now_t)
    s["rainIn"] = soon
    # alert once per rain spell: the spell ends when a refresh sees no rain coming
    s["rainAlert"] = False
    if soon is None:
        s["rainSpell"] = False
    elif not s.get("rainSpell"):
        s["rainSpell"] = True
        if now_t - (s.get("rainAlertAt") or 0) >= RAIN_COOLDOWN:
            s["rainAlert"] = True
            s["rainAlertAt"] = now_t
    return s


def search(req):
    q = (req.get("q") or "").strip()
    if not q:
        return {"results": []}
    # pasted coordinates ("21.0285, 105.8542" from a map) pin that exact point
    m = re.fullmatch(r"\s*(-?\d+(?:\.\d+)?)\s*[,\s]\s*(-?\d+(?:\.\d+)?)\s*", q)
    if m and abs(float(m.group(1))) <= 90 and abs(float(m.group(2))) <= 180:
        lat, lon = float(m.group(1)), float(m.group(2))
        name = place_name({}, lat, lon) or f"{lat:.4f}, {lon:.4f}"
        return {"results": [{"name": name, "admin": "", "country": "", "lat": lat, "lon": lon, "timezone": ""}]}
    r = http_json(GEOCODE, {"name": q, "count": 8, "language": "en", "format": "json"})
    out = []
    for x in r.get("results") or []:
        out.append({"name": x.get("name", ""), "admin": x.get("admin1", ""), "country": x.get("country", ""),
                    "lat": x["latitude"], "lon": x["longitude"], "timezone": x.get("timezone", "")})
    return {"results": out}


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    try:
        req = json.loads(sys.stdin.read() or "{}")
    except ValueError:
        req = {}
    if cmd == "search":
        try:
            print(json.dumps(search(req), ensure_ascii=False))
        except Exception as e:
            print(json.dumps({"results": [], "error": str(e)}))
        return
    path = os.path.join(req.get("dir") or ".", "weather.json")
    s = load_state(path)
    if cmd == "pin":
        p = req.get("place")
        if p:
            s["pinned"] = {"name": p.get("name", ""), "admin": p.get("admin", ""), "country": p.get("country", ""),
                           "lat": float(p["lat"]), "lon": float(p["lon"])}
        else:
            s.pop("pinned", None)
        req = {"fetch": True, "locate": not p}
        cmd = "refresh"
    if cmd != "refresh":
        print(json.dumps({"error": f"unknown command {cmd!r}"}))
        return
    s = refresh(req, s)
    s["checkedAt"] = int(time.time())
    save_state(path, s)
    out = dict(s)
    out.pop("places", None)
    print(json.dumps(out, ensure_ascii=False))


if __name__ == "__main__":
    main()
