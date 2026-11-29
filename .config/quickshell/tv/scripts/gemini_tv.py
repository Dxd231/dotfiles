#!/usr/bin/env python3
"""Ask Gemini couch concierge worker for TV mode (JSON lines over stdin/stdout).

Key storage: <state>/quickshell/tv-gemini-key.json  {"key": "...", "model": "gemini-4-hydrogen"}  (mode 0600)
Fallback: GEMINI_API_KEY env var.
Uses Python stdlib urllib.request against Gemini REST v1beta generateContent with Structured Outputs.

Ops:
  {"id", "op": "status"}                              -> {hasKey, model, source}
  {"id", "op": "setKey", "key": "..."}                -> {hasKey, model, source}
  {"id", "op": "setModel", "model": "..."}            -> {hasKey, model, source}
  {"id", "op": "testKey"}                             -> {status: "ok" | "missing" | error}
  {"id", "op": "ask", "query": "...", "catalog": [...]} -> {reply, mood, picks: [{key, reason}]}
"""
import json
import os
import sys
import tempfile
import urllib.error
import urllib.request

STATE = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "quickshell")
KEY_FILE = os.path.join(STATE, "tv-gemini-key.json")
DEFAULT_MODEL = "gemini-4-hydrogen"
API_BASE = "https://generativelanguage.googleapis.com/v1beta/models"

RESPONSE_SCHEMA = {
    "type": "OBJECT",
    "properties": {
        "reply": {
            "type": "STRING",
            "description": "Warm, concise 1-2 sentence couch recommendation pitch."
        },
        "mood": {
            "type": "STRING",
            "description": "Short 1-2 word vibe tag, e.g. Cozy, Hype, Quick Bite, Deep Dive."
        },
        "picks": {
            "type": "ARRAY",
            "items": {
                "type": "OBJECT",
                "properties": {
                    "key": {
                        "type": "STRING",
                        "description": "Exact item key copied verbatim from the provided catalog."
                    },
                    "reason": {
                        "type": "STRING",
                        "description": "Short 4-8 word reason why this pick fits the request."
                    }
                },
                "required": ["key", "reason"]
            }
        }
    },
    "required": ["reply", "mood", "picks"]
}


def send(obj):
    sys.stdout.write(json.dumps(obj, ensure_ascii=False) + "\n")
    sys.stdout.flush()


def load_cfg():
    try:
        with open(KEY_FILE, "r", encoding="utf-8") as f:
            d = json.load(f)
            if isinstance(d, dict):
                return d
    except (OSError, ValueError):
        pass
    return {}


def save_cfg(cfg):
    os.makedirs(os.path.dirname(KEY_FILE), exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(KEY_FILE))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(cfg, f, ensure_ascii=False)
        os.chmod(tmp, 0o600)
        os.replace(tmp, KEY_FILE)
    except Exception:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def get_key_and_model():
    cfg = load_cfg()
    model = (cfg.get("model") or DEFAULT_MODEL).strip() or DEFAULT_MODEL
    key = (cfg.get("key") or "").strip()
    if key:
        return key, model, "file"
    env_key = (os.environ.get("GEMINI_API_KEY") or "").strip()
    if env_key:
        return env_key, model, "env"
    return "", model, "none"


def call_gemini(key, model, body, timeout=22):
    url = "%s/%s:generateContent?key=%s" % (API_BASE, model, key)
    raw = json.dumps(body).encode("utf-8")
    req = urllib.request.Request(
        url,
        data=raw,
        headers={"Content-Type": "application/json", "User-Agent": "quickshell-tv/1.0"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return json.loads(r.read().decode("utf-8"))
    except urllib.error.HTTPError as e:
        msg = ""
        try:
            err_body = json.loads(e.read().decode("utf-8", "replace"))
            msg = ((err_body.get("error") or {}).get("message") or "").strip()
        except Exception:
            pass
        raise RuntimeError(msg or ("HTTP %d" % e.code))
    except urllib.error.URLError as e:
        raise RuntimeError("Network error: %s" % e.reason)


def op_status():
    key, model, src = get_key_and_model()
    return {"hasKey": bool(key), "model": model, "source": src}


def op_set_key(req):
    cfg = load_cfg()
    cfg["key"] = (req.get("key") or "").strip()
    save_cfg(cfg)
    return op_status()


def op_set_model(req):
    cfg = load_cfg()
    m = (req.get("model") or "").strip()
    cfg["model"] = m or DEFAULT_MODEL
    save_cfg(cfg)
    return op_status()


def op_test_key():
    key, model, _ = get_key_and_model()
    if not key:
        return {"status": "missing"}
    try:
        call_gemini(key, model, {
            "contents": [{"parts": [{"text": "Reply with OK"}]}],
            "generationConfig": {
                "maxOutputTokens": 16,
                "thinkingConfig": {"thinkingBudget": 0},
            }
        }, timeout=12)
        return {"status": "ok"}
    except Exception as e:
        return {"status": str(e)[:180]}


def op_ask(req):
    query = (req.get("query") or "").strip()
    if not query:
        raise ValueError("empty query")
    key, model, _ = get_key_and_model()
    if not key:
        raise RuntimeError("no_key")

    catalog = req.get("catalog") or []
    # Keep prompt compact and fast (~120 items max)
    compact = []
    for it in catalog[:140]:
        if not isinstance(it, dict) or not it.get("key"):
            continue
        compact.append({
            "key": it["key"],
            "kind": it.get("kind", ""),
            "title": (it.get("title") or "")[:70],
            "detail": (it.get("detail") or "")[:50],
            "genres": (it.get("genres") or [])[:4],
            "dur": it.get("duration") or "",
        })

    sys_prompt = (
        "You are a friendly 10-foot Living Room TV concierge. "
        "Pick 3 to 6 of the BEST matching items ONLY from the user's real catalog JSON below. "
        "Every pick's 'key' MUST match an exact 'key' from the catalog verbatim. "
        "Write a warm, punchy 1-2 sentence reply and short 4-8 word reasons per card."
    )
    user_text = "User request: %s\n\nCatalog JSON:\n%s" % (query, json.dumps(compact, ensure_ascii=False))

    resp = call_gemini(key, model, {
        "systemInstruction": {"parts": [{"text": sys_prompt}]},
        "contents": [{"parts": [{"text": user_text}]}],
        "generationConfig": {
            "responseMimeType": "application/json",
            "responseSchema": RESPONSE_SCHEMA,
            "thinkingConfig": {"thinkingBudget": 0},
            "temperature": 0.6,
            "maxOutputTokens": 1024,
        },
    })

    cands = resp.get("candidates") or []
    parts = ((cands[0].get("content") or {}).get("parts") or []) if cands else []
    text = "".join(p.get("text") or "" for p in parts if not p.get("thought")).strip()
    if not text:
        raise RuntimeError("Empty response from Gemini")
    parsed = json.loads(text)
    valid_keys = {c["key"] for c in compact}
    picks = []
    seen = set()
    for p in parsed.get("picks") or []:
        k = p.get("key") or ""
        if k in valid_keys and k not in seen:
            seen.add(k)
            picks.append({"key": k, "reason": (p.get("reason") or "")[:80]})
    return {
        "reply": (parsed.get("reply") or "").strip()[:260],
        "mood": (parsed.get("mood") or "Picks").strip()[:24],
        "picks": picks[:6],
    }


def main():
    st = op_status()
    send({"ready": True, **st})
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            req = json.loads(line)
        except ValueError:
            continue
        rid = req.get("id")
        op = req.get("op")
        try:
            if op == "status":
                data = op_status()
            elif op == "setKey":
                data = op_set_key(req)
            elif op == "setModel":
                data = op_set_model(req)
            elif op == "testKey":
                data = op_test_key()
            elif op == "ask":
                data = op_ask(req)
            else:
                raise ValueError("unknown op")
            send({"id": rid, "ok": True, "data": data})
        except Exception as e:
            send({"id": rid, "ok": False, "error": str(e)[:220]})


if __name__ == "__main__":
    main()
