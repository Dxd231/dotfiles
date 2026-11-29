#!/usr/bin/env python3
"""Headless Anki for the shell: owns the collection in place of Anki desktop. Long-running, started by
Services/AnkiReview.qml. One JSON object per line on stdin, one per line on stdout, plus two local HTTP servers:

  127.0.0.1:8765  an AnkiConnect v6 subset, so Yomitan, mpvacious, lexicon.py/m3e-mpv and Services/Anki.qml keep
                  mining and counting with no Anki window
  127.0.0.1:8766  POST {"noteId": n} -> {"ok": bool}: rebuild SentenceFurigana with AJT Japanese (was the
                  qs_ajt_bridge add-on)

Notes added over AnkiConnect get AJT Japanese's note-added tasks (furigana, pitch number, word audio from the local
NHK/jpod indexes) the way desktop ran them, by loading the add-on's own code behind a small `aqt` stand-in (no Qt).

Request:  {id, op, ...args}
Reply:    {id, ok: true, data} | {id, ok: false, error}
Event:    {event, ...}   (no id)
  ready    {deck, counts, anki:{running, installed}}   collection open, servers up
  ajt      {ok, error}                        AJT Japanese loaded (after ready) or failed on a note
  version  {running, installed}               the anki package on disk changed (pacman): restart to load it
  handover {}                                 collection and ports released for Anki desktop (`handover` op)
  waiting  {reason: "desktop"|"locked"|"port", detail}   retried every 5 s until it clears
  changed  {what: "add"|"edit"|"review"|..., noteIds?}    the collection changed behind the UI's back (AnkiConnect)
  added    {noteId, expression}               a note came in over AnkiConnect
  gui      {action: "review"|"browse"|"edit", deck?, query?, noteId?}   an AnkiConnect gui* call, for the shell
  error    {error}

Review ops:
  status                       -> {deck, counts:{new, learn, review}, undo, total}
  decks                        -> [{id, name, depth, new, learn, review}]   (deck tree, flattened)
  set_deck {name}              -> status
  next                         -> {card | null, counts, congrats?}   card = see card_payload()
  answer {cardId, ease}        -> next   ease 1 = Again, 3 = Good (PassFail: no Hard/Easy)
  undo                         -> {undone, next}
  learning                     -> {due, nextIn}   intraday learning cards due now, secs until the next (null)
  rebuild {noteId}             -> {ok}   AJT furigana for the Sentence field
Browse/edit ops:
  search {query, offset, limit, order, reverse}  -> {total, items:[row]}   Anki search syntax on cards
  search_ids {query}           -> {cardId: [noteId, suspended]}   every match, no rows (select all)
  note {noteId}                -> {noteId, model, fields:[{name, value}], tags, cards:[row], pictures, fieldAudio}
  update_note {noteId, fields:{name: value}, tags?:[...]}   -> note   (Sentence changed: AJT rebuild)
  suspend|unsuspend|bury|forget {cardIds}
  flag {cardIds, flag}         flag 0..7
  move {cardIds, deck}
  delete {noteIds}             undoable with `undo`
  add_tags|remove_tags {noteIds, tags}   tags: space-separated
  tags                         -> [every tag in the collection]
  set_due {cardIds, days}      Anki's set-due-date syntax ("0", "1-7", "3!")
Other:
  handover                     closes the collection, stops both servers and runs Anki desktop (add-on and
                               notetype updates, deck options); takes everything back once desktop exits

Env: QS_ANKI_PROFILE (folder with collection.anki2, default ~/.local/share/Anki2/User 1),
     QS_ANKI_ADDONS (default ~/.local/share/Anki2/addons21), QS_ANKI_PORT (8765), QS_AJT_PORT (8766, 0 = off),
     QS_ANKI_NOTIFY (1: notify-send when a note is added, like the old notifier add-on),
     QS_ANKI_DESKTOP (the command `handover` runs, default "anki").
"""
import base64
from datetime import datetime
import html
import http.server
import importlib
import importlib.abc
import importlib.machinery
import json
import os
import re
import signal
import socketserver
import subprocess
import sys
import threading
import time
import types
import urllib.request

ANKI2 = os.path.expanduser("~/.local/share/Anki2")
PROFILE = os.environ.get("QS_ANKI_PROFILE") or os.path.join(ANKI2, "User 1")
ADDONS = os.environ.get("QS_ANKI_ADDONS") or os.path.join(ANKI2, "addons21")
PORT = int(os.environ.get("QS_ANKI_PORT") or 8765)
AJT_PORT = int(os.environ.get("QS_AJT_PORT") or 8766)
NOTIFY = os.environ.get("QS_ANKI_NOTIFY", "1") != "0"
DESKTOP = (os.environ.get("QS_ANKI_DESKTOP") or "anki").split()
AJT = "1344485230"                  # AJT Japanese's add-on folder
ANKICONNECT = "2055492159"          # only its CORS list is read
LIVE = os.path.realpath(PROFILE) == os.path.realpath(os.path.join(ANKI2, "User 1"))
# decks the shell acts as if they weren't there (the user's call): left out of the deck list and every browse
# search. They stay in the collection, and AnkiConnect clients still see them
HIDDEN_DECKS = ("Kaishi 1.5k",)
BACKUP_EVERY = 5 * 60               # desktop checks this often; the backend throttles to its own interval
API_VERSION = 6

col = None                          # anki.collection.Collection once open
lock = threading.RLock()            # one owner of the collection at a time: stdin ops and every HTTP thread
out_lock = threading.Lock()
servers = []
served = {}                         # cardId -> (Card, SchedulingStates) handed to the UI, waiting for an answer
stopping = threading.Event()


# the protocol gets its own copy of stdout; fd 1 then goes nowhere, so the anki lib's and AJT's debug prints
# ("mecab cmd: ...", a line per mecab token) can't break a line. Errors still go to stderr through log().
OUT = os.fdopen(os.dup(1), "w", encoding="utf-8")
os.dup2(os.open(os.devnull, os.O_WRONLY), 1)
sys.stdout = open(os.devnull, "w")


def emit(obj):
    line = json.dumps(obj, ensure_ascii=False)
    with out_lock:
        OUT.write(line + "\n")
        OUT.flush()


def log(*a):
    print("anki_worker:", *a, file=sys.stderr, flush=True)


# ---------------------------------------------------------------- opening

def desktop_running():
    """Anki desktop (`/usr/bin/anki`, a python script) has the live collection."""
    me = os.getpid()
    for pid in os.listdir("/proc"):
        if not pid.isdigit() or int(pid) == me:
            continue
        try:
            with open("/proc/%s/cmdline" % pid, "rb") as f:
                argv = f.read().split(b"\0")
        except OSError:
            continue
        if any(os.path.basename(a) in (b"anki", b"aqt") for a in argv[:2]):
            return True
    return False


def open_collection():
    global col
    import anki.lang
    from anki.collection import Collection
    col = Collection(os.path.join(PROFILE, "collection.anki2"))
    # AJT keeps its own handle on the collection: after a handover it must see the reopened one
    aqt = sys.modules.get("aqt")
    if aqt is not None and getattr(aqt, "mw", None) is not None:
        aqt.mw.col = col
    # html_to_text_line and friends go through the i18n backend, which must be the one holding the collection
    anki.lang.current_i18n = col._backend
    no_learn_ahead()


def no_learn_ahead():
    """Learning steps show only once they are due: Anki's learn-ahead limit (20 min by default) would hand out the
    soonest one early whenever nothing else is due. The shell's toast says when one comes due instead. Set on every
    open, since Anki desktop (handover) can put it back."""
    prefs = col.get_preferences()
    if prefs.scheduling.learn_ahead_secs:
        prefs.scheduling.learn_ahead_secs = 0
        col.set_preferences(prefs)


def wait_and_open():
    """Waits until the collection is free (desktop closed, no lock) and our ports are free, then opens it."""
    said = None
    while not stopping.is_set():
        reason, detail = None, ""
        if LIVE and desktop_running():
            reason = "desktop"
        else:
            try:
                open_collection()
            except Exception as e:      # DBError "database is locked" while another process holds it
                reason, detail = "locked", "%s: %s" % (type(e).__name__, e)
        if reason is None:
            try:
                start_servers()
                return True
            except OSError as e:
                stop_servers()
                close_collection(backup=False)
                reason, detail = "port", str(e)
        if said != reason:
            emit({"event": "waiting", "reason": reason, "detail": detail})
            said = reason
        stopping.wait(5)
    return False


def lib_versions():
    """The anki version this process runs, and the one on disk now ("" when the package moved, e.g. a new
    Python). A pacman upgrade replaces the files under a running worker, which keeps the old code until restarted."""
    import anki.buildinfo
    installed = ""
    try:
        with open(anki.buildinfo.__file__, encoding="utf-8") as f:
            m = re.search(r"""^version\s*=\s*['"]([^'"]+)""", f.read(), re.M)
            installed = m.group(1) if m else ""
    except OSError:
        pass
    return {"running": anki.buildinfo.version, "installed": installed}


def close_collection(backup=True):
    global col
    with lock:
        if col is None:
            return
        try:
            if backup:
                col.create_backup(backup_folder=backup_dir(), force=False, wait_for_completion=True)
        except Exception as e:
            log("backup on close failed:", e)
        try:
            col.close(downgrade=False)
        except Exception as e:
            log("close failed:", e)
        col = None


def backup_dir():
    path = os.path.join(PROFILE, "backups")
    os.makedirs(path, exist_ok=True)
    return path


def backup_loop():
    said = lib_versions()["installed"]
    while not stopping.wait(BACKUP_EVERY):
        v = lib_versions()
        if v["installed"] != said:
            said = v["installed"]
            emit({"event": "version", **v})
        with lock:
            if col is None:
                continue
            try:
                col.create_backup(backup_folder=backup_dir(), force=False, wait_for_completion=False)
            except Exception as e:
                log("periodic backup failed:", e)


# ---------------------------------------------------------------- AJT Japanese, headless

class _Dummy:
    """Whatever the add-on asks `aqt` for at import time: callable, subclassable, falsy."""
    def __init__(self, *a, **k): pass
    def __call__(self, *a, **k): return _Dummy()
    def __getattr__(self, n): return _Dummy()
    def __mro_entries__(self, bases): return (object,)
    def __bool__(self): return False
    def __iter__(self): return iter(())


class _StubModule(types.ModuleType):
    def __getattr__(self, n):
        if n.startswith("__"):
            raise AttributeError(n)
        return _Dummy()


class _AqtFinder(importlib.abc.MetaPathFinder, importlib.abc.Loader):
    """Answers every `aqt` import with a stub, so the add-on's non-GUI code loads without Qt (~135 MB)."""
    def find_spec(self, name, path, target=None):
        if name == "aqt" or name.startswith("aqt."):
            return importlib.machinery.ModuleSpec(name, self, is_package=True)
    def create_module(self, spec): return _StubModule(spec.name)
    def exec_module(self, m): m.__path__ = []


class _AddonManager:
    def __init__(self, folder):
        self.folder = folder
    def getConfig(self, module):
        with open(os.path.join(self.folder, "meta.json")) as f:
            meta = json.load(f)
        return meta.get("config") or self.addonConfigDefaults(module)
    def addonConfigDefaults(self, module):
        with open(os.path.join(self.folder, "config.json")) as f:
            return json.load(f)
    def addonFromModule(self, module): return module.split(".")[0]
    def addonsFolder(self, module=None): return os.path.join(ADDONS, module) if module else ADDONS
    def writeConfig(self, *a): pass
    def __getattr__(self, n): return _Dummy()


class _MainWindow:
    col = None
    def __init__(self, folder): self.addonManager = _AddonManager(folder)
    def __getattr__(self, n): return _Dummy()


_ajt = None                         # {"tasks", "profiles"} once loaded, False when it can't be


def ajt():
    """AJT's task runner, loaded on first use (mecab + pitch tables, ~20 MB). False when the add-on is missing."""
    global _ajt
    if _ajt is not None:
        return _ajt
    folder = os.path.join(ADDONS, AJT)
    if not os.path.isdir(folder):
        _ajt = False
        return _ajt
    try:
        sys.meta_path.insert(0, _AqtFinder())
        import aqt
        aqt.mw = _MainWindow(folder)
        aqt.mw.col = col
        if ADDONS not in sys.path:
            sys.path.insert(0, ADDONS)
        # the package's __init__ builds menus and dialogs: register the folder without running it
        pkg = types.ModuleType(AJT)
        pkg.__path__ = [folder]
        sys.modules[AJT] = pkg
        tasks = importlib.import_module(AJT + ".tasks")
        profiles = importlib.import_module(AJT + ".helpers.profiles")
        audio = importlib.import_module(AJT + ".audio")
        cfg = importlib.import_module(AJT + ".config_view").config_view

        def gen_audio(self, src_text):
            # desktop hands the download to a Qt background op; here it happens inline and lands in collection.media
            session = audio.aud_src_mgr.request_new_session(self._db)
            hits = session.search_audio(
                src_text,
                split_morphemes=self._task.split_morphemes,
                ignore_inflections=cfg.audio_settings.ignore_inflections,
                stop_if_one_source_has_results=cfg.audio_settings.stop_if_one_source_has_results,
            )[: cfg.audio_settings.maximum_results]
            for fut in session._download_tags(audio.only_missing(col, hits)):
                try:
                    got = fut.result()
                    col.media.write_data(got.desired_filename, got.data)
                except Exception as e:
                    log("AJT audio:", e)
            return audio.format_audio_tags(hits)

        tasks.AddAudio._generate_text = gen_audio
        _ajt = {"tasks": tasks, "profiles": profiles}
    except Exception as e:
        log("AJT Japanese unavailable:", repr(e))
        _ajt = False
        _ajt_said(False, "AJT Japanese did not load: %s" % e)
    return _ajt


_ajt_ok = None


def _ajt_said(ok, error=""):
    """Tells the shell when AJT starts or stops working (an add-on update can break the headless stand-in)."""
    global _ajt_ok
    if ok != _ajt_ok:
        _ajt_ok = ok
        emit({"event": "ajt", "ok": ok, "error": error})


def ajt_check():
    """Loads AJT right after ready so a broken add-on shows in Health before the next mined card, not after it."""
    with lock:
        if col is None:
            return
        if not os.path.isdir(os.path.join(ADDONS, AJT)):
            _ajt_said(False, "AJT Japanese is not installed")
        elif ajt():
            _ajt_said(True)


def ajt_run(note, caller, src_field=None):
    """Runs AJT's profiles for `caller` ("note_added", "bulk_add") on `note` in memory. True if a field changed."""
    a = ajt()
    if not a:
        return False
    try:
        changed = a["tasks"].DoTasks(note=note, caller=getattr(a["profiles"].TaskCaller, caller), src_field=src_field).run()
        _ajt_said(True)
        return changed
    except Exception as e:
        log("AJT %s failed:" % caller, repr(e))
        _ajt_said(False, "AJT Japanese failed on a note: %s" % e)
        return False


def rebuild_furigana(note_id):
    with lock:
        note = col.get_note(int(note_id))
        if ajt_run(note, "bulk_add", "Sentence"):
            col.update_note(note)
            return True
    return False


# ---------------------------------------------------------------- helpers

def deck_id(name, create=False):
    did = col.decks.id(name, create=create) if create else col.decks.id_for_name(name)
    if not did:
        raise Exception("deck was not found: %s" % name)
    return did


def model_by_name(name):
    m = col.models.by_name(name)
    if not m:
        raise Exception("model was not found: %s" % name)
    return m


SOUND = re.compile(r"\[sound:([^\]]+)\]")
IMG = re.compile(r"""<img[^>]*?src=["']?([^"'>\s]+)""", re.I)


def media_path(name):
    return os.path.join(col.media.dir(), html.unescape(name))


def counts():
    n, l, r = col.sched.counts()
    return {"new": n, "learn": l, "review": r}


def undo_label():
    st = col.undo_status()
    return st.undo or None


def notify_change(what, note_ids=None):
    served.clear()                  # states handed out before the change may be stale
    ev = {"event": "changed", "what": what}
    if note_ids:
        ev["noteIds"] = list(note_ids)
    emit(ev)


# ---------------------------------------------------------------- review

KINDS = (("IsWordAndSentenceCard", "wordAndSentence"), ("IsClickCard", "click"),
         ("IsSentenceCard", "sentence"), ("IsAudioCard", "audio"))
QUEUE = {0: "new", 1: "learn", 2: "review", 3: "learn", 4: "preview"}


def card_payload(card, states=None):
    note = card.note()
    fields = dict(note.items())
    kind = next((k for f, k in KINDS if fields.get(f, "").strip()), "word")
    # Fluent wraps the number in bidi isolates ("<⁨1⁩m"); the shell's text has no use for them
    labels = [re.sub("[⁨⁩]", "", s) for s in col.sched.describe_next_states(states)] if states is not None else []
    pictures = []
    for f in ("Picture", "DefinitionPicture"):
        pictures += [{"field": f, "path": media_path(n)} for n in IMG.findall(fields.get(f, ""))]
    return {
        "cardId": card.id,
        "noteId": note.id,
        "model": note.note_type()["name"],
        "template": card.template()["name"],
        "deck": col.decks.name(card.did),
        "queue": QUEUE.get(card.queue, "review"),
        "kind": kind,
        "fields": fields,
        "tags": note.tags,
        "flag": card.user_flag(),
        "ivl": card.ivl,
        "lapses": card.lapses,
        "reps": card.reps,
        # sound files of each side in play order; the answer side repeats the question's ones in Anki
        "audio": {"question": [media_path(t.filename) for t in card.question_av_tags() if hasattr(t, "filename")],
                  "answer": [media_path(t.filename) for t in card.answer_av_tags() if hasattr(t, "filename")]},
        "fieldAudio": {f: [media_path(n) for n in SOUND.findall(v)] for f, v in fields.items() if "[sound:" in v},
        "pictures": pictures,
        "next": {"again": labels[0] if labels else "", "good": labels[2] if len(labels) > 2 else ""},
    }


handing_over = threading.Event()


def op_handover(req):
    if handing_over.is_set():
        raise Exception("already handed over")
    handing_over.set()
    threading.Thread(target=_handover, daemon=True).start()
    return {}


def _handover():
    """Gives the collection and both ports to Anki desktop and takes them back when it exits."""
    with lock:
        served.clear()
        stop_servers()
        close_collection()
    emit({"event": "handover"})
    try:
        # its own session: desktop outlives a worker restart (the next worker then waits for it)
        proc = subprocess.Popen(DESKTOP, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                stderr=subprocess.DEVNULL, start_new_session=True)
        proc.wait()
    except OSError as e:
        emit({"event": "error", "error": "could not start Anki desktop: %s" % e})
    # a second desktop window or a stale lock still holds it: wait_and_open waits those out
    if wait_and_open():
        handing_over.clear()
        with lock:
            emit({"event": "ready", **op_status(), "anki": lib_versions()})


def op_status(req=None):
    return {"deck": col.decks.name(col.decks.get_current_id()), "counts": counts(), "undo": undo_label()}


def op_decks(req):
    out = []

    def walk(node, depth):
        for child in node.children:
            if col.decks.name(child.deck_id) in HIDDEN_DECKS:
                continue
            out.append({"id": child.deck_id, "name": col.decks.name(child.deck_id), "depth": depth,
                        "new": child.new_count, "learn": child.learn_count, "review": child.review_count})
            walk(child, depth + 1)
    walk(col.sched.deck_due_tree(), 0)
    return out


def op_set_deck(req):
    col.decks.select(deck_id(req["name"]))
    served.clear()
    return op_status()


def op_next(req=None):
    from anki.cards import Card
    served.clear()
    q = col.sched.get_queued_cards(fetch_limit=1)
    out = {"counts": counts(), "undo": undo_label(), "card": None}
    if not q.cards:
        info = col.sched.congratulations_info()
        out["congrats"] = {"learnRemaining": info.learn_remaining, "secsUntilNextLearn": info.secs_until_next_learn,
                           "reviewRemaining": info.review_remaining, "newRemaining": info.new_remaining,
                           "haveSchedBuried": info.have_sched_buried, "haveUserBuried": info.have_user_buried}
        return out
    qc = q.cards[0]
    card = Card(col, backend_card=qc.card)
    card.start_timer()
    served[card.id] = (card, qc.states)
    out["card"] = card_payload(card, qc.states)
    return out


def op_learning(req=None):
    """Intraday learning cards (queue 1, due in epoch seconds) of the current deck: how many are due now and how
    long until the next one comes due."""
    dids = [d for d in col.decks.deck_and_child_ids(col.decks.get_current_id()) if col.decks.name(d) not in HIDDEN_DECKS]
    if not dids:
        return {"due": 0, "nextIn": None}
    now = int(time.time())
    ids = ",".join(str(int(d)) for d in dids)
    due = col.db.scalar("select count() from cards where queue = 1 and due <= ? and did in (%s)" % ids, now)
    nxt = col.db.scalar("select min(due) from cards where queue = 1 and due > ? and did in (%s)" % ids, now)
    return {"due": due or 0, "nextIn": nxt - now if nxt else None}


def op_answer(req):
    from anki.scheduler.v3 import CardAnswer
    cid = int(req["cardId"])
    if cid not in served:
        raise Exception("card is no longer current")
    card, states = served.pop(cid)
    rating = {1: CardAnswer.AGAIN, 3: CardAnswer.GOOD}.get(int(req["ease"]))
    if rating is None:
        raise Exception("ease must be 1 (Again) or 3 (Good)")
    col.sched.answer_card(col.sched.build_answer(card=card, states=states, rating=rating))
    return op_next()


def op_undo(req):
    label = undo_label()
    if not label:
        raise Exception("nothing to undo")
    col.undo()
    return {"undone": label, "next": op_next()}


def op_rebuild(req):
    return {"ok": rebuild_furigana(req["noteId"])}


def op_unbury(req):
    from anki.scheduler.base import UnburyDeck
    modes = {"all": UnburyDeck.Mode.ALL, "sched": UnburyDeck.Mode.SCHED_ONLY, "user": UnburyDeck.Mode.USER_ONLY}
    mode = modes.get(req.get("mode") or "all", UnburyDeck.Mode.ALL)
    col.sched.unbury_deck(col.decks.get_current_id(), mode)
    return op_next()


def op_card_preview(req):
    return card_payload(col.get_card(int(req["cardId"])), None)


def op_card_info(req):
    card = col.get_card(int(req["cardId"]))
    note = card.note()
    ms = card.memory_state
    rev = col.db.first(
        "select count(), coalesce(sum(time), 0), coalesce(avg(time), 0), min(id), max(id) from revlog where cid = ?",
        card.id,
    ) or (0, 0, 0, None, None)
    return {
        "cardId": card.id,
        "noteId": note.id,
        "deck": col.decks.name(card.odid or card.did),
        "model": note.note_type()["name"],
        "template": card.template()["name"],
        "state": "suspended" if card.queue == -1 else "buried" if card.queue in (-2, -3) else STATE.get(card.type, "new"),
        "queue": QUEUE.get(card.queue, "review"),
        "dueText": due_text(card),
        "ivl": card.ivl,
        "reps": card.reps,
        "lapses": card.lapses,
        "flag": card.user_flag(),
        "tags": note.tags,
        "added": note.id,
        "ease": round(card.factor / 10) if card.factor else 0,
        "stability": round(ms.stability, 1) if ms is not None else None,
        "difficulty": round(ms.difficulty, 1) if ms is not None else None,
        "revCount": rev[0] or 0,
        "totalTimeMs": int(rev[1] or 0),
        "avgTimeMs": int(round(rev[2] or 0)),
        "firstReview": rev[3],
        "lastReview": rev[4],
    }


# ---------------------------------------------------------------- browse / edit

STATE = {0: "new", 1: "learning", 2: "review", 3: "relearning"}


def span(days):
    days = abs(days)
    return "%dd" % days if days < 31 else "%dmo" % round(days / 30) if days < 365 else "%.1fy" % (days / 365)


def due_text(card):
    """When the card comes up, as a short label: "new", "today", "in 3d", "2d late", "in 10m"."""
    if card.type == 0:
        return "new"
    due = card.odue if card.odid else card.due
    if due > 1_000_000_000:         # intraday learning: an epoch time
        mins = max(0, round((due - time.time()) / 60))
        return "now" if mins == 0 else "in %dm" % mins if mins < 60 else "in %dh" % round(mins / 60)
    days = due - col.sched.today
    return "today" if days == 0 else "tomorrow" if days == 1 else "in " + span(days) if days > 0 else span(days) + " late"


READINGS = ("ExpressionReading", "Word Reading", "Reading")


def card_row(card, note=None):
    from anki.utils import strip_html_media
    note = note or card.note()
    fields = note.keys()
    first = strip_html_media(note.fields[0]).strip() if note.fields else ""
    reading = next((strip_html_media(note[f]).strip() for f in READINGS if f in fields), "")
    return {"cardId": card.id, "noteId": note.id, "sort": first, "reading": reading,
            "deck": col.decks.name(card.odid or card.did), "model": note.note_type()["name"],
            "state": "suspended" if card.queue == -1 else "buried" if card.queue in (-2, -3) else STATE.get(card.type, "new"),
            "due": card.due, "dueText": due_text(card), "ivl": card.ivl, "lapses": card.lapses,
            "flag": card.user_flag(), "tags": note.tags, "id": card.id}


ORDERS = {"due": "c.type, c.due", "added": "n.id", "interval": "c.ivl", "lapses": "c.lapses", "sort": "n.sfld collate nocase"}


def op_search(req):
    order = ORDERS.get(req.get("order") or "added", ORDERS["added"])
    query = "(%s) " % (req.get("query") or "deck:*") + " ".join('-"deck:%s"' % d for d in HIDDEN_DECKS)
    ids = col.find_cards(query, order=order, reverse=bool(req.get("reverse")))
    off, lim = int(req.get("offset") or 0), int(req.get("limit") or 100)
    return {"total": len(ids), "items": [card_row(col.get_card(c)) for c in ids[off:off + lim]]}


def op_search_ids(req):
    """Every card the search matches, without rendering rows (Ctrl+A reaches the cards below the loaded page):
    card id -> [note id, suspended]."""
    query = "(%s) " % (req.get("query") or "deck:*") + " ".join('-"deck:%s"' % d for d in HIDDEN_DECKS)
    ids = col.find_cards(query)
    if not ids:
        return {}
    rows = col.db.all("select id, nid, queue from cards where id in (%s)" % ",".join(str(int(c)) for c in ids))
    return {str(c): [n, q == -1] for c, n, q in rows}


def op_note(req):
    note = col.get_note(int(req["noteId"]))
    items = note.items()
    return {"noteId": note.id, "model": note.note_type()["name"], "fields": [{"name": k, "value": v} for k, v in items],
            "tags": note.tags, "cards": [card_row(c, note) for c in note.cards()],
            "pictures": [{"field": k, "path": media_path(n)} for k, v in items for n in IMG.findall(v)],
            "fieldAudio": {k: [media_path(n) for n in SOUND.findall(v)] for k, v in items if "[sound:" in v}}


def op_update_note(req):
    note = col.get_note(int(req["noteId"]))
    before = note["Sentence"] if "Sentence" in note else None
    for k, v in (req.get("fields") or {}).items():
        if k in note:
            note[k] = v
    if req.get("tags") is not None:
        note.tags = list(req["tags"])
    if before is not None and note["Sentence"] != before:
        ajt_run(note, "bulk_add", "Sentence")
    col.update_note(note)
    return op_note({"noteId": note.id})


def cids(req):
    return [int(c) for c in req["cardIds"]]


def op_suspend(req): return {"count": col.sched.suspend_cards(cids(req)).count}
def op_unsuspend(req): col.sched.unsuspend_cards(cids(req)); return {}
def op_bury(req): return {"count": col.sched.bury_cards(cids(req), manual=True).count}
def op_flag(req): return {"count": col.set_user_flag_for_cards(int(req["flag"]), cids(req)).count}
def op_forget(req): col.sched.schedule_cards_as_new(cids(req), restore_position=True, reset_counts=False); return {}
def op_set_due(req): col.sched.set_due_date(cids(req), str(req["days"])); return {}
def op_move(req): col.set_deck(cids(req), deck_id(req["deck"], create=True)); return {}
def op_delete(req): return {"count": col.remove_notes([int(n) for n in req["noteIds"]]).count}
def op_add_tags(req): return {"count": col.tags.bulk_add([int(n) for n in req["noteIds"]], req["tags"]).count}
def op_remove_tags(req): return {"count": col.tags.bulk_remove([int(n) for n in req["noteIds"]], req["tags"]).count}
def op_tags(req): return col.tags.all()


def _stats_deck_ids(scope, deck_name):
    """Return (mode, dids, label) where mode is 'in' (include dids), 'notin' (exclude hidden dids), or 'all'."""
    if scope == "deck":
        name = deck_name or col.decks.current()["name"]
        did = col.decks.id_for_name(name)
        if not did:
            return ("in", [], name)
        dids = [did] + [d for _, d in col.decks.children(did)]
        return ("in", dids, name)
    hidden = []
    for h in HIDDEN_DECKS:
        hdid = col.decks.id_for_name(h)
        if hdid:
            hidden.append(hdid)
            hidden.extend(d for _, d in col.decks.children(hdid))
    return ("notin", hidden, "All decks") if hidden else ("all", [], "All decks")


def op_stats(req):
    scope = req.get("scope") or "deck"
    rng = req.get("range") or "1m"
    mode, dids, deck_label = _stats_deck_ids(scope, req.get("deck") or "")

    # Build SQL filter fragments for cards (c) and revlog (r)
    if mode == "in":
        if not dids:
            card_where = "1=0"
            rev_where = "1=0"
        else:
            id_csv = ",".join(str(int(d)) for d in dids)
            card_where = f"did IN ({id_csv})"
            rev_where = f"cid IN (SELECT id FROM cards WHERE did IN ({id_csv}))"
    elif mode == "notin":
        id_csv = ",".join(str(int(d)) for d in dids)
        card_where = f"did NOT IN ({id_csv})"
        rev_where = f"cid NOT IN (SELECT id FROM cards WHERE did IN ({id_csv}))"
    else:
        card_where = "1=1"
        rev_where = "1=1"

    day_cutoff = int(col.sched.day_cutoff)           # epoch sec of tomorrow's rollover
    today_start = day_cutoff - 86400                 # epoch sec of today's rollover
    today_noon = today_start + 43200                 # DST-safe noon anchor for calendar date keys
    cutoff_ms = day_cutoff * 1000
    today_num = int(col.sched.today)

    range_days_map = {"1m": 30, "3m": 90, "1y": 365, "all": 0}
    range_days = range_days_map.get(rng, 30)

    def day_key(days_ago):
        return datetime.fromtimestamp(today_noon - days_ago * 86400).strftime("%Y-%m-%d")

    # ---- 1. Fetch all revlog rows in scope (id, cid, ease, ivl, lastIvl, time, type) ----
    # Note: 60k rows in SQLite takes ~20 ms in Python and gives exact streaks, heatmap, retention, history, hourly
    rows = col.db.all(
        f"SELECT id, cid, ease, ivl, lastIvl, time, type FROM revlog WHERE {rev_where} ORDER BY id ASC"
    )

    # First pass: group by days_ago for streaks & heatmap + compute range window
    day_totals = {}          # days_ago -> {reviews, timeMs, again, hard, good, easy, learn, review, relearn, revPass, revTotal}
    today_learn_cids = set()
    today_mature_pass = 0
    today_mature_total = 0

    # Retention buckets: today (0), week (0..6), month (0..29), range
    def new_ret():
        return {"pass": 0, "fail": 0, "yPass": 0, "yFail": 0, "mPass": 0, "mFail": 0}

    ret_today = new_ret()
    ret_week = new_ret()
    ret_month = new_ret()
    ret_range = new_ret()
    btn_range = {1: 0, 2: 0, 3: 0, 4: 0}
    hourly = [{"hour": h, "reviews": 0, "pass": 0, "totalReview": 0, "pct": -1} for h in range(24)]

    max_days_ago = 0
    if rows:
        first_ago = max(0, int((cutoff_ms - rows[0][0]) // 86400000))
        max_days_ago = first_ago
    eff_range_days = range_days if range_days > 0 else max(1, max_days_ago + 1)

    for rid, cid, ease, ivl, last_ivl, rtime, rtype in rows:
        days_ago = int((cutoff_ms - rid) // 86400000)
        if days_ago < 0:
            days_ago = 0
        d = day_totals.get(days_ago)
        if d is None:
            d = {"reviews": 0, "timeMs": 0, "again": 0, "hard": 0, "good": 0, "easy": 0,
                 "learn": 0, "review": 0, "relearn": 0, "revPass": 0, "revTotal": 0}
            day_totals[days_ago] = d
        d["reviews"] += 1
        d["timeMs"] += max(0, int(rtime or 0))
        if ease == 1:
            d["again"] += 1
        elif ease == 2:
            d["hard"] += 1
        elif ease == 3:
            d["good"] += 1
        elif ease == 4:
            d["easy"] += 1
        if rtype == 0:
            d["learn"] += 1
            if days_ago == 0:
                today_learn_cids.add(cid)
        elif rtype == 1:
            d["review"] += 1
            d["revTotal"] += 1
            if ease > 1:
                d["revPass"] += 1
        elif rtype == 2:
            d["relearn"] += 1

        # True Retention (rtype == 1: review cards)
        if rtype == 1:
            passed = ease > 1
            mature = (last_ivl or 0) >= 21
            if days_ago == 0:
                if mature:
                    today_mature_total += 1
                    if passed:
                        today_mature_pass += 1
            for limit, bucket in ((1, ret_today), (7, ret_week), (30, ret_month), (eff_range_days, ret_range)):
                if days_ago < limit:
                    if passed:
                        bucket["pass"] += 1
                        bucket["mPass" if mature else "yPass"] += 1
                    else:
                        bucket["fail"] += 1
                        bucket["mFail" if mature else "yFail"] += 1

        if days_ago < eff_range_days:
            if ease in btn_range:
                btn_range[ease] += 1
            hr = datetime.fromtimestamp(rid / 1000.0).hour
            hb = hourly[hr]
            hb["reviews"] += 1
            if rtype == 1:
                hb["totalReview"] += 1
                if ease > 1:
                    hb["pass"] += 1

    for hb in hourly:
        if hb["totalReview"] > 0:
            hb["pct"] = round(hb["pass"] * 1000 / hb["totalReview"]) / 10.0

    def fin_ret(b):
        tot = b["pass"] + b["fail"]
        ytot = b["yPass"] + b["yFail"]
        mtot = b["mPass"] + b["mFail"]
        return {
            "pass": b["pass"],
            "fail": b["fail"],
            "total": tot,
            "pct": round(b["pass"] * 1000 / tot) / 10.0 if tot > 0 else -1,
            "youngPct": round(b["yPass"] * 1000 / ytot) / 10.0 if ytot > 0 else -1,
            "maturePct": round(b["mPass"] * 1000 / mtot) / 10.0 if mtot > 0 else -1,
        }

    # ---- 2. Today summary ----
    td = day_totals.get(0) or {"reviews": 0, "timeMs": 0, "again": 0, "hard": 0, "good": 0, "easy": 0,
                               "revPass": 0, "revTotal": 0}
    today_time_sec = round(td["timeMs"] / 1000.0)
    today_out = {
        "reviews": td["reviews"],
        "timeSec": today_time_sec,
        "avgSec": round(td["timeMs"] / 1000.0 / td["reviews"], 1) if td["reviews"] > 0 else 0,
        "again": td["again"],
        "hard": td["hard"],
        "good": td["good"],
        "easy": td["easy"],
        "newLearned": len(today_learn_cids),
        "maturePassed": today_mature_pass,
        "matureTotal": today_mature_total,
        "retention": round(td["revPass"] * 1000 / td["revTotal"]) / 10.0 if td["revTotal"] > 0 else -1,
    }

    # ---- 3. Streaks & range totals ----
    studied_set = set(day_totals.keys())
    cur_streak = 0
    probe = 0 if 0 in studied_set else (1 if 1 in studied_set else -1)
    if probe >= 0:
        while probe in studied_set:
            cur_streak += 1
            probe += 1
    longest_streak = 0
    if studied_set:
        sorted_days = sorted(studied_set)
        run = 1
        longest_streak = 1
        for i in range(1, len(sorted_days)):
            if sorted_days[i] == sorted_days[i - 1] + 1:
                run += 1
                if run > longest_streak:
                    longest_streak = run
            else:
                run = 1

    range_days_studied = 0
    range_total_reviews = 0
    range_total_ms = 0
    for da, info in day_totals.items():
        if da < eff_range_days:
            range_days_studied += 1
            range_total_reviews += info["reviews"]
            range_total_ms += info["timeMs"]

    streak_out = {
        "current": cur_streak,
        "longest": longest_streak,
        "daysStudied": range_days_studied,
        "totalDays": eff_range_days,
        "avgReviewsPerDay": round(range_total_reviews / range_days_studied) if range_days_studied > 0 else 0,
        "totalReviews": range_total_reviews,
        "totalTimeSec": round(range_total_ms / 1000.0),
    }

    # ---- 4. Heatmap (last 365 days, always full year) ----
    hm_days = {}
    hm_counts = []
    for da, info in day_totals.items():
        if da <= 366:
            hm_days[day_key(da)] = {
                "reviews": info["reviews"],
                "timeSec": round(info["timeMs"] / 1000.0),
                "again": info["again"],
                "good": info["good"],
            }
            if info["reviews"] > 0:
                hm_counts.append(info["reviews"])
    hm_counts.sort()

    def pct_val(arr, p):
        if not arr:
            return 0
        idx = min(len(arr) - 1, max(0, int(len(arr) * p)))
        return arr[idx]

    heatmap_out = {
        "days": hm_days,
        "p25": pct_val(hm_counts, 0.25),
        "p50": pct_val(hm_counts, 0.50),
        "p75": pct_val(hm_counts, 0.75),
        "p90": pct_val(hm_counts, 0.90),
    }

    # ---- 5. Review history buckets ----
    if rng == "1m":
        bucket_days = 1
        num_buckets = 30
    elif rng == "3m":
        bucket_days = 3
        num_buckets = 30
    elif rng == "1y":
        bucket_days = 10
        num_buckets = 37
    else:
        num_buckets = min(36, max(12, eff_range_days))
        bucket_days = max(1, (eff_range_days + num_buckets - 1) // num_buckets)
        num_buckets = (eff_range_days + bucket_days - 1) // bucket_days

    history_out = []
    # oldest -> newest
    for bi in range(num_buckets - 1, -1, -1):
        start_ago = bi * bucket_days
        end_ago = start_ago + bucket_days - 1
        learn = review = relearn = total = time_ms = rev_pass = rev_tot = 0
        for da in range(start_ago, end_ago + 1):
            info = day_totals.get(da)
            if info:
                learn += info["learn"]
                review += info["review"]
                relearn += info["relearn"]
                total += info["reviews"]
                time_ms += info["timeMs"]
                rev_pass += info["revPass"]
                rev_tot += info["revTotal"]
        sk = day_key(end_ago)
        ek = day_key(start_ago)
        label = ek[5:] if bucket_days == 1 else sk[5:]
        history_out.append({
            "label": label,
            "startKey": sk,
            "endKey": ek,
            "learn": learn,
            "review": review,
            "relearn": relearn,
            "total": total,
            "timeSec": round(time_ms / 1000.0),
            "passPct": round(rev_pass * 1000 / rev_tot) / 10.0 if rev_tot > 0 else -1,
        })

    # ---- 6. Card counts, maturity, future due, FSRS stability & difficulty ----
    card_rows = col.db.all(f"SELECT queue, ivl, due, data FROM cards WHERE {card_where}")
    c_new = c_learn = c_young = c_mature = c_susp = c_buried = 0
    ivl_sum = 0
    ivl_cnt = 0
    ivl_max = 0

    forecast_days = 30 if rng == "1m" else (60 if rng == "3m" else 90)
    due_young = [0] * forecast_days
    due_mature = [0] * forecast_days
    overdue = 0

    stabilities = []
    difficulties = []
    drs = []
    s_bins = [0, 0, 0, 0, 0, 0]       # <1d, 1-7d, 7-21d, 21-90d, 90-365d, 365d+
    d_bins = [0] * 10                 # 1..10

    for queue, ivl, due, raw_data in card_rows:
        if queue == 0:
            c_new += 1
        elif queue in (1, 3):
            c_learn += 1
        elif queue == 2:
            if ivl >= 21:
                c_mature += 1
            else:
                c_young += 1
            ivl_sum += ivl
            ivl_cnt += 1
            if ivl > ivl_max:
                ivl_max = ivl
            delta = due - today_num
            if delta < 0:
                overdue += 1
                if ivl >= 21:
                    due_mature[0] += 1
                else:
                    due_young[0] += 1
            elif delta < forecast_days:
                if ivl >= 21:
                    due_mature[delta] += 1
                else:
                    due_young[delta] += 1
        elif queue == -1:
            c_susp += 1
        elif queue in (-2, -3):
            c_buried += 1

        if queue in (1, 2, 3) and raw_data and len(raw_data) > 2:
            try:
                cd = json.loads(raw_data)
            except ValueError:
                cd = None
            if isinstance(cd, dict) and "s" in cd and "d" in cd:
                s = float(cd["s"])
                dv = float(cd["d"])
                stabilities.append(s)
                difficulties.append(dv)
                if "dr" in cd:
                    drs.append(float(cd["dr"]))
                if s < 1:
                    s_bins[0] += 1
                elif s < 7:
                    s_bins[1] += 1
                elif s < 21:
                    s_bins[2] += 1
                elif s < 90:
                    s_bins[3] += 1
                elif s < 365:
                    s_bins[4] += 1
                else:
                    s_bins[5] += 1
                di = min(9, max(0, int(round(dv)) - 1))
                d_bins[di] += 1

    future_out = []
    cum = 0
    for i in range(forecast_days):
        tot = due_young[i] + due_mature[i]
        cum += tot
        lbl = "Today" if i == 0 else ("Tmrw" if i == 1 else datetime.fromtimestamp(today_noon + i * 86400).strftime("%m-%d"))
        future_out.append({
            "day": i,
            "label": lbl,
            "young": due_young[i],
            "mature": due_mature[i],
            "total": tot,
            "cumulative": cum,
        })

    stabilities.sort()
    s_labels = ["<1d", "1–7d", "7–21d", "21–90d", "3–12m", "1y+"]
    fsrs_out = {
        "enabled": len(stabilities) > 0,
        "count": len(stabilities),
        "avgStability": round(sum(stabilities) / len(stabilities), 1) if stabilities else 0,
        "medianStability": round(stabilities[len(stabilities) // 2], 1) if stabilities else 0,
        "avgDifficulty": round(sum(difficulties) / len(difficulties), 2) if difficulties else 0,
        "desiredRetention": round(sum(drs) / len(drs) * 100, 1) if drs else 0,
        "stabilityBuckets": [{"label": s_labels[i], "count": s_bins[i]} for i in range(6)],
        "difficultyBuckets": [{"label": str(i + 1), "count": d_bins[i]} for i in range(10)],
    }

    btn_tot = sum(btn_range.values())
    btn_pass = btn_range[2] + btn_range[3] + btn_range[4]

    return {
        "meta": {
            "scope": scope,
            "range": rng,
            "deckName": deck_label,
            "daysInRange": eff_range_days,
            "bucketDays": bucket_days,
            "forecastDays": forecast_days,
            "overdue": overdue,
        },
        "today": today_out,
        "streak": streak_out,
        "heatmap": heatmap_out,
        "retention": {
            "today": fin_ret(ret_today),
            "week": fin_ret(ret_week),
            "month": fin_ret(ret_month),
            "range": fin_ret(ret_range),
            "buttons": {
                "again": btn_range[1],
                "hard": btn_range[2],
                "good": btn_range[3],
                "easy": btn_range[4],
                "total": btn_tot,
                "passPct": round(btn_pass * 1000 / btn_tot) / 10.0 if btn_tot > 0 else -1,
            },
        },
        "cards": {
            "total": len(card_rows),
            "new": c_new,
            "learning": c_learn,
            "young": c_young,
            "mature": c_mature,
            "suspended": c_susp,
            "buried": c_buried,
            "avgIvl": round(ivl_sum / ivl_cnt, 1) if ivl_cnt > 0 else 0,
            "maxIvl": ivl_max,
        },
        "futureDue": future_out,
        "history": history_out,
        "hourly": hourly,
        "fsrs": fsrs_out,
    }


OPS = {"status": op_status, "decks": op_decks, "set_deck": op_set_deck, "next": op_next, "answer": op_answer,
       "undo": op_undo, "unbury": op_unbury, "card_info": op_card_info, "card_preview": op_card_preview,
       "learning": op_learning, "rebuild": op_rebuild,
       "stats": op_stats,
       "search": op_search, "search_ids": op_search_ids, "note": op_note, "update_note": op_update_note,
       "suspend": op_suspend, "unsuspend": op_unsuspend, "bury": op_bury, "flag": op_flag, "forget": op_forget,
       "set_due": op_set_due, "move": op_move, "delete": op_delete, "add_tags": op_add_tags,
       "remove_tags": op_remove_tags, "tags": op_tags,
       "handover": op_handover}


def handle(req):
    rid = req.get("id")
    try:
        fn = OPS.get(req.get("op"))
        if fn is None:
            raise Exception("unknown op %r" % req.get("op"))
        with lock:
            if col is None:
                raise Exception("collection is not open")
            data = fn(req)
        emit({"id": rid, "ok": True, "data": data})
    except Exception as e:
        emit({"id": rid, "ok": False, "error": "%s: %s" % (type(e).__name__, e)})


# ---------------------------------------------------------------- AnkiConnect subset

class AnkiConnect:
    """Each method is one action; params arrive as keyword arguments. Shapes follow AnkiConnect v6."""

    def version(self):
        return API_VERSION

    def requestPermission(self, origin="", allowed=True):
        if not allowed:
            return {"permission": "denied"}
        return {"permission": "granted", "requireApikey": False, "version": API_VERSION}

    def apiReflect(self, scopes=None, actions=None):
        have = [n for n in dir(self) if not n.startswith("_") and callable(getattr(self, n))]
        if actions is not None:
            have = [a for a in actions if a in have]
        return {"scopes": [s for s in (scopes or []) if s == "actions"], "actions": have}

    def multi(self, actions):
        return [self._call_one(a) for a in actions]

    def _call_one(self, req):
        try:
            return {"result": self._dispatch(req.get("action", ""), req.get("params") or {}), "error": None}
        except Exception as e:
            return {"result": None, "error": str(e)}

    def _dispatch(self, action, params):
        fn = getattr(self, action, None) if not action.startswith("_") else None
        if fn is None or not callable(fn):
            raise Exception("unsupported action")
        return fn(**params)

    def sync(self):
        return None                 # no AnkiWeb

    def getProfiles(self):
        return [os.path.basename(PROFILE)]

    def getActiveProfile(self):
        return os.path.basename(PROFILE)

    # ---- decks / models
    def deckNames(self):
        return [d.name for d in col.decks.all_names_and_ids()]

    def deckNamesAndIds(self):
        return {d.name: d.id for d in col.decks.all_names_and_ids()}

    def createDeck(self, deck):
        did = col.decks.id(deck, create=True)
        notify_change("deck")
        return did

    def changeDeck(self, cards, deck):
        col.set_deck([int(c) for c in cards], deck_id(deck, create=True))
        notify_change("deck")
        return None

    def getDeckStats(self, decks):
        out = {}

        def walk(node):
            for child in node.children:
                name = col.decks.name(child.deck_id)
                if name in decks:
                    out[str(child.deck_id)] = {"deck_id": child.deck_id, "name": name, "new_count": child.new_count,
                                               "learn_count": child.learn_count, "review_count": child.review_count,
                                               "total_in_deck": child.total_in_deck}
                walk(child)
        walk(col.sched.deck_due_tree())
        return out

    def getNumCardsReviewedToday(self):
        cutoff = (col.sched.day_cutoff - 86400) * 1000
        return col.db.scalar("select count() from revlog where id > ?", cutoff) or 0

    def modelNames(self):
        return [m.name for m in col.models.all_names_and_ids()]

    def modelNamesAndIds(self):
        return {m.name: m.id for m in col.models.all_names_and_ids()}

    def modelFieldNames(self, modelName):
        return [f["name"] for f in model_by_name(modelName)["flds"]]

    def findModelsByName(self, modelNames):
        return [model_by_name(n) for n in modelNames]

    # ---- search / info
    def findNotes(self, query=None):
        return list(col.find_notes(query or ""))

    def findCards(self, query=None):
        return list(col.find_cards(query or ""))

    def notesInfo(self, notes=None, query=None):
        ids = notes if notes is not None else col.find_notes(query or "")
        out = []
        for nid in ids:
            try:
                note = col.get_note(int(nid))
            except Exception:
                out.append({})
                continue
            out.append({"noteId": note.id, "profile": os.path.basename(PROFILE), "modelName": note.note_type()["name"],
                        "tags": note.tags, "mod": note.mod, "cards": list(note.card_ids()),
                        "fields": {k: {"value": v, "order": i} for i, (k, v) in enumerate(note.items())}})
        return out

    def notesModTime(self, notes):
        return [{"noteId": n.id, "mod": n.mod} for n in (col.get_note(int(i)) for i in notes)]

    def cardsInfo(self, cards, fields=None):
        out = []
        for cid in cards:
            try:
                card = col.get_card(int(cid))
            except Exception:
                out.append({})
                continue
            note = card.note()
            model = note.note_type()
            info = {"cardId": card.id, "note": note.id, "deckName": col.decks.name(card.did), "modelName": model["name"],
                    "fieldOrder": card.ord, "ord": card.ord, "interval": card.ivl, "type": card.type, "queue": card.queue,
                    "due": card.due, "reps": card.reps, "lapses": card.lapses, "left": card.left, "mod": card.mod,
                    "factor": card.factor, "flags": card.flags,
                    "fields": {k: {"value": v, "order": i} for i, (k, v) in enumerate(note.items())}}
            # rendering is ~1 ms a card; bulk readers (lexicon.py's 500-card pages) never look at it
            if fields is None or "question" in fields or "answer" in fields:
                if len(cards) <= 50 or fields is not None:
                    info["question"] = card.question()
                    info["answer"] = card.answer()
                    info["css"] = model["css"]
            out.append(info)
        return out

    def areSuspended(self, cards):
        return [col.get_card(int(c)).queue == -1 for c in cards]

    def areDue(self, cards):
        due = set(col.find_cards("is:due"))
        return [int(c) in due for c in cards]

    # ---- notes
    def _build_note(self, spec):
        model = model_by_name(spec["modelName"])
        note = col.new_note(model)
        for k, v in (spec.get("fields") or {}).items():
            if k in note:
                note[k] = v
        tags = spec.get("tags") or []
        note.tags = [t for t in (tags.split() if isinstance(tags, str) else tags) if t]
        return note, model

    def _duplicate(self, note, model, spec):
        """AnkiConnect's rule: same first field in the same note type (all types with checkAllModels), in the
        whole collection or, for duplicateScope "deck", in the target deck (and its children with checkChildren)."""
        from anki.utils import field_checksum, split_fields, strip_html_media
        opts = spec.get("options") or {}
        first = strip_html_media(note.fields[0]).strip()
        if not first:
            return "cannot create note because it is empty"
        if opts.get("allowDuplicate"):
            return None
        scope_opts = opts.get("duplicateScopeOptions") or {}
        sql, args = "select id, flds from notes where csum = ?", [field_checksum(first)]
        if not scope_opts.get("checkAllModels"):
            sql += " and mid = ?"
            args.append(model["id"])
        dids = None
        if opts.get("duplicateScope") == "deck":
            did = col.decks.id_for_name(scope_opts.get("deckName") or spec.get("deckName") or "")
            if not did:
                return None         # the deck doesn't exist yet, so nothing in it can match
            dids = {did}
            if scope_opts.get("checkChildren"):
                dids |= {d for _, d in col.decks.children(did)}
        for nid, flds in col.db.execute(sql, *args):
            if strip_html_media(split_fields(flds)[0]).strip() != first:
                continue
            in_decks = "select 1 from cards where nid = ? and did in (%s) limit 1" % ",".join(str(d) for d in dids or ())
            if dids is None or col.db.scalar(in_decks, nid):
                return "cannot create note because it is a duplicate"
        return None

    def _media(self, spec, note):
        for kind in ("audio", "video", "picture"):
            items = spec.get(kind) or []
            for m in ([items] if isinstance(items, dict) else items):
                try:
                    name = self.storeMediaFile(m["filename"], data=m.get("data"), path=m.get("path"), url=m.get("url"),
                                               deleteExisting=m.get("deleteExisting", True))
                except Exception as e:
                    log("note media skipped:", e)
                    continue
                tag = '<img src="%s">' % name if kind == "picture" else "[sound:%s]" % name
                for f in m.get("fields") or []:
                    if f in note:
                        note[f] += tag

    def addNote(self, note):
        spec = note
        n, model = self._build_note(spec)
        err = self._duplicate(n, model, spec)
        if err:
            raise Exception(err)
        self._media(spec, n)
        ajt_run(n, "note_added")    # desktop runs AJT from note_will_be_added, before the note is stored
        col.add_note(n, deck_id(spec["deckName"], create=True))
        expression = re.sub(r"<[^>]+>", "", n.fields[0]).strip()
        emit({"event": "added", "noteId": n.id, "expression": expression})
        notify_change("add", [n.id])
        if NOTIFY:
            try:
                subprocess.Popen(["notify-send", "-a", "Anki", "-i", "anki", "Added New Card:", expression or "New Card"],
                                 stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            except OSError:
                pass
        return n.id

    def addNotes(self, notes):
        out = []
        for spec in notes:
            try:
                out.append(self.addNote(spec))
            except Exception:
                out.append(None)
        return out

    def canAddNotes(self, notes):
        return [d["canAdd"] for d in self.canAddNotesWithErrorDetail(notes)]

    def canAddNotesWithErrorDetail(self, notes):
        out = []
        for spec in notes:
            try:
                n, model = self._build_note(spec)
                err = self._duplicate(n, model, spec)
            except Exception as e:
                err = str(e)
            out.append({"canAdd": True} if err is None else {"canAdd": False, "error": err})
        return out

    def updateNoteFields(self, note):
        n = col.get_note(int(note["id"]))
        for k, v in (note.get("fields") or {}).items():
            if k in n:
                n[k] = v
        self._media(note, n)
        col.update_note(n)
        notify_change("edit", [n.id])
        return None

    def updateNoteTags(self, note, tags):
        n = col.get_note(int(note))
        n.tags = tags.split() if isinstance(tags, str) else list(tags)
        col.update_note(n)
        notify_change("edit", [n.id])
        return None

    def getNoteTags(self, note):
        return col.get_note(int(note)).tags

    def addTags(self, notes, tags, add=True):
        col.tags.bulk_add([int(n) for n in notes], tags if isinstance(tags, str) else " ".join(tags))
        notify_change("edit", notes)
        return None

    def removeTags(self, notes, tags):
        col.tags.bulk_remove([int(n) for n in notes], tags if isinstance(tags, str) else " ".join(tags))
        notify_change("edit", notes)
        return None

    def deleteNotes(self, notes):
        col.remove_notes([int(n) for n in notes])
        notify_change("delete", notes)
        return None

    # ---- cards
    def suspend(self, cards, suspend=True):
        ids = [int(c) for c in cards]
        if suspend:
            col.sched.suspend_cards(ids)
        else:
            col.sched.unsuspend_cards(ids)
        notify_change("suspend")
        return True

    def unsuspend(self, cards):
        return self.suspend(cards, False)

    # ---- media
    def storeMediaFile(self, filename, data=None, path=None, url=None, skipHash=None, deleteExisting=True):
        if data is not None:
            raw = base64.b64decode(data)
        elif path:
            with open(path, "rb") as f:
                raw = f.read()
        elif url:
            with urllib.request.urlopen(url, timeout=30) as r:
                raw = r.read()
        else:
            raise Exception("you must provide a \"data\", \"path\", or \"url\" field")
        if deleteExisting and col.media.have(filename):
            col.media.trash_files([filename])
        return col.media.write_data(filename, raw)

    def retrieveMediaFile(self, filename):
        p = media_path(filename)
        if not os.path.isfile(p):
            return False
        with open(p, "rb") as f:
            return base64.b64encode(f.read()).decode()

    def getMediaDirPath(self):
        return col.media.dir()

    # ---- gui: no window here; the shell decides what to open
    def guiDeckReview(self, name):
        emit({"event": "gui", "action": "review", "deck": name})
        return True

    def guiBrowse(self, query=None, reorderCards=None):
        emit({"event": "gui", "action": "browse", "query": query or ""})
        return list(col.find_cards(query or ""))

    def guiEditNote(self, note):
        emit({"event": "gui", "action": "edit", "noteId": int(note)})
        return None

    def guiSelectedNotes(self):
        return []

    def guiCheckDatabase(self):
        return True


api = AnkiConnect()


def cors_origins():
    try:
        with open(os.path.join(ADDONS, ANKICONNECT, "meta.json")) as f:
            return list(json.load(f)["config"]["webCorsOriginList"])
    except (OSError, ValueError, KeyError):
        return ["http://localhost"]


def allow_origin(origin):
    """AnkiConnect's own admission: listed origins, and for "http://localhost" also extensions and 127.0.0.1."""
    origins = cors_origins()
    if "*" in origins:
        return True, origin or "*"
    allowed = not origin or origin in origins
    if "http://localhost" in origins and (origin.startswith(("http://127.0.0.1", "https://127.0.0.1", "chrome-extension://",
                                                              "moz-extension://", "safari-web-extension://"))):
        allowed = True
    return allowed, origin if allowed and origin else "http://localhost"


class Server(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    allow_reuse_address = True


class ConnectHandler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *a):
        pass

    def _send(self, code, body, origin):
        data = json.dumps(body, ensure_ascii=False).encode() if body is not None else b""
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Access-Control-Allow-Origin", origin)
        self.send_header("Vary", "Origin")
        self.send_header("Access-Control-Allow-Headers", "Content-Type, Authorization, *")
        self.send_header("Access-Control-Allow-Methods", "POST, OPTIONS")
        if self.headers.get("Access-Control-Request-Private-Network") == "true":
            self.send_header("Access-Control-Allow-Private-Network", "true")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(data)

    def do_OPTIONS(self):
        allowed, origin = allow_origin(self.headers.get("Origin", ""))
        self._send(200, None, self.headers.get("Origin", "") or origin)

    def do_GET(self):
        allowed, origin = allow_origin(self.headers.get("Origin", ""))
        self._send(200, {"apiVersion": "AnkiConnect v.%d" % API_VERSION}, origin)

    def do_POST(self):
        allowed, origin = allow_origin(self.headers.get("Origin", ""))
        try:
            req = json.loads(self.rfile.read(int(self.headers.get("Content-Length") or 0)) or b"{}")
        except ValueError:
            return self._send(200, {"result": None, "error": "invalid JSON"}, origin)
        version = int(req.get("version") or 4)
        action = req.get("action", "")
        try:
            if not allowed and action != "requestPermission":
                raise Exception("origin not allowed: %s" % self.headers.get("Origin", ""))
            params = req.get("params") or {}
            if action == "requestPermission":
                params = {"origin": self.headers.get("Origin", ""), "allowed": allowed}
            with lock:
                if col is None:
                    raise Exception("collection is not available")
                result = api._dispatch(action, params)
            body = {"result": result, "error": None} if version > 4 else result
        except TypeError as e:
            body = {"result": None, "error": str(e)}
        except Exception as e:
            body = {"result": None, "error": str(e)}
        self._send(200, body, origin)


class AjtHandler(http.server.BaseHTTPRequestHandler):
    """The old qs_ajt_bridge contract: POST {"noteId": n} -> {"ok": bool, "info"?}."""

    def log_message(self, *a):
        pass

    def do_POST(self):
        out = {"ok": False}
        try:
            req = json.loads(self.rfile.read(int(self.headers.get("Content-Length") or 0)) or b"{}")
            out = {"ok": rebuild_furigana(req["noteId"])}
            if out["ok"]:
                notify_change("edit", [int(req["noteId"])])
        except Exception as e:
            out = {"ok": False, "info": repr(e)}
        data = json.dumps(out).encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)


def start_servers():
    for port, handler in ((PORT, ConnectHandler), (AJT_PORT, AjtHandler)):
        if not port:
            continue
        srv = Server(("127.0.0.1", port), handler)
        servers.append(srv)
        threading.Thread(target=srv.serve_forever, daemon=True).start()


def stop_servers():
    while servers:
        srv = servers.pop()
        srv.shutdown()
        srv.server_close()


# ---------------------------------------------------------------- main

def main():
    signal.signal(signal.SIGTERM, lambda *a: (_ for _ in ()).throw(SystemExit(0)))
    try:
        if not wait_and_open():
            return
        threading.Thread(target=backup_loop, daemon=True).start()
        with lock:
            emit({"event": "ready", **op_status(), "anki": lib_versions()})
        threading.Thread(target=ajt_check, daemon=True).start()
        for line in sys.stdin:
            line = line.strip()
            if not line:
                continue
            try:
                req = json.loads(line)
            except ValueError:
                continue
            handle(req)     # in order: an answer must land before the next card is asked for
    except (SystemExit, KeyboardInterrupt):
        pass
    finally:
        stopping.set()
        stop_servers()
        close_collection()


if __name__ == "__main__":
    main()
