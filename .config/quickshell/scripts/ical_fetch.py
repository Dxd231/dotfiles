"""Subscribed calendars (ICS feeds) for the shell's calendar panel.

One run per call: `python3 -I ical_fetch.py fetch`, with a JSON object on stdin and one JSON object on stdout.
Services/Calendar.qml is the only caller. The script owns `<cache>/calendar-feeds.json`.

  fetch  {cache, subs: [{id, url}], force?}  fetch each feed (unless fetched < 10 min ago), expand repeats
                                              from 90 days back to 400 days ahead, print the cache

Times come out in the machine's local time. A feed that fails keeps its last good events and reports the error.
Needs python-icalendar, python-recurring-ical-events and python-x-wr-timezone (Arch extra); without them every
feed reports `libs`. Feed URLs are secrets (Google's private address): they are never printed or logged.
"""

import datetime as dt
import json
import os
import sys
import time
import urllib.request

UA = "quickshell-calendar/1.0"
FETCH_EVERY = 10 * 60
BACK_DAYS = 90
AHEAD_DAYS = 400


def load(path):
    try:
        with open(path) as f:
            s = json.load(f)
            return s if isinstance(s, dict) else {}
    except (OSError, ValueError):
        return {}


def save(path, s):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        json.dump(s, f, ensure_ascii=False, separators=(",", ":"))
    os.replace(tmp, path)


def libs():
    try:
        import icalendar  # noqa: F401
        import recurring_ical_events  # noqa: F401
        import x_wr_timezone  # noqa: F401
        return True
    except ImportError:
        return False


def download(url):
    if url.startswith("webcal://"):
        url = "https://" + url[len("webcal://"):]
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": "text/calendar"})
    with urllib.request.urlopen(req, timeout=15) as r:
        return r.read()


def text(v):
    return str(v).strip() if v is not None else ""


def expand(raw, sub_id):
    import icalendar
    import recurring_ical_events
    import x_wr_timezone

    cal = x_wr_timezone.to_standard(icalendar.Calendar.from_ical(raw))
    today = dt.date.today()
    start, end = today - dt.timedelta(days=BACK_DAYS), today + dt.timedelta(days=AHEAD_DAYS)
    out = []
    for ev in recurring_ical_events.of(cal, skip_bad_series=True).between(start, end):
        if text(ev.get("STATUS")).upper() == "CANCELLED":
            continue
        s = ev.get("DTSTART")
        if s is None:
            continue
        s = s.dt
        e = ev.get("DTEND")
        e = e.dt if e is not None else None
        uid = text(ev.get("UID"))
        title = text(ev.get("SUMMARY")) or "(No title)"
        loc = text(ev.get("LOCATION"))
        if isinstance(s, dt.datetime):
            s = s.astimezone() if s.tzinfo else s
            e = (e.astimezone() if isinstance(e, dt.datetime) and e.tzinfo else e) if isinstance(e, dt.datetime) else s
            out.append({"sub": sub_id, "uid": uid, "title": title, "location": loc, "allDay": False,
                        "date": s.date().isoformat(), "start": s.strftime("%H:%M"),
                        "end": e.strftime("%H:%M") if e.date() == s.date() else "24:00",
                        "endDate": e.date().isoformat()})
        else:
            # all-day: DTEND is exclusive; one entry per day it covers
            last = (e - dt.timedelta(days=1)) if isinstance(e, dt.date) and e > s else s
            d = max(s, start)
            while d <= min(last, end):
                out.append({"sub": sub_id, "uid": uid, "title": title, "location": loc, "allDay": True,
                            "date": d.isoformat(), "start": "", "end": "", "endDate": last.isoformat()})
                d += dt.timedelta(days=1)
    return out


def fetch(req):
    path = os.path.join(req.get("cache") or ".", "calendar-feeds.json")
    s = load(path)
    feeds = s.get("feeds") or {}
    now = int(time.time())
    have_libs = libs()
    keep = {}
    for sub in req.get("subs") or []:
        sid, url = str(sub.get("id", "")), str(sub.get("url", ""))
        if not sid or not url:
            continue
        f = feeds.get(sid) or {"events": [], "fetchedAt": 0}
        if not have_libs:
            f["error"] = "libs"
        elif req.get("force") or now - f.get("fetchedAt", 0) >= FETCH_EVERY or f.get("error"):
            try:
                f["events"] = expand(download(url), sid)
                f["fetchedAt"] = now
                f["error"] = ""
            except Exception as e:  # noqa: BLE001 - any failure keeps the old events
                f["error"] = type(e).__name__ + ": " + str(e).replace(url, "<url>")[:200]
        keep[sid] = f
    s = {"feeds": keep, "libs": have_libs, "checkedAt": now}
    save(path, s)
    return s


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    try:
        req = json.loads(sys.stdin.read() or "{}")
    except ValueError:
        req = {}
    if cmd != "fetch":
        print(json.dumps({"error": f"unknown command {cmd!r}"}))
        return
    print(json.dumps(fetch(req), ensure_ascii=False))


if __name__ == "__main__":
    main()
