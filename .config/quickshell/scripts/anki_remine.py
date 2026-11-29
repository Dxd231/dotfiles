#!/usr/bin/env python3
"""Anki remining helper for Quickshell's headless Anki client.

Matches existing Kiku notes back to their source anime video and sidecar subtitle file
in /mnt/GAME_DISK/Animes (and mpv.jsonl history), so cards can be:
  - inspected (video path, subtitle cues around timestamp, current snapshot resolution)
  - re-captured at higher resolution (480p animated AVIF / 720p still AVIF + MP3 audio)
    with optional start/end timestamp nudges
  - re-spanned to include/exclude neighbouring subtitle lines (+ AJT furigana rebuild + media)
  - re-fetched from Yomitan (if LibreWolf is running) + AJT furigana rebuild
  - batch-upgraded from low-res (<= 240p) snapshots to 480p with streaming NDJSON progress

All note updates preserve noteId and Anki review history.
"""
import base64
import json
import os
import re
import subprocess
import sys
import tempfile
import urllib.error
import urllib.request

ANKI_URL = os.environ.get("QS_ANKI_URL", "http://127.0.0.1:8765")
AJT_URL = os.environ.get("QS_AJT_URL", "http://127.0.0.1:8766")
YOMITAN_URL = os.environ.get("QS_YOMITAN_URL", "http://127.0.0.1:19633")
ANKI_PROFILE = os.environ.get("QS_ANKI_PROFILE", os.path.expanduser("~/.local/share/Anki2/User 1"))
MEDIA_DIR = os.path.join(ANKI_PROFILE, "collection.media")
SUBS2SRS_CONF = os.path.expanduser("~/.config/mpv/script-opts/subs2srs.conf")
MPV_LOG = os.path.join(
    os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"),
    "quickshell", "immersion", "mpv.jsonl",
)
VIDEO_ROOTS = [
    os.environ.get("QS_ANIME_ROOT", "/mnt/GAME_DISK/Animes"),
    os.path.expanduser("~/Videos"),
]
VIDEO_EXTS = (".mkv", ".mp4", ".webm", ".m4v", ".avi")
SUB_EXTS = (".srt", ".ass", ".ssa", ".vtt")
MEDIA_TMP = os.path.join(tempfile.gettempdir(), "qs-anki-remine")


# ---- config & AnkiConnect helpers ----

def read_subs2srs():
    opts = {}
    try:
        with open(SUBS2SRS_CONF, encoding="utf-8", errors="replace") as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                k, v = line.split("=", 1)
                opts[k.strip()] = v.strip()
    except OSError:
        pass
    return opts


def anki(action, **params):
    payload = json.dumps({"action": action, "version": 6, "params": params}).encode("utf-8")
    req = urllib.request.Request(ANKI_URL, data=payload, headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=20) as resp:
        res = json.loads(resp.read().decode("utf-8"))
    if res.get("error"):
        raise RuntimeError(res["error"])
    return res.get("result")


def ajt_rebuild(note_id):
    try:
        payload = json.dumps({"noteId": int(note_id)}).encode("utf-8")
        req = urllib.request.Request(
            AJT_URL + "/rebuild", data=payload, headers={"Content-Type": "application/json"}
        )
        with urllib.request.urlopen(req, timeout=25) as resp:
            return json.loads(resp.read().decode("utf-8"))
    except Exception as e:
        return {"ok": False, "error": str(e)}


# ---- timestamp & filename matching ----

def sanitize_stem(path):
    stem = re.sub(r"\.\w+$", "", os.path.basename(path))
    return re.sub(r"[\W_]+", "", stem)[:40].lower() or "clip"


def fmt_hms(t):
    t = max(0.0, float(t))
    h, m, sec = int(t // 3600), int(t // 60) % 60, int(t % 60)
    return ("%dh" % h if h else "") + "%02dm%02ds%03dms" % (m, sec, int(round(t * 1000)) % 1000)


_HMS_RE = re.compile(r"(?:(\d+)h)?(\d+)m(\d+)s(\d+)ms")


def parse_hms(s):
    m = _HMS_RE.fullmatch(s)
    if not m:
        return None
    h = int(m.group(1) or 0)
    mi = int(m.group(2))
    sec = int(m.group(3))
    ms = int(m.group(4))
    return h * 3600.0 + mi * 60.0 + sec + ms / 1000.0


def parse_media_name(filename):
    """Parse `show_06m38s190ms_06m42s500ms.avif` or `show_06m38s190ms.avif` -> (show, t0, t1)."""
    if not filename:
        return "", None, None
    base = os.path.splitext(os.path.basename(filename))[0]
    parts = base.split("_")
    if len(parts) >= 3:
        t0 = parse_hms(parts[-2])
        t1 = parse_hms(parts[-1])
        if t0 is not None and t1 is not None:
            return "_".join(parts[:-2]).lower(), t0, t1
    if len(parts) >= 2:
        t0 = parse_hms(parts[-1])
        if t0 is not None:
            return "_".join(parts[:-1]).lower(), max(0.0, t0 - 1.5), t0 + 1.5
    return "", None, None


def extract_img_src(html_val):
    m = re.search(r'<img[^>]+src=["\']([^"\']+)["\']', html_val or "")
    return m.group(1) if m else ""


def extract_sound_name(val):
    m = re.search(r"\[sound:([^\]]+)\]", val or "")
    return m.group(1) if m else ""


def build_video_index():
    """Map sanitized stem -> full video path across VIDEO_ROOTS and mpv.jsonl."""
    idx = {}
    for root in VIDEO_ROOTS:
        if not os.path.isdir(root):
            continue
        for dirpath, _dirs, files in os.walk(root):
            for fn in files:
                if fn.lower().endswith(VIDEO_EXTS):
                    full = os.path.join(dirpath, fn)
                    key = sanitize_stem(fn)
                    idx.setdefault(key, full)
    if os.path.isfile(MPV_LOG):
        try:
            with open(MPV_LOG, encoding="utf-8", errors="replace") as f:
                for line in f:
                    try:
                        row = json.loads(line)
                    except Exception:
                        continue
                    p = row.get("path") or ""
                    if p and os.path.isfile(p) and p.lower().endswith(VIDEO_EXTS):
                        idx.setdefault(sanitize_stem(p), p)
        except OSError:
            pass
    return idx


def find_video(show_key, idx):
    if not show_key:
        return ""
    if show_key in idx:
        return idx[show_key]
    # Prefix match (some tools truncate at 30-40 chars)
    for k, path in idx.items():
        if k.startswith(show_key) or show_key.startswith(k):
            return path
    return ""


def find_subtitle(video_path):
    if not video_path or not os.path.isfile(video_path):
        return ""
    stem = os.path.splitext(video_path)[0]
    for ext in SUB_EXTS:
        cand = stem + ext
        if os.path.isfile(cand):
            return cand
    # Fallback: look for .ja.srt / .jp.srt / .jpn.srt
    for suffix in (".ja", ".jp", ".jpn", ".Japanese"):
        for ext in SUB_EXTS:
            cand = stem + suffix + ext
            if os.path.isfile(cand):
                return cand
    return ""


# ---- subtitle parser (SRT & ASS) ----

def _srt_time(s):
    m = re.match(r"(\d+):(\d+):(\d+)[,.](\d+)", s.strip())
    if not m:
        return 0.0
    h, mi, sec, ms = int(m.group(1)), int(m.group(2)), int(m.group(3)), m.group(4)
    ms_val = int(ms.ljust(3, "0")[:3])
    return h * 3600.0 + mi * 60.0 + sec + ms_val / 1000.0


def _ass_time(s):
    m = re.match(r"(\d+):(\d+):(\d+)\.(\d+)", s.strip())
    if not m:
        return 0.0
    h, mi, sec, cs = int(m.group(1)), int(m.group(2)), int(m.group(3)), m.group(4)
    cs_val = int(cs.ljust(2, "0")[:2])
    return h * 3600.0 + mi * 60.0 + sec + cs_val / 100.0


def _clean_sub_text(text):
    text = re.sub(r"\{[^}]*\}", "", text)  # ASS override tags
    text = re.sub(r"<[^>]+>", "", text)    # HTML tags
    text = text.replace("\\N", " ").replace("\\n", " ").replace("\r", "")
    lines = [ln.strip() for ln in text.split("\n") if ln.strip()]
    return " ".join(lines).strip()


def parse_subtitles(sub_path):
    """Return list of (start_sec, end_sec, text) sorted by start."""
    if not sub_path or not os.path.isfile(sub_path):
        return []
    with open(sub_path, encoding="utf-8-sig", errors="replace") as f:
        raw = f.read()
    cues = []
    ext = os.path.splitext(sub_path)[1].lower()
    if ext in (".ass", ".ssa"):
        for line in raw.splitlines():
            if not line.startswith("Dialogue:"):
                continue
            parts = line.split(",", 9)
            if len(parts) < 10:
                continue
            t0, t1 = _ass_time(parts[1]), _ass_time(parts[2])
            txt = _clean_sub_text(parts[9])
            if txt:
                cues.append((t0, t1, txt))
    else:
        for block in re.split(r"\r?\n\s*\r?\n", raw):
            lines = [ln.strip() for ln in block.splitlines() if ln.strip()]
            ts_idx = -1
            for i, ln in enumerate(lines):
                if "-->" in ln:
                    ts_idx = i
                    break
            if ts_idx < 0:
                continue
            ts_parts = lines[ts_idx].split("-->")
            t0 = _srt_time(ts_parts[0])
            t1 = _srt_time(ts_parts[1].split()[0])
            txt = _clean_sub_text("\n".join(lines[ts_idx + 1:]))
            if txt:
                cues.append((t0, t1, txt))
    cues.sort(key=lambda c: (c[0], c[1]))
    return cues


def strip_html(s):
    return re.sub(r"<[^>]+>", "", s or "").strip()


# ---- media probing & ffmpeg ----

def probe_image_size(path):
    if not path or not os.path.isfile(path):
        return 0, 0
    try:
        r = subprocess.run(
            ["ffprobe", "-v", "error", "-select_streams", "v:0",
             "-show_entries", "stream=width,height", "-of", "json", path],
            capture_output=True, text=True, timeout=10,
        )
        data = json.loads(r.stdout or "{}")
        streams = data.get("streams") or []
        if streams:
            return int(streams[0].get("width") or 0), int(streams[0].get("height") or 0)
    except Exception:
        pass
    return 0, 0


def pick_jp_audio_map(video_path):
    """Prefer Japanese audio stream if the container has multiple audio tracks."""
    try:
        r = subprocess.run(
            ["ffprobe", "-v", "error", "-select_streams", "a",
             "-show_entries", "stream=index:stream_tags=language,title", "-of", "json", video_path],
            capture_output=True, text=True, timeout=10,
        )
        streams = json.loads(r.stdout or "{}").get("streams") or []
        if len(streams) <= 1:
            return "0:a:0"
        for s in streams:
            tags = s.get("tags") or {}
            lang = (tags.get("language") or "").lower()
            title = (tags.get("title") or "").lower()
            if lang in ("jpn", "ja", "jap") or "japan" in title:
                return "0:%d" % int(s["index"])
    except Exception:
        pass
    return "0:a:0"


def run_ffmpeg(args):
    r = subprocess.run(
        ["ffmpeg", "-hide_banner", "-loglevel", "error", "-y"] + args,
        capture_output=True, text=True, timeout=180,
    )
    if r.returncode != 0:
        msg = r.stderr.strip().splitlines()[-1] if r.stderr.strip() else "ffmpeg failed"
        raise RuntimeError(msg)


def encode_and_store_media(note_id, video_path, t0, t1, animated=True, capture_pic=True, capture_audio=False):
    if not video_path or not os.path.isfile(video_path):
        raise RuntimeError("Source video not found on disk")
    t0 = max(0.0, float(t0))
    t1 = max(t0 + 0.4, float(t1))
    dur = min(14.0, t1 - t0)
    opts = read_subs2srs()
    show = sanitize_stem(video_path)
    os.makedirs(MEDIA_TMP, exist_ok=True)

    fields = {}
    out = {"noteId": int(note_id), "t0": round(t0, 3), "t1": round(t0 + dur, 3)}

    if capture_audio:
        afmt = opts.get("audio_format", "mp3")
        ext = ".ogg" if afmt == "opus" and opts.get("opus_container", "ogg") == "ogg" else ".opus" if afmt == "opus" else ".mp3"
        aname = "%s_%s_%s%s" % (show, fmt_hms(t0), fmt_hms(t0 + dur), ext)
        apath = os.path.join(MEDIA_TMP, aname)
        codec = ["-c:a", "libopus"] if afmt == "opus" else ["-c:a", "libmp3lame"]
        amap = pick_jp_audio_map(video_path)
        run_ffmpeg(
            ["-ss", "%.3f" % t0, "-t", "%.3f" % dur, "-i", video_path, "-map", amap, "-vn"]
            + codec + ["-b:a", opts.get("audio_bitrate", "128k"), apath]
        )
        with open(apath, "rb") as f:
            b64 = base64.b64encode(f.read()).decode("ascii")
        os.remove(apath)
        anki("storeMediaFile", filename=aname, data=b64)
        fields[opts.get("audio_field", "SentenceAudio")] = opts.get("audio_template", "[sound:%s]").replace("%s", aname)
        out["audio"] = aname

    if capture_pic:
        if animated:
            h = opts.get("animated_snapshot_height", "720")
            fps = opts.get("animated_snapshot_fps", "24")
            q = int(opts.get("animated_snapshot_quality", "80"))
            crf = str(max(12, min(50, 100 - q)))
            pname = "%s_%s_%s.avif" % (show, fmt_hms(t0), fmt_hms(t0 + dur))
            ppath = os.path.join(MEDIA_TMP, pname)
            run_ffmpeg([
                "-ss", "%.3f" % t0, "-t", "%.3f" % dur, "-i", video_path, "-an", "-sn",
                "-vf", "fps=%s,scale=-2:%s:flags=lanczos" % (fps, h),
                "-c:v", "libsvtav1", "-crf", crf, "-preset", "6", ppath,
            ])
        else:
            h = opts.get("snapshot_height", "1080")
            q = opts.get("snapshot_quality", "15")
            mid = t0 + dur / 2.0
            pname = "%s_%s.avif" % (show, fmt_hms(mid))
            ppath = os.path.join(MEDIA_TMP, pname)
            run_ffmpeg([
                "-ss", "%.3f" % mid, "-i", video_path, "-frames:v", "1", "-an", "-sn",
                "-vf", "scale=-2:%s:flags=lanczos" % h,
                "-c:v", "libaom-av1", "-still-picture", "1", "-crf", q, "-cpu-used", "8", ppath,
            ])
        w, ph = probe_image_size(ppath)
        with open(ppath, "rb") as f:
            b64 = base64.b64encode(f.read()).decode("ascii")
        os.remove(ppath)
        anki("storeMediaFile", filename=pname, data=b64)
        fields[opts.get("image_field", "Picture")] = opts.get("image_template", '<img alt="snapshot" src="%s">').replace("%s", pname)
        out["picture"] = pname
        out["picWidth"] = w
        out["picHeight"] = ph

    if fields:
        anki("updateNoteFields", note={"id": int(note_id), "fields": fields})
    out["done"] = True
    return out


# ---- operations ----

def op_inspect(note_id):
    notes = anki("notesInfo", notes=[int(note_id)])
    if not notes:
        raise RuntimeError("Note not found")
    n = notes[0]
    f = n.get("fields") or {}
    expr = strip_html((f.get("Expression") or {}).get("value", ""))
    reading = strip_html((f.get("ExpressionReading") or {}).get("value", ""))
    sentence = strip_html((f.get("Sentence") or {}).get("value", ""))
    pic_name = extract_img_src((f.get("Picture") or {}).get("value", ""))
    aud_name = extract_sound_name((f.get("SentenceAudio") or {}).get("value", ""))
    misc = strip_html((f.get("MiscInfo") or {}).get("value", ""))

    show_p, pt0, pt1 = parse_media_name(pic_name)
    show_a, at0, at1 = parse_media_name(aud_name)
    show_key = show_p or show_a
    t0 = pt0 if pt0 is not None else at0
    t1 = pt1 if pt1 is not None else at1

    idx = build_video_index()
    video_path = find_video(show_key, idx)
    sub_path = find_subtitle(video_path)

    pic_path = os.path.join(MEDIA_DIR, pic_name) if pic_name else ""
    pw, ph = probe_image_size(pic_path)

    cues_out = []
    span = [-1, -1]
    center_line = -1
    if sub_path and t0 is not None:
        all_cues = parse_subtitles(sub_path)
        if all_cues:
            mid = (t0 + (t1 if t1 is not None else t0)) / 2.0
            # Find cues overlapping [t0, t1] or closest to mid
            best_i = min(range(len(all_cues)), key=lambda i: abs((all_cues[i][0] + all_cues[i][1]) / 2.0 - mid))
            overlap = [
                i for i, (s, e, _tx) in enumerate(all_cues)
                if e >= t0 + 0.15 and s <= (t1 if t1 is not None else t0 + 1.0) - 0.15
            ]
            if overlap:
                span = [overlap[0], overlap[-1]]
                center_line = overlap[0]
            else:
                span = [best_i, best_i]
                center_line = best_i
            lo = max(0, span[0] - 4)
            hi = min(len(all_cues) - 1, span[1] + 4)
            for i in range(lo, hi + 1):
                cues_out.append({
                    "i": i,
                    "start": round(all_cues[i][0], 3),
                    "end": round(all_cues[i][1], 3),
                    "text": all_cues[i][2],
                })

    return {
        "noteId": int(note_id),
        "expression": expr,
        "reading": reading,
        "sentence": sentence,
        "misc": misc,
        "showKey": show_key,
        "videoPath": video_path,
        "videoName": os.path.basename(video_path) if video_path else "",
        "subPath": sub_path,
        "t0": round(t0, 3) if t0 is not None else -1,
        "t1": round(t1, 3) if t1 is not None else -1,
        "currentPic": pic_name,
        "picWidth": pw,
        "picHeight": ph,
        "cues": cues_out,
        "span": span,
        "line": center_line,
    }


def op_recapture(req):
    return encode_and_store_media(
        note_id=req["noteId"],
        video_path=req["videoPath"],
        t0=req["t0"],
        t1=req["t1"],
        animated=bool(req.get("animated", True)),
        capture_pic=bool(req.get("capturePicture", True)),
        capture_audio=bool(req.get("captureAudio", False)),
    )


def op_respan(req):
    note_id = int(req["noteId"])
    sub_path = req.get("subPath") or ""
    video_path = req.get("videoPath") or ""
    a, b = int(req["span"][0]), int(req["span"][1])
    if a > b:
        a, b = b, a
    cues = parse_subtitles(sub_path)
    if not cues or a < 0 or b >= len(cues):
        raise RuntimeError("Invalid subtitle span")

    raw_text = "".join(cues[i][2] for i in range(a, b + 1))
    expr = (req.get("expression") or "").strip()
    if expr and expr in raw_text:
        sentence_html = raw_text.replace(expr, "<b>%s</b>" % expr, 1)
    else:
        sentence_html = raw_text

    # Update Sentence + clear derived SentenceFurigana so AJT rebuilds it fresh
    anki("updateNoteFields", note={"id": note_id, "fields": {
        "Sentence": sentence_html,
        "SentenceFurigana": "",
    }})
    ajt_res = ajt_rebuild(note_id)

    t0, t1 = cues[a][0], cues[b][1]
    media_res = {}
    if req.get("captureMedia", True) and video_path and os.path.isfile(video_path):
        media_res = encode_and_store_media(
            note_id=note_id,
            video_path=video_path,
            t0=t0,
            t1=t1,
            animated=bool(req.get("animated", True)),
            capture_pic=True,
            capture_audio=True,
        )

    return {
        "done": True,
        "noteId": note_id,
        "sentence": sentence_html,
        "t0": round(t0, 3),
        "t1": round(t1, 3),
        "ajt": ajt_res,
        "media": media_res,
    }


def op_refetch(req):
    note_id = int(req["noteId"])
    term = (req.get("term") or "").strip()
    reading = (req.get("reading") or "").strip()
    yomitan_ok = False
    yomitan_msg = ""

    # Try Yomitan API if LibreWolf is running
    if term:
        try:
            body = json.dumps({"term": term, "reading": reading}).encode("utf-8")
            r = urllib.request.Request(
                YOMITAN_URL + "/termEntries",
                data=body,
                headers={"Content-Type": "application/json"},
            )
            with urllib.request.urlopen(r, timeout=5) as resp:
                entries = json.loads(resp.read().decode("utf-8"))
            if isinstance(entries, dict) and entries.get("dictionaryEntries"):
                yomitan_ok = True
        except Exception:
            yomitan_msg = "Yomitan offline (LibreWolf closed) — ran AJT rebuild"

    # Always clear derived AJT fields and run AJT rebuild (furigana, pitch, word audio)
    anki("updateNoteFields", note={"id": note_id, "fields": {
        "ExpressionFurigana": "",
        "SentenceFurigana": "",
    }})
    ajt_res = ajt_rebuild(note_id)
    return {
        "done": True,
        "noteId": note_id,
        "yomitanOk": yomitan_ok,
        "message": yomitan_msg or "Rebuilt furigana, pitch & reading via AJT",
        "ajt": ajt_res,
    }


def _find_upgradeable_cards(max_height=540):
    idx = build_video_index()
    nids = anki("findNotes", query="note:Kiku")
    if not nids:
        return []
    # Chunk notesInfo in batches of 200
    candidates = []
    for i in range(0, len(nids), 200):
        chunk = anki("notesInfo", notes=nids[i:i + 200])
        for n in chunk:
            f = n.get("fields") or {}
            pic_name = extract_img_src((f.get("Picture") or {}).get("value", ""))
            if not pic_name:
                continue
            show_key, t0, t1 = parse_media_name(pic_name)
            if not show_key or t0 is None or t1 is None:
                continue
            video = find_video(show_key, idx)
            if not video:
                continue
            pic_path = os.path.join(MEDIA_DIR, pic_name)
            w, h = probe_image_size(pic_path)
            if 0 < h <= max_height:
                candidates.append({
                    "noteId": n["noteId"],
                    "expression": strip_html((f.get("Expression") or {}).get("value", "")),
                    "videoPath": video,
                    "t0": t0,
                    "t1": t1,
                    "picHeight": h,
                })
    return candidates


def op_batch_scan():
    cands = _find_upgradeable_cards(540)
    return {"count": len(cands), "items": [{"noteId": c["noteId"], "expression": c["expression"], "picHeight": c["picHeight"]} for c in cands[:20]]}


def op_batch_upgrade(note_ids=None, animated=True, capture_audio=False):
    if note_ids is not None:
        idx = build_video_index()
        cands = []
        nids = [int(x) for x in note_ids]
        for i in range(0, len(nids), 200):
            chunk = anki("notesInfo", notes=nids[i:i + 200])
            for n in chunk:
                f = n.get("fields") or {}
                pic_name = extract_img_src((f.get("Picture") or {}).get("value", ""))
                aud_name = extract_sound_name((f.get("SentenceAudio") or {}).get("value", ""))
                show_p, pt0, pt1 = parse_media_name(pic_name)
                show_a, at0, at1 = parse_media_name(aud_name)
                show_key = show_p or show_a
                t0 = pt0 if pt0 is not None else at0
                t1 = pt1 if pt1 is not None else at1
                video = find_video(show_key, idx)
                if video and t0 is not None and t1 is not None:
                    cands.append({
                        "noteId": n["noteId"],
                        "expression": strip_html((f.get("Expression") or {}).get("value", "")),
                        "videoPath": video,
                        "t0": t0,
                        "t1": t1,
                    })
    else:
        cands = _find_upgradeable_cards(540)
    total = len(cands)
    upgraded = 0
    failed = 0
    print(json.dumps({"event": "progress", "done": 0, "total": total, "upgraded": 0, "failed": 0, "current": ""}), flush=True)
    for i, c in enumerate(cands):
        try:
            encode_and_store_media(
                note_id=c["noteId"],
                video_path=c["videoPath"],
                t0=c["t0"],
                t1=c["t1"],
                animated=animated,
                capture_pic=True,
                capture_audio=capture_audio,
            )
            upgraded += 1
        except Exception:
            failed += 1
        print(json.dumps({
            "event": "progress",
            "done": i + 1,
            "total": total,
            "upgraded": upgraded,
            "failed": failed,
            "current": c["expression"],
        }), flush=True)
    print(json.dumps({"event": "done", "total": total, "upgraded": upgraded, "failed": failed}), flush=True)


def main():
    if len(sys.argv) < 2:
        print(json.dumps({"error": "usage: anki_remine.py <inspect|recapture|respan|refetch|batch_scan|batch_upgrade|batch_notes>"}))
        sys.exit(1)
    cmd = sys.argv[1]
    try:
        if cmd == "inspect":
            res = op_inspect(int(sys.argv[2]))
            print(json.dumps(res, ensure_ascii=False))
        elif cmd == "batch_scan":
            res = op_batch_scan()
            print(json.dumps(res, ensure_ascii=False))
        elif cmd == "batch_upgrade":
            op_batch_upgrade()
        elif cmd == "batch_notes":
            req = json.loads(sys.stdin.read() or "{}")
            op_batch_upgrade(
                note_ids=req.get("noteIds") or [],
                animated=bool(req.get("animated", True)),
                capture_audio=bool(req.get("captureAudio", False)),
            )
        elif cmd in ("recapture", "respan", "refetch"):
            req = json.loads(sys.stdin.read() or "{}")
            if cmd == "recapture":
                res = op_recapture(req)
            elif cmd == "respan":
                res = op_respan(req)
            else:
                res = op_refetch(req)
            print(json.dumps(res, ensure_ascii=False))
        else:
            raise RuntimeError("Unknown command: " + cmd)
    except Exception as e:
        print(json.dumps({"error": str(e)}))
        sys.exit(1)


if __name__ == "__main__":
    main()
