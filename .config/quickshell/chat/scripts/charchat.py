"""Character chat worker (roleplay with a character card + lorebook through Antigravity's `agy` CLI).

JSON lines on stdin/stdout, like the other workers: requests {"id", "op", ...} answer {"id", "ok", "data"|"error"};
a turn streams events: {"event": "delta"|"done"|"error"|"summary", "chat", ...}.

Characters: every folder under $QS_CHARACTERS (default ~/Projects/llm) holding a `*-prompt.md` (roleplay
instructions + card + lore, then a "# Opening scene" section = the first message). Optional in that folder:
avatar.(png|jpg|webp), expressions/<name>.(png|webp|jpg|gif) (file names = the expression set), character.json
({"name", "expressions"}).

Chats live in <state>/quickshell/charchat/<char>/<chat>.json. We own the history: every reply is a fresh
`agy -p` run (unmodified agy, headless mode; permitted by Antigravity's terms §6 as of 2026-12-01) in the
character's own workspace folder (agy loads its GEMINI.md), with the transcript in the prompt; the agy
conversation is deleted afterwards. Model: gemini-4-hydrogen-low (the user's pick; agy quota is tight).
$QS_AGY overrides the agy binary (tests use a fake).
"""
import contextlib, json, os, re, shutil, subprocess, sys, threading, time, uuid
from pathlib import Path

HOME = Path.home()
ROOT = Path(os.environ.get("QS_CHARACTERS") or HOME / "Projects/llm")
STATE = Path(os.environ.get("XDG_STATE_HOME") or HOME / ".local/state") / "quickshell/charchat"
AGY = os.environ.get("QS_AGY") or (str(HOME / ".local/bin/agy") if (HOME / ".local/bin/agy").exists()
                                   else shutil.which("agy") or "agy")
MODEL = "gemini-4-hydrogen-low"
DEFAULT_EXPRESSIONS = ["neutral", "happy", "amused", "teasing", "embarrassed", "surprised", "annoyed", "sad",
                       "worried", "thinking"]
IMAGE_EXT = (".png", ".webp", ".jpg", ".jpeg", ".gif")
# Long-chat memory: once the unsummarized transcript passes MEMORY_CHARS, everything but the last KEEP_RECENT
# messages is folded into the chat's running summary (one extra agy request).
MEMORY_CHARS = 24000
KEEP_RECENT = 12

out_lock = threading.Lock()
chat_locks = {}  # chat id -> Lock (one turn / edit at a time per chat)
running = {}  # chat id -> Popen of the turn in flight
locks_lock = threading.Lock()


class Err(Exception):
    pass


def emit(obj):
    line = json.dumps(obj, ensure_ascii=False)
    with out_lock:
        sys.stdout.write(line + "\n")
        sys.stdout.flush()


def lock_of(chat_id):
    with locks_lock:
        return chat_locks.setdefault(chat_id, threading.Lock())


# ---- characters -------------------------------------------------------------------------------------------

def char_dir(cid):
    d = ROOT / cid
    if "/" in cid or cid.startswith(".") or not d.is_dir() or not any(d.glob("*-prompt.md")):
        raise Err("no character %r" % cid)
    return d


def load_char(cid):
    d = char_dir(cid)
    text = next(d.glob("*-prompt.md")).read_text()
    system, sep, opening = text.partition("# Opening scene\n")
    meta = {}
    if (d / "character.json").exists():
        meta = json.loads((d / "character.json").read_text())
    m = re.search(r"^# Character: (.+)$", system, re.M)
    name = meta.get("name") or (m.group(1).strip() if m else cid)
    edir = d / "expressions"
    images = {p.stem: str(p) for p in sorted(edir.iterdir()) if p.suffix.lower() in IMAGE_EXT} if edir.is_dir() else {}
    exprs = meta.get("expressions") or sorted(images) or DEFAULT_EXPRESSIONS
    avatar = next((str(p) for p in sorted(d.glob("avatar.*")) if p.suffix.lower() in IMAGE_EXT), "")
    return {"id": cid, "name": name, "short": name.split()[0], "system": system.strip(),
            "opening": opening.strip() if sep else "", "expressions": exprs, "images": images, "avatar": avatar}


def public_char(c):
    return {k: c[k] for k in ("id", "name", "short", "expressions", "images", "avatar")}


def workspace(c):
    """The character's agy workspace: GEMINI.md there = agy's rules for every turn run in that folder."""
    ws = STATE / c["id"] / "ws"
    ws.mkdir(parents=True, exist_ok=True)
    rules = ("# This workspace is a roleplay chat, not a coding task\n\n"
             "Every message you receive here asks for the character's next reply in an ongoing roleplay. Do not use "
             "tools, read or write files, run commands, or make plans. Reply with the character's in-character "
             "message only: no preamble, no notes, no headings.\n\n"
             "Start every reply with exactly one expression tag in square brackets, naming the character's facial "
             "expression for this reply, chosen from: " + ", ".join(c["expressions"]) + ". Example: [" +
             c["expressions"][0] + "] Then the reply itself.\n\n" + c["system"] + "\n")
    f = ws / "GEMINI.md"
    if not f.exists() or f.read_text() != rules:
        f.write_text(rules)
    return ws


def summarizer_ws():
    ws = STATE / "summarizer"
    ws.mkdir(parents=True, exist_ok=True)
    f = ws / "GEMINI.md"
    rules = ("# This workspace writes story summaries, not code\n\nEvery message here asks you to update the running "
             "summary of a roleplay story. Do not use tools, read or write files, or run commands. Reply with the "
             "updated summary only: plain prose, past tense, no headings or notes.\n")
    if not f.exists() or f.read_text() != rules:
        f.write_text(rules)
    return ws


# ---- chats ------------------------------------------------------------------------------------------------

def chat_path(cid, chat_id):
    if not re.fullmatch(r"[0-9a-f-]{8,40}", chat_id or ""):
        raise Err("bad chat id")
    return STATE / cid / (chat_id + ".json")


def load_chat(cid, chat_id):
    p = chat_path(cid, chat_id)
    if not p.exists():
        raise Err("no chat %s" % chat_id)
    return json.loads(p.read_text())


def save_chat(chat):
    chat["updated"] = time.time()
    p = chat_path(chat["char"], chat["id"])
    p.parent.mkdir(parents=True, exist_ok=True)
    tmp = p.with_suffix(".tmp")
    tmp.write_text(json.dumps(chat, ensure_ascii=False, indent=1))
    tmp.replace(p)


def text_of(m):
    return m["swipes"][m["swipe"]] if m["role"] == "char" else m["text"]


def expr_of(m):
    return m["exprs"][m["swipe"]] if m["role"] == "char" else ""


def forget_summary_from(chat, index):
    """An edit at or before the summarized part makes the summary stale: drop it (rebuilt on the next turn)."""
    if index < chat.get("summarized", 0):
        chat["summary"], chat["summarized"] = "", 0


# ---- agy --------------------------------------------------------------------------------------------------

TAG = re.compile(r"^\s*\[([A-Za-z_-]{1,24})\]\s*")


def run_agy(chat_id, ws, prompt, on_text=None):
    """One headless agy turn. Returns (text, usage). on_text gets the reply so far (expression tag stripped)."""
    p = subprocess.Popen([AGY, "-p", prompt, "--model", MODEL, "--disable-slash-commands", "--sandbox",
                          "--output-format", "stream-json", "--print-timeout", "240s"],
                         cwd=ws, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    if chat_id:
        running[chat_id] = p
    text, usage, conv, err = "", {}, None, None
    try:
        for line in p.stdout:
            try:
                ev = json.loads(line)
            except ValueError:
                continue
            conv = conv or ev.get("conversation_id") or (ev.get("step_update") or {}).get("conversation_id")
            su = ev.get("step_update")
            if isinstance(su, dict) and su.get("step_type") == "agent_response":
                text += su.get("text_delta") or ""
                if su.get("usage"):
                    usage = su["usage"]
                if on_text:
                    on_text(text)
            elif ev.get("event") == "error" or ev.get("error"):
                err = str(ev.get("error") or ev)[:400]
        p.wait(timeout=30)
        stderr = p.stderr.read()[-400:]
    finally:
        running.pop(chat_id, None)
        if conv:  # every turn is a fresh agy conversation (~0.6 MB each): delete it
            subprocess.run([AGY, "conversations", "clean", "-y", conv], capture_output=True, timeout=60)
    if p.returncode < 0:
        raise Err("stopped")
    if not text.strip():
        raise Err(err or stderr.strip() or "agy gave no reply (exit %s)" % p.returncode)
    return text.strip(), usage


def split_tag(text, exprs):
    m = TAG.match(text)
    if m and m.group(1).lower() in exprs:
        return m.group(1).lower(), text[m.end():]
    if m:  # a tag outside the set: still hide it
        return "", text[m.end():]
    return "", text


def visible(text):
    """While streaming: hide a leading tag that may still be arriving ("[hap")."""
    s = text.lstrip()
    if s.startswith("[") and "]" not in s[:30] and len(s) < 30:
        return ""
    return TAG.sub("", text, count=1)


def transcript(c, chat, upto):
    lines = []
    for m in chat["messages"][chat.get("summarized", 0):upto]:
        who = c["short"] if m["role"] == "char" else "User"
        lines.append("%s: %s" % (who, text_of(m)))
    return "\n\n".join(lines)


def turn_prompt(c, chat, upto):
    parts = []
    if chat.get("summary"):
        parts.append("Summary of the story so far:\n\n" + chat["summary"])
    parts.append(("The latest part of the story:" if chat.get("summary") else "The story so far:") + "\n\n" +
                 transcript(c, chat, upto))
    parts.append("Write %s's next reply to the user's last message." % c["short"])
    return "\n\n---\n\n".join(parts)


def summarize_if_long(c, chat, upto):
    """Fold all but the last KEEP_RECENT messages before `upto` into the summary once they're long."""
    start = chat.get("summarized", 0)
    msgs = chat["messages"][:upto]
    if sum(len(text_of(m)) for m in msgs[start:]) < MEMORY_CHARS or len(msgs) - start <= KEEP_RECENT:
        return
    end = len(msgs) - KEEP_RECENT
    fold = "\n\n".join("%s: %s" % (c["short"] if m["role"] == "char" else "User", text_of(m)) for m in msgs[start:end])
    prompt = ("Roleplay between the user and %s.\n\nCurrent summary:\n\n%s\n\nNew events to fold in:\n\n%s\n\n"
              "Write the updated summary (at most 400 words): keep facts, promises, names, relationships, places "
              "and running jokes; drop small talk." % (c["name"], chat.get("summary") or "(none yet)", fold))
    text, usage = run_agy(None, summarizer_ws(), prompt)
    chat["summary"], chat["summarized"] = text, end
    save_chat(chat)
    emit({"event": "summary", "chat": chat["id"], "summarized": end, "usage": usage})


def reply(c, chat, index):
    """Fill chat["messages"][index] (a char message) with a new swipe, streaming deltas. Returns the final
    event, which the caller emits once the chat lock is released (so the UI can send again right away)."""
    try:  # long-chat memory first: the summary has to cover the turns this prompt leaves out
        summarize_if_long(c, chat, index)
    except Exception as e:
        emit({"event": "error", "chat": chat["id"], "index": -1, "error": "summary: %s" % e})
    msg = chat["messages"][index]
    last = [0.0]

    def on_text(t):
        now = time.monotonic()
        if now - last[0] > 0.05:
            last[0] = now
            emit({"event": "delta", "chat": chat["id"], "index": index, "text": visible(t)})

    try:
        raw, usage = run_agy(chat["id"], workspace(c), turn_prompt(c, chat, index), on_text)
    except Exception as e:
        if not msg["swipes"]:  # nothing to show: drop the empty placeholder
            del chat["messages"][index]
        else:
            msg["swipe"] = len(msg["swipes"]) - 1
        save_chat(chat)
        return {"event": "error", "chat": chat["id"], "index": index, "error": str(e)}
    expr, text = split_tag(raw, c["expressions"])
    msg["swipes"].append(text)
    msg["exprs"].append(expr or "neutral" if "neutral" in c["expressions"] else expr)
    msg["swipe"] = len(msg["swipes"]) - 1
    msg["ts"] = time.time()
    save_chat(chat)
    return {"event": "done", "chat": chat["id"], "index": index, "message": msg, "usage": usage}


@contextlib.contextmanager
def editing(req, turn=None):
    """(character, chat) loaded under the chat's lock; refuses ("busy") while a turn runs. If the block sets
    turn[0] = index, the lock passes straight to a background reply for that message (nothing slips in)."""
    c = load_char(req["char"])
    lk = lock_of(req["chat"])
    if not lk.acquire(blocking=False):
        raise Err("busy")
    handed = False
    try:
        chat = load_chat(c["id"], req["chat"])
        yield c, chat
        if turn and turn[0] is not None:
            threading.Thread(target=run_turn, args=(c, chat, turn[0], lk), daemon=True).start()
            handed = True
    finally:
        if not handed:
            lk.release()


def run_turn(c, chat, index, lk):
    """Background reply; owns the chat lock and emits the final event once it is released."""
    ev = None
    try:
        ev = reply(c, chat, index)
    except Exception as e:
        ev = {"event": "error", "chat": chat["id"], "index": index, "error": "%s: %s" % (type(e).__name__, e)}
    finally:
        lk.release()
        if ev:
            emit(ev)


# ---- ops --------------------------------------------------------------------------------------------------

def op_characters(req):
    out = []
    for d in sorted(ROOT.iterdir()) if ROOT.is_dir() else []:
        if d.is_dir() and not d.name.startswith(".") and any(d.glob("*-prompt.md")):
            try:
                out.append(public_char(load_char(d.name)))
            except Exception as e:
                print("charchat: %s: %s" % (d.name, e), file=sys.stderr)
    return out


def op_chats(req):
    cid = load_char(req["char"])["id"]
    out = []
    for p in (STATE / cid).glob("*.json"):
        try:
            ch = json.loads(p.read_text())
        except ValueError:
            continue
        last = ch["messages"][-1] if ch["messages"] else None
        out.append({"id": ch["id"], "title": ch.get("title", ""), "updated": ch.get("updated", 0),
                    "count": len(ch["messages"]), "last": text_of(last)[:120] if last else ""})
    return sorted(out, key=lambda x: -x["updated"])


def op_open(req):
    """Open a chat by id, or start a new one (opening scene as the first message)."""
    c = load_char(req["char"])
    if req.get("chat"):
        chat = load_chat(c["id"], req["chat"])
    else:
        chat = {"id": str(uuid.uuid4()), "char": c["id"], "title": "", "created": time.time(), "summary": "",
                "summarized": 0, "messages": []}
        if c["opening"]:
            chat["messages"].append({"role": "char", "swipes": [c["opening"]], "exprs": [
                "neutral" if "neutral" in c["expressions"] else c["expressions"][0]], "swipe": 0, "ts": time.time()})
        save_chat(chat)
    return {"chat": chat, "character": public_char(c), "busy": lock_of(chat["id"]).locked()}


def op_send(req):
    text = (req.get("text") or "").strip()
    if not text:
        raise Err("empty message")
    turn = [None]
    with editing(req, turn) as (c, chat):
        chat["messages"].append({"role": "user", "text": text, "ts": time.time()})
        if not chat.get("title"):
            chat["title"] = text[:48]
        chat["messages"].append({"role": "char", "swipes": [], "exprs": [], "swipe": 0, "ts": time.time()})
        save_chat(chat)
        turn[0] = len(chat["messages"]) - 1
    return {"index": turn[0]}


def regenerate_last(chat):
    """The message to (re)write: the last one if it is the character's (a new swipe), or a new reply after
    the user's last line (a stopped or failed turn left it unanswered)."""
    index = len(chat["messages"]) - 1
    if index >= 0 and chat["messages"][index]["role"] == "user":
        chat["messages"].append({"role": "char", "swipes": [], "exprs": [], "swipe": 0, "ts": time.time()})
        save_chat(chat)
        return index + 1
    if index < 1 or chat["messages"][index]["role"] != "char":
        raise Err("nothing to regenerate")
    forget_summary_from(chat, index)
    return index


def op_regenerate(req):
    """A new swipe for the last message (not the opening scene), or the missing reply after the user's line."""
    turn = [None]
    with editing(req, turn) as (c, chat):
        turn[0] = regenerate_last(chat)
    return {"index": turn[0]}


def op_swipe(req):
    """Show another version of a character message: {"index", "to"} (or "dir": -1/+1).
    Past the last version of the last message, "dir": +1 regenerates (like SillyTavern): {"index", "regenerating"}."""
    turn = [None]
    with editing(req, turn) as (c, chat):
        i = req["index"]
        m = chat["messages"][i]
        if m["role"] != "char":
            raise Err("not a character message")
        to = req["to"] if "to" in req else m["swipe"] + req.get("dir", 1)
        if to >= len(m["swipes"]) and i == len(chat["messages"]) - 1 and i > 0:
            turn[0] = regenerate_last(chat)
            return {"index": i, "regenerating": True}
        m["swipe"] = max(0, min(to, len(m["swipes"]) - 1))
        forget_summary_from(chat, i)
        save_chat(chat)
        return {"index": i, "message": m}


def op_edit(req):
    text = (req.get("text") or "").strip()
    if not text:
        raise Err("empty text")
    with editing(req) as (c, chat):
        i = req["index"]
        m = chat["messages"][i]
        if m["role"] == "char":
            m["swipes"][m["swipe"]] = text
        else:
            m["text"] = text
        forget_summary_from(chat, i)
        save_chat(chat)
        return {"message": m}


def op_delete(req):
    """Delete one message."""
    with editing(req) as (c, chat):
        i = req["index"]
        del chat["messages"][i]
        forget_summary_from(chat, i)
        save_chat(chat)
        return {"count": len(chat["messages"])}


def op_truncate(req):
    """Cut the chat back: delete message `index` and everything after it."""
    with editing(req) as (c, chat):
        i = req["index"]
        del chat["messages"][i:]
        forget_summary_from(chat, i)
        save_chat(chat)
        return {"count": len(chat["messages"])}


def op_stop(req):
    p = running.get(req["chat"])
    if p:
        p.terminate()
    return {"stopped": bool(p)}


def op_rename(req):
    with editing(req) as (c, chat):
        chat["title"] = (req.get("title") or "").strip()[:80]
        save_chat(chat)
        return {"title": chat["title"]}


def op_deleteChat(req):
    c = load_char(req["char"])
    lk = lock_of(req["chat"])
    if not lk.acquire(blocking=False):
        raise Err("busy")
    try:
        chat_path(c["id"], req["chat"]).unlink(missing_ok=True)
    finally:
        lk.release()
    return {"deleted": req["chat"]}


OPS = {k[3:]: v for k, v in globals().items() if k.startswith("op_")}


def handle(req):
    rid = req.get("id")
    try:
        fn = OPS.get(req.get("op"))
        if not fn:
            raise Err("unknown op %r" % req.get("op"))
        emit({"id": rid, "ok": True, "data": fn(req)})
    except Err as e:
        emit({"id": rid, "ok": False, "error": str(e)})
    except Exception as e:  # keep the worker alive whatever one request does
        emit({"id": rid, "ok": False, "error": "%s: %s" % (type(e).__name__, e)})


def main():
    emit({"event": "ready", "root": str(ROOT), "model": MODEL})
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            req = json.loads(line)
        except ValueError:
            continue
        threading.Thread(target=handle, args=(req,), daemon=True).start()


if __name__ == "__main__":
    main()
