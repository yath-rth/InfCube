"""Runs every gameplay test: unit tests, replays of recordings from the Unity build, and matches between real
headless Godot clients on a live backend. Independent parts run at the same time.

  docker compose -f Godot/tests/docker-compose.test.yml up -d --build     (once; listens on 127.0.0.1:8090)
  python Godot/tests/run_tests.py [name ...]                               (all tests, or only those named)

Environment: GODOT (engine executable), INFCUBE_SERVER (default 127.0.0.1:8090),
INFCUBE_UNITY_EXE (patched build of tools/unity_reference; without it the interop test is skipped).
Exit code 1 if anything failed."""
import base64, json, os, secrets, shutil, socket, struct, subprocess, sys, tempfile, threading, time, urllib.error, urllib.request
from bisect import bisect_left
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
PROJECT = os.path.dirname(HERE)
SERVER = os.environ.get("INFCUBE_SERVER", "127.0.0.1:8090")
GODOT = os.environ.get("GODOT") or shutil.which("godot") or \
    r"D:\Godot_v4.6.1-stable_mono_win64\Godot_v4.6.1-stable_mono_win64\Godot_v4.6.1-stable_mono_win64_console.exe"
UNITY = os.environ.get("INFCUBE_UNITY_EXE", "")
TMP = tempfile.mkdtemp(prefix="infcube_tests_")
# The backend pairs whoever is in its one queue, so only one test at a time may have searching clients
QUEUE = threading.Lock()


class Checks:
    def __init__(self):
        self.lines, self.failed, self.count = [], 0, 0

    def check(self, what, ok, detail=""):
        self.count += 1
        if not ok:
            self.failed += 1
        self.lines.append(("  ok   " if ok else "  FAIL ") + what + (f"  ({detail})" if detail != "" else ""))
        return ok

    def note(self, text):
        self.lines.append("  note " + text)


class Client:
    """One Godot process; events are read as they are printed."""

    def __init__(self, script, name=None):
        self.name = name or "c" + secrets.token_hex(4)
        self.password = secrets.token_hex(6)
        self.go = os.path.join(TMP, self.name + ".go").replace("\\", "/")
        script = script.replace("$ME", f"{self.name} {self.password}").replace("$GO", self.go).replace("$NEXT", self.go + "2")
        self.events, self.other, self.lock = [], [], threading.Lock()
        self.p = subprocess.Popen([GODOT, "--headless", "--max-fps", "120", "--path", PROJECT, "res://tests/net/client.tscn", "--",
                                   f"--server={SERVER}", f"--save=test_{self.name}", f"--script={script}"],
                                  stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, encoding="utf8", errors="replace")
        self.reader = threading.Thread(target=self._read, daemon=True)
        self.reader.start()

    def _read(self):
        for line in self.p.stdout:
            with self.lock:
                if line.startswith("@@ "):
                    self.events.append(json.loads(line[3:]))
                else:
                    self.other.append(line.rstrip())

    def all(self, ev, **match):
        with self.lock:
            return [e for e in self.events if e["ev"] == ev and all(e.get(k) == v for k, v in match.items())]

    def wait(self, ev, seconds, **match):
        end = time.time() + seconds
        while time.time() < end:
            found = self.all(ev, **match)
            if found:
                return found[0]
            if self.script_errors() or (self.p.poll() is not None and not self.reader.is_alive()):
                break
            time.sleep(0.02)
        found = self.all(ev, **match)
        return found[0] if found else None

    def start_search(self):
        open(self.go, "w").close()

    def start_next(self):
        open(self.go + "2", "w").close()

    def finish(self, seconds):
        try:
            self.p.wait(seconds)
        except subprocess.TimeoutExpired:
            self.kill()
            return False
        self.reader.join(5)
        return True

    def kill(self):
        self.p.kill()  # this process only: the one started above
        self.p.wait()
        self.reader.join(5)

    def script_errors(self):
        return [l for l in self.other if "SCRIPT ERROR" in l]


def login_status(name, password):
    """HTTP status of a login from elsewhere: 200 if the server holds no session (it does now), 409 if it does."""
    body = json.dumps({"username": name, "password": password}).encode()
    try:
        return urllib.request.urlopen(urllib.request.Request(f"http://{SERVER}/auth/login", body, {"Content-Type": "application/json"}), timeout=10).status
    except urllib.error.HTTPError as e:
        return e.code


def pair(c, clients):
    """Lets the clients search together and waits until each has its welcome."""
    ready = all(x.wait("cmd", 40, cmd="waitfile") for x in clients)
    c.check("clients registered", ready and all(x.wait("auth", 1, ok=True) for x in clients))
    with QUEUE:
        for x in clients:
            # MatchService.queuePlayer queues a player before registering it, so two joins in the same instant can
            # fail with "Exactly two players are required for a match" and drop both. Keep joins apart.
            x.start_search()
            time.sleep(0.25)
        got = [x.wait("welcome", 20) for x in clients]
    return c.check("everyone got a welcome", all(got)) and got


def finish(c, clients, seconds):
    for x in clients:
        c.check(f"{x.name} ended by itself", x.finish(seconds))
        c.check(f"{x.name} had no script errors", not x.script_errors(), "; ".join(x.script_errors()[:2]))


def f32(v):
    return struct.unpack("f", struct.pack("f", v))[0]


def check_same_match(c, a, b):
    wa, wb = a.all("welcome")[0], b.all("welcome")[0]
    c.check("same room and path of 1000 segments", wa["room"] == wb["room"] and wa["path"] == wb["path"] and wa["segments"] == 1000, wa["room"])
    c.check("start speed 4", wa["speed"] == 4.0 and wb["speed"] == 4.0, wa["speed"])
    if wa["me"] == wa["other"] or wb["me"] == wb["other"]:
        c.note(f"backend bug: one welcome names the player as its own opponent: {wa['me']}/{wa['other']} and {wb['me']}/{wb['other']}")


def check_speed(c, a):
    u = a.all("update")
    speed, wrong = 4.0, 0
    for e in u:
        speed = f32(speed + f32(0.0005))
        wrong += abs(e["speed"] - speed) > 1e-6
    c.check("speed grows by 0.0005 per tick from 4", wrong == 0 and len(u) > 20, f"{len(u)} ticks, last {u[-1]['speed']:.4f}, {wrong} wrong")
    ms = (u[-1]["ts"] - u[0]["ts"]) / (len(u) - 1)
    c.check("20 ticks per second", 49 <= ms <= 51.5, f"{ms:.2f} ms")
    track = [t for t in a.all("track") if t["t"] > u[0]["t"]]
    times = [e["t"] for e in u]
    lag = max(min(abs(t["speed"] - e["speed"]) for e in u[max(0, bisect_left(times, t["t"]) - 3):][:5]) for t in track)
    c.check("the client uses the server's speed", lag < 1e-6, lag)


def check_relay(c, a, b, tolerance=0.25):
    """a's turns arrive at b, and b shows a mirrored in x where a really is."""
    end = min(a.events[-1]["t"], b.events[-1]["t"], *[e["t"] for e in a.all("over") + b.all("over")])
    turns = [e for e in a.all("side") if e["side"] != 0 and e["t"] < end - 0.3]
    moves = b.all("player_move")
    late, wrong = 0.0, 0
    for t, m in zip(turns, moves):
        p = m["payload"]
        late = max(late, m["t"] - t["t"])
        side = 0 if t["side"] == -1 else 1
        # an auto turn is sent from the frame before the side event is logged; both hold the same position
        wrong += p["side"] != side or abs(p["posX"] - t["x"]) > 1e-3 or abs(p["posZ"] - t["z"]) > 1e-3
    c.check(f"{a.name}: every turn arrives unchanged", len(turns) <= len(moves) and len(turns) > 0 and wrong == 0, f"{len(turns)} turns, {wrong} wrong")
    c.check(f"{a.name}: turns arrive within 0.15 s", late < 0.15, f"{late * 1000:.0f} ms at most")
    own = [e for e in a.all("track") if e["t"] < end]
    shown = [e for e in b.all("track") if e["t"] < end and "rx" in e]
    if not moves or not own or not shown:
        c.check("tracks", False)
        return
    times, worst, total, n = [e["t"] for e in own], 0.0, 0.0, 0
    for s in shown:
        i = bisect_left(times, s["t"])
        if s["t"] < moves[0]["t"] + 0.1 or i == 0 or i == len(own):
            continue
        p, q = own[i - 1], own[i]
        k = (s["t"] - p["t"]) / max(q["t"] - p["t"], 1e-9)
        x, z = p["x"] + (q["x"] - p["x"]) * k, p["z"] + (q["z"] - p["z"]) * k
        d = ((s["rx"] + x) ** 2 + (s["rz"] - z) ** 2) ** 0.5
        worst, total, n = max(worst, d), total + d, n + 1
    c.check(f"{a.name}: opponent drawn where it is, mirrored in x, within {tolerance} units", n > 20 and worst < tolerance,
            f"worst {worst:.3f}, mean {total / max(n, 1):.3f}, {n} samples")
    c.check(f"{a.name}: opponent height never changes", len({e["ry"] for e in shown}) == 1, shown[0]["ry"])


def ended_early(clients):
    """Whether the match was over before one of its players quit, which ends it for the other one."""
    quits = min(x.all("end")[0]["t"] for x in clients)
    return any(e["t"] < quits for x in clients for e in x.all("over") + x.all("game_over"))


JOIN = "register $ME;wait 1.1;waitfile $GO;search;waitstate 1 60;autoturn on;track 0.05;"


# ── Tests ──

def godot_scene(scene, *args, fps=50):
    def run(c):
        p = subprocess.run([GODOT, "--headless", "--fixed-fps", str(fps), "--path", PROJECT, scene, "--", *args],
                           capture_output=True, text=True, encoding="utf8", errors="replace", timeout=300)
        out = p.stdout + p.stderr
        lines = [l for l in out.splitlines() if l.startswith(("FAIL", "  FAIL", "unit tests", "golden", "  skipped"))]
        c.check(lines[-1] if lines else "ran", p.returncode == 0 and "SCRIPT ERROR" not in out, "" if p.returncode == 0 else "\n".join(lines) or out[-800:])
    return run


def test_auth(c):
    name, pw = "c" + secrets.token_hex(4), secrets.token_hex(6)
    x = Client(f"register {name} {pw};register {name} {pw};login {name} {pw};logout;login {name} wrong;login no{name} {pw};login {name} {pw};wait 1.1;refresh;logout;"
               "token nonsense;wait 1;search;wait 2;mark refused;quit", name)
    x.finish(40)
    got = [e.get("error", "ok") if not e["ok"] else "ok" for e in x.all("auth")]
    want = [("register", "ok"), ("same name again", "HTTP/1.1 400 Bad Request"), ("login while the session is open", "HTTP/1.1 409 Conflict"),
            ("wrong password", "HTTP/1.1 401 Unauthorized"), ("unknown user", "HTTP/1.1 404 Not Found"), ("login after logout", "ok")]
    for i, (what, text) in enumerate(want):
        c.check(f"{what}: {text}", len(got) > i and got[i] == text, got[i] if len(got) > i else "nothing")
    r = x.all("refreshed")
    c.check("the session can be refreshed", bool(r) and r[0]["kept"] and r[0]["changed"])
    m = x.all("mark", text="refused")
    c.check("a refused WebSocket ends the search",
            bool(m) and not m[0]["searching"] and not m[0]["connected"] and m[0]["state"] == 0 and not x.all("welcome"))
    c.check("no script errors", not x.script_errors())
    host, port = SERVER.split(":")
    for what, header in [("without a token", ""), ("with a false token", "Authorization: Bearer nonsense\r\n")]:
        s = socket.create_connection((host, int(port)), 5)
        key = base64.b64encode(os.urandom(16)).decode()
        s.sendall(f"GET /game HTTP/1.1\r\nHost: {SERVER}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n{header}\r\n".encode())
        status = s.recv(200).decode("latin1").split("\r\n")[0]
        s.close()
        c.check(f"WebSocket {what} is rejected", " 401" in status or " 403" in status, status)


def test_ui(c):
    """Signs in with mouse and keyboard on the real screen, plays, and is still signed in after the match."""
    form = "click username;type $U;click password;type $P;wait 0.3;click Auth/{};wait 1.5"
    def script(x, press):
        return (f"wait 1.5;mark start;{form.format('Register').replace('$U', x).replace('$P', 'pw' + x)};mark in;track 0;"
                f"waitfile $GO;{press};waitstate 1 30;autoturn on;wait 1;mark play;" )
    a, b = "u" + secrets.token_hex(4), "u" + secrets.token_hex(4)
    x = Client(script(a, "key CapsLock") + f"autoturn off;waitover 40;waitmenu 5;wait 1.5;mark after;close", a)
    y = Client(script(b, "key CapsLock") + "waitover 40;waitmenu 5;quit", b)
    if not pair(c, [x, y]):
        return finish(c, [x, y], 1)
    finish(c, [x, y], 60)
    m = {e["text"]: e for e in x.all("mark")}
    c.check("login panel shown at start", m["start"]["auth_panel"] and not m["start"]["authenticated"])
    c.check("Register button signs in and hides the panel", m["in"]["authenticated"] and not m["in"]["auth_panel"])
    c.check("in the match the menu is hidden and the score shown", m["play"]["state"] == 1 and not m["play"]["menu"] and m["play"]["score_ui"])
    c.check("after the match the menu is back and the player still signed in", m["after"]["menu"] and not m["after"]["auth_panel"] and m["after"]["authenticated"])
    c.check("closing the window logs out on the server", login_status(a, "pw" + a) == 200)
    c.check("a client that just stops leaves its session behind (backend)", login_status(b, "pw" + b) == 409)


def test_match(c):
    a = Client(JOIN + "wait 14;autoturn off;waitover 20;waitmenu 5;wait 1.3;mark after;waitfile $NEXT;search;waitstate 1 60;mark second;wait 2;close")
    b = Client(JOIN + "waitover 60;waitmenu 5;wait 1.3;mark after;waitfile $NEXT;search;waitstate 1 60;mark second;wait 2;close")
    if not pair(c, [a, b]):
        return [x.kill() for x in (a, b)]
    for x in (a, b):
        x.wait("mark", 60, text="after")
    with QUEUE:
        for x in (a, b):
            x.start_next()
            time.sleep(0.25)
        for x in (a, b):
            x.wait("mark", 30, text="second")
    finish(c, [a, b], 60)
    second = [x.all("welcome")[1:] for x in (a, b)]
    c.check("both play a second match without signing in again", all(second) and all(x.all("mark", text="second")[0]["state"] == 1 for x in (a, b))
            and second[0][0]["room"] == second[1][0]["room"] != a.all("welcome")[0]["room"])
    # the checks below are about the first match
    for x in (a, b):
        x.events = x.events[:next(i for i, e in enumerate(x.events) if e["ev"] == "mark" and e["text"] == "after") + 1]
    check_same_match(c, a, b)
    check_speed(c, a)
    check_speed(c, b)
    check_relay(c, a, b)
    check_relay(c, b, a)
    over = [x.all("over", over=True) for x in (a, b)]
    c.check("the fall ends the match on both sides", all(over) and all(x.all("game_over") for x in (a, b)))
    c.check("the server decides: over only after its message", all(x.all("game_over")[0]["t"] <= o[0]["t"] + 0.05 for x, o in zip((a, b), over)))
    c.check("faller below -1, the other still up", over[0][0]["y"] < -1 and over[1][0]["y"] > 0, f"{over[0][0]['y']:.2f} / {over[1][0]['y']:.2f}")
    for x, o in zip((a, b), over):
        m = x.all("mark", text="after")[0]
        loaded = x.all("loaded")
        c.check(f"{x.name}: scene reloaded into the menu, score saved", len(loaded) == 2 and m["state"] == 0 and loaded[1]["last_score"] == o[0]["score"] > 0, o[0]["score"])
        wait = loaded[1]["t"] - o[0]["t"] if len(loaded) == 2 else 0
        c.check(f"{x.name}: reload after the 1 s transition", 1.0 <= wait < 1.4, f"{wait:.2f} s")
        c.check(f"{x.name}: still signed in", m["authenticated"] and not m["auth_panel"])
    ints = [p[1] for e in a.all("update") for p in e["players"] if p[1]]
    if ints and all(p["x"] == int(p["x"]) and p["z"] == int(p["z"]) for p in ints):
        c.note(f"backend bug: positions in `update` are cut to whole numbers, e.g. {ints[-1]}")


def test_map_over(c):
    clients = [Client(JOIN + "trimpath 52;wait 40;quit") for _ in range(2)]
    if not pair(c, clients):
        return [x.kill() for x in clients]
    finish(c, clients, 70)
    a, b = clients
    for x in clients:
        w, m = x.all("welcome")[0], x.all("map_update")
        c.check(f"{x.name}: asks at 50 segments and gets 1000 more", len(m) >= 1 and m[0]["segments"] == 1000, len(m))
        c.check(f"{x.name}: the extension repeats the same path", all(e["path"] == w["path"] for e in m))
        last = x.all("track")[-1]
        c.check(f"{x.name}: plays on past the 52 original segments", not ended_early(clients) and last["y"] > 0 and last["left"] < 1000 * len(m) - 5, last["left"])
    if len(a.all("map_update")) == 2:
        c.note("each client's map_over extends both paths, so two clients get two extensions per request")
    check_relay(c, a, b)
    check_relay(c, b, a)


def test_disconnect(c):
    a, b = Client(JOIN + "waitover 40;waitmenu 5;wait 1.3;mark later;quit"), Client(JOIN + "wait 60;quit")
    if not pair(c, [a, b]):
        return [x.kill() for x in (a, b)]
    b.wait("state", 20, state=1)
    time.sleep(4)
    b.kill()
    killed = time.time()
    finish(c, [a], 30)
    gone = a.all("opponent_disconnected")
    c.check("the other player is told", bool(gone) and gone[0]["t"] - killed < 2, f"{gone[0]['t'] - killed:.2f} s" if gone else "")
    over, later = a.all("over", over=True), a.all("mark", text="later")
    c.check("the match ends at once, as after a fall", bool(gone and over) and abs(over[0]["t"] - gone[0]["t"]) < 0.1 and over[0]["y"] > 0)
    c.check("back in the menu, signed in, score saved", bool(later) and later[0]["state"] == 0 and later[0]["authenticated"]
            and a.all("loaded")[-1]["last_score"] == over[0]["score"] > 0)


def test_left_early(c):
    """The opponent leaves between being found and the start of the match."""
    a, b = Client("register $ME;wait 1.1;waitfile $GO;search;wait 6;mark later;quit"), Client("register $ME;wait 1.1;waitfile $GO;search;wait 30;quit")
    c.check("clients registered", all(x.wait("cmd", 40, cmd="waitfile") for x in (a, b)))
    with QUEUE:
        a.start_search()
        time.sleep(0.25)
        b.start_search()
        welcome = b.wait("welcome", 20)
        b.kill()
        a.wait("welcome", 5)
    finish(c, [a], 30)
    m = a.all("mark", text="later")
    c.check("matched, then left", bool(welcome) and bool(a.all("opponent_disconnected")))
    c.check("back in a fresh menu, not searching", bool(m) and m[0]["state"] == 0 and m[0]["menu"] and not m[0]["searching"] and len(a.all("loaded")) == 2)
    c.note("left before the start" if not a.all("state", state=1) else "the match had already started")


def test_connection_lost(c):
    a, b = Client(JOIN + "wait 3;drop;waitover 5;waitmenu 5;wait 1.3;mark later;quit"), Client(JOIN + "waitover 20;waitmenu 5;quit")
    if not pair(c, [a, b]):
        return [x.kill() for x in (a, b)]
    finish(c, [a, b], 40)
    m = a.all("mark", text="later")
    c.check("a player who loses the connection is back in the menu, not searching", bool(a.all("over", over=True)) and bool(m)
            and m[0]["state"] == 0 and not m[0]["searching"] and not m[0]["connected"])
    c.check("the other player's match ends too", bool(b.all("opponent_disconnected")) and bool(b.all("over", over=True)))


def test_cancel(c):
    ended_search_leaves_the_queue(c, "search;wait 1;cancel", 0)


def test_timeout(c):
    ended_search_leaves_the_queue(c, "timeout 2;search;wait 3.5;timeout 60", 1)


def ended_search_leaves_the_queue(c, script, timeouts):
    a = Client(f"register $ME;wait 1.1;waitfile $GO;{script};mark ended;waitfile $NEXT;search;waitstate 1 20;mark second;wait 2;quit")
    b = Client("register $ME;wait 1.1;waitfile $GO;search;wait 2;mark alone;waitstate 1 20;mark second;wait 2;quit")
    c.check("clients registered", all(x.wait("cmd", 40, cmd="waitfile") for x in (a, b)))
    with QUEUE:
        a.start_search()
        a.wait("mark", 20, text="ended")
        time.sleep(0.2)
        b.start_search()
        b.wait("mark", 20, text="alone")
        alone = not a.all("welcome") and not b.all("welcome")
        a.start_next()
        for x in (a, b):
            x.wait("mark", 25, text="second")
    finish(c, [a, b], 20)
    m = a.all("mark", text="ended")
    c.check("the search has ended", bool(m) and not m[0]["searching"] and not m[0]["connected"] and m[0]["state"] == 0)
    c.check("timed out", len([l for l in a.other if "Matchmaking timed out" in l]) == timeouts)
    c.check("the player is no longer matched", alone)
    c.check("a new search works", all(x.all("welcome") and x.all("mark", text="second")[0]["state"] == 1 for x in (a, b)))


def test_two_matches(c):
    clients = [Client(JOIN + "wait %s;%swait 11;quit" % (5, "autoturn off;" if i == 0 else "")) for i in range(4)]
    if not pair(c, clients):
        return [x.kill() for x in clients]
    finish(c, clients, 60)
    room = {x: x.all("welcome")[0]["room"] for x in clients}
    first = [x for x in clients if room[x] == room[clients[0]]]
    second = [x for x in clients if x not in first]
    c.check("two matches of two", len(first) == 2 and len(second) == 2 and room[second[0]] == room[second[1]])
    c.check("different paths", first[0].all("welcome")[0]["path"] != second[0].all("welcome")[0]["path"])
    check_same_match(c, *first)
    check_same_match(c, *second)
    c.check("the first match ends by a fall", all(x.all("over", over=True) for x in first))
    c.check("the second one goes on until a player quits", not ended_early(second))
    for a, b in (first, first[::-1], second, second[::-1]):
        check_relay(c, a, b)
    for a, b in (second, second[::-1]):
        c.check("no moves of other players", len(b.all("player_move")) <= len([e for e in a.all("side") if e["side"] != 0]))
        check_speed(c, a)


def test_soak(c):
    clients = [Client(JOIN + "wait 60;mark end;wait 2;quit") for _ in range(2)]
    if not pair(c, clients):
        return [x.kill() for x in clients]
    finish(c, clients, 100)
    check_same_match(c, *clients)
    for a, b in (clients, clients[::-1]):
        check_relay(c, a, b)
        check_speed(c, a)
        t = a.all("track")
        c.check(f"{a.name}: 60 s without a fall", a.all("mark", text="end")[0]["state"] == 1 and not ended_early(clients) and min(e["y"] for e in t) > 0,
                f"score {t[-1]['score']}, {t[-1]['tiles']} tiles, z {t[-1]['z']:.0f}")


def test_manual_turns(c):
    a, b = Client(JOIN + "tap;wait 14;quit"), Client(JOIN + "wait 14;quit")
    if not pair(c, [a, b]):
        return [x.kill() for x in (a, b)]
    finish(c, [a, b], 60)
    moves = b.all("player_move")
    sent = {m["payload"]["side"] for m in moves}
    c.check("Player.turn() sends 0 and 1", sent == {0, 1}, sent)
    z = [m["payload"]["posZ"] for m in moves]
    c.check("one tap per corner, the first one included", len(z) > 5 and min(q - p for p, q in zip(z, z[1:])) > 0.5)
    check_relay(c, a, b)
    c.check("the tapping player survives", not ended_early([a, b]))


def test_interop(c):
    if not UNITY:
        return c.note("skipped: INFCUBE_UNITY_EXE is not set")
    out = os.path.join(TMP, "unity")
    os.makedirs(out)
    script = os.path.join(out, "script.run")
    # the Unity driver has no waitfile: it registers, waits and searches; the queue is held from before its search
    with open(script, "w") as f:
        f.write(f"color 5\nwait 2\nauth u{secrets.token_hex(4)} {secrets.token_hex(8)}\nwait 1\nsearch\nwaitfound 60\ntrack match\nwaitover 60\nwait 0.2\ntrackstop\nquit\n")
    a = Client(JOIN + "wait 20;autoturn off;waitover 20;quit")
    a.wait("cmd", 40, cmd="waitfile")
    with QUEUE:
        u = subprocess.Popen([UNITY, "-batchmode", "-nographics", "-logFile", os.path.join(out, "player.log")],
                             env=dict(os.environ, REF_OUT=out, REF_SCRIPT=script, REF_SIZE="540x960", REF_X="0"))
        a.start_search()
        w = a.wait("welcome", 60)
    c.check("Godot and Unity are matched", bool(w))
    try:
        u.wait(70)
    except subprocess.TimeoutExpired:
        c.check("the Unity client ended by itself", False)
        u.kill()  # the process started above
        u.wait()
    finish(c, [a], 30)
    rows = [l.split(",") for l in open(os.path.join(out, "match_frames.csv")).read().splitlines()]
    head = {n: i for i, n in enumerate(rows[0])}
    rows = [[float(r[head[n]]) for n in ("realtime", "state", "px", "pz", "rx", "ry", "rz", "gameover", "side", "rside")] for r in rows[1:] if len(r) == len(head)]
    play = [r for r in rows if r[1] == 1 and r[7] == 0]
    track = a.all("track")
    # Two clocks: align them by the turns Unity made and Godot received, using the median offset
    moves = a.all("player_move")
    unity_turns = [q[0] for p, q in zip(play, play[1:]) if p[8] != q[8]]
    if play[0][8] != 0:
        unity_turns.insert(0, play[0][0])
    c.check("Godot receives Unity's turns", len(moves) >= 10 and abs(len(moves) - len(unity_turns)) <= 1, f"{len(moves)} / {len(unity_turns)}")
    offsets = sorted(m["t"] - t for m, t in zip(moves, unity_turns))
    offset = offsets[len(offsets) // 2]
    first = max(moves[0]["t"], a.all("side", side=1)[0]["t"] if a.all("side", side=1) else 0, a.all("side", side=-1)[0]["t"] if a.all("side", side=-1) else 0) + 0.3
    end = a.all("over")[0]["t"] - 4.5  # before Godot's cube leaves the path
    times = [r[0] + offset for r in play]
    worst, n = [0.0, 0.0], 0
    for e in track:
        i = bisect_left(times, e["t"])
        if not first < e["t"] < end or i == 0 or i == len(times):
            continue
        p, q = play[i - 1], play[i]
        k = (e["t"] - times[i - 1]) / (times[i] - times[i - 1])
        at = [x + (y - x) * k for x, y in zip(p, q)]
        worst[0] = max(worst[0], ((e["rx"] + at[2]) ** 2 + (e["rz"] - at[3]) ** 2) ** 0.5)  # Unity's cube as drawn by Godot
        worst[1] = max(worst[1], ((at[4] + e["x"]) ** 2 + (at[6] - e["z"]) ** 2) ** 0.5)  # Godot's cube as drawn by Unity
        n += 1
    c.check("Unity's cube as drawn by Godot, within 0.35 units", n > 50 and worst[0] < 0.35, f"worst {worst[0]:.3f}, {n} samples")
    c.check("Godot's cube as drawn by Unity, within 0.35 units", n > 50 and worst[1] < 0.35, f"worst {worst[1]:.3f}, {n} samples")
    c.check("Godot's fall ends the match in Unity", any(r[7] == 1 for r in rows))


TESTS = {
    "unit": godot_scene("res://tests/unit/unit_tests.tscn"),
    "golden 50 fps": godot_scene("res://tests/unit/golden_replay.tscn", "g50", "50", "4", "auto"),
    "golden fall": godot_scene("res://tests/unit/golden_replay.tscn", "gfall", "50", "4", "fall"),
    "golden 165 fps": godot_scene("res://tests/unit/golden_replay.tscn", "g165", "165", "4", "auto", fps=165),
    "golden 60 fps speed 11": godot_scene("res://tests/unit/golden_replay.tscn", "g60f", "60", "11", "auto", fps=60),
    "ui": test_ui, "soak": test_soak, "map_over": test_map_over, "match": test_match, "two matches": test_two_matches, "interop": test_interop,
    "disconnect": test_disconnect, "connection lost": test_connection_lost, "left early": test_left_early, "manual turns": test_manual_turns, "timeout": test_timeout, "cancel": test_cancel, "auth": test_auth,
}


def main():
    names = [n for n in TESTS if not sys.argv[1:] or any(a in n for a in sys.argv[1:])]
    started = time.time()

    def run(name):
        c, t = Checks(), time.time()
        try:
            TESTS[name](c)
        except Exception as e:  # a broken test is a failed test, the others go on
            import traceback
            c.check("no exception", False, traceback.format_exc() if os.environ.get("TRACE") else repr(e))
        print(f"{'FAIL' if c.failed else 'ok  '} {name}: {c.count} checks, {c.failed} failed, {time.time() - t:.0f} s\n" + "\n".join(c.lines), flush=True)
        return c

    with ThreadPoolExecutor(len(names) or 1) as pool:
        results = list(pool.map(run, names))
    failed = sum(r.failed for r in results)
    print(f"\n{len(names)} tests, {sum(r.count for r in results)} checks, {failed} failed, {time.time() - started:.0f} s")
    shutil.rmtree(TMP, ignore_errors=True)
    # save files the clients left in user://
    user = os.path.join(os.environ.get("APPDATA", ""), "Godot", "app_userdata", "InfCube")
    if os.path.isdir(user):
        for f in os.listdir(user):
            if f.startswith(("test_c", "golden_g", "unit_save")) and f.endswith(".json"):
                os.remove(os.path.join(user, f))
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
