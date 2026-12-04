#!/usr/bin/env python3
"""Spotify Web API worker for Services/Spotify.qml. Long-running: one JSON object per line on stdin,
one per line on stdout. Playback transport lives in Soloist, not here; this only browses the library and
tells Spotify what to start (play / queue / transfer).

Request:  {id, op, ...args}
Reply:    {id, ok: true, data} | {id, ok: false, error, code?}
Event:    {event: "auth", state: "signed_out"|"signed_in"|"waiting", name?, expired?}   (no id)

State:   <state>/quickshell/spotify-app.json   {clientId, redirect}   (written by the user, outside the repo)
Token:   <state>/quickshell/spotify-auth.json  {access_token, refresh_token, expires_at, authorized_at}   (mode 600)
Login:   <state>/quickshell/spotify-login.json {authorizedAt (ms), expired}   no secrets, read by the shell
Covers:  <cache>/quickshell/spotify-covers/<image id>.jpg   cover fields name the saved file once it is there

Ops (Development Mode: search max 10, no recommendations/related/new releases, no Spotify-owned playlists):
  status                         -> {state, name}
  login                          -> {url}  opens a one-shot 127.0.0.1 callback server; an auth event follows
  logout
  playlists  {offset, limit}     -> {items:[playlist], total}   playlist.readable = tracks can be listed (own or collaborative); snap = snapshot_id
  playlist_items {target, offset, limit} -> {items:[track], total, next}   (unplayable tracks dropped; track.pos = playlist index)
  albums     {offset, limit}     -> {items:[album], total}       saved albums
  album_tracks {target}          -> {items:[track], total}   (track.pos = album index)
  liked      {offset, limit}     -> {items:[track], total, next}   (next = offset of the following page)
  recent                         -> {items:[track]}
  artist_albums {target}         -> {items: albums, total}       up to 30, newest first
  search     {q}                 -> {tracks, albums, artists}    10 at most each
  queue                          -> {now, items:[track]}
  play       {context?, uris?, offset?, device?}   context = spotify:album:..., offset = track index or uri
  queue_add  {uri, device?}
  transfer   {device, play?}     device = a device name or id
  devices                        -> {items:[{id, name, active}]}
"""
import base64
import concurrent.futures
import fcntl
import hashlib
import html
import http.client
import http.server
import json
import os
import secrets
import socketserver
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

# -I (isolated mode) omits the script's directory from sys.path
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from music_block import filter_blocked

STATE = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "quickshell")
APP = os.path.join(STATE, "spotify-app.json")
AUTH = os.path.join(STATE, "spotify-auth.json")
# no secrets: when the sign-in was given and whether Spotify has refused it since. The shell reads it with the
# worker stopped, to warn before the refresh token runs out (6 months after sign-in; refreshing does not extend it)
LOGIN = os.path.join(STATE, "spotify-login.json")
API_HOST = "api.spotify.com"
API = "/v1"
CACHE = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "quickshell")
COVERS = os.path.join(CACHE, "spotify-covers")
COVERS_MAX = 2000          # saved covers kept; the oldest go past this
# Soloist's Connect device id (the Web API uses the same one)
SOLOIST_ID = os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share"), "soloist", ".device_id")
ACCOUNTS = "https://accounts.spotify.com"
UA = "quickshell-spotify/1.0"
SCOPES = " ".join([
    "user-library-read", "playlist-read-private", "playlist-read-collaborative",
    "user-read-recently-played", "user-read-playback-state", "user-modify-playback-state",
    "playlist-modify-public", "playlist-modify-private",
    # Feb 2026 library endpoints (save / remove / contains, follow) and Home's top artists and tracks
    "user-library-modify", "user-follow-modify", "user-follow-read", "user-top-read",
])
EDIT_SCOPE = "playlist-modify-private"
LIKE_SCOPE = "user-library-modify"
FOLLOW_SCOPE = "user-follow-modify"
TOP_SCOPE = "user-top-read"

out_lock = threading.Lock()
tok_lock = threading.Lock()
login_lock = threading.Lock()
login_server = [None]


def emit(obj):
    line = json.dumps(obj, ensure_ascii=False)
    with out_lock:
        sys.stdout.write(line + "\n")
        sys.stdout.flush()


def load(path, default):
    try:
        with open(path) as f:
            return json.load(f)
    except (OSError, ValueError):
        return default


def save(path, obj, mode):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path))
    with os.fdopen(fd, "w") as f:
        json.dump(obj, f)
    os.chmod(tmp, mode)
    os.replace(tmp, path)


class ApiError(Exception):
    def __init__(self, msg, code=0):
        super().__init__(msg)
        self.code = code


def app():
    a = load(APP, {})
    if not a.get("clientId"):
        raise ApiError("no client id in spotify-app.json")
    a.setdefault("redirect", "http://127.0.0.1:8898/callback")
    return a


# ---- tokens ----

def token_post(form):
    data = urllib.parse.urlencode(form).encode()
    req = urllib.request.Request(ACCOUNTS + "/api/token", data,
                                 {"Content-Type": "application/x-www-form-urlencoded", "User-Agent": UA})
    try:
        with urllib.request.urlopen(req, timeout=15) as r:
            return json.load(r)
    except urllib.error.HTTPError as e:
        try:
            body = json.load(e)
        except ValueError:
            body = {}
        raise ApiError(body.get("error_description") or body.get("error") or "token error", e.code)
    except (urllib.error.URLError, OSError) as e:
        raise ApiError("offline: %s" % e)


def store_token(t, old=None):
    """old = the stored auth on a refresh; None for a fresh sign-in, which starts the 6-month clock."""
    auth = {
        "access_token": t["access_token"],
        # the response may leave the refresh token out: keep the old one then
        "refresh_token": t.get("refresh_token") or (old or {}).get("refresh_token"),
        "expires_at": time.time() + int(t.get("expires_in", 3600)) - 60,
        "authorized_at": (old or {}).get("authorized_at") or time.time(),
        # what the sign-in allowed: a sign-in from before the playlist scopes can't add to playlists
        "scope": t.get("scope") if t.get("scope") is not None else (old or {}).get("scope"),
    }
    save(AUTH, auth, 0o600)
    if old is None:
        save_login(auth["authorized_at"], False)
    return auth


def save_login(at, expired):
    save(LOGIN, {"authorizedAt": int(at * 1000), "expired": expired}, 0o644)


def access_token(force=False):
    # the file lock: the TV instance runs its own worker, and two refreshes at once could store a stale token
    with tok_lock, open(AUTH + ".lock", "a") as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        auth = load(AUTH, {})
        if not auth.get("refresh_token"):
            raise ApiError("signed out", 401)
        if not force and auth.get("access_token") and auth.get("expires_at", 0) > time.time():
            return auth["access_token"]
        try:
            t = token_post({"grant_type": "refresh_token", "refresh_token": auth["refresh_token"],
                            "client_id": app()["clientId"]})
        except ApiError as e:
            if e.code == 400:  # refresh token revoked or expired: back to the login screen
                try:
                    os.remove(AUTH)
                except OSError:
                    pass
                save_login(auth.get("authorized_at") or 0, True)
                emit({"event": "auth", "state": "signed_out", "expired": True})
                raise ApiError("signed out", 401)
            raise
        return store_token(t, auth)["access_token"]


# ---- HTTP ----

# a few kept-alive connections per host (the API, the cover CDNs): a fresh TLS handshake costs 150-500 ms
pool_lock = threading.Lock()
pools = {}
POOL_MAX = 8


def _conn(host):
    """(connection, came from the pool)"""
    with pool_lock:
        if pools.get(host):
            return pools[host].pop(), True
    return http.client.HTTPSConnection(host, timeout=15), False


def _put(host, c):
    with pool_lock:
        p = pools.setdefault(host, [])
        if len(p) < POOL_MAX:
            p.append(c)
            return
    c.close()


def _send(method, url, data, headers, host=API_HOST):
    """(status, headers, body) over a pooled connection. A kept-alive one the server has dropped in the
    meantime fails before any reply: that one try is repeated on a fresh connection."""
    while True:
        c, reused = _conn(host)
        try:
            c.request(method, url, data, headers)
            r = c.getresponse()
            body = r.read()
        except (http.client.HTTPException, OSError) as e:
            c.close()
            if reused and not isinstance(e, TimeoutError):
                continue
            raise ApiError("offline: %s" % e)
        if r.will_close:
            c.close()
        else:
            _put(host, c)
        return r.status, r.headers, body


def call(method, path, query=None, body=None, retry=True, authed=True):
    url = API + path
    if query:
        url += "?" + urllib.parse.urlencode({k: v for k, v in query.items() if v is not None})
    data = json.dumps(body).encode() if body is not None else None
    headers = {"User-Agent": UA, "Accept": "application/json"}
    if data is not None:
        headers["Content-Type"] = "application/json"
    headers["Authorization"] = "Bearer " + access_token()
    status, rh, raw = _send(method, url, data, headers)
    if status < 400:
        try:
            return json.loads(raw) if raw else {}
        except ValueError:  # some write endpoints answer with plain text
            return {}
    if status == 401 and retry:
        access_token(force=True)
        return call(method, path, query, body, False)
    if status == 429 and retry:
        time.sleep(min(int(rh.get("Retry-After") or 2), 10))
        return call(method, path, query, body, False)
    msg = ""
    try:
        msg = json.loads(raw).get("error", {}).get("message", "")
    except (ValueError, AttributeError):
        pass
    raise ApiError(msg or "HTTP %d" % status, status)


# ---- covers on disk ----
# Qt keeps no disk cache for web images and i.scdn.co takes 0.2-4 s a cover, so every open used to download
# them all again. Image urls never change content (the last path part is the image id): a saved copy is good
# for ever. A list names the saved file when there is one; the rest are fetched in the background, and a list the
# user is opening waits a moment for them (settle) so they arrive as files instead of trickling in over Qt.

fetcher = concurrent.futures.ThreadPoolExecutor(max_workers=POOL_MAX)
fetching = {}              # url -> Future
fetch_lock = threading.Lock()
COVER_WAIT = 1.0           # longest a reply waits for its covers


def _cover_path(url):
    name = url.rstrip("/").rsplit("/", 1)[-1]
    if not name or not name.isalnum():
        name = hashlib.sha1(url.encode()).hexdigest()
    return os.path.join(COVERS, name + ".jpg")


def _fetch(url, path):
    try:
        u = urllib.parse.urlsplit(url)
        status, _, raw = _send("GET", u.path, None, {"User-Agent": UA}, u.netloc)
        if status == 200 and raw:
            os.makedirs(COVERS, exist_ok=True)
            fd, tmp = tempfile.mkstemp(dir=COVERS, suffix=".part")
            with os.fdopen(fd, "wb") as f:
                f.write(raw)
            os.replace(tmp, path)
    except (ApiError, OSError, ValueError):
        pass
    finally:
        with fetch_lock:
            fetching.pop(url, None)


def local_cover(url):
    if not url.startswith("https://"):
        return url
    path = _cover_path(url)
    if os.path.exists(path):
        return "file://" + path
    with fetch_lock:
        if url not in fetching:
            fetching[url] = fetcher.submit(_fetch, url, path)
    return url


def settle(items, key="cover"):
    """Wait up to COVER_WAIT for the covers of `items` still being fetched, and name the saved files."""
    with fetch_lock:
        futs = {fetching[i[key]] for i in items if i.get(key, "").startswith("https://") and i[key] in fetching}
    if futs:
        concurrent.futures.wait(futs, timeout=COVER_WAIT)
    for i in items:
        if i.get(key, "").startswith("https://"):
            i[key] = local_cover(i[key])
    return items


def prune_covers():
    try:
        files = [os.path.join(COVERS, f) for f in os.listdir(COVERS)]
    except OSError:
        return
    if len(files) <= COVERS_MAX:
        return
    files.sort(key=lambda f: os.path.getmtime(f))
    for f in files[:len(files) - COVERS_MAX * 4 // 5]:
        try:
            os.remove(f)
        except OSError:
            pass


# ---- shapes ----

def cover(images, want=300):
    """The smallest image that is at least `want` wide, else the biggest."""
    imgs = [i for i in (images or []) if i and i.get("url")]
    if not imgs:
        return ""
    big = [i for i in imgs if (i.get("width") or 0) >= want]
    if big:
        return local_cover(min(big, key=lambda i: i.get("width") or 0)["url"])
    return local_cover(max(imgs, key=lambda i: i.get("width") or 0)["url"])


def track_of(t, pos=None):
    if not t or not t.get("uri"):
        return None
    # with MARKET asked, tracks not licensed here (greyed out in the official app) say is_playable false; local files never play
    if t.get("is_playable") is False or t.get("is_local"):
        return None
    # podcast episodes aren't music: never listed
    if t.get("type") == "episode" or t["uri"].startswith("spotify:episode:"):
        return None
    al = t.get("album") or {}
    raw_artists = [a for a in (t.get("artists") or []) if a]
    names = [a.get("name", "") for a in raw_artists]
    a0 = raw_artists[0] if raw_artists else {}
    return {"uri": t["uri"], "id": t.get("id") or "", "name": t.get("name", ""), "artists": names,
            "artist": ", ".join(names), "artistId": a0.get("id") or "", "artistUri": a0.get("uri") or "",
            "artistName": a0.get("name") or "",
            "artistObjs": [{"id": a.get("id") or "", "uri": a.get("uri") or "", "name": a.get("name") or ""}
                           for a in raw_artists if a.get("id")],
            "album": al.get("name", ""), "albumUri": al.get("uri", ""),
            "cover": cover(al.get("images")), "ms": t.get("duration_ms", 0), "kind": t.get("type", "track"),
            "pos": pos}


def album_of(a):
    names = [x.get("name", "") for x in a.get("artists") or []]
    return {"uri": a["uri"], "id": a.get("id") or "", "name": a.get("name", ""), "artist": ", ".join(names),
            "cover": cover(a.get("images")), "year": (a.get("release_date") or "")[:4],
            "total": a.get("total_tracks", 0), "group": a.get("album_group") or a.get("album_type") or "album"}


_me = [None]


def me_id():
    if not _me[0]:
        _me[0] = call("GET", "/me").get("id") or ""
    return _me[0]


def playlist_of(p):
    # the Feb 2026 API renamed the "tracks" counter to "items"
    n = (p.get("items") or p.get("tracks") or {}).get("total", 0)
    # Development Mode only lists the tracks of playlists you own or collaborate on (others give 403);
    # they can still be played as a context
    mine = (p.get("owner") or {}).get("id") == me_id()
    readable = bool(p.get("collaborative")) or mine
    # `mine`: only the owner renames or deletes it; collaborators can still add, remove and move tracks
    return {"readable": readable, "mine": mine, "desc": html.unescape(p.get("description") or ""),
            "uri": p["uri"], "id": p.get("id") or "", "name": p.get("name", ""),
            "owner": (p.get("owner") or {}).get("display_name") or "", "cover": cover(p.get("images")), "total": n,
            "snap": p.get("snapshot_id") or ""}


def artist_of(a):
    return {"uri": a["uri"], "id": a.get("id") or "", "name": a.get("name", ""), "cover": cover(a.get("images"))}


def page_args(a, default=50, most=50):
    return {"limit": max(1, min(int(a.get("limit") or default), most)), "offset": int(a.get("offset") or 0)}


# unplayable tracks are dropped, so a page can come back short: `next` is where the following page starts
def paged(res, fn, offset=0):
    raw = res.get("items") or []
    return {"items": settle([x for x in (fn(i) for i in raw if i) if x]), "total": res.get("total", 0),
            "next": offset + len(raw)}


# makes the API mark tracks not playable in the account's country (is_playable)
MARKET = {"market": "from_token"}


# ---- ops ----

def can_edit(auth, scope=EDIT_SCOPE):
    """True / False from the scopes the sign-in granted; None when they were never recorded."""
    sc = auth.get("scope")
    return None if sc is None else scope in sc.split()


def grants(auth):
    """What the sign-in may do, for the auth event and status."""
    return {"canEdit": can_edit(auth), "canLike": can_edit(auth, LIKE_SCOPE),
            "canFollow": can_edit(auth, FOLLOW_SCOPE), "canTop": can_edit(auth, TOP_SCOPE)}


def op_status(a):
    auth = load(AUTH, {})
    if not auth.get("refresh_token"):
        return {"state": "waiting" if login_server[0] else "signed_out", "name": ""}
    me = call("GET", "/me")
    return {"state": "signed_in", "name": me.get("display_name") or me.get("id") or "", **grants(load(AUTH, {}))}


class Callback(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def do_GET(self):
        q = urllib.parse.parse_qs(urllib.parse.urlparse(self.path).query)
        if urllib.parse.urlparse(self.path).path != "/callback":
            self.send_response(404)
            self.end_headers()
            return
        ok = False
        try:
            if q.get("state", [""])[0] != self.server.expect or "code" not in q:
                raise ApiError(q.get("error", ["denied"])[0])
            t = token_post({"grant_type": "authorization_code", "code": q["code"][0],
                            "redirect_uri": self.server.redirect, "client_id": self.server.client,
                            "code_verifier": self.server.verifier})
            store_token(t)
            ok = True
        except ApiError as e:
            sys.stderr.write("spotify login failed: %s\n" % e)
        body = ("<h2>Signed in. You can close this tab.</h2>" if ok else "<h2>Sign-in failed.</h2>").encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
        self.server.done = True
        threading.Thread(target=self.server.shutdown, daemon=True).start()


class OneShot(socketserver.TCPServer):
    allow_reuse_address = True


def op_login(a):
    cfg = app()
    u = urllib.parse.urlparse(cfg["redirect"])
    with login_lock:
        if login_server[0]:
            login_server[0].shutdown()
            login_server[0] = None
        verifier = secrets.token_urlsafe(64)[:96]
        challenge = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).rstrip(b"=").decode()
        srv = OneShot((u.hostname, u.port or 80), Callback)
        srv.expect = secrets.token_urlsafe(16)
        srv.verifier, srv.client, srv.redirect, srv.done = verifier, cfg["clientId"], cfg["redirect"], False
        login_server[0] = srv
    url = ACCOUNTS + "/authorize?" + urllib.parse.urlencode({
        "client_id": cfg["clientId"], "response_type": "code", "redirect_uri": cfg["redirect"],
        "code_challenge_method": "S256", "code_challenge": challenge, "state": srv.expect, "scope": SCOPES})

    def serve():
        srv.timeout = 1
        deadline = time.time() + 300
        while not srv.done and time.time() < deadline and login_server[0] is srv:
            srv.handle_request()
        srv.server_close()
        if login_server[0] is srv:
            login_server[0] = None
        try:
            emit({"event": "auth", **op_status({})} if srv.done else {"event": "auth", "state": "signed_out"})
        except ApiError:
            emit({"event": "auth", "state": "signed_out"})

    threading.Thread(target=serve, daemon=True).start()
    emit({"event": "auth", "state": "waiting"})
    return {"url": url}


def op_logout(a):
    for f in (AUTH, LOGIN):
        try:
            os.remove(f)
        except OSError:
            pass
    emit({"event": "auth", "state": "signed_out"})
    return {}


def op_playlists(a):
    pa = page_args(a)
    return paged(call("GET", "/me/playlists", pa), playlist_of, pa["offset"])


def op_playlist_items(a):
    pa = page_args(a, 100, 100)
    res = call("GET", "/playlists/%s/items" % a["target"], dict(pa, **MARKET))
    # each entry holds the track under "item" (new) or "track" (old); pos = its place in the playlist, for play offsets
    raw = res.get("items") or []
    items = [track_of(e and (e.get("item") or e.get("track")), pa["offset"] + i) for i, e in enumerate(raw)]
    return {"items": settle([t for t in items if t]), "total": res.get("total", 0), "next": pa["offset"] + len(raw)}


def op_albums(a):
    pa = page_args(a)
    return paged(call("GET", "/me/albums", pa), lambda i: album_of(i["album"]) if i.get("album") else None, pa["offset"])


def op_album_tracks(a):
    # an album comes whole: pages of 50 until its end (box sets run past 50)
    off = int(a.get("offset") or 0)
    out, total = [], 0
    while True:
        res = call("GET", "/albums/%s/tracks" % a["target"], dict({"limit": 50, "offset": off}, **MARKET))
        page = res.get("items") or []
        total = res.get("total", 0)
        for i, t in enumerate(page):
            # album track objects carry no album: the caller knows it
            out.append(track_of(t, off + i))
        off += len(page)
        if not page or off >= total or off >= 1000:
            break
    return {"items": [t for t in out if t], "total": total}


def op_artist_albums(a):
    # Development Mode caps this endpoint at 10 per page: take up to three pages (newest first)
    items, total = [], 0
    for off in (0, 10, 20):
        res = call("GET", "/artists/%s/albums" % a["target"], {"include_groups": "album,single", "limit": 10, "offset": off})
        total = res.get("total", 0)
        items += [album_of(i) for i in res.get("items") or [] if i]
        if off + 10 >= total:
            break
    return {"items": settle(items), "total": total}


def op_liked(a):
    pa = page_args(a)
    return paged(call("GET", "/me/tracks", dict(pa, **MARKET)), lambda i: track_of(i.get("track")), pa["offset"])


def op_recent(a):
    res = call("GET", "/me/player/recently-played", {"limit": 50})
    seen, items, contexts, ctx_albums = set(), [], [], {}
    for e in res.get("items") or []:
        raw_t = e.get("track") or {}
        t = track_of(raw_t)
        if t and t["uri"] not in seen:
            seen.add(t["uri"])
            items.append(t)
        # where it was played from (playlist / album / artist), newest first: Home's "Jump back in"
        c = (e.get("context") or {}).get("uri") or ""
        if c.startswith(("spotify:show:", "spotify:episode:")):
            c = ""
        if c and c not in contexts:
            contexts.append(c)
        al = raw_t.get("album") or {}
        if c and c == al.get("uri") and c not in ctx_albums:
            ctx_albums[c] = album_of(al)
    settle(items)
    if ctx_albums:
        settle(list(ctx_albums.values()))
    return {"items": items, "contexts": contexts, "contextAlbums": ctx_albums}


def op_search(a):
    q = str(a.get("q") or "").strip()
    if not q:
        return {"tracks": [], "albums": [], "artists": []}
    res = call("GET", "/search", {"q": q, "type": "track,album,artist", "limit": 10})  # no MARKET: search answers 403 (scope) with it
    pick = lambda k: (res.get(k) or {}).get("items") or []
    return {"tracks": [t for t in (track_of(i) for i in pick("tracks") if i) if t],
            "albums": [album_of(i) for i in pick("albums") if i],
            "artists": [artist_of(i) for i in pick("artists") if i]}


def op_queue(a):
    res = call("GET", "/me/player/queue")
    return {"now": track_of(res.get("currently_playing")),
            "items": [t for t in (track_of(i) for i in res.get("queue") or []) if t]}


def op_devices(a):
    res = call("GET", "/me/player/devices")
    return {"items": [{
        "id": d.get("id"),
        "name": d.get("name") or "Unknown device",
        "type": d.get("type") or "Computer",
        "active": bool(d.get("is_active", False)),
        "volume": d.get("volume_percent") if d.get("volume_percent") is not None else -1,
    } for d in res.get("devices") or [] if d.get("id")]}


dev_seen = {}


def device_id(name):
    """A device by id or name. None means the active one."""
    if not name:
        return None
    for d in op_devices({})["items"]:
        if name in (d["id"], d["name"]):
            dev_seen[name] = d["id"]
            return d["id"]
    # the list sometimes leaves out a device that is connected and playing (seen with Soloist): address it by the
    # id it had, or by Soloist's own (the only named device the shell asks for)
    if dev_seen.get(name):
        return dev_seen[name]
    try:
        with open(SOLOIST_ID) as f:
            known = f.read().strip()
    except OSError:
        known = ""
    if known:
        return known
    raise ApiError("device '%s' not found" % name, 404)


def op_play(a):
    body = {}
    if a.get("context"):
        body["context_uri"] = a["context"]
        if a.get("offset") is not None:
            o = a["offset"]
            body["offset"] = {"uri": o} if isinstance(o, str) else {"position": int(o)}
    elif a.get("uris"):
        body["uris"] = a["uris"]
        if a.get("offset") is not None:
            o = a["offset"]
            body["offset"] = {"uri": o} if isinstance(o, str) else {"position": int(o)}
    call("PUT", "/me/player/play", {"device_id": device_id(a.get("device"))}, body)
    return {}


def op_queue_add(a):
    call("POST", "/me/player/queue", {"uri": a["uri"], "device_id": device_id(a.get("device"))})
    return {}


# the tracks of a playlist (every one, greyed-out too), kept per playlist id with the snapshot they belong to
pl_uris = {}
pl_lock = threading.Lock()


def playlist_uris(pid):
    snap = call("GET", "/playlists/%s" % pid, {"fields": "snapshot_id"}).get("snapshot_id") or ""
    with pl_lock:
        hit = pl_uris.get(pid)
    if hit and hit[0] == snap:
        return hit[1]
    uris, off = set(), 0
    while True:
        res = call("GET", "/playlists/%s/items" % pid, {"limit": 100, "offset": off})
        raw = res.get("items") or []
        for e in raw:
            t = e and (e.get("item") or e.get("track"))
            if t and t.get("uri"):
                uris.add(t["uri"])
        off += len(raw)
        if not raw or off >= res.get("total", 0):
            break
    with pl_lock:
        pl_uris[pid] = (snap, uris)
    return uris


def add_items(pid, uris):
    snap = ""
    for i in range(0, len(uris), 100):  # 100 a request at most
        snap = call("POST", "/playlists/%s/items" % pid, None, {"uris": uris[i:i + 100]}).get("snapshot_id") or ""
    with pl_lock:
        hit = pl_uris.get(pid)
        if hit and snap:
            pl_uris[pid] = (snap, hit[1] | set(uris))


def op_playlist_add(a):
    """Add `uris` to playlist `target`. Tracks already in it are left out (and named in `dupes`) unless `force`."""
    uris = [u for u in a.get("uris") or [] if u]
    if not a.get("force"):
        have = playlist_uris(a["target"])
        dupes = [u for u in uris if u in have]
        uris = [u for u in uris if u not in have]
    else:
        dupes = []
    if uris:
        add_items(a["target"], uris)
    return {"added": len(uris), "dupes": dupes}


def op_playlist_create(a):
    """A new private playlist named `name`, with `uris` in it."""
    p = call("POST", "/me/playlists", None, {"name": str(a.get("name") or "New playlist")[:100], "public": False})
    uris = [u for u in a.get("uris") or [] if u]
    if uris:
        add_items(p["id"], uris)
    return dict(playlist_of(p), total=len(uris))


# ---- the library (Feb 2026: one set of endpoints for every kind of uri, 40 a request) ----

def _chunks(uris, n=40):
    uris = [u for u in uris or [] if u]
    return [uris[i:i + n] for i in range(0, len(uris), n)]


def op_library_save(a):
    for c in _chunks(a.get("uris")):
        call("PUT", "/me/library", {"uris": ",".join(c)})
    return {}


def op_library_remove(a):
    for c in _chunks(a.get("uris")):
        call("DELETE", "/me/library", {"uris": ",".join(c)})
    return {}


def op_library_contains(a):
    """{uri: saved} for `uris`."""
    out = {}
    for c in _chunks(a.get("uris")):
        res = call("GET", "/me/library/contains", {"uris": ",".join(c)})
        if isinstance(res, list):
            out.update(zip(c, (bool(x) for x in res)))
    return {"saved": out}


# ---- Home and artists ----

def op_top(a):
    """Your top artists or tracks (`type`), over `range` (short_term ~4 weeks, medium_term, long_term)."""
    kind = "tracks" if a.get("type") == "tracks" else "artists"
    res = call("GET", "/me/top/%s" % kind, {"time_range": a.get("range") or "short_term",
                                            "limit": max(1, min(int(a.get("limit") or 20), 50))})
    fn = track_of if kind == "tracks" else artist_of
    return {"items": settle([x for x in (fn(i) for i in res.get("items") or [] if i) if x])}


def op_artist(a):
    r = call("GET", "/artists/%s" % a["target"])
    out = dict(artist_of(r), cover=cover(r.get("images"), 640), genres=r.get("genres") or [])
    return settle([out])[0]


def _resolve_one_context(uri):
    parts = uri.split(":")
    if len(parts) < 3 or parts[0] != "spotify":
        return None
    kind, sid = parts[1], parts[2]
    try:
        if kind == "playlist":
            p = call("GET", "/playlists/%s" % sid, {
                "fields": "id,uri,name,description,collaborative,owner(id,display_name),images,snapshot_id,items(total),tracks(total)"
            })
            if not p or not p.get("uri"):
                return None
            pl = playlist_of(p)
            return {**pl, "kind": "playlist", "sub": pl["owner"]}
        if kind == "album":
            al = album_of(call("GET", "/albums/%s" % sid))
            return {**al, "kind": "album", "readable": True, "sub": al["artist"] + (" · " + al["year"] if al["year"] else "")}
        if kind == "artist":
            ar = artist_of(call("GET", "/artists/%s" % sid))
            return {**ar, "kind": "artist", "readable": True, "sub": "Artist"}
    except ApiError:
        return None
    return None


def op_resolve_contexts(a):
    """Resolve up to 8 context URIs (playlist / album / artist) into card dicts for Home's Jump back in."""
    uris = [u for u in (a.get("uris") or []) if isinstance(u, str)][:8]
    if not uris:
        return {"items": {}}
    futs = {u: fetcher.submit(_resolve_one_context, u) for u in uris}
    out = {}
    for u, f in futs.items():
        try:
            r = f.result(timeout=10)
            if r:
                out[u] = r
        except Exception:
            pass
    if out:
        settle(list(out.values()))
    return {"items": out}


def op_artist_popular(a):
    """Dev Mode has no top tracks: the first songs a search by the artist's name finds (search ranks by
    popularity), kept to the ones the artist is on."""
    name = str(a.get("name") or "").replace('"', "")
    res = call("GET", "/search", {"q": 'artist:"%s"' % name, "type": "track", "limit": 10})
    items = []
    for t in (res.get("tracks") or {}).get("items") or []:
        if t and any(x.get("id") == a["target"] for x in t.get("artists") or []):
            tr = track_of(t)
            if tr:
                items.append(tr)
    return {"items": settle(items)}


# ---- editing your playlists ----

def _pl_changed(pid, snap, drop=None):
    """Keep the duplicate-check cache in step with an edit made here."""
    with pl_lock:
        hit = pl_uris.get(pid)
        if hit and snap:
            pl_uris[pid] = (snap, hit[1] - set(drop or ()))


def op_playlist_remove(a):
    """Take `uris` out of playlist `target` (every copy of each)."""
    snap = ""
    uris = [u for u in a.get("uris") or [] if u]
    for i in range(0, len(uris), 100):
        snap = call("DELETE", "/playlists/%s/items" % a["target"], None,
                    {"items": [{"uri": u} for u in uris[i:i + 100]]}).get("snapshot_id") or snap
    _pl_changed(a["target"], snap, uris)
    return {"snap": snap}


def op_playlist_insert(a):
    """Put `uris` back at `position` (an undo)."""
    body = {"uris": [u for u in a.get("uris") or [] if u][:100]}
    if a.get("position") is not None:
        body["position"] = int(a["position"])
    snap = call("POST", "/playlists/%s/items" % a["target"], None, body).get("snapshot_id") or ""
    with pl_lock:
        hit = pl_uris.get(a["target"])
        if hit and snap:
            pl_uris[a["target"]] = (snap, hit[1] | set(body["uris"]))
    return {"snap": snap}


def op_playlist_move(a):
    """Move `length` rows starting at `start` to before row `before` (positions in the whole playlist)."""
    body = {"range_start": int(a["start"]), "insert_before": int(a["before"]), "range_length": int(a.get("length") or 1)}
    if a.get("snap"):
        body["snapshot_id"] = a["snap"]
    snap = call("PUT", "/playlists/%s/items" % a["target"], None, body).get("snapshot_id") or ""
    _pl_changed(a["target"], snap)
    return {"snap": snap}


def op_playlist_details(a):
    body = {k: a[k] for k in ("name", "description") if a.get(k) is not None}
    if "name" in body:
        body["name"] = str(body["name"])[:100]
    call("PUT", "/playlists/%s" % a["target"], None, body)
    return {}


def op_playlist_delete(a):
    """Your playlists can't be deleted, only left: it goes from your library (Spotify keeps it for a recovery)."""
    call("DELETE", "/me/library", {"uris": a["uri"]})
    return {}


def op_transfer(a):
    call("PUT", "/me/player", None, {"device_ids": [device_id(a["device"])], "play": bool(a.get("play", True))})
    return {}


OPS = {k[3:]: v for k, v in globals().items() if k.startswith("op_")}


def handle(req):
    rid = req.get("id")
    try:
        fn = OPS.get(req.get("op"))
        if not fn:
            raise ApiError("unknown op %r" % req.get("op"))
        emit({"id": rid, "ok": True, "data": filter_blocked(fn(req))})
    except ApiError as e:
        emit({"id": rid, "ok": False, "error": str(e), "code": e.code})
    except Exception as e:  # keep the worker alive whatever one request does
        emit({"id": rid, "ok": False, "error": "%s: %s" % (type(e).__name__, e)})


def main():
    # say where we stand right away; no network needed to know we are signed out
    auth = load(AUTH, {})
    signed = bool(auth.get("refresh_token"))
    # a sign-in from before the date was kept: count from now (it can only make the warning late, never early)
    if signed and not auth.get("authorized_at"):
        with tok_lock:
            auth["authorized_at"] = time.time()
            save(AUTH, auth, 0o600)
            save_login(auth["authorized_at"], False)
    emit({"event": "auth", "state": "signed_in" if signed else "signed_out", **grants(auth)})
    threading.Thread(target=prune_covers, daemon=True).start()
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
