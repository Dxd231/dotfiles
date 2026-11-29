#!/usr/bin/env python3
"""Japanese subtitles made on this machine, for episodes nobody subtitled: silero VAD finds the speech and sets the
timing, litagin/anime-whisper (a Whisper fine-tune on anime/visual-novel dialogue) writes the text. Saved next to
the video as <video name>.ja.srt, or <video name>.ja.ai.srt when a Japanese subtitle is already there.
Runs under ~/.venv/bin/python (torch). Input comes in on stdin as JSON; the result is printed as JSON.

State: <state>/quickshell/immersion/transcribe.json
  { jobs: {"<video path>": {state, stage, progress, eta, saved, error, model, precision, at}} }
  state is queued | running | done | error | cancelled; stage is audio | vad | model | text | wait (GPU memory full) while running

  transcribe.py start   stdin {path}   queue the video; a detached worker runs the queue, one job at a time
  transcribe.py cancel  stdin {path}
  transcribe.py scan    stdin {path}   -> {folder, files, pending}: the videos in the folder of path (a video or a
                                       folder) that still need subtitles, in episode order
  transcribe.py folder  stdin {path}   queue every one of those (no Japanese .ja.* file, no Japanese track)
  transcribe.py cancelfolder stdin {path}   stop the folder's running job and drop its queued ones
  transcribe.py status  stdin {}       -> the state file
  transcribe.py run     stdin {path}   do it now, in the foreground (tests)
  transcribe.py worker                 (internal) the detached queue runner
"""
import fcntl
import json
import os
import re
import subprocess
import sys
import tempfile
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import anilist  # noqa: E402

DIR = anilist.DIR
FILE = os.path.join(DIR, "transcribe.json")
LOCK = os.path.join(DIR, "transcribe.lock")        # held by the worker while it runs the queue
STATE_LOCK = os.path.join(DIR, "transcribe.state.lock")
MODEL = os.environ.get("QS_TRANSCRIBE_MODEL") or "litagin/anime-whisper"
RATE = 16000
BATCH = int(os.environ.get("QS_TRANSCRIBE_BATCH") or 8)   # spans per model call; 8 peaks ~3.7 GB, 16 runs out on 6 GB
GROUP = 16           # spans between progress writes / cancel checks
KEEP = 50
OOM_TRIES, OOM_WAIT = 10, 30   # GPU memory full: wait 30 s and retry, up to 10 times
SUB_EXT = (".srt", ".vtt", ".ass", ".ssa")
MEDIA_EXT = (".mkv", ".mp4", ".m4v", ".webm", ".avi", ".mov", ".ts", ".m2ts", ".wmv", ".flv")

# the model card: no initial prompt (it hallucinates with one); its evaluation used no_repeat_ngram_size=5.
# Greedy, not the config's beam search: same text on the test episode, ~1.6x faster and far less memory.
GEN = {"language": "Japanese", "no_repeat_ngram_size": 5, "repetition_penalty": 1.0, "num_beams": 1}

# Whisper's stock lines for silence/music (YouTube outros it was trained on)
STOCK = re.compile(r"ご視聴ありがとうございました|チャンネル登録|字幕(制作|作成|提供)")
TEXTY = re.compile(r"[぀-ヿ㐀-鿿A-Za-z0-9０-９Ａ-ｚ]")
REPEAT = re.compile(r"(.{1,6}?)\1{4,}")


class Fail(Exception):
    pass


class Cancelled(Exception):
    pass


# ---- state ----
def _locked(fn):
    os.makedirs(DIR, exist_ok=True)
    with open(STATE_LOCK, "w") as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        s = anilist.load(FILE, {})
        if not isinstance(s, dict) or not isinstance(s.get("jobs"), dict):
            s = {"jobs": {}}
        out = fn(s)
        if out is not False:
            jobs = s["jobs"]
            if len(jobs) > KEEP:
                old = sorted((k for k in jobs if jobs[k].get("state") not in ("queued", "running")),
                             key=lambda k: jobs[k].get("at", 0))
                for k in old[:len(jobs) - KEEP]:
                    del jobs[k]
            anilist.save(FILE, s)
        return s


def job(path):
    return (anilist.load(FILE, {}).get("jobs") or {}).get(path) or {}


def put(path, **fields):
    def f(s):
        rec = dict(s["jobs"].get(path) or {})
        rec.update(fields)
        rec["at"] = time.time()
        s["jobs"][path] = rec
    _locked(f)


# ---- audio ----
def audio_stream(path):
    """Index (among audio streams) of the Japanese track, else the default one, else the first."""
    try:
        out = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "a", "-show_entries",
                              "stream=index:stream_tags=language:stream_disposition=default", "-of", "json", path],
                             capture_output=True, text=True, timeout=60).stdout
        streams = json.loads(out or "{}").get("streams") or []
    except (OSError, ValueError, subprocess.TimeoutExpired):
        streams = []
    if not streams:
        raise Fail("No audio track")
    for i, s in enumerate(streams):
        if ((s.get("tags") or {}).get("language") or "").lower() in ("ja", "jpn", "jp"):
            return i
    for i, s in enumerate(streams):
        if (s.get("disposition") or {}).get("default"):
            return i
    return 0


def load_audio(path):
    import numpy as np
    n = audio_stream(path)
    p = subprocess.run(["ffmpeg", "-nostdin", "-v", "error", "-i", path, "-map", "0:a:%d" % n, "-vn",
                        "-ac", "1", "-ar", str(RATE), "-f", "s16le", "-"], capture_output=True)
    if p.returncode != 0 or not p.stdout:
        raise Fail("Couldn't read the audio: " + p.stderr.decode("utf-8", "replace").strip()[-200:])
    return np.frombuffer(p.stdout, dtype=np.int16).astype(np.float32) / 32768.0


# ---- speech spans ----
def speech_spans(wav):
    import torch
    from silero_vad import get_speech_timestamps, load_silero_vad
    model = load_silero_vad()
    ts = get_speech_timestamps(torch.from_numpy(wav), model, sampling_rate=RATE, threshold=0.4,
                               min_speech_duration_ms=200, min_silence_duration_ms=150, speech_pad_ms=120,
                               max_speech_duration_s=7, return_seconds=False)
    return [(t["start"], t["end"]) for t in ts]


# ---- text ----
def tidy(text):
    t = re.sub(r"\s+", " ", (text or "").strip())
    t = REPEAT.sub(lambda m: m.group(1) * 3, t)       # あはははは… stays, a 200-char loop doesn't
    if not TEXTY.search(t) or STOCK.search(t):
        return ""
    return t


def wrap(t):
    """Two lines for a long cue, broken at the punctuation nearest the middle."""
    if len(t) <= 26:
        return [t]
    mid = len(t) // 2
    cuts = [i + 1 for i, ch in enumerate(t[:-1]) if ch in "、。！？!? 　…"]
    if not cuts:
        return [t]
    c = min(cuts, key=lambda i: abs(i - mid))
    a, b = t[:c].strip(), t[c:].strip()
    return [a, b] if a and b else [t]


class Recognizer:
    """fp32 unless QS_TRANSCRIBE_FP16=1: on the GTX 1660 Super fp16 overflows (every line comes out "-")."""
    def __init__(self):
        import torch
        from transformers import pipeline
        self.torch = torch
        self.half = torch.cuda.is_available() and os.environ.get("QS_TRANSCRIBE_FP16") == "1"
        self.batch = BATCH
        self.pipe = pipeline("automatic-speech-recognition", model=MODEL,
                             device="cuda" if torch.cuda.is_available() else "cpu",
                             dtype=torch.float16 if self.half else torch.float32)

    @property
    def precision(self):
        return "fp16" if self.half else "fp32"

    def __call__(self, clips):
        while True:
            try:
                out = self.pipe([{"raw": c, "sampling_rate": RATE} for c in clips], batch_size=self.batch,
                                generate_kwargs=GEN)
                return [o.get("text", "") for o in out]
            except self.torch.OutOfMemoryError:
                # something else (a game) holds VRAM: smaller batches, down to one span at a time
                self.torch.cuda.empty_cache()
                if self.batch == 1:
                    raise
                self.batch //= 2


def transcribe(path, report=lambda **k: None):
    report(stage="audio", progress=0.0)
    wav = load_audio(path)
    report(stage="vad", progress=0.0)
    spans = speech_spans(wav)
    report(stage="model", progress=0.0)
    rec = Recognizer()
    report(stage="text", progress=0.0)
    texts, t0 = [], time.time()
    i = 0
    while i < len(spans):
        part = spans[i:i + GROUP]
        texts += rec([wav[s:e] for s, e in part])
        i += len(part)
        rate = (time.time() - t0) / i
        report(stage="text", progress=i / len(spans), eta=int(rate * (len(spans) - i)), precision=rec.precision)
    cues = []
    for (s, e), t in zip(spans, texts):
        t = tidy(t)
        if t and (not cues or cues[-1]["text"] != t or s / RATE - cues[-1]["end"] > 2):
            cues.append({"start": s / RATE, "end": e / RATE, "text": t})
    return cues, rec.precision


# ---- files ----
def stem_of(path):
    return os.path.splitext(os.path.basename(path))[0]


def stamp(t):
    ms = int(round(t * 1000))
    return "%02d:%02d:%02d,%03d" % (ms // 3600000, ms // 60000 % 60, ms // 1000 % 60, ms % 1000)


def to_srt(cues):
    return "\n".join("%d\n%s --> %s\n%s\n" % (i, stamp(c["start"]), stamp(c["end"]), "\n".join(wrap(c["text"])))
                     for i, c in enumerate(cues, 1))


def has_japanese_sub(path):
    d, pre = os.path.dirname(path), stem_of(path) + ".ja."
    try:
        return any(n.startswith(pre) and n.lower().endswith(SUB_EXT) and not n.startswith(stem_of(path) + ".ja.ai.")
                   for n in os.listdir(d))
    except OSError:
        return False


def any_japanese_file(path):
    """Any <stem>.ja.* subtitle, ours (.ja.ai.*) included."""
    d, pre = os.path.dirname(path), stem_of(path) + ".ja."
    try:
        return any(n.startswith(pre) and n.lower().endswith(SUB_EXT) for n in os.listdir(d))
    except OSError:
        return False


def japanese_track(path):
    try:
        out = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "s", "-show_entries", "stream_tags=language",
                              "-of", "csv=p=0", path], capture_output=True, text=True, timeout=30).stdout
    except (OSError, subprocess.TimeoutExpired):
        return False
    return any(l.strip().lower() in ("ja", "jpn", "jp") for l in out.splitlines())


def natural(name):
    return [int(t) if t.isdigit() else t.lower() for t in re.split(r"(\d+)", name)]


def folder_of(path):
    return path if os.path.isdir(path) else os.path.dirname(path)


def pending_in(folder):
    """Videos of the folder still without a Japanese subtitle (and not queued or running), in episode order."""
    try:
        names = sorted((n for n in os.listdir(folder) if n.lower().endswith(MEDIA_EXT) and not n.startswith(".")),
                       key=natural)
    except OSError:
        return []
    jobs = anilist.load(FILE, {}).get("jobs") or {}
    out = []
    for n in names:
        p = os.path.join(folder, n)
        if not os.path.isfile(p) or (jobs.get(p) or {}).get("state") in ("queued", "running"):
            continue
        if any_japanese_file(p) or japanese_track(p):
            continue
        out.append(p)
    return out


def save_to(path, srt):
    """<stem>.ja.srt when the video has no Japanese subtitle, else <stem>.ja.ai.srt (never over someone's file)."""
    d = os.path.dirname(path)
    mine = os.path.join(d, stem_of(path) + ".ja.ai.srt")
    plain = os.path.join(d, stem_of(path) + ".ja.srt")
    prev = job(path).get("saved")
    dest = plain if (not has_japanese_sub(path) or prev == plain) else mine
    fd, tmp = tempfile.mkstemp(dir=d, prefix=".transcribe-")
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.write(srt)
    os.chmod(tmp, 0o644)
    os.replace(tmp, dest)
    return dest


# ---- jobs ----
def run_job(path):
    last = [0.0]

    def report(**k):
        if job(path).get("state") == "cancelled":
            raise Cancelled()
        now = time.time()
        if now - last[0] >= 1 or k.get("progress") in (0.0, 1.0):
            last[0] = now
            put(path, state="running", **k)

    put(path, state="running", stage="audio", progress=0.0, eta=None, error="", model=MODEL)
    try:
        for attempt in range(OOM_TRIES + 1):
            try:
                cues, precision = transcribe(path, report)
                break
            except Exception as e:
                if type(e).__name__ != "OutOfMemoryError" or attempt == OOM_TRIES:
                    raise
                wait_for_vram(path)
        if not cues:
            raise Fail("No speech found")
        dest = save_to(path, to_srt(cues))
        put(path, state="done", stage="", progress=1.0, eta=0, saved=dest, lines=len(cues), precision=precision)
        return {"ok": True, "state": "done", "saved": dest, "lines": len(cues)}
    except Cancelled:
        return {"ok": False, "state": "cancelled"}
    except Fail as e:
        put(path, state="error", error=str(e))
        return {"ok": False, "state": "error", "error": str(e)}
    except Exception as e:  # torch/CUDA errors: keep the message for the panel
        put(path, state="error", error=type(e).__name__ + ": " + str(e)[:300])
        return {"ok": False, "state": "error", "error": str(e)[:300]}


def wait_for_vram(path):
    """Something else (a game, another model) filled the GPU: free ours and wait, rather than fail the rest of a
    season in a second. Shown as stage "wait"."""
    import gc
    import torch
    gc.collect()
    torch.cuda.empty_cache()
    put(path, state="running", stage="wait", progress=0.0, eta=None)
    for _ in range(OOM_WAIT):
        if job(path).get("state") == "cancelled":
            raise Cancelled()
        time.sleep(1)


def next_queued():
    jobs = anilist.load(FILE, {}).get("jobs") or {}
    q = [p for p, j in jobs.items() if j.get("state") == "queued"]
    return min(q, key=lambda p: jobs[p].get("at", 0)) if q else None


def worker():
    os.makedirs(DIR, exist_ok=True)
    while True:
        with open(LOCK, "w") as lk:
            try:
                fcntl.flock(lk, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except OSError:
                return                      # another worker has the queue
            while True:
                p = next_queued()
                if not p:
                    break
                run_job(p)
        if not next_queued():               # a start may have queued one while the lock was let go
            return


def spawn_worker():
    log = open(os.path.join(DIR, "transcribe.log"), "ab")
    subprocess.Popen(["nice", "-n", "10", sys.executable, os.path.abspath(__file__), "worker"],
                     stdin=subprocess.DEVNULL, stdout=log, stderr=log, start_new_session=True, close_fds=True)


def do_start(a):
    path = a.get("path") or ""
    if not path.startswith("/") or not os.path.isfile(path):
        return {"ok": False, "state": "error", "error": "Not a local file"}
    if job(path).get("state") in ("queued", "running"):
        return {"ok": True, "state": job(path)["state"]}
    put(path, state="queued", stage="", progress=0.0, eta=None, error="", model=MODEL)   # keeps "saved": ours to replace
    spawn_worker()
    return {"ok": True, "state": "queued"}


def do_cancel(a):
    path = a.get("path") or ""
    if job(path).get("state") in ("queued", "running"):
        put(path, state="cancelled", stage="")
    return {"ok": True, "state": "cancelled"}


def do_scan(a):
    path = a.get("path") or ""
    if not path.startswith("/") or not os.path.exists(path):
        return {"ok": False, "error": "Not a local file"}
    folder = folder_of(path)
    files = pending_in(folder)
    return {"ok": True, "folder": folder, "files": files, "pending": len(files)}


def do_folder(a):
    out = do_scan(a)
    if not out.get("ok"):
        return out
    for p in out["files"]:      # one at a time, so `at` keeps episode order in the queue
        put(p, state="queued", stage="", progress=0.0, eta=None, error="", model=MODEL)
    if out["files"]:
        spawn_worker()
    return {"ok": True, "folder": out["folder"], "queued": len(out["files"])}


def do_cancel_folder(a):
    path = a.get("path") or ""
    folder = folder_of(path) if path.startswith("/") else ""
    if not folder:
        return {"ok": False, "error": "Not a local file"}
    jobs = anilist.load(FILE, {}).get("jobs") or {}
    n = 0
    for p, j in jobs.items():
        if os.path.dirname(p) == folder and j.get("state") in ("queued", "running"):
            put(p, state="cancelled", stage="")
            n += 1
    return {"ok": True, "cancelled": n}


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "worker":
        worker()
        return
    try:
        arg = json.loads(sys.stdin.read() or "{}") or {}
    except ValueError:
        return
    if cmd == "start":
        out = do_start(arg)
    elif cmd == "cancel":
        out = do_cancel(arg)
    elif cmd == "scan":
        out = do_scan(arg)
    elif cmd == "folder":
        out = do_folder(arg)
    elif cmd == "cancelfolder":
        out = do_cancel_folder(arg)
    elif cmd == "status":
        out = anilist.load(FILE, {"jobs": {}})
    elif cmd == "run":
        path = arg.get("path") or ""
        if not os.path.isfile(path):
            out = {"ok": False, "state": "error", "error": "Not a local file"}
        else:
            out = run_job(path)
    else:
        return
    print(json.dumps(out, ensure_ascii=False))


if __name__ == "__main__":
    main()
