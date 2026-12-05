#!/usr/bin/env python3
"""Subtitle lexicon helper for the interactive-subtitle overlay. One long-lived process, JSON lines
on stdin/stdout (same shape as ocr_server.py). Run with ~/.venv/bin/python (needs fugashi + unidic_lite).

Words are cut with fugashi/unidic (merged into "head + trailing auxiliaries"), looked up through the
Yomitan API that LibreWolf exposes on 127.0.0.1:19633 (deinflection, frequency, pitch, glossaries),
and given a status from the known-words store (Anki cards + manual marks).

  -> {"ready": true, "yomitan": bool, "words": N, "tokenizer": "fugashi"|"sudachi"}
  <- {"id": 1, "op": "segment", "text": "...", "lines": ["...", ...]}   "text" or "lines"
  -> {"id": 1, "lines": [[{s, k, term, reading, status, freq, key}, ...], ...]}
        k is word | func | punct; term/reading/freq are empty when Yomitan has no answer
  <- {"id": 2, "op": "define", "term": "分かる", "reading": "わかる", "surface": "分かってた"}
  -> {"id": 2, "term", "reading", "freq": [..], "pitch": [..], "chain": [..], "sections": [{dict, tags, html}],
        "grammar": {base: {term, reading, cls}, steps: [{name, meanings, usage}], built} | null}
  <- {"id": 3, "op": "mark", "term": "..", "reading": "..", "status": "known|learning|ignored|unknown|clear"}
  <- {"id": 4, "op": "sync"}                       pull card status from AnkiConnect
  -> {"id": 4, "known": n, "learning": n}
  <- {"id": 5, "op": "parse_file", "path": "x.ja.srt"}
  -> {"id": 5, "lines": n, "tokens": n, "known": n, "unknown": n, "pct": 87.1, "learning": n, "learnPct": 4.2, "newWords": n, "plusOne": n}
  <- {"id": 12, "op": "learning", "path": "x.ja.srt"}   (path optional)
  -> {"words": [{term, reading, ivl, lapses, due, leech, note, source: anki|manual, here}], "marks": [{term, reading, status, updated, ivl, lapses, due, leech, note, anki, here}]}
        words = everything being learned, here = lines it is in; marks = the user's own known/unknown/ignored marks
  <- {"id": 7, "op": "transcript", "path": "x.ja.srt"}
  -> {"id": 7, "lines": [{start, end, text, toks, unk, lrn, flag}], "stats": {..as parse_file..}}
        lrn = learning words in the line, flag = one of them is due or a leech; learning word tokens carry due, leech, ivl, lapses
  <- {"id": 8, "op": "mine", "term", "reading", "surface", "prefix", "body", "suffix", "force"?, "replace"? (note id to overwrite), "path"?, "start"?}
  -> {"noteId", "span": [a, b], "line": i, "lines": n} | {"dup": true, "noteId"} | {"error": "yomitan-offline|no-entry|..."}
     with path (the subtitle file) and start (the line's file time) the sentence takes in the neighbouring lines it continues into
  <- {"id": 9, "op": "capture", "noteId", "path", "video", "span": [a, b], "line": i}
  -> {"done": bool, "audio"?, "picture"?}   cuts the span's audio and the line's picture with ffmpeg into the note
  <- {"id": 5, "op": "pick", "surface", "base", "term", "reading"}      -> {"ok": true}   which dictionary entry a word means (empty term clears)
  <- {"id": 8, "op": "recheck", "term", "reading", "rank"}
  -> {"status", "changed": bool, "noteId"?}   asks Anki again about one word (a deleted or re-graded card), no full sync
  <- {"id": 10, "op": "span", "path", "start"}
  -> {"line": i, "auto": [a, b], "lines": [{i, text, start, end}]}   the cue and its neighbours; line -1 when not found
  <- {"id": 11, "op": "respan", "noteId", "term", ..., "span": [a, b]}   -> {"span", "line", "lines"}   rewrites the sentence of a mined note
  <- {"id": 6, "op": "status"}                     -> {"yomitan": bool, "words": n, "tokenizer": ...}
  <- {"quit": true}                                (or close stdin) to exit

Errors come back as {"id": n, "error": "..."}. stdout carries the protocol only.
"""
import base64
import json
import math
import os
import re
import socket
import sqlite3
import subprocess
import sys
import threading
import time
import urllib.parse
import urllib.request

_out = os.fdopen(os.dup(1), "w", buffering=1, encoding="utf-8")
sys.stdout = sys.stderr
_out_lock = threading.Lock()

STATE = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"),
                     "quickshell", "lexicon")
YOMITAN = os.environ.get("QS_YOMITAN_API", "http://127.0.0.1:19633")
ANKI = os.environ.get("QS_ANKI_URL", "http://127.0.0.1:8765")
ANKI_QUERY = os.environ.get("QS_LEXICON_QUERY", 'deck:Japanese note:Kiku')
MATURE_DAYS = 21
# a word with this many lapses is a leech
LEECH_LAPSES = int(os.environ.get("QS_LEECH_LAPSES", 4))
# words at or above this frequency rank (1 = most common) count as known without a card
KNOWN_FREQ = int(os.environ.get("QS_KNOWN_FREQ", 4500))

FUNC_POS = {"助詞", "助動詞", "補助記号", "記号", "空白", "接頭辞"}
PUNCT_POS = {"補助記号", "記号", "空白"}
# vocal reactions (うう, フフッ, ハハハ, うわぁ): interjections made only of vowel / laugh / gasp kana are not vocabulary
SOUND_KANA = re.compile(r"[あ-おぁ-ぉア-オァ-ォうゔヴッっーんンはひふへほハヒフヘホわワゃャキ]+")
SOUND_KEEP = {"はい", "いえ", "ええ", "うん", "ほう"}
RANK = {"unknown": 0, "ignored": 1, "learning": 2, "known": 3}
KANA_ONLY = re.compile(r"[\u3040-\u309f\u30a0-\u30ffー]+")
HAS_KANJI = re.compile(r"[\u3400-\u9fff]")
# JMdict spelling tags that mark a spelling as irregular / rare, so it is never the default form
ODD_TAGS = {"⚠️", "ateji", "iK", "rK", "oK", "sK", "io", "ik", "gikun"}
PRIO_TAG = re.compile(r"^(⭐|ichi\d*|news\d*k?|spec\d*|gai\d*|nf\d+)$")


def send(obj):
    with _out_lock:
        _out.write(json.dumps(obj, ensure_ascii=False) + "\n")
        _out.flush()


def post(url, body, timeout=8):
    req = urllib.request.Request(url, json.dumps(body).encode(), {"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.loads(r.read().decode("utf-8"))


# ------------------------------------------------------------------ store

class Store:
    """Manual marks (words.db) + Anki-derived status (anki table). Manual wins."""

    def __init__(self):
        os.makedirs(STATE, exist_ok=True)
        self.db = sqlite3.connect(os.path.join(STATE, "words.db"), check_same_thread=False)
        self.lock = threading.Lock()
        self.db.execute("create table if not exists manual(term text primary key, reading text, status text, updated real)")
        self.db.execute("create table if not exists anki(term text primary key, reading text, status text)")
        have = {r[1] for r in self.db.execute("pragma table_info(anki)")}
        for col in ("ivl", "lapses", "due", "note"):
            if col not in have:
                self.db.execute("alter table anki add column %s int default 0" % col)
        self.db.execute("create table if not exists names(surface text primary key, flag int)")
        self.db.execute("create table if not exists cuts(span text primary key, parts text)")
        self.db.execute("create table if not exists picks(surface text, base text, term text, reading text, primary key(surface, base))")
        self.db.commit()
        # raw rows as the user / Anki wrote them; the dicts below are those rows merged by dictionary entry
        # (見つける, 見付ける and みつける are one word), see reindex
        self.canon = lambda term, reading="": term
        self._mrows = {t: (r or "", s, up or 0) for t, r, s, up in self.db.execute("select term, reading, status, updated from manual")}
        self._arows = {t: (r or "", s, ivl or 0, lap or 0, due or 0, note or 0)
                       for t, r, s, ivl, lap, due, note in self.db.execute("select term, reading, status, ivl, lapses, due, note from anki")}
        self.names = {t: f for t, f in self.db.execute("select surface, flag from names")}
        self.cuts = {t: p.split("|") for t, p in self.db.execute("select span, parts from cuts")}
        self.picks = {(s, b): (t, r) for s, b, t, r in self.db.execute("select surface, base, term, reading from picks")}
        self.reindex()

    def reindex(self):
        """Rebuilds manual / anki / card / readings keyed by the canonical spelling of each word. Several rows of one
        word merge: the newest mark wins, the best card status wins (a younger learning card beats an older one)."""
        manual, readings = {}, {}
        for t, (r, s, _up) in sorted(self._mrows.items(), key=lambda kv: kv[1][2]):
            c = self.canon(t, r)
            manual[c] = s
            readings[c] = r
        anki, card = {}, {}
        for t, (r, s, ivl, lap, due, note) in self._arows.items():
            c = self.canon(t, r)
            row = {"ivl": ivl, "lapses": lap, "due": bool(due), "note": note}
            old = anki.get(c)
            if old is None or RANK[s] > RANK[old]:
                anki[c], card[c] = s, row
            elif s == old:
                o = card[c]
                card[c] = {"ivl": min(o["ivl"], ivl) if s == "learning" else max(o["ivl"], ivl), "lapses": max(o["lapses"], lap),
                           "due": o["due"] or bool(due), "note": o["note"] or note}
            readings.setdefault(c, r)
        self.manual, self.anki, self.card, self.readings = manual, anki, card, readings
        self._index_kana()

    def rows_readings(self):
        return [r for r, *_ in list(self._mrows.values()) + list(self._arows.values()) if r]

    def _index_kana(self):
        # cards written in kana (する, ある) also stand for the kanji headword Yomitan returns (為る, 有る)
        self.kana = {}
        for t, s in self.anki.items():
            if re.fullmatch(r"[\u3040-\u309f\u30a0-\u30ffー]+", t):
                if RANK.get(s, 0) > RANK.get(self.kana.get(t), -1):
                    self.kana[t] = s

    def status(self, term, reading="", rank=0):
        return (self.manual.get(term) or self.anki.get(term) or (self.kana.get(reading) if reading else None)
                or ("known" if 0 < rank <= KNOWN_FREQ else "unknown"))

    def is_auto(self, term, reading, rank):
        """known only because the word is common"""
        return (0 < rank <= KNOWN_FREQ and not self.manual.get(term) and not self.anki.get(term)
                and not (reading and self.kana.get(reading)))

    def mark(self, term, reading, status):
        with self.lock:
            c = self.canon(term, reading)
            # every spelling of the word loses its old mark, so a clear really clears
            for t in [t for t, (r, _s, _u) in self._mrows.items() if t == term or self.canon(t, r) == c]:
                self._mrows.pop(t)
                self.db.execute("delete from manual where term=?", (t,))
            if status != "clear":
                now = time.time()
                self._mrows[c] = (reading or "", status, now)
                self.db.execute("insert or replace into manual values(?,?,?,?)", (c, reading, status, now))
            self.db.commit()
            self.reindex()

    def set_name(self, surface, flag):
        with self.lock:
            if flag == "clear":
                self.names.pop(surface, None)
                self.db.execute("delete from names where surface=?", (surface,))
            else:
                self.names[surface] = int(flag)
                self.db.execute("insert or replace into names values(?,?)", (surface, int(flag)))
            self.db.commit()

    def set_cut(self, span, parts):
        with self.lock:
            if parts is None:
                self.cuts.pop(span, None)
                self.db.execute("delete from cuts where span=?", (span,))
            else:
                self.cuts[span] = parts
                self.db.execute("insert or replace into cuts values(?,?)", (span, "|".join(parts)))
            self.db.commit()

    def set_pick(self, surface, base, term, reading):
        with self.lock:
            if not term:
                self.picks.pop((surface, base), None)
                self.db.execute("delete from picks where surface=? and base=?", (surface, base))
            else:
                self.picks[(surface, base)] = (term, reading)
                self.db.execute("insert or replace into picks values(?,?,?,?)", (surface, base, term, reading))
            self.db.commit()

    def replace_anki(self, rows):
        with self.lock:
            self.db.execute("delete from anki")
            self.db.executemany("insert or replace into anki(term, reading, status, ivl, lapses, due, note) values(?,?,?,?,?,?,?)", rows)
            self.db.commit()
            self._arows = {r[0]: (r[1] or "", r[2], r[3] or 0, r[4] or 0, r[5] or 0, r[6] or 0) for r in rows}
            self.reindex()

    def set_anki(self, term, reading, status, card=None):
        """The cards of one word, as recheck_anki found them: replaces the rows of every spelling of the word."""
        with self.lock:
            c = self.canon(term, reading)
            for t in [t for t, (r, *_x) in self._arows.items() if t == term or self.canon(t, r) == c]:
                self._arows.pop(t)
                self.db.execute("delete from anki where term=?", (t,))
            if status:
                k = card or {}
                row = (reading or "", status, k.get("ivl", 0), k.get("lapses", 0), int(bool(k.get("due"))), k.get("note", 0))
                self._arows[c] = row
                self.db.execute("insert or replace into anki(term, reading, status, ivl, lapses, due, note) values(?,?,?,?,?,?,?)",
                                (c, reading) + row[1:])
            self.db.commit()
            self.reindex()

    def reading_of(self, term):
        return self.readings.get(term, "")

    def card_of(self, term, reading=""):
        """Card facts for a word being learned: the card behind its term, or behind the kana spelling of its reading."""
        if self.manual.get(term):
            return None
        c = self.card.get(term)
        if c is None and reading and self.kana.get(reading) == "learning":
            c = self.card.get(reading)
        return c

    def counts(self):
        return len(set(self.manual) | set(self.anki))

    def words_with(self, ch, limit=12):
        """words with this character that are known or being learned, known first"""
        seen = {}
        for t in list(self.manual) + list(self.anki):
            if ch in t and t not in seen:
                st = self.manual.get(t) or self.anki.get(t)
                if st in ("known", "learning"):
                    seen[t] = st
        order = sorted(seen.items(), key=lambda kv: (kv[1] != "known", len(kv[0])))
        return [{"term": t, "status": st} for t, st in order[:limit]]


# ------------------------------------------------------------------ segmentation

_tagger = None
BACKEND = "fugashi"
# Sudachi (Core dictionary, split mode B) is the default, behind the same token shape as fugashi/UniDic.
# QS_TOKENIZER=fugashi switches back to the old UniDic cut.
# It falls back to fugashi when sudachipy is missing, so a broken install never takes the parser down.
WANT_SUDACHI = os.environ.get("QS_TOKENIZER", "sudachi").lower() == "sudachi"
LATIN = re.compile(r"[A-Za-z0-9０-９Ａ-Ｚａ-ｚ\-'’.]+")
SYMBOL_ONLY = re.compile(r"[^぀-ヿ㐀-鿿々ーA-Za-z0-9０-９Ａ-Ｚａ-ｚ]+")


class _SudachiFeature:
    """A Sudachi morpheme seen through the UniDic feature names _segment already reads."""
    sudachi = True

    def __init__(self, m, lform):
        p = m.part_of_speech()
        sym = p[0] in PUNCT_POS or SYMBOL_ONLY.fullmatch(m.surface()) is not None
        self.pos1, self.pos2, self.pos3 = ("補助記号", "*", "*") if sym else (p[0], p[1], p[2])
        self.cForm = p[5]
        self.lemma = m.surface() if sym else m.dictionary_form()
        self.kana = m.reading_form()
        self.orthBase = self.lemma
        self.lForm = "" if sym or p[1] == "数詞" or LATIN.fullmatch(m.surface()) else lform


class _SudachiToken:
    def __init__(self, m, lform):
        self.surface = m.surface()
        self.feature = _SudachiFeature(m, lform)


def _sudachi_tagger():
    from sudachipy import Dictionary, SplitMode
    dic = Dictionary(dict="core")
    tok = dic.tokenizer(SplitMode.B)
    lforms = {}

    def lform_of(m):
        # the reading of the dictionary form (UniDic's lForm), which Sudachi only gives for the surface
        df = m.dictionary_form()
        if df == m.surface():
            return m.reading_form()
        if df not in lforms:
            found = dic.lookup(df)
            lforms[df] = found[0].reading_form() if found else ""
        return lforms[df]

    def run(text):
        # fugashi drops blanks but keeps the ideographic space as a symbol token
        return [_SudachiToken(m, lform_of(m)) for m in tok.tokenize(text) if m.surface().strip() or m.surface() == "　"]
    return run


def tagger():
    global _tagger, BACKEND
    if _tagger is None:
        if WANT_SUDACHI:
            try:
                _tagger = _sudachi_tagger()
                BACKEND = "sudachi"
            except Exception as e:
                print("sudachi unavailable (%s), using fugashi" % e, file=sys.stderr)
        if _tagger is None:
            import fugashi
            _tagger = fugashi.Tagger()
    return _tagger


def is_sound(w):
    return w["k"] == "word" and w["pos"] == "感動詞" and w["s"] not in SOUND_KEEP and SOUND_KANA.fullmatch(w["s"]) is not None


def kata_to_hira(s):
    return "".join(chr(ord(c) - 0x60) if "ァ" <= c <= "ヶ" else c for c in s or "")


def _segment(text):
    """-> [{s, k, lemma, kana}] words; trailing auxiliaries (た, て, ない, させ, られ ...) join the verb."""
    words = []
    for t in tagger()(text):
        f = t.feature
        pos1 = f.pos1 or ""
        pos2 = f.pos2 or ""
        verbish = words and words[-1]["pos"] in ("動詞", "形容詞", "助動詞", "形状詞") and words[-1]["k"] == "word"
        glue = verbish and (pos1 == "助動詞" or (pos1 == "助詞" and pos2 == "接続助詞")
                            or (pos1 == "動詞" and pos2 == "非自立可能") or pos1 == "接尾辞")
        # a verb's own aux chain only: stop at sentence-ending / copula-like だ,です after a noun
        if glue and words[-1]["pos"] == "助動詞" and pos1 == "助詞":
            glue = words[-1]["tail"] in ("て", "で")
        if glue:
            w = words[-1]
            if (pos1 == "動詞" and pos2 == "非自立可能" and getattr(f, "sudachi", False) and f.lemma != "する" and len(w["morph"]) == 1
                    and w["pos"] == "動詞" and w.get("cform", "").startswith("連用")):
                # 通り+過ぎる, 溢れ+出す: Sudachi cuts the compound verb, UniDic keeps it whole, so the lemma is the compound
                w["lemma"] = w["base"] = w["s"] + f.lemma
                w["lform"] = kata_to_hira(w["morph"][0][1]) + kata_to_hira(f.lForm or "")
            w["cform"] = getattr(f, "cForm", "") or ""
            w["s"] += t.surface
            w["tail"] = t.surface
            w["morph"].append((t.surface, getattr(f, "kana", "") or ""))
            continue
        kind = "punct" if pos1 in PUNCT_POS else ("func" if pos1 in FUNC_POS or pos2 == "準体助詞" else "word")
        lemma = f.lemma or t.surface
        if not getattr(f, "sudachi", False):
            lemma = lemma.split("-")[0]  # UniDic marks a gloss after the hyphen
        base = getattr(f, "orthBase", "") or t.surface
        words.append({"s": t.surface, "k": kind, "lemma": lemma, "kana": getattr(f, "kana", "") or "",
                      "base": base, "lform": kata_to_hira(getattr(f, "lForm", "") or ""),
                      "cform": getattr(f, "cForm", "") or "",
                      "pos": pos1, "tail": t.surface, "morph": [(t.surface, getattr(f, "kana", "") or "")],
                      "name": pos2 == "固有名詞" and (f.pos3 or "") == "人名"})
    return words


# 加藤(かとう): a kanji run with its kana reading in brackets right after it. The kanji is a name (or a rare
# spelling), the bracketed reading is not a word.
INLINE_READING = re.compile(r"([\u3400-\u9fff々〆ヶ]+)([(（])([\u3041-\u3096\u30a1-\u30faー]+)([)）])")


KANJI = re.compile(r"[\u3400-\u9fff々〆ヶ]+")


def ruby(morph):
    """[(surface, kana)] -> [[text, reading]]: the reading sits over the kanji only ("" over okurigana)."""
    out = []
    for surf, kana in morph:
        reading = kata_to_hira(kana)
        parts = re.split(r"([\u3400-\u9fff々〆ヶ]+)", surf)
        parts = [x for x in parts if x]
        if not KANJI.search(surf) or not reading:
            out.append([surf, ""])
            continue
        pat = "".join("(.+?)" if KANJI.fullmatch(x) else re.escape(kata_to_hira(x)) for x in parts)
        m = re.fullmatch(pat, reading)
        if not m:
            out.append([surf, reading])
            continue
        g = iter(m.groups())
        for x in parts:
            out.append([x, next(g)] if KANJI.fullmatch(x) else [x, ""])
    merged = []
    for t, r in out:
        if merged and r == "" and merged[-1][1] == "":
            merged[-1][0] += t
        else:
            merged.append([t, r])
    return merged


def _punct(s):
    return {"s": s, "k": "punct", "lemma": s, "kana": "", "pos": "補助記号", "tail": s, "name": False}


def _chunk(text, label=False):
    words, pos = [], 0
    for m in INLINE_READING.finditer(text):
        if m.start() > pos:
            words.extend(_segment(text[pos:m.start()]))
        words.append({"s": m.group(1), "k": "word", "lemma": m.group(1), "kana": m.group(3), "pos": "名詞",
                      "tail": m.group(1), "morph": [(m.group(1), m.group(3))], "name": True})
        words.append(_punct(m.group(2) + m.group(3) + m.group(4)))
        pos = m.end()
    if pos < len(text):
        words.extend(_segment(text[pos:]))
    if label:
        for w in words:
            if w["k"] == "word":
                w["name"] = True
    return words


def segment_text(text):
    """_segment plus the subtitle conventions: a leading （speaker） label is all names, and kanji(reading) is a name."""
    if text[:1] in ("（", "("):
        depth = 0
        for j, ch in enumerate(text):
            depth += ch in "（(" 
            depth -= ch in "）)"
            if depth == 0:
                break
        if depth == 0 and 2 < j <= 24 and j + 1 < len(text):
            return [_punct(text[0])] + _chunk(text[1:j], True) + [_punct(text[j])] + _chunk(text[j + 1:])
    return _chunk(text)


def default_cut(span):
    return [w["s"] for w in segment_text(span)]


def apply_cuts(words, cuts):
    """Re-cut runs of whole words whose joined text has a saved rule (longest run first)."""
    if not cuts:
        return words
    out, i = [], 0
    while i < len(words):
        for n in (4, 3, 2, 1):
            run = words[i:i + n]
            if len(run) < n or any(w["k"] == "punct" for w in run):
                continue
            parts = cuts.get("".join(w["s"] for w in run))
            if parts and parts != [w["s"] for w in run]:
                for part in parts:
                    out.extend(segment_text(part) if part else [])
                i += n
                break
        else:
            out.append(words[i])
            i += 1
    return out


# ------------------------------------------------------------------ yomitan

class Yomitan:
    def __init__(self):
        self.path = os.path.join(STATE, "lookups7.json")
        self.cache = {}
        self.kanji_cache = {}
        self.up = False
        self.dirty = 0
        try:
            self.cache = json.load(open(self.path))
        except Exception:
            pass

    def alive(self):
        try:
            post(YOMITAN + "/serverVersion", {}, 1.5)
            self.up = True
        except Exception:
            self.up = False
        return self.up

    def save(self):
        if not self.dirty:
            return
        try:
            tmp = self.path + ".tmp"
            json.dump(self.cache, open(tmp, "w"), ensure_ascii=False)
            os.replace(tmp, self.path)
            self.dirty = 0
        except Exception as e:
            print("save failed:", e)

    @staticmethod
    def _ranks(entry, term):
        """(best rank over every spelling, best rank of this spelling's own); 0 = none. JPDB also ranks the kana
        spelling of a kanji word (displayValue ends in ㋕); that says nothing about how common the kanji word
        is, so the auto-known rule ignores it."""
        allr = [f["frequency"] for f in entry.get("frequencies", [])
                if f.get("frequencyMode") == "rank-based" and isinstance(f.get("frequency"), (int, float))]
        kana_term = KANA_ONLY.fullmatch(term) is not None
        own = [f["frequency"] for f in entry.get("frequencies", [])
               if f.get("frequencyMode") == "rank-based" and isinstance(f.get("frequency"), (int, float))
               and (kana_term or "㋕" not in str(f.get("displayValue", "")))]
        return (min(allr) if allr else 0), (min(own) if own else 0)

    @staticmethod
    def _seq(entry):
        """JMdict's id of the word: every spelling of it (見つける, 見付ける) carries the same one. 0 = not in JMdict."""
        for d in entry.get("definitions", []):
            if d.get("dictionary", "").startswith("JMdict") and d.get("sequences"):
                return d["sequences"][0]
        return 0

    @staticmethod
    def _uk(entry):
        """JMdict says the word is usually written in kana"""
        return any(t.get("name") == "uk" for d in entry.get("definitions", []) if d.get("dictionary", "").startswith("JMdict")
                   for t in d.get("tags", []))

    @staticmethod
    def _summary(entry):
        hw = entry["headwords"][0]
        pitch = []
        for p in entry.get("pronunciations", []):
            for x in p.get("pronunciations", []):
                if x.get("type") == "pitch-accent" and isinstance(x.get("positions"), int):
                    pitch.append(x["positions"])
        chain = [r["name"] for c in entry.get("inflectionRuleChainCandidates", [])[:1] for r in c.get("inflectionRules", [])]
        freq, rank = Yomitan._ranks(entry, hw["term"])
        return {"term": hw["term"], "reading": hw["reading"], "freq": freq, "rank": rank, "pitch": pitch[:1], "chain": chain}

    WORD_CLASS = {"adj-i": "i-adjective", "adj-ix": "i-adjective", "adj-na": "na-adjective", "v1": "ichidan verb",
                  "vs": "する verb", "vs-i": "する verb", "vs-s": "する verb", "vk": "くる verb", "vz": "ずる verb"}

    @staticmethod
    def _grammar(entry, built=False):
        """how the looked-up text is built from the entry's dictionary form: the base word, then Yomitan's rules in the
        order they apply, each with its meanings and usage cut from the rule's description; None when nothing applies"""
        rules = next((c["inflectionRules"] for c in entry.get("inflectionRuleChainCandidates", []) if c.get("inflectionRules")), [])
        if not rules:
            return None
        hw = entry["headwords"][0]
        cls = next((Yomitan.WORD_CLASS.get(c) or ("godan verb" if c.startswith("v5") else "")
                    for c in hw.get("wordClasses", []) if Yomitan.WORD_CLASS.get(c) or c.startswith("v5")), "")
        steps = []
        for r in rules:
            meanings, usage = [], []
            for ln in (r.get("description") or "").splitlines():
                ln = ln.strip()
                if not ln:
                    continue
                if usage or ln.startswith("Usage:"):
                    usage.append(ln[6:].strip() if ln.startswith("Usage:") else ln)
                else:
                    meanings.append(re.sub(r"^\d+\.\s*", "", ln))
            steps.append({"name": r["name"], "meanings": meanings, "usage": " ".join(usage)})
        return {"base": {"term": hw["term"], "reading": hw["reading"], "cls": cls}, "steps": steps, "built": built}

    @staticmethod
    def _built_from(entry, ents, surface):
        """a dictionary word that is itself a derived form (欲しがる = 欲しい + がる): the grammar of another entry that
        derives the whole surface"""
        term = entry["headwords"][0]["term"]
        for e in ents:
            h = e["headwords"][0]
            src = (h.get("sources") or [{}])[0]
            if h["term"] != term and src.get("originalText") == surface:
                g = Yomitan._grammar(e, True)
                if g:
                    return g
        return None

    # ---- one word, many spellings: groups of entries sharing a JMdict id, cached per reading ----

    def _build_groups(self, reading, entries):
        """[{seq, uk, canon, terms, freq, rank}] for the JMdict words read `reading`. canon is the default spelling:
        the best kanji one (priority tags, then frequency, never an irregular one), or the kana reading when JMdict says
        the word is usually written in kana (する, うるさい), or the only spelling a kana word has."""
        by = {}
        for e in entries:
            h = e["headwords"][0]
            seq = self._seq(e)
            if kata_to_hira(h["reading"]) != reading or not seq:      # スゴイ is read すごい
                continue
            g = by.setdefault(seq, {"seq": seq, "uk": False, "freq": 0, "rank": 0, "t": {}})
            g["uk"] = g["uk"] or self._uk(e)
            allr, own = self._ranks(e, h["term"])
            for key, v in (("freq", allr), ("rank", own)):
                if v and (not g[key] or v < g[key]):
                    g[key] = v
            if not re.search(r"[\u3040-\u30ff\u3400-\u9fff]", h["term"]):      # １ and 1 are spellings of 一, but not the word
                continue
            c = g["t"].setdefault(h["term"], {"tags": set(), "rank": 0})
            c["tags"].update(t.get("name") for t in h.get("tags", []))
            if own and (not c["rank"] or own < c["rank"]):
                c["rank"] = own
        out = []
        for g in by.values():
            terms = list(g["t"])
            if not terms:
                continue
            kanji = [t for t in terms if HAS_KANJI.search(t)]
            good = [t for t in kanji if not (g["t"][t]["tags"] & ODD_TAGS)] or kanji
            score = lambda t: (sum(1 for x in g["t"][t]["tags"] if x and PRIO_TAG.match(x)), -(g["t"][t]["rank"] or 10 ** 9))
            if g["uk"]:
                canon = reading
            else:
                canon = max(good or terms, key=score)
            out.append({"seq": g["seq"], "uk": g["uk"], "canon": canon, "terms": terms + ([reading] if g["uk"] else []),
                        "freq": g["freq"], "rank": g["freq"] if g["uk"] else g["rank"]})   # a kana word is as common as its kana spelling
        return out

    def prime(self, readings):
        """Looks up the word groups of readings not seen before (one batch request per 40)."""
        need = [r for r in dict.fromkeys(kata_to_hira(r) for r in readings) if r and "r:" + r not in self.cache]
        if not need or not self.up:
            return
        for i in range(0, len(need), 40):
            batch = need[i:i + 40]
            try:
                res = post(YOMITAN + "/termEntries", {"term": batch}, 30)
            except Exception as e:
                print("termEntries (readings) failed:", e)
                self.up = False
                return
            for r in res:
                rd = batch[r["index"]]
                self.cache["r:" + rd] = self._build_groups(rd, r.get("dictionaryEntries", []))
                self.dirty += 1
        self.save()

    def _group_for(self, reading, term, seq=0):
        reading = kata_to_hira(reading or "")
        groups = (self.cache.get("r:" + reading) or []) if reading else []
        if seq:
            for g in groups:
                if g["seq"] == seq:
                    return g
        for g in groups:
            if term in g["terms"]:
                return g
        # a kana-only spelling (a dictionary without JMdict ids) of the only word read this way
        if len(groups) == 1 and KANA_ONLY.fullmatch(term) and kata_to_hira(term) == reading:
            return groups[0]
        return None

    def canon_term(self, term, reading=""):
        g = self._group_for(reading, term)
        return g["canon"] if g else term

    def variants(self, term, reading=""):
        """every spelling of the word `term` is a spelling of (the kana one only for a usually-kana word)"""
        g = self._group_for(reading, term)
        return list(dict.fromkeys([term] + (g["terms"] if g else [])))

    def finish(self, s, seq=0):
        """a summary in its canonical spelling, with the frequency of the best spelling of the word"""
        g = self._group_for(s["reading"], s["term"], seq)
        if g:
            s["written"] = s["term"]
            s["term"] = g["canon"]
            if not re.search(r"[\u30a0-\u30ff]", g["canon"]):      # スゴイ is read すごい; a katakana word keeps its reading
                s["reading"] = kata_to_hira(s["reading"])
            v = [x for x in (s["freq"], g["freq"]) if x]
            s["freq"] = min(v) if v else 0
            s["rank"] = g["rank"] or s["rank"]      # the same for every spelling of the word
        return s

    @staticmethod
    def _matches(surface, entries):
        for e in entries:
            if e.get("headwords") and any(s.get("isPrimary") and s.get("originalText") == surface
                                           for s in e["headwords"][0].get("sources", [])):
                yield e

    def _pick(self, surface, entries, hint=None):
        """The entry for a surface. Yomitan lists exact nouns first (しない -> 市内, 竹刀 before する), so
        what unidic says about the word in context (dictionary form, reading, inflected or not) re-ranks them;
        a manual choice in hint["pick"] = (term, reading) beats that."""
        hint = hint or {}
        best, top = None, -1
        cands = list(self._matches(surface, entries))
        # keep the entries that spell the word the way the subtitle does: a kana surface wants a kana
        # headword (した -> する, not 下), a kanji one the same written stem (感じてる -> 感じる, not unidic's
        # older 感ずる). Surfaces with no such entry (はし) keep them all for the scoring.
        KANA = re.compile(r"[\u3040-\u309f\u30a0-\u30ffー]+")
        if KANA.fullmatch(surface):
            # (and read the way unidic reads the word, or a short-causative う would beat 箸 for はし)
            faithful = [e for e in cands if KANA.fullmatch(e["headwords"][0]["term"])
                        and (not hint.get("lform") or e["headwords"][0]["reading"] == hint["lform"])]
        else:
            faithful = [e for e in cands if re.search(r"[\u3400-\u9fff]", e["headwords"][0]["term"])
                        and surface.startswith(e["headwords"][0]["term"][:-1] or e["headwords"][0]["term"])]
        if faithful and not hint.get("pick"):
            cands = faithful
        for e in cands:
            h = e["headwords"][0]
            if hint.get("pick"):
                if (h["term"], h["reading"]) == tuple(hint["pick"]) or self._is_pick(e, hint["pick"]):
                    return e
                continue
            score = 0
            if hint.get("base") and h["term"] in (hint["base"], hint.get("lemma")):
                score += 4
            if hint.get("lform") and h["reading"] == hint["lform"]:
                score += 2
            if "infl" in hint and bool(e.get("inflectionRuleChainCandidates")) == hint["infl"]:
                score += 2
            if score > top:
                best, top = e, score
        return best

    def _is_pick(self, e, pick):
        h = e["headwords"][0]
        g = self._group_for(h["reading"], h["term"], self._seq(e))
        return g is not None and (g["canon"], kata_to_hira(h["reading"])) == tuple(pick)

    @staticmethod
    def _key(surface, hint):
        if not hint:
            return surface
        pick = hint.get("pick")
        return "\t".join([surface, hint.get("base", ""), "p:%s|%s" % tuple(pick) if pick else "v" if hint.get("infl") else "n"])

    def lookup_many(self, items):
        """items: surfaces, or (surface, hint) pairs where the hint is the unidic view of the word in context
        ({base, lemma, lform, infl, pick}). -> [summary or None] in the same order. Cached by surface + hint;
        misses go to /termEntries in batches."""
        items = [(x, None) if isinstance(x, str) else x for x in items]
        keys = [self._key(s, h) for s, h in items]
        need = {}
        for (s, h), k in zip(items, keys):
            if k not in self.cache:
                need.setdefault(s, {})[k] = h
        names = list(need)
        if names and self.alive():
            for i in range(0, len(names), 40):
                batch = names[i:i + 40]
                try:
                    res = post(YOMITAN + "/termEntries", {"term": batch}, 30)
                except Exception as e:
                    print("termEntries failed:", e)
                    self.up = False
                    break
                pend = []
                for r in res:
                    s = batch[r["index"]]
                    for k, h in need[s].items():
                        e = self._pick(s, r.get("dictionaryEntries", []), h)
                        e = self._follow(e) if e else e
                        if e:
                            pend.append((k, self._summary(e), self._seq(e)))
                        else:
                            self.cache[k] = None
                            self.dirty += 1
                self.prime([sm["reading"] for _k, sm, _q in pend])
                for k, sm, seq in pend:
                    self.cache[k] = self.finish(sm, seq)
                    self.dirty += 1
            self.save()
        return [self.cache.get(k) for k in keys]

    def alternates(self, surface):
        """the words Yomitan offers for a surface, in its order; spellings of one word are one row, in the default spelling"""
        res = post(YOMITAN + "/termEntries", {"term": surface}, 15)
        ents = list(self._matches(surface, res.get("dictionaryEntries", [])))
        self.prime([e["headwords"][0]["reading"] for e in ents])
        out, seen = [], set()
        for e in ents:
            h = e["headwords"][0]
            g = self._group_for(h["reading"], h["term"], self._seq(e))
            term = g["canon"] if g else h["term"]
            if (term, kata_to_hira(h["reading"])) in seen:
                continue
            seen.add((term, kata_to_hira(h["reading"])))
            chain = [r["name"] for c in e.get("inflectionRuleChainCandidates", [])[:1] for r in c.get("inflectionRules", [])]
            out.append({"term": term, "reading": kata_to_hira(h["reading"]) if g else h["reading"], "chain": chain})
        return out

    def entry(self, surface, term, reading, found=None):
        """the dictionary entry for a word in its default spelling: an entry written exactly so, else one of its other
        spellings (JMdict's, preferably, so the glossary is there), else the first Yomitan lists; `found` (a list)
        receives every entry Yomitan gave for the surface"""
        ents = post(YOMITAN + "/termEntries", {"term": surface}, 15).get("dictionaryEntries", [])
        if found is not None:
            found.extend(ents)
        if not any(e["headwords"][0]["term"] == term for e in ents):
            ents = ents + post(YOMITAN + "/termEntries", {"term": term}, 15).get("dictionaryEntries", [])
        self.prime([e["headwords"][0]["reading"] for e in ents])
        best, top = None, 0
        for e in ents:
            h = e["headwords"][0]
            if reading and kata_to_hira(h["reading"]) != kata_to_hira(reading):
                continue
            jm = bool(self._seq(e))
            g = self._group_for(h["reading"], h["term"], self._seq(e))
            score = 3 if h["term"] == term and jm else 2 if g and g["canon"] == term and jm else 1 if h["term"] == term else 0
            if score > top:
                best, top = e, score
        if best:
            return best
        return self._follow(ents[0]) if ents else None

    def kanji(self, ch):
        """one summary for a character, merged from the kanji dictionaries (KANJIDIC, JPDB Kanji); kanji data
        never changes, so it is kept for the session"""
        if ch in self.kanji_cache:
            return self.kanji_cache[ch]
        res = post(YOMITAN + "/kanjiEntries", {"character": ch}, 15)
        out = None
        for e in res if isinstance(res, list) else []:
            name = e.get("dictionary", "")
            misc = {x["name"]: x["value"] for x in e.get("stats", {}).get("misc", [])}
            if name.startswith("KANJIDIC"):
                out = out or {"char": ch}
                out.update(meanings=e.get("definitions", []), on=e.get("onyomi", []), kun=e.get("kunyomi", []),
                           strokes=misc.get("strokes", ""), grade=misc.get("grade", ""), jlpt=misc.get("jlpt", ""),
                           freq=misc.get("freq", ""), jouyou=any(t.get("name") == "jouyou" for t in e.get("tags", [])))
            elif name.startswith("JPDB Kanji"):
                out = out or {"char": ch}
                defs = e.get("definitions", [])
                cut = defs.index("漢字分解:") if "漢字分解:" in defs else len(defs)
                out.update(words=[w for w in defs[:cut] if w][:12],
                           parts=(defs[cut + 1].split() if cut + 1 < len(defs) else []),
                           share=e.get("kunyomi", []), kentei=misc.get("漢字検定", ""))
        if out:
            out.setdefault("meanings", [])
            out.setdefault("on", [])
            out.setdefault("kun", [])
            out.setdefault("words", [])
            out.setdefault("parts", [])
            out.setdefault("share", [])
        self.kanji_cache[ch] = out
        return out

    def _follow(self, entry):
        """JMdict lists a spelling variant (降りはじめる) as a stub that only says ⟶降り始める: use the entry it points to."""
        target = _redirect(entry)
        if not target:
            return entry
        try:
            ents = post(YOMITAN + "/termEntries", {"term": target}, 15).get("dictionaryEntries", [])
        except Exception:
            return entry
        tail = re.sub(r"[^\u3040-\u309f]", "", entry["headwords"][0]["term"])
        best = [e for e in ents if e["headwords"][0]["term"] == target]
        best.sort(key=lambda e: tail not in e["headwords"][0]["reading"])
        return best[0] if best else entry


# ------------------------------------------------------------------ glossary -> html

GLOSS_SEP = "\u2063|\u2063"     # between the senses of one definition; the card dims it, see WordPopup.tidy


def _inline_glossary(html):
    """Anki's rendered glossary lists (data-sc-content="glossary") as one line: a | b | c, the pipes dimmed"""
    def one(m):
        items = re.findall(r"<li[^>]*>(.*?)</li>", m.group(1), re.S)
        if not items:
            return m.group(0)
        pipe = '<span style="opacity:0.4"> | </span>'
        return '<span data-sc-content="glossary">%s</span>' % pipe.join(items)
    return re.sub(r'<ul[^>]*data-sc-content="glossary"[^>]*>(.*?)</ul>', one, html, flags=re.S)


def sc_html(n):
    if n is None:
        return ""
    if isinstance(n, str):
        return n.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
    if isinstance(n, list):
        return "".join(sc_html(x) for x in n)
    if isinstance(n, dict):
        t = n.get("type")
        if t == "structured-content":
            return sc_html(n.get("content"))
        if t == "image":
            return ""
        tag = n.get("tag")
        if tag in ("ul", "ol") and (n.get("data") or {}).get("content") == "glossary":
            items = n.get("content")
            items = items if isinstance(items, list) else [items]
            return GLOSS_SEP.join(sc_html(i.get("content") if isinstance(i, dict) else i) for i in items) + "<br>"
        inner = sc_html(n.get("content"))
        if tag == "rt":
            return '<span style="font-size:small">(%s)</span>' % inner
        if tag == "rp":
            return ""
        if tag in ("ul", "ol", "li", "b", "i", "br", "strong", "em", "sup", "sub"):
            return "<%s>%s</%s>" % (tag, inner, tag) if tag != "br" else "<br>"
        if tag == "ruby":
            return inner
        if tag in ("div", "p", "tr", "table", "details", "summary"):
            return inner + "<br>"
        if tag in ("td", "th"):
            return inner + " "
        return inner
    return ""


def _sc_text(n, links):
    """plain text of structured content, hrefs collected into links"""
    if isinstance(n, str):
        return n
    if isinstance(n, list):
        return "".join(_sc_text(x, links) for x in n)
    if isinstance(n, dict):
        if n.get("tag") == "a" and n.get("href"):
            links.append(n["href"])
        return _sc_text(n.get("content"), links)
    return ""


def _redirect(entry):
    """the term an entry only points to (every definition is just ⟶ and one link), else None"""
    target = None
    defs = entry.get("definitions", [])
    for d in defs:
        for g in d.get("entries", []):
            links = []
            text = _sc_text(g, links).strip()
            if not text.startswith("⟶") or len(links) != 1:
                return None
            q = urllib.parse.parse_qs(urllib.parse.urlparse(links[0]).query).get("query")
            if not q or (target and q[0] != target):
                return None
            target = q[0]
    return target


def glossary(entry):
    out = []
    for d in entry.get("definitions", []):
        parts = []
        for g in d.get("entries", []):
            if isinstance(g, dict) and g.get("type") == "image":
                continue
            parts.append(sc_html(g if not isinstance(g, dict) or g.get("type") else g))
        html = "<br>".join(p for p in parts if p.strip())
        tags = [t["name"] for t in d.get("tags", []) if t.get("category") in ("partOfSpeech", "misc", "field", "dialect")]
        if html:
            out.append({"dict": d.get("dictionary", ""), "tags": tags, "html": html})
    return out


# ------------------------------------------------------------------ anki sync

def anki(action, **params):
    r = post(ANKI, {"action": action, "version": 6, "params": params}, 20)
    if r.get("error"):
        raise RuntimeError(r["error"])
    return r["result"]


def plain(s):
    return re.sub(r"<[^>]+>|\[sound:[^\]]*\]", "", s or "").strip()


# (query, word field, reading field, kind). "core" decks are a suspended starter list the user
# already studied: every word counts as known. "mined" cards are graded by their interval.
ANKI_SOURCES = [
    (ANKI_QUERY, "Expression", "ExpressionReading", "mined"),
    (os.environ.get("QS_LEXICON_CORE", 'deck:"Kaishi 1.5k"'), "Word", "Word Reading", "core"),
]


def _grade(c, kind):
    if kind == "core":
        return "known"
    if c.get("queue") == -1:                     # suspended mined card: no information
        return None
    return "known" if c.get("type") == 2 and c.get("interval", 0) >= MATURE_DAYS else "learning"


def _card(c, due):
    return {"ivl": c.get("interval", 0), "lapses": c.get("lapses", 0), "due": c.get("cardId", 0) in due,
            "note": c.get("note", 0)}


def _due_ids(extra=""):
    ids = anki("findCards", query="(%s) is:due%s" % (ANKI_QUERY, extra))
    return set(ids or [])


def recheck_anki(store, term, reading="", rank=0):
    """Re-reads the cards of one word, so a card deleted (or suspended, or matured) in Anki is noticed when the
    word is looked at instead of at the next full sync."""
    spellings = yom.variants(term, reading)          # a card may spell the word any of its ways
    best, card = None, None
    due = _due_ids()
    for spelling in spellings:
        esc = spelling.replace("\\", "\\\\").replace('"', '\\"').replace("*", "\\*").replace("_", "\\_")
        for query, wf, rf, kind in ANKI_SOURCES:
            ids = anki("findCards", query='(%s) "%s:*%s*"' % (query, wf, esc))
            for c in anki("cardsInfo", cards=ids) if ids else []:
                if plain(c.get("fields", {}).get(wf, {}).get("value")) != spelling:
                    continue
                st = _grade(c, kind)
                if st and (best is None or RANK[st] > RANK[best]):
                    best, card = st, _card(c, due)
    before = store.anki.get(term)
    if best != before or (card and card != store.card.get(term)):
        store.set_anki(term, reading, best, card)
    return {"status": store.status(term, reading, rank), "changed": best != before, "noteId": (card or {}).get("note", 0)}


def sync_anki(store):
    best = {}
    due = _due_ids()
    for query, wf, rf, kind in ANKI_SOURCES:
        ids = anki("findCards", query=query)
        for i in range(0, len(ids), 500):
            for c in anki("cardsInfo", cards=ids[i:i + 500]):
                f = c.get("fields", {})
                term = plain(f.get(wf, {}).get("value"))
                if not term or len(term) > 20:       # Kaishi's first note is a welcome text
                    continue
                reading = plain(f.get(rf, {}).get("value"))
                st = _grade(c, kind)
                if not st:                           # suspended mined card: no information
                    continue
                k = _card(c, due) if kind != "core" else {"ivl": 0, "lapses": 0, "due": False, "note": 0}
                old = best.get(term)
                if old is None or RANK[st] > RANK[old[2]] or (st == old[2] == "learning" and k["ivl"] < old[3]):
                    best[term] = (term, reading, st, k["ivl"], k["lapses"], int(k["due"]), k["note"])
                elif st == old[2]:                   # several cards of one word: lapses add up, due if any is
                    best[term] = old[:4] + (max(old[4], k["lapses"]), int(old[5] or k["due"]), old[6])
    if yom.alive():
        yom.prime([v[1] for v in best.values()])
    store.replace_anki(list(best.values()))
    return {"known": sum(1 for v in best.values() if v[2] == "known"),
            "learning": sum(1 for v in best.values() if v[2] == "learning")}


# ------------------------------------------------------------------ core

store = Store()
yom = Yomitan()
store.canon = yom.canon_term       # rows of one word (見つける / 見付ける / みつける) merge once Yomitan has grouped them
store.reindex()


# ソロ, コンクール: loan words are not tracked (plain, outside the stats) unless a card or a mark of yours says otherwise.
# QS_TRACK_KATAKANA=1 brings them back.
KATAKANA_WORD = re.compile(r"[\u30a1-\u30faー・]+")
TRACK_KATAKANA = os.environ.get("QS_TRACK_KATAKANA", "") == "1"


def _status(term, reading, rank, matched):
    st = store.status(term, reading, rank)
    if st == "unknown" and (not matched or (not TRACK_KATAKANA and KATAKANA_WORD.fullmatch(term) and term not in store.manual)):
        return "none"
    return st


def hint_of(w):
    """what unidic knows about a word in context, for Yomitan._pick; a manual pick overrides it"""
    base = w.get("base") or w["lemma"]
    h = {"base": base, "lemma": w["lemma"], "lform": w.get("lform", ""),
         "infl": w["pos"] in ("動詞", "形容詞", "助動詞") and w["s"] != base}
    pick = store.picks.get((w["s"], base))
    if pick:
        h["pick"] = list(pick)
    return h


def flag_card(t):
    """Marks a word token being learned with what its card says: due today, leech, interval, lapses."""
    for k in ("due", "leech", "ivl", "lapses"):
        t.pop(k, None)
    if t.get("status") != "learning":
        return
    c = store.card_of(t["term"], t.get("reading", ""))
    if c:
        t.update(due=c["due"], leech=c["lapses"] >= LEECH_LAPSES, ivl=c["ivl"], lapses=c["lapses"])


def _retry_form(w):
    alt = w["lemma"] if w["lemma"] != w["s"] else kata_to_hira(w["s"]).rstrip("っー")
    return alt if alt and alt != w["s"] else None


def _strays(cand, found):
    """kana words Yomitan matched to an unrelated kanji word read the same: one morpheme the tokenizer reads as another
    word (ゆる -> 揺る while the tokenizer says ゆるい, なると -> 鳴門 for なる). -> {id: lemma} to look up instead."""
    out = {}
    for w in cand:
        info = found.get(id(w))
        lform = w.get("lform", "")
        if (info and lform and len(w["morph"]) == 1 and w["lemma"] != w["s"] and not KANJI.search(w["s"])
                and KANJI.search(info["term"]) and not info.get("chain") and info["term"] not in (w["lemma"], w.get("base"))
                and kata_to_hira(info["reading"]) != lform):
            out[id(w)] = w["lemma"]
    return out


def _resolve(cand):
    """{id: summary or None} for the words, with the lemma standing in for a stray match when it reads as the tokenizer says"""
    found = {id(w): r for w, r in zip(cand, yom.lookup_many([(w["s"], hint_of(w)) for w in cand]))}
    stray = _strays(cand, found)
    if stray:
        ws = [w for w in cand if id(w) in stray]
        for w, r in zip(ws, yom.lookup_many([(stray[id(w)], hint_of(w)) for w in ws])):
            if r and kata_to_hira(r["reading"]) == w["lform"]:
                found[id(w)] = r
    # words Yomitan could not match as a whole: retry with the dictionary form (or, when that is the surface itself,
    # the hiragana without a trailing っ/ー: コラッ -> こら)
    retry = {id(w): _retry_form(w) for w in cand if not found[id(w)]}
    miss = [w for w in cand if retry.get(id(w))]
    if miss:
        found.update({id(w): r for w, r in zip(miss, yom.lookup_many([retry[id(w)] for w in miss]))})
    return found


# Dictionary merge: the tokenizer cuts words its own dictionary lacks (ゆるふわ -> ゆる + ふわ). A run of 2-4 neighbouring
# content words whose joined text is itself a dictionary word is merged when that is the cheaper path, scored the way
# yomitan-core's lattice segmenter does: ln(rank) + 6 per word, +1.5 for a deinflected match, 20 per unmatched character.
MERGE_MAX = 4
MERGE_CHARS = 10
NO_RANK = 200000       # a match with no frequency rank counts as this rare


def _cost(info, s):
    if not info:
        return 20.0 * len(s)
    return math.log(info.get("freq") or info.get("rank") or NO_RANK) + 6 + (1.5 if info.get("chain") else 0)


LATIN = re.compile(r"[A-Za-zＡ-Ｚａ-ｚ]")
DIGITS = str.maketrans("０１２３４５６７８９〇一二三四五六七八九", "01234567890123456789")


def _merge_runs(ws, isname):
    """-> [(i, n)] runs worth joining in one line's words (n = 1 elsewhere). English is left alone (Yomitan reads
    romaji: Are you -> 荒れる), interjections (いや もう -> 嫌儲) and a run the next character drags on (かんぱ～い)."""
    ok = [w["k"] == "word" and not isname(w) and w["pos"] != "感動詞" and not LATIN.search(w["s"]) for w in ws]
    runs = []
    for i in range(len(ws)):
        for n in range(2, MERGE_MAX + 1):
            if i + n > len(ws) or not all(ok[i:i + n]):
                break
            if len("".join(w["s"] for w in ws[i:i + n])) > MERGE_CHARS:
                break
            if i + n < len(ws) and ws[i + n]["s"][:1] in "～〜ー":
                continue
            runs.append((i, n))
    return runs


def _plain(s):
    return kata_to_hira(s).translate(DIGITS)


def _faithful(info, s):
    """the joined text really is that word: spelled or read the same (numbers either way), or for a deinflected match,
    its dictionary form's stem starts the text (消したくない -> 消す). Yomitan's fuzzy kana folding (何カット -> 何かと) fails."""
    p = _plain(s)
    if not info.get("chain"):
        return p in (_plain(info["term"]), _plain(info["reading"]))
    stem = info["term"][:-1] or info["term"]
    return p.startswith(_plain(stem)) or p.startswith(_plain(info["reading"])[:-1] or "\0")


def _joined(run):
    w = dict(run[-1])
    s = "".join(x["s"] for x in run)
    w.update(s=s, lemma=s, base=s, lform="", kana="".join(x["kana"] for x in run),
             morph=[m for x in run for m in x["morph"]], name=False, merged=True)
    return w


def merge_dict_words(segs, isname):
    """segs with dictionary words the tokenizer split joined back (cheapest path over words and joined runs)"""
    runs = [(ws, _merge_runs(ws, isname)) for ws in segs]
    if not any(r for _ws, r in runs):
        return segs
    joined = {(li, i, n): _joined(ws[i:i + n]) for li, (ws, rs) in enumerate(runs) for i, n in rs}
    singles = [w for ws, rs in runs if rs for w in ws if w["k"] == "word" and not isname(w)]
    found = _resolve(singles)
    jw = list(joined.values())
    found.update({id(w): r for w, r in zip(jw, yom.lookup_many([(w["s"], hint_of(w)) for w in jw]))})
    out = []
    for li, (ws, rs) in enumerate(runs):
        if not rs:
            out.append(ws)
            continue
        # best[j] = (cost, previous cut) over the first j words; non-content words cost nothing and never merge
        best = [(0.0, None)] + [(float("inf"), None)] * len(ws)
        for i in range(len(ws)):
            c0 = best[i][0]
            w = ws[i]
            step = _cost(found.get(id(w)), w["s"]) if w["k"] == "word" and not isname(w) else 0.0
            if c0 + step < best[i + 1][0]:
                best[i + 1] = (c0 + step, (i, 1))
            for n in range(2, MERGE_MAX + 1):
                j = joined.get((li, i, n))
                if j is None:
                    continue
                info = found.get(id(j))
                if info and _faithful(info, j["s"]) and c0 + _cost(info, j["s"]) < best[i + n][0]:
                    best[i + n] = (c0 + _cost(info, j["s"]), (i, n))
        cuts, j = [], len(ws)
        while j > 0:
            i, n = best[j][1]
            cuts.append((i, n))
            j = i
        out.append([ws[i] if n == 1 else joined[(li, i, n)] for i, n in reversed(cuts)])
    return out


def annotate(texts):
    """texts: [str] -> [[token]] with lookups resolved in one batch."""
    isname = lambda w: bool(store.names.get(w["s"], w.get("name"))) or is_sound(w)
    segs = merge_dict_words([apply_cuts(segment_text(t), store.cuts) for t in texts], isname)
    cand = [w for ws in segs for w in ws if w["k"] == "word" and not isname(w)]
    found = _resolve(cand)
    out = []
    for ws in segs:
        toks = []
        for w in ws:
            tok = {"s": w["s"], "k": w["k"]}
            if is_sound(w) and not store.names.get(w["s"]):
                reading = kata_to_hira(w["kana"])
                tok.update(term=w["s"], reading=reading, freq=0, rank=0, status="none", known=False, auto=False,
                           sound=True, key=w["s"] + "|" + reading)
            elif w["k"] == "word" and (store.names.get(w["s"], w.get("name"))):
                reading = kata_to_hira(w["kana"])
                tok.update(term=w["s"], reading=reading, freq=0, rank=0, status="name", known=False, auto=False,
                           name=True, key=w["s"] + "|" + reading)
                if KANJI.search(w["s"]):
                    tok["ruby"] = ruby(w["morph"])
            elif w["k"] == "word":
                info = found.get(id(w))
                term = info["term"] if info else w["lemma"]
                reading = info["reading"] if info else kata_to_hira(w["kana"])
                rank = info["rank"] if info else 0
                tok.update(term=term, reading=reading, freq=info["freq"] if info else 0, rank=rank,
                           status=_status(term, reading, rank, bool(info)), known=bool(info),
                           auto=store.is_auto(term, reading, rank))
                tok["key"] = term + "|" + reading
                tok["base"] = w.get("base") or w["lemma"]
                if (w["s"], tok["base"]) in store.picks:
                    tok["picked"] = True
                flag_card(tok)
                if KANJI.search(w["s"]):
                    tok["ruby"] = ruby(w["morph"])
            toks.append(tok)
        out.append(toks)
    return out


def parse_ass(raw):
    """(start, end, text) of the dialogue in an .ass/.ssa file; karaoke, drawings and OP/ED/song styles skipped."""
    def secs(t):
        m = re.match(r"\s*(\d+):(\d+):(\d+)[.,](\d+)", t)
        return int(m[1]) * 3600 + int(m[2]) * 60 + int(m[3]) + int(m[4].ljust(3, "0")[:3]) / 1000 if m else None
    lines, cols, in_events = [], None, False
    for raw_line in raw.split("\n"):
        line = raw_line.strip()
        if line.startswith("["):
            in_events = line.lower() == "[events]"
        elif not in_events:
            continue
        elif line.lower().startswith("format:"):
            cols = [c.strip().lower() for c in line[7:].split(",")]
        elif line.lower().startswith("dialogue:") and cols and "text" in cols:
            parts = line[9:].lstrip().split(",", len(cols) - 1)
            if len(parts) < len(cols):
                continue
            row = dict(zip(cols, parts))
            body = row["text"]
            if re.search(r"\\p[1-9]|\\k[fo]?\d", body) or re.search(r"(?<![a-z])(op|ed|song|kara|karaoke|insert)(?![a-z])", row.get("style", ""), re.I):
                continue
            body = re.sub(r"\{[^}]*\}", "", body).replace("\\h", " ")
            body = " ".join(x.strip() for x in re.split(r"\\[Nn]", body) if x.strip())
            a, b = secs(row.get("start", "")), secs(row.get("end", ""))
            if body and a is not None and b is not None:
                lines.append((a, b, body))
    return sorted(lines)


def parse_srt(path):
    raw = open(path, encoding="utf-8-sig", errors="replace").read().replace("\r", "")
    if path.lower().endswith((".ass", ".ssa")):
        return parse_ass(raw)
    lines = []
    for block in re.split(r"\n\s*\n", raw):
        m = re.search(r"(\d+):(\d+):(\d+)[,.](\d+)\s*-->\s*(\d+):(\d+):(\d+)[,.](\d+)", block)
        if not m:
            continue
        g = [int(x) for x in m.groups()]
        text = block[m.end():].strip()
        text = re.sub(r"<[^>]+>|\{[^}]*\}", "", text).replace("\n", " ").strip()
        if text:
            lines.append((g[0] * 3600 + g[1] * 60 + g[2] + g[3] / 1000, g[4] * 3600 + g[5] * 60 + g[6] + g[7] / 1000, text))
    return lines


_lines_cache = {}  # path -> (mtime, lines): fast cue-only parse for span/mine/capture (no full-file tokenization)
_parsed = {}       # path -> (mtime, lines, toks): annotating a whole file is slow, statuses are re-read on every call


def _load_lines(path):
    mt = os.path.getmtime(path)
    hit = _lines_cache.get(path)
    if not hit or hit[0] != mt:
        hit = (mt, parse_srt(path))
        _lines_cache[path] = hit
    return hit[1]


def _load(path):
    mt = os.path.getmtime(path)
    hit = _parsed.get(path)
    if not hit or hit[0] != mt:
        lines = _load_lines(path)
        hit = (mt, lines, annotate([l[2] for l in lines]))
        _parsed[path] = hit
    return hit[1], hit[2]


def _stats(lines, toks):
    n_known = n_unknown = n_tokens = plus_one = n_learn = 0
    new = set()
    for ts in toks:
        unk_here = set()
        for t in ts:
            if t["k"] != "word":
                continue
            if t.get("name") or t.get("sound"):
                continue
            t["status"] = _status(t["term"], t["reading"], t.get("rank", 0), t.get("known", False))
            if t["status"] == "none":
                continue
            n_tokens += 1
            t["auto"] = store.is_auto(t["term"], t["reading"], t.get("rank", 0))
            flag_card(t)
            if t["status"] == "learning":
                n_learn += 1
            if t["status"] in ("known", "ignored"):
                n_known += 1
            elif t["status"] == "unknown":
                n_unknown += 1
                unk_here.add(t["key"])
        new |= unk_here
        if len(unk_here) == 1:
            plus_one += 1
    return {"lines": len(lines), "tokens": n_tokens, "known": n_known, "unknown": n_unknown,
            "pct": round(100.0 * n_known / n_tokens, 1) if n_tokens else 0.0,
            "learning": n_learn, "learnPct": round(100.0 * n_learn / n_tokens, 1) if n_tokens else 0.0,
            "newWords": len(new), "plusOne": plus_one}


def parse_file(path):
    lines, toks = _load(path)
    return _stats(lines, toks)


def transcript(path):
    """Every line of the file with its words (statuses fresh), and the file's stats."""
    lines, toks = _load(path)
    stats = _stats(lines, toks)
    out = []
    for (a, b, text), ts in zip(lines, toks):
        unk = {t["key"] for t in ts if t["k"] == "word" and t["status"] == "unknown"}
        lrn = {t["key"] for t in ts if t["k"] == "word" and t["status"] == "learning"}
        flag = any(t.get("due") or t.get("leech") for t in ts if t["k"] == "word")
        out.append({"start": a, "end": b, "text": text, "toks": ts, "unk": len(unk), "lrn": len(lrn), "flag": flag})
    return {"lines": out, "stats": stats}


def learning_list(path=""):
    """Every word being learned (a card with interval under 21 days, or marked learning by hand), with its card facts
    and how often it comes up in the subtitle file."""
    here = {}
    if path:
        lines, toks = _load(path)
        _stats(lines, toks)
        for ts in toks:
            seen = set()
            for t in ts:
                if t["k"] == "word" and t["term"] not in seen:
                    seen.add(t["term"])
                    here[t["term"]] = here.get(t["term"], 0) + 1
    out = []
    # a manual mark wins over the card, so a word the user marked known/unknown/ignored is no longer being learned
    terms = {t for t, s in store.anki.items() if s == "learning" and store.manual.get(t, "learning") == "learning"} | {t for t, s in store.manual.items() if s == "learning"}
    for term in terms:
        manual = store.manual.get(term) == "learning"
        c = {} if manual else store.card.get(term, {})
        out.append({"term": term, "reading": store.reading_of(term), "ivl": c.get("ivl", 0), "lapses": c.get("lapses", 0),
                    "due": bool(c.get("due")), "leech": c.get("lapses", 0) >= LEECH_LAPSES, "note": c.get("note", 0),
                    "source": "manual" if manual else "anki", "here": here.get(term, 0)})
    marks = []
    with store.lock:
        rows = store.db.execute("select term, reading, status, updated from manual where status != 'learning' order by updated desc").fetchall()
    for term, reading, status, updated in rows:
        c = store.card.get(term, {})
        marks.append({"term": term, "reading": reading or "", "status": status, "updated": updated or 0, "ivl": c.get("ivl", 0),
                      "lapses": c.get("lapses", 0), "due": bool(c.get("due")), "leech": c.get("lapses", 0) >= LEECH_LAPSES,
                      "note": c.get("note", 0), "anki": store.anki.get(term, ""), "here": here.get(term, 0)})
    return out, marks


# ------------------------------------------------------------------ mining

MINE_FORMAT = os.environ.get("QS_MINE_FORMAT", "")
MINE_TAGS = [t for t in os.environ.get("QS_MINE_TAGS", "mining").split(",") if t]
MEDIA_TMP = os.path.join(STATE, "media")
SUBS2SRS_CONF = os.path.expanduser("~/.config/mpv/script-opts/subs2srs.conf")


def anki(action, **params):
    r = post(ANKI, {"action": action, "version": 6, "params": params}, 15)
    if r.get("error"):
        raise RuntimeError(r["error"])
    return r.get("result")


def mpvacious_opt(name, default):
    """mpvacious's own setting, so the wait looks at the field its script fills"""
    try:
        for line in open(SUBS2SRS_CONF, encoding="utf-8"):
            k, _, v = line.partition("=")
            if k.strip() == name and v.strip():
                return v.strip()
    except OSError:
        pass
    return default


def _plain_pitch(html):
    return ",".join(re.findall(r"\d+", re.sub(r"<[^>]+>", " ", html)))


SPAN_LIMIT = 4       # lines either side of the target the card can be stretched to


def _prepare(req):
    """The note fields for a word: the format's templates filled from /ankiFields, with the cloze sentence taken from
    the lines the span covers (req["span"], else sentence_span's pick). -> dict, or {"error"}."""
    term, reading, surface = req["term"], req.get("reading", ""), req.get("surface") or req["term"]
    if not yom.alive():
        return {"error": "yomitan-offline"}
    try:
        fmts = post(YOMITAN + "/ankiCardFormats", {}, 5)
    except Exception:
        return {"error": "yomitan-offline"}
    fmt = next((f for f in fmts if f["name"] == MINE_FORMAT), fmts[0] if fmts else None)
    if not fmt:
        return {"error": "no-format"}
    templates = {k: v["value"] for k, v in fmt["fields"].items()}
    markers = sorted({m for v in templates.values() for m in re.findall(r"\{([^{}]+)\}", v)})
    body = {"type": "term", "markers": markers, "maxEntries": 1, "includeMedia": True}
    res = post(YOMITAN + "/ankiFields", dict(body, text=surface), 30)
    if not res.get("fields") or res["fields"][0].get("expression") != term:
        res = post(YOMITAN + "/ankiFields", dict(body, text=term), 30)
    if not res.get("fields"):
        return {"error": "no-entry"}
    vals = dict(res["fields"][0])
    nospace = lambda t: re.sub(r"\s+", "", t)
    prefix, suffix = nospace(req.get("prefix", "")), nospace(req.get("suffix", ""))
    span, line = [0, 0], -1
    if req.get("path") and req.get("start") is not None and req["start"] >= 0:
        try:
            lines = _load_lines(req["path"])
            line = _line_at(lines, req["start"])
            if line >= 0:
                a, b = sentence_span(lines, line)
                if req.get("span"):
                    a = min(line, max(line - SPAN_LIMIT, req["span"][0]))
                    b = max(line, min(line + SPAN_LIMIT, len(lines) - 1, req["span"][1]))
                span = [a, b]
                # the caller sent one row of the cue (the live line is drawn row by row): add the rest of the cue
                cue = nospace(lines[line][2])
                row = prefix + nospace(req.get("body", surface)) + suffix
                at = cue.find(row)
                before, after = (cue[:at], cue[at + len(row):]) if at >= 0 else ("", "")
                prefix = "".join(nospace(l[2]) for l in lines[a:line]) + before + prefix
                suffix = suffix + after + "".join(nospace(l[2]) for l in lines[line + 1:b + 1])
                if not req.get("span"):
                    prefix, suffix = _own_speaker(prefix, suffix)
        except OSError:
            pass
    prefix = _strip_label(prefix)
    vals["cloze-prefix"] = prefix
    vals["cloze-body"] = req.get("body", surface)
    vals["cloze-suffix"] = suffix
    vals["popup-selection-text"] = ""
    vals["document-title"] = ""
    if "pitch-accent-positions" in vals:
        vals["pitch-accent-positions"] = _plain_pitch(vals["pitch-accent-positions"])
    for k in vals:
        if "glossary" in k and isinstance(vals[k], str):
            vals[k] = _inline_glossary(vals[k])
    fields = {k: re.sub(r"\{([^{}]+)\}", lambda m: str(vals.get(m.group(1), "")), v) for k, v in templates.items()}
    return {"fmt": fmt, "fields": fields, "templates": templates, "res": res, "vals": vals, "span": span, "line": line}


def _blank_derived(note_id, fields, out):
    """Fields an Anki add-on derives from the sentence (Kiku's furigana) would go stale when `fields` rewrites it:
    blank them in `out`, Anki then shows the plain sentence."""
    if "Sentence" not in fields:
        return
    have = (anki("notesInfo", notes=[note_id]) or [{}])[0].get("fields", {})
    for k in ("SentenceFurigana",):
        if k in have and k not in fields:
            out[k] = ""


def _refurigana(note_id):
    """Asks the qs_ajt_bridge Anki add-on (127.0.0.1:8766) to have AJT Japanese rebuild SentenceFurigana. AnkiConnect
    can't trigger AJT, and AJT's own note-added hook skips the note while an Anki window is active. Best effort."""
    try:
        urllib.request.urlopen(urllib.request.Request("http://127.0.0.1:8766", json.dumps({"noteId": note_id}).encode()), timeout=12).read()
    except (OSError, ValueError):
        pass


def mine(req):
    """Add the word the way Yomitan's own card format would (see _prepare). The caller then asks `capture` for the
    sentence's audio and picture."""
    term, reading = req["term"], req.get("reading", "")
    p = _prepare(req)
    if "error" in p:
        return p
    fmt, fields, vals, res, span, line = p["fmt"], p["fields"], p["vals"], p["res"], p["span"], p["line"]

    # media Yomitan attached: the audio marker holds the [sound:name] tags in the order of audioMedia
    names = re.findall(r"\[sound:([^\]]+)\]", str(vals.get("audio", "")))
    for name, m in zip(names, res.get("audioMedia", [])):
        anki("storeMediaFile", filename=name, data=m["content"])
    for m in res.get("dictionaryMedia", []):
        if m.get("ankiFilename") and m.get("content"):
            anki("storeMediaFile", filename=m["ankiFilename"], data=m["content"])

    if req.get("replace"):
        # overwrite the card already in Anki: same note (id, tags, review history), every field rebuilt
        note_id = req["replace"]
        _blank_derived(note_id, fields, fields)
        anki("updateNoteFields", note={"id": note_id, "fields": fields})
        _refurigana(note_id)
        return {"noteId": note_id, "span": span, "line": line, "lines": span[1] - span[0] + 1 if line >= 0 else 1}

    first = next(iter(fields))
    tags = MINE_TAGS + [t for t in req.get("tags") or [] if t not in MINE_TAGS]
    note = {"deckName": fmt["deck"], "modelName": fmt["model"], "fields": fields, "tags": tags,
            "options": {"allowDuplicate": bool(req.get("force"))}}
    if not req.get("force"):
        ok = anki("canAddNotesWithErrorDetail", notes=[note])[0]
        if not ok.get("canAdd"):
            ids = anki("findNotes", query='"note:%s" "%s:%s"' % (fmt["model"], first, fields[first].replace('"', '\\"')))
            return {"dup": True, "noteId": ids[-1] if ids else 0}
    note_id = anki("addNote", note=note)
    if store.manual.get(term) == "unknown":
        store.mark(term, reading, "clear")
    _refurigana(note_id)
    recheck_anki(store, term, reading)               # the new card makes the word "learning" now, not at the next sync
    return {"noteId": note_id, "span": span, "line": line, "lines": span[1] - span[0] + 1 if line >= 0 else 1}


MINE_DECK_QUERY = os.environ.get("QS_MINE_QUERY", 'deck:"Japanese" note:Kiku')
SHELL_STATE = os.path.dirname(STATE)


def _budget():
    """The shell's daily mining goal (anki.json, halved on a busy day like DayMarks.goalOn) less the cards mined today.
    -> (goal, minedToday, budget); budget is None when AnkiConnect does not answer."""
    goal = 10
    try:
        goal = int(json.load(open(os.path.join(SHELL_STATE, "anki.json"))).get("goal", 10))
    except (OSError, ValueError, TypeError):
        pass
    day = time.strftime("%Y-%m-%d", time.localtime(time.time() - 4 * 3600))
    try:
        if json.load(open(os.path.join(SHELL_STATE, "daymarks.json"))).get("marks", {}).get(day) == "busy":
            goal = max(1, -(-goal // 2))
    except (OSError, ValueError, AttributeError):
        pass
    try:
        mined = len(anki("findNotes", query=MINE_DECK_QUERY + " added:1"))
    except Exception:
        return goal, 0, None
    return goal, mined, max(0, goal - mined)


def _occ_score(lines, a, b, text):
    """Lower is better: a whole sentence, of a readable length, without a speaker label or a song line."""
    whole = "".join(re.sub(r"\s+", "", lines[k][2]) for k in range(a, b + 1))
    score = 0
    if whole.rstrip()[-1:] not in END_MARKS and _unfinished(whole) != 0:
        score += 4
    if text[:1] in LABEL_START or "♪" in whole:
        score += 6
    if MID_LABEL.search(re.sub(r"\s+", "", text)[1:]) or text.lstrip()[:1] in "-－‐":
        score += 5
    n = len(whole)
    score += 0 if 6 <= n <= 35 else 2 if n < 6 else 1 + (n - 35) // 15
    if lines[b][1] - lines[a][0] > SPAN_MAX:
        score += 3
    return score


def candidates(req):
    """Batch i+1 mining: the words that are the only unknown in a line of the file, one entry per word with every line
    it is i+1 in (best sentence first), words with a card or rarer than focusRank left out; plus today's budget."""
    lines, toks = _load(req["path"])
    _stats(lines, toks)
    focus = int(req.get("focusRank") or 0)
    words = {}
    for i, ts in enumerate(toks):
        # a word inside （…） is a speaker label, a sound note or furigana, not the sentence
        depth, unk = 0, []
        for t in ts:
            if t["k"] != "word":
                depth = max(0, depth + sum(t["s"].count(c) for c in "（(") - sum(t["s"].count(c) for c in "）)"))
            elif depth == 0 and t.get("status") == "unknown":
                unk.append(t)
        if len({t["key"] for t in unk}) != 1:
            continue
        t = unk[0]
        rank = t.get("rank", 0)
        if focus > 0 and not 0 < rank <= focus:
            continue
        if store.card_of(t["term"], t.get("reading", "")):
            continue
        at = ts.index(t)
        a, b = sentence_span(lines, i)
        w = words.setdefault(t["key"], {"term": t["term"], "reading": t.get("reading", ""), "rank": rank, "occ": []})
        w["occ"].append({"line": i, "start": lines[i][0], "end": lines[i][1], "text": _strip_label(re.sub(r"\s+", "", lines[i][2])),
                         "prefix": "".join(x["s"] for x in ts[:at]), "body": t["s"], "suffix": "".join(x["s"] for x in ts[at + 1:]),
                         "auto": [a, b], "score": _occ_score(lines, a, b, lines[i][2])})
    # how often each word comes up at all, i+1 or not
    here = {}
    for ts in toks:
        for key in {t["key"] for t in ts if t["k"] == "word"}:
            here[key] = here.get(key, 0) + 1
    out = []
    for key, w in words.items():
        w["occ"].sort(key=lambda o: (o["score"], o["line"]))
        w["here"] = here.get(key, 0)
        out.append(w)
    out.sort(key=lambda w: (w["rank"] if w["rank"] > 0 else 10 ** 9, -w["here"], w["occ"][0]["line"]))
    goal, mined, budget = _budget()
    return {"words": out, "goal": goal, "minedToday": mined, "budget": budget}


def span_info(req):
    """The cue under the word and its neighbours, for the card's sentence preview: `auto` is what mining would take."""
    try:
        lines = _load_lines(req["path"])
    except (OSError, KeyError):
        return {"line": -1}
    line = _line_at(lines, req.get("start", -1)) if req.get("start", -1) >= 0 else -1
    if line < 0:
        return {"line": -1}
    a, b = sentence_span(lines, line)
    lo, hi = max(0, line - SPAN_LIMIT), min(len(lines) - 1, line + SPAN_LIMIT)
    return {"line": line, "auto": [a, b],
            "lines": [{"i": k, "text": _strip_label(re.sub(r"\s+", "", lines[k][2])), "start": lines[k][0], "end": lines[k][1]}
                      for k in range(lo, hi + 1)]}


def respan(req):
    """Rewrite the sentence of a note already mined, for another set of lines; the caller then re-runs `capture`."""
    p = _prepare(req)
    if "error" in p:
        return p
    want = {k: v for k, v in p["fields"].items() if re.search(r"\{(cloze-prefix|cloze-suffix|cloze-body|sentence)\}", p["templates"][k])}
    if want:
        _blank_derived(req["noteId"], want, want)
        anki("updateNoteFields", note={"id": req["noteId"], "fields": want})
        _refurigana(req["noteId"])
    a, b = p["span"]
    return {"noteId": req["noteId"], "span": p["span"], "line": p["line"], "lines": b - a + 1 if p["line"] >= 0 else 1}


# A subtitle cue is often half a sentence. These decide whether the neighbours belong to the target's sentence.
SPAN_GAP = 1.2       # seconds of silence that still counts as one utterance
SPAN_MAX = 12.0      # longest span taken
END_MARKS = "。！？!?」』"
OPEN_MARKS = "、…‥ー,"
WEAK_PARTICLES = {"けど", "けれど", "けれども", "が", "から", "し", "のに", "ので", "って", "と"}
FINAL_PARTICLES = {"か", "ね", "よ", "な", "わ", "ぞ", "ぜ", "さ", "の", "かな", "かしら", "よね"}
LABEL_START = ("（", "(")


def _unfinished(text):
    """How sure a line stops mid-sentence: 2 a comma, a trailing て/を/に, a stem form; 1 a trailing けど/が/から/…
    (often a speaker trailing off: those join only when the next line starts like a continuation); 0 it is finished."""
    t = text.rstrip()
    if not t:
        return 0
    if t[-1] in END_MARKS:
        return 0
    if t[-1] in "…‥" or t.endswith("..."):
        return 1
    if t[-1] in OPEN_MARKS:
        return 2
    last = None
    for tk in tagger()(t):
        if (tk.feature.pos1 or "") not in PUNCT_POS:
            last = tk
    if last is None:
        return 0
    f = last.feature
    pos1, pos2 = f.pos1 or "", f.pos2 or ""
    if pos1 == "助詞":
        if pos2 == "終助詞" or last.surface in FINAL_PARTICLES:
            return 0
        return 1 if last.surface in WEAK_PARTICLES else 2
    if pos1 in ("動詞", "形容詞", "助動詞", "形状詞"):
        form = getattr(f, "cForm", "") or ""
        return 2 if form.startswith(("連用", "未然", "仮定")) else 0
    return 0


def _continues(text):
    """True when a line starts like the tail of a sentence (、 or a particle / auxiliary)."""
    t = text.lstrip()
    if t[:1] == "、":
        return True
    for tk in tagger()(t):
        pos1 = tk.feature.pos1 or ""
        if pos1 in PUNCT_POS:
            continue
        return pos1 in ("助詞", "助動詞")
    return False


def sentence_span(lines, i):
    """-> (first, last): the target line index with at most one neighbour either side that is part of the same sentence."""
    def joins(a, b):
        if b < 0 or b >= len(lines) or a < 0 or a >= len(lines):
            return False
        gap = lines[b][0] - lines[a][1]
        if gap > SPAN_GAP or lines[b][2][:1] in LABEL_START or "♪" in lines[a][2] + lines[b][2]:
            return False
        # a row the subtitle file repeats in the next cue, or a two-speaker cue (-（A）… -（B）…), is not the sentence's rest
        na, nb = re.sub(r"\s+", "", lines[a][2]), re.sub(r"\s+", "", lines[b][2])
        if na in nb or nb in na or na[:1] in "-－‐" or nb[:1] in "-－‐":
            return False
        if _continues(lines[b][2]):
            return True
        return _unfinished(lines[a][2]) == 2

    first, last = i, i
    if joins(i - 1, i):
        first = i - 1
    if joins(i, i + 1):
        last = i + 1
    if lines[last][1] - lines[first][0] > SPAN_MAX:
        last = i
    if lines[last][1] - lines[first][0] > SPAN_MAX:
        first = i
    return first, last


# a speaker label inside a line: （name）, not furigana (all kana), with an optional dialogue dash in front
MID_LABEL = re.compile(r"[-－‐]?[（(](?![ぁ-ゖー]+[）)])[^（()）]{1,12}[）)]")


def _own_speaker(prefix, suffix):
    """The automatic sentence keeps to the target's speaker: another speaker's words before a label in front of the
    word, or after the next label, are cut off."""
    last = None
    for m in MID_LABEL.finditer(prefix):
        last = m
    if last:
        prefix = prefix[last.end():]
    first = MID_LABEL.search(suffix)
    if first:
        suffix = suffix[:first.start()]
    return prefix, re.sub(r"[-－‐]+$", "", suffix)


def _strip_label(t):
    """Drop a leading （speaker） label: it is not part of the sentence."""
    if t[:1] in LABEL_START:
        depth = 0
        for j, ch in enumerate(t):
            depth += ch in "（("
            depth -= ch in "）)"
            if depth == 0:
                break
        if depth == 0 and 2 < j <= 24 and j + 1 < len(t):
            return t[j + 1:]
    return t


def _line_at(lines, start):
    best, gap = -1, 0.3
    for k, (a, _b, _t) in enumerate(lines):
        if abs(a - start) < gap:
            best, gap = k, abs(a - start)
    return best


def _mpv_get(*props):
    """Properties of the running mpv through its IPC socket (the shell's own, QS_MPV_SOCKET); {} when it is not there."""
    out = {}
    try:
        s = socket.socket(socket.AF_UNIX)
        s.settimeout(2)
        s.connect(os.environ.get("QS_MPV_SOCKET") or "/tmp/mpv-socket")
        f = s.makefile("rw", encoding="utf-8")
        for k, p in enumerate(props, 1):
            f.write(json.dumps({"command": ["get_property", p], "request_id": k}) + "\n")
            f.flush()
            while True:
                line = f.readline()
                if not line:
                    return out
                r = json.loads(line)
                if r.get("request_id") == k:
                    out[p] = r.get("data")
                    break
    except Exception:
        pass
    return out


def _tag_name(filename):
    """mpvacious's %n and %d for a file name: show name with the episode number cut out, and the number."""
    name = re.sub(r"\.\w+$", "", filename)
    name = re.sub(r"2160p|1080p|720p|576p|480p", "", name)
    name = re.sub(r"\[[^\]]*\]", "", name) if mpvacious_opt("tag_nuke_brackets", "yes") == "yes" else name
    ep = ""
    m = re.search(r"(?:[\s_]|^)[sS]?\d*[eE][pP]?(\d{1,3})(?!\d)", name) or re.search(r"[\s_-](\d{1,3})(?:[\s_]|$)", name)
    if m:
        ep = m.group(1)
        name = name[:m.start(1)].rstrip("EePp") if mpvacious_opt("tag_del_episode_num", "yes") == "yes" else name
        name = re.sub(r"[sS]\d*$", "", name) if mpvacious_opt("tag_del_after_episode_num", "yes") == "yes" else name
    name = re.sub(r"_-_", "_", name.strip().replace(" ", "_")).strip("-_ ")
    return name, ep


def _hms(t):
    h, m, sec = int(t // 3600), int(t // 60) % 60, int(t % 60)
    return ("%dh" % h if h else "") + "%02dm%02ds%03dms" % (m, sec, int(t * 1000) % 1000)


def _ffmpeg(args):
    r = subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y"] + args, capture_output=True, text=True, timeout=120)
    if r.returncode != 0:
        raise RuntimeError(r.stderr.strip().splitlines()[-1] if r.stderr.strip() else "ffmpeg failed")


def capture(req):
    """Cut the sentence's audio and the target line's picture straight from the video and put them in the note.
    Settings come from mpvacious's subs2srs.conf so the files look like the ones mpvacious makes."""
    lines = _load_lines(req["path"])
    a, b = req["span"]
    i = req.get("line", a)
    video = req.get("video") or ""
    mp = _mpv_get("path", "working-directory", "sub-delay", "track-list")
    if not os.path.isabs(video):
        video = os.path.join(mp.get("working-directory") or "", video)
    if not os.path.exists(video):
        return {"error": "no-video"}
    delay = float(mp.get("sub-delay") or 0) if os.path.basename(str(mp.get("path") or "")) == os.path.basename(video) else 0.0
    amap = "0:a:0"
    for t in mp.get("track-list") or []:
        if t.get("type") == "audio" and t.get("selected") and t.get("ff-index") is not None:
            amap = "0:%d" % t["ff-index"]

    opt = mpvacious_opt
    pad = float(opt("audio_padding", "0") or 0)
    t0 = max(0.0, lines[a][0] + delay - pad)
    t1 = lines[b][1] + delay + pad
    show = re.sub(r"[\W_]+", "", re.sub(r"\.\w+$", "", os.path.basename(video)))[:40].lower() or "clip"
    stamp = "_%s_%s" % (_hms(t0), _hms(t1))
    out = {"done": False}
    fields = {}

    afmt = opt("audio_format", "mp3")
    aname = show + stamp + (".ogg" if afmt == "opus" and opt("opus_container", "ogg") == "ogg" else ".opus" if afmt == "opus" else ".mp3")
    apath = os.path.join(MEDIA_TMP, aname)
    os.makedirs(MEDIA_TMP, exist_ok=True)
    codec = ["-c:a", "libopus"] if afmt == "opus" else ["-c:a", "libmp3lame"]
    _ffmpeg(["-ss", "%.3f" % t0, "-t", "%.3f" % (t1 - t0), "-i", video, "-map", amap, "-vn"] + codec
            + ["-b:a", opt("audio_bitrate", "128k"), apath])
    anki("storeMediaFile", filename=aname, data=base64.b64encode(open(apath, "rb").read()).decode())
    os.remove(apath)
    fields[opt("audio_field", "SentenceAudio")] = opt("audio_template", "[sound:%s]").replace("%s", aname)
    out["audio"] = aname

    ts, te = lines[i][0] + delay, lines[i][1] + delay
    try:
        if opt("animated_snapshot_enabled", "no") == "yes":
            # the clip covers the whole span, so it follows the sentence when a neighbouring line is added
            cs, ce = lines[a][0] + delay, lines[b][1] + delay
            dur = min(12.0, max(0.5, ce - cs))
            pname = show + "_" + _hms(cs) + "_" + _hms(cs + dur) + ".avif"
            ppath = os.path.join(MEDIA_TMP, pname)
            _ffmpeg(["-ss", "%.3f" % max(0.0, cs), "-t", "%.3f" % dur, "-i", video, "-an", "-sn",
                     "-vf", "fps=%s,scale=-2:%s" % (opt("animated_snapshot_fps", "24"), opt("animated_snapshot_height", "200")),
                     "-c:v", "libsvtav1", "-crf", str(100 - int(opt("animated_snapshot_quality", "80"))), "-preset", "8", ppath])
        else:
            pname = show + "_" + _hms((ts + te) / 2) + ".avif"
            ppath = os.path.join(MEDIA_TMP, pname)
            _ffmpeg(["-ss", "%.3f" % ((ts + te) / 2), "-i", video, "-frames:v", "1",
                     "-vf", "scale=-2:%s" % opt("snapshot_height", "350"), "-c:v", "libaom-av1", "-still-picture", "1",
                     "-crf", opt("snapshot_quality", "15"), "-cpu-used", "8", ppath])
        anki("storeMediaFile", filename=pname, data=base64.b64encode(open(ppath, "rb").read()).decode())
        os.remove(ppath)
        fields[opt("image_field", "Picture")] = opt("image_template", '<img alt="snapshot" src="%s">').replace("%s", pname)
        out["picture"] = pname
    except Exception as e:
        out["pictureError"] = str(e)

    if opt("miscinfo_enable", "no") == "yes":
        name, ep = _tag_name(os.path.basename(video))
        fmt = opt("miscinfo_format", "%n EP%d (%t)")
        fields[opt("miscinfo_field", "MiscInfo")] = fmt.replace("%n", name).replace("%d", ep).replace("%t", _hms(ts))
    anki("updateNoteFields", note={"id": req["noteId"], "fields": fields})
    out["done"] = "audio" in out
    return out


def capture_image(req):
    """The picture of a manga card: the bubble(s) of the sentence with the panel around them, cut from the page
    with ffmpeg. `rect` is [x0, y0, x1, y1] in page pixels, grown 1.5x about its centre and kept on the page; the
    result is scaled down (never up) to subs2srs's snapshot height and put in the note's picture field."""
    import hashlib
    path = req["image"]
    if not os.path.exists(path):
        return {"error": "no-image"}
    pw, ph = float(req.get("pw") or 0), float(req.get("ph") or 0)
    x0, y0, x1, y1 = [float(v) for v in req["rect"]]
    if pw <= 0 or ph <= 0:
        raise RuntimeError("no page size")
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    w, h = max(80.0, (x1 - x0) * 1.5), max(80.0, (y1 - y0) * 1.5)
    w, h = min(w, pw), min(h, ph)
    x, y = min(max(0.0, cx - w / 2), pw - w), min(max(0.0, cy - h / 2), ph - h)
    cw, ch = max(2, int(w) // 2 * 2), max(2, int(h) // 2 * 2)
    opt = mpvacious_opt
    th = min(int(opt("snapshot_height", "350")), ch)
    tw = max(2, int(round(cw * th / ch)) // 2 * 2)
    pname = "manga_%s.avif" % hashlib.sha1(("%s|%d|%d|%d|%d" % (path, x, y, cw, ch)).encode()).hexdigest()[:12]
    ppath = os.path.join(MEDIA_TMP, pname)
    os.makedirs(MEDIA_TMP, exist_ok=True)
    _ffmpeg(["-i", path, "-frames:v", "1", "-vf", "crop=%d:%d:%d:%d,scale=%d:%d" % (cw, ch, int(x), int(y), tw, th),
             "-c:v", "libaom-av1", "-still-picture", "1", "-crf", opt("snapshot_quality", "15"), "-cpu-used", "8", ppath])
    anki("storeMediaFile", filename=pname, data=base64.b64encode(open(ppath, "rb").read()).decode())
    os.remove(ppath)
    fields = {opt("image_field", "Picture"): opt("image_template", '<img alt="snapshot" src="%s">').replace("%s", pname)}
    if opt("miscinfo_enable", "no") == "yes" and req.get("title"):
        fields[opt("miscinfo_field", "MiscInfo")] = req["title"] + (" p.%s" % req["page"] if req.get("page") else "")
    anki("updateNoteFields", note={"id": req["noteId"], "fields": fields})
    return {"done": True, "picture": pname}


def handle(req):
    op = req.get("op")
    if op == "segment":
        texts = req.get("lines") or [req.get("text", "")]
        return {"lines": annotate(texts)}
    if op == "define":
        surface, term, reading = req.get("surface") or req["term"], req["term"], req.get("reading", "")
        if not yom.alive():
            return {"error": "yomitan-offline"}
        found = []
        e = yom.entry(surface, term, reading, found)
        if not e:
            return {"error": "no-entry"}
        s = Yomitan._summary(e)
        s["grammar"] = Yomitan._grammar(e) or Yomitan._built_from(e, found, surface)
        yom.prime([s["reading"]])
        s = yom.finish(s, Yomitan._seq(e))
        s["alts"] = yom.alternates(surface)
        s["freqs"] = [{"dict": f["dictionary"], "value": f.get("displayValue") or str(f.get("frequency", ""))}
                      for f in e.get("frequencies", []) if f.get("headwordIndex", 0) == 0]
        s["sections"] = glossary(e)
        s["uk"] = any(t.get("name") == "uk" for d in e.get("definitions", []) for t in d.get("tags", []))
        s["status"] = store.status(s["term"], s["reading"], s["rank"])
        s["auto"] = store.is_auto(s["term"], s["reading"], s["rank"])
        base = req.get("base")
        s["picked"] = (surface, base) in store.picks if base else any(k[0] == surface for k in store.picks)
        return s
    if op == "kanji":
        if not yom.alive():
            return {"error": "yomitan-offline"}
        out = []
        for ch in req.get("chars", []):
            k = yom.kanji(ch)
            out.append(dict(k, mine=store.words_with(ch)) if k else None)
        return {"kanji": out}
    if op == "mark":
        store.mark(req["term"], req.get("reading", ""), req["status"])
        return {"ok": True, "status": store.status(req["term"], req.get("reading", ""), req.get("rank", 0))}
    if op == "name":
        store.set_name(req["surface"], req["flag"])
        _parsed.clear()
        return {"ok": True}
    if op == "pick":
        store.set_pick(req["surface"], req["base"], req.get("term", ""), req.get("reading", ""))
        _parsed.clear()
        return {"ok": True}
    if op == "cut":
        span, parts = req["span"], [p for p in req["parts"] if p]
        if "".join(parts) != span:
            return {"error": "parts do not join to span"}
        store.set_cut(span, None if parts == default_cut(span) else parts)
        _parsed.clear()
        return {"ok": True, "toks": annotate([span])[0]}
    if op == "sync":
        return sync_anki(store)
    if op == "recheck":
        return recheck_anki(store, req["term"], req.get("reading", ""), req.get("rank", 0))
    if op == "learning":
        words, marks = learning_list(req.get("path", ""))
        return {"words": words, "marks": marks}
    if op == "text_stats":
        texts = req.get("texts") or []
        return _stats(texts, annotate(texts))
    if op == "parse_file":
        return parse_file(req["path"])
    if op == "transcript":
        return transcript(req["path"])
    if op == "candidates":
        return candidates(req)
    if op == "mine":
        return mine(req)
    if op == "span":
        return span_info(req)
    if op == "respan":
        return respan(req)
    if op == "browse":
        anki("guiBrowse", query="nid:%d" % req["noteId"])
        return {"ok": True}
    if op == "capture":
        return capture(req)
    if op == "capture_image":
        return capture_image(req)
    if op == "status":
        return {"yomitan": yom.alive(), "words": store.counts(), "tokenizer": BACKEND}
    return {"error": "unknown op %r" % op}


def run(req):
    try:
        res = handle(req)
    except Exception as e:
        res = {"error": "%s: %s" % (type(e).__name__, e)}
    res["id"] = req.get("id")
    send(res)


def warm():
    """groups the readings of the words already in words.db, so their rows merge by dictionary entry"""
    if yom.up:
        yom.prime(store.rows_readings())
        store.reindex()


def migrate_picks():
    """Sudachi lemmas can spell a word differently from UniDic's (ケンカ/ゲンカ, 考える/考えすぎる), which orphans a pick
    keyed by the old one. Copies each such pick to the new key and keeps the old row, so going back to fugashi is safe."""
    for (surface, base), (term, reading) in list(store.picks.items()):
        words = [w for w in segment_text(surface) if w["k"] == "word"]
        if len(words) == 1 and words[0]["s"] == surface:
            new = words[0].get("base") or words[0]["lemma"]
            if new != base and (surface, new) not in store.picks:
                store.set_pick(surface, new, term, reading)


def main():
    try:
        tagger()
    except Exception as e:
        send({"ready": False, "error": "fugashi: %s" % e})
        return 1
    if BACKEND == "sudachi":
        migrate_picks()
    send({"ready": True, "yomitan": yom.alive(), "words": store.counts(), "tokenizer": BACKEND})
    threading.Thread(target=warm, daemon=True).start()
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            req = json.loads(line)
        except ValueError:
            continue
        if req.get("quit"):
            break
        # slow ops run on a thread so a long parse_file never blocks hover lookups
        if req.get("op") in ("parse_file", "transcript", "candidates", "sync", "mine", "respan", "span", "capture", "capture_image", "text_stats"):
            threading.Thread(target=run, args=(req,), daemon=True).start()
        else:
            run(req)
    yom.save()
    return 0


if __name__ == "__main__":
    sys.exit(main())
