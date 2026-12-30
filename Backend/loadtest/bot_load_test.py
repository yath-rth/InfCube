"""Load test for the InfCube backend: a crowd of bots that sign up, find matches and play like the real client.

  pip install aiohttp
  docker compose -f Godot/tests/docker-compose.test.yml up -d --build      (throwaway backend on 127.0.0.1:8090)
  python Backend/loadtest/bot_load_test.py                                 (50 bots for 30 s)
  python Backend/loadtest/bot_load_test.py --bots 100 200 400 800          (step up until the server fails)

Each bot registers over HTTP, opens /game with its token, joins the queue, then follows the path the server sent: an
"input" at every corner, a "position" twice a second, "map_over" when the path runs low. One of the two falls after about
--match-seconds, and both reconnect and queue again.

Every bot leaves an account in the database, and nothing deletes it, so use the throwaway backend above.

Measured once all bots are playing (register, connect and match times cover the whole stage):
  relay   from one bot sending an input to its opponent receiving it
  tick    time between two "update" messages; 50 ms when the 20 Hz game loop keeps up
Exit code: 0 passed, 1 a limit was exceeded, 2 wrong usage or no server."""
import argparse, asyncio, json, math, multiprocessing as mp, os, queue, random, secrets, signal, sys, time
import urllib.error, urllib.request
from collections import Counter
from urllib.parse import urlsplit

try:
    import aiohttp
except ImportError:
    print("This script needs aiohttp:  pip install aiohttp", file=sys.stderr)
    sys.exit(2)

TILE_SIZE = 1.25            # GameConstants.TILE_SIZE
POSITION_INTERVAL = 0.5     # position_transmitter.gd
PATH_LOW = 50               # path_spawner.gd asks for more path at this many segments
STAMP_RANGE = 1 << 31       # tileCount is a Java int
HTTP_TIMEOUT = 30
MATCH_TIMEOUT = 30
SILENCE_TIMEOUT = 5         # updates come at 20 Hz, so this long without any message is a stalled match
TOKEN_REFRESH_AGE = 30 * 60
BOTS_PER_WORKER = 200


class BotError(Exception):
    """A failure of the server, as seen by a bot. The text is the key it is counted under."""


def now_us():
    """Microseconds on a clock that all processes on this machine share"""
    return time.perf_counter_ns() // 1000


class Histogram(Counter):
    """Milliseconds, counted in steps of 0.1 so that millions of samples stay small and can be merged"""

    def add(self, ms):
        self[round(ms * 10)] += 1

    def mean(self):
        return sum(k * n for k, n in self.items()) / self.total() / 10 if self else math.nan

    def percentile(self, p):
        rank, seen = self.total() * p / 100, 0
        for key in sorted(self):
            seen += self[key]
            if seen >= rank:
                return key / 10
        return math.nan


class Stats:
    TIMES = ("register", "connect", "match", "relay", "tick", "lag")

    def __init__(self):
        self.times = {name: Histogram() for name in self.TIMES}
        self.counts, self.errors = Counter(), Counter()

    def merge(self, other):
        for name in self.TIMES:
            self.times[name].update(other.times[name])
        self.counts.update(other.counts)
        self.errors.update(other.errors)


class Shared:
    """Flags set by the parent and per-worker counters written by the workers; one writer each, so no locks"""

    def __init__(self, workers):
        self.measuring = mp.RawValue("b", 0)
        self.stop = mp.RawValue("b", 0)
        self.ready = mp.RawArray("i", workers)      # bots that have been in a match at least once
        self.playing = mp.RawArray("i", workers)    # bots in a match now
        self.errors = mp.RawArray("i", workers)


class Bot:
    def __init__(self, name, worker, http, stats, shared, opts):
        self.name, self.worker, self.http = name, worker, http
        self.stats, self.shared, self.opts = stats, shared, opts
        self.token = self.refresh_token = None
        self.token_time = 0.0
        self.was_ready = False
        self.path, self.speed = [], 4.0

    async def run(self, delay):
        await asyncio.sleep(delay)
        while True:
            try:
                if self.token is None:
                    await self.authenticate("register", {"username": self.name, "password": secrets.token_hex(8)})
                elif time.monotonic() - self.token_time > TOKEN_REFRESH_AGE:
                    await self.authenticate("refresh", {"token": self.token, "refreshToken": self.refresh_token})
                await self.play_match()
                continue
            except BotError as e:
                error = str(e)
            except asyncio.TimeoutError:
                error = "timeout"
            except (aiohttp.ClientError, OSError) as e:
                error = f"connection: {type(e).__name__}"
            self.stats.errors[error] += 1
            self.shared.errors[self.worker] += 1
            await asyncio.sleep(random.uniform(0.5, 1.5))

    async def authenticate(self, action, body):
        start = time.perf_counter()
        try:
            async with self.http.post(f"{self.opts.http_url}/auth/{action}", json=body) as response:
                if response.status != 200:
                    raise BotError(f"{action}: HTTP {response.status}")
                answer = await response.json()
        except asyncio.TimeoutError:
            raise BotError(f"{action}: no answer in {HTTP_TIMEOUT} s") from None
        if action == "register":
            self.stats.times["register"].add((time.perf_counter() - start) * 1000)
        self.token, self.refresh_token = answer["token"], answer["refreshToken"]
        self.token_time = time.monotonic()

    async def play_match(self):
        start = time.perf_counter()
        try:
            ws = await asyncio.wait_for(self.http.ws_connect(
                f"{self.opts.ws_url}/game", headers={"Authorization": "Bearer " + self.token}), HTTP_TIMEOUT)
        except aiohttp.WSServerHandshakeError as e:
            raise BotError(f"connect: HTTP {e.status}") from None
        except asyncio.TimeoutError:
            raise BotError(f"connect: no answer in {HTTP_TIMEOUT} s") from None
        async with ws:
            self.stats.times["connect"].add((time.perf_counter() - start) * 1000)
            start = time.perf_counter()
            await self.send(ws, "join")
            welcome = await self.receive(ws, MATCH_TIMEOUT, f"no match in {MATCH_TIMEOUT} s")
            if welcome["type"] == "update":
                # The game loop can reach a new match before its welcome has been sent
                self.stats.counts["early_update"] += 1
                while welcome["type"] == "update":
                    welcome = await self.receive(ws, SILENCE_TIMEOUT, "updates but no welcome")
            if welcome["type"] != "welcome":
                raise BotError(f"expected welcome, got {welcome['type']}")
            self.stats.times["match"].add((time.perf_counter() - start) * 1000)
            self.path = list(welcome["payload"]["path"])
            self.speed = welcome["payload"]["startSpeed"]
            if not self.was_ready:
                self.was_ready = True
                self.shared.ready[self.worker] += 1
            self.shared.playing[self.worker] += 1
            driver = asyncio.create_task(self.drive(ws))
            try:
                await self.listen(ws)
            finally:
                self.shared.playing[self.worker] -= 1
                driver.cancel()
                await asyncio.gather(driver, return_exceptions=True)

    async def listen(self, ws):
        """Until the match is over"""
        last_update = None
        times, counts, measuring = self.stats.times, self.stats.counts, self.shared.measuring
        while True:
            message = await self.receive(ws, SILENCE_TIMEOUT, f"match silent for {SILENCE_TIMEOUT} s")
            now = now_us()
            kind, payload = message["type"], message["payload"]
            if measuring.value:
                counts["received"] += 1
            if kind == "update":
                self.speed = payload["speed"]
                if last_update is not None and measuring.value:
                    times["tick"].add((now - last_update) / 1000)
                last_update = now
            elif kind == "player_move":
                if measuring.value:
                    # the opponent's clock reading, which the server passes on untouched
                    times["relay"].add((now - payload["tileCount"]) % STAMP_RANGE / 1000)
            elif kind == "map_update":
                self.path.extend(payload["extension"])
            elif kind == "game_over":
                counts["game_over"] += 1
                return
            elif kind == "opponent_disconnected":
                # Not a failure of its own: the bot that dropped out reports why. At the end of a stage all of them do.
                if not self.shared.stop.value:
                    counts["abandoned"] += 1
                return

    async def drive(self, ws):
        """Moves along the path and falls off in the end"""
        x = z = 0.0
        start = last = time.perf_counter()
        fall_at = start + self.opts.match_seconds * random.uniform(0.75, 1.5)
        next_position = start + random.uniform(0, POSITION_INTERVAL)
        segment, tiles_left, asked_at = 0, self.path[0]["count"], 0
        try:
            while True:
                until_corner = tiles_left * TILE_SIZE / self.speed
                await asyncio.sleep(max(0.0, min(last + until_corner, next_position, fall_at) - time.perf_counter()))
                now = time.perf_counter()
                moved = (now - last) * self.speed
                last = now
                tiles_left -= moved / TILE_SIZE
                z += moved / math.sqrt(2)
                x += moved / math.sqrt(2) * (1 if self.path[segment]["side"] == 0 else -1)
                if now >= fall_at:
                    await self.send(ws, "position", {"x": x, "y": -2.0, "z": z})
                    return
                if tiles_left <= 1e-3 and segment + 1 < len(self.path):
                    segment += 1
                    tiles_left += self.path[segment]["count"]
                    await self.send(ws, "input", {"side": self.path[segment]["side"], "tileCount": now_us() % STAMP_RANGE,
                                                  "posX": int(x), "posZ": int(z)})
                    # both players ask, and the server answers each of them to both, as with real clients
                    if len(self.path) - segment <= PATH_LOW and asked_at != len(self.path):
                        asked_at = len(self.path)
                        await self.send(ws, "map_over")
                elif tiles_left <= 1e-3:
                    tiles_left = 1.0    # out of path until the map_update arrives
                if now >= next_position:
                    next_position = now + POSITION_INTERVAL
                    await self.send(ws, "position", {"x": x, "y": 0.0, "z": z})
        except (aiohttp.ClientError, OSError):
            pass    # listen() notices the closed socket

    async def send(self, ws, kind, payload=None):
        if self.shared.measuring.value:
            self.stats.counts["sent"] += 1
        await ws.send_str(json.dumps({"type": kind, "roomId": "testing", "playerId": self.name, "payload": payload}))

    async def receive(self, ws, timeout, timeout_error):
        try:
            message = await ws.receive(timeout)
        except asyncio.TimeoutError:
            raise BotError(timeout_error) from None
        if message.type != aiohttp.WSMsgType.TEXT:
            raise BotError(f"socket closed by the server (code {ws.close_code})")
        return json.loads(message.data)


async def watch_lag(stats, shared):
    """How late this process itself runs. If it is overloaded, the other times say nothing about the server."""
    while True:
        due = time.perf_counter() + 0.05
        await asyncio.sleep(0.05)
        if shared.measuring.value:
            stats.times["lag"].add(max(0.0, time.perf_counter() - due) * 1000)


async def run_worker(worker, bots, shared, opts):
    """`bots` is a list of (name, seconds to wait before starting)"""
    stats = Stats()
    async with aiohttp.ClientSession(connector=aiohttp.TCPConnector(limit=0),
                                     timeout=aiohttp.ClientTimeout(total=HTTP_TIMEOUT)) as http:
        tasks = [asyncio.create_task(Bot(name, worker, http, stats, shared, opts).run(delay)) for name, delay in bots]
        tasks.append(asyncio.create_task(watch_lag(stats, shared)))
        while not shared.stop.value:
            # Bots handle every server failure, so a task that ended is a bug in this script
            for task in tasks:
                if task.done():
                    task.result()
            await asyncio.sleep(0.1)
        for task in tasks:
            task.cancel()
        await asyncio.wait(tasks, timeout=15)
    return stats


def worker_main(worker, bots, shared, opts, results):
    signal.signal(signal.SIGINT, signal.SIG_IGN)    # Ctrl+C is handled by the parent
    try:
        results.put(asyncio.run(run_worker(worker, bots, shared, opts)))
    except Exception as e:
        results.put(e)
        raise


def run_stage(count, opts):
    """Returns (stats, seconds measured, bots that got into a match, True if interrupted)"""
    workers = opts.workers or min(max(1, (os.cpu_count() or 2) // 2), math.ceil(count / BOTS_PER_WORKER))
    workers = min(workers, count)
    shared, results = Shared(workers), mp.Queue()
    run_id = secrets.token_hex(4)
    bots = [(f"bot_{run_id}_{i}", i / opts.ramp) for i in range(count)]
    processes = [mp.Process(target=worker_main, args=(w, bots[w::workers], shared, opts, results), daemon=True)
                 for w in range(workers)]
    print(f"\n{count} bots, {workers} worker process{'es' if workers > 1 else ''}, {opts.ramp:g} new bots/s")

    def progress(phase):
        print(f"  {phase:<8} in a match {sum(shared.playing):>5}/{count}   errors {sum(shared.errors)}", flush=True)

    def wait(seconds, phase, done=lambda: False):
        end = time.monotonic() + seconds
        next_print = time.monotonic() + 5
        while time.monotonic() < end and not done():
            if any(p.exitcode is not None for p in processes):
                return
            time.sleep(0.1)
            if time.monotonic() >= next_print:
                next_print += 5
                progress(phase)

    measured, interrupted = 0.0, False
    for p in processes:
        p.start()
    try:
        wait(count / opts.ramp + 60, "ramp-up", lambda: sum(shared.ready) >= count)
        progress("ready")
        wait(2, "settle")
        started = time.monotonic()
        shared.measuring.value = 1
        try:
            wait(opts.duration, "measure")
        finally:
            shared.measuring.value = 0
            measured = time.monotonic() - started
    except KeyboardInterrupt:
        print("  interrupted, stopping the bots")
        interrupted = True
    ready = sum(shared.ready)
    shared.stop.value = 1

    stats = Stats()
    for _ in processes:
        try:
            result = results.get(timeout=30)
        except queue.Empty:
            result = RuntimeError("a worker process died")
        if isinstance(result, Exception):
            for p in processes:
                p.terminate()
            raise result
        stats.merge(result)
    for p in processes:
        p.join(10)
    return stats, measured, ready, interrupted


def report(count, stats, measured, ready, opts):
    """Prints the stage and returns the limits that it exceeded"""
    print(f"\n  {'ms':<10}{'samples':>9}{'mean':>9}{'p50':>9}{'p95':>9}{'p99':>9}{'max':>9}")
    for name in Stats.TIMES[:-1]:
        h = stats.times[name]
        if h:
            print(f"  {name:<10}{h.total():>9}{h.mean():>9.1f}" + "".join(f"{h.percentile(p):>9.1f}" for p in (50, 95, 99, 100)))
    tick, relay, lag = stats.times["tick"], stats.times["relay"], stats.times["lag"]
    hz = 1000 / tick.mean() if tick and tick.mean() else 0.0
    if measured:
        print(f"\n  tick rate {hz:.1f} Hz   to server {stats.counts['sent'] / measured:.0f} msg/s   "
              f"from server {stats.counts['received'] / measured:.0f} msg/s")
    print(f"  matches finished {stats.counts['game_over'] // 2}   abandoned {stats.counts['abandoned']}   "
          f"errors {stats.errors.total()}")
    for error, n in stats.errors.most_common(10):
        print(f"    {n:>6} x {error}")
    if stats.counts["early_update"]:
        print(f"  note: {stats.counts['early_update']} times a bot got an update before its welcome")
    if lag and lag.percentile(99) > 50:
        print(f"  WARNING: the bots themselves ran up to {lag.percentile(99):.0f} ms late (p99), so this machine is too busy "
              "and the times above are too high.\n           Try more --workers, or run the bots on another machine.")

    problems = []
    if ready < count:
        problems.append(f"only {ready} of {count} bots got into a match")
    if stats.errors.total() > opts.max_errors:
        problems.append(f"{stats.errors.total()} errors (limit {opts.max_errors})")
    if not tick or not relay:
        problems.append("no gameplay was measured")
    else:
        if relay.percentile(95) > opts.max_relay_ms:
            problems.append(f"relay p95 {relay.percentile(95):.1f} ms (limit {opts.max_relay_ms:g})")
        if hz < opts.min_tick_hz:
            problems.append(f"tick rate {hz:.1f} Hz (limit {opts.min_tick_hz:g})")
    print("  " + ("FAIL: " + "; ".join(problems) if problems else "PASS"))
    return problems


def parse_args():
    def positive(text):
        value = float(text)
        if not (value > 0 and math.isfinite(value)):
            raise argparse.ArgumentTypeError("must be above 0")
        return value

    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--url", default="http://127.0.0.1:8090", help="backend address (default %(default)s)")
    p.add_argument("--bots", type=int, nargs="+", default=[50], metavar="N",
                   help="number of bots, even; several numbers run one stage each and stop at the first failure (default 50)")
    p.add_argument("--duration", type=positive, default=30, help="seconds to measure in each stage (default %(default)s)")
    p.add_argument("--ramp", type=positive, default=20, help="new bots per second (default %(default)s)")
    p.add_argument("--match-seconds", type=positive, default=20, help="rough length of a match (default %(default)s)")
    p.add_argument("--workers", type=int, default=0, help=f"bot processes (default: one per {BOTS_PER_WORKER} bots)")
    p.add_argument("--max-relay-ms", type=positive, default=100, help="limit for relay p95 (default %(default)s)")
    p.add_argument("--min-tick-hz", type=positive, default=19, help="limit for the mean tick rate (default %(default)s)")
    p.add_argument("--max-errors", type=int, default=0, help="errors allowed in each stage (default %(default)s)")
    p.add_argument("--allow-remote", action="store_true",
                   help="needed for a server that is not on this machine; only use it on servers you run")
    opts = p.parse_args()

    if any(n < 2 or n % 2 for n in opts.bots):
        p.error("--bots must be even and at least 2, since a match takes two")
    if opts.workers < 0:
        p.error("--workers must not be negative")
    url = urlsplit(opts.url)
    if url.scheme not in ("http", "https") or not url.hostname:
        p.error("--url must look like http://127.0.0.1:8090")
    if url.hostname not in ("localhost", "127.0.0.1", "::1") and not opts.allow_remote:
        p.error(f"{url.hostname} is not this machine; pass --allow-remote if you run that server")
    opts.http_url = opts.url.rstrip("/")
    opts.ws_url = "ws" + opts.http_url[len("http"):]
    return opts


def main():
    opts = parse_args()
    try:
        urllib.request.urlopen(opts.http_url, timeout=5).close()
    except urllib.error.HTTPError:
        pass    # it answered; the root is closed to anonymous users
    except OSError as e:
        print(f"No backend at {opts.http_url} ({e})", file=sys.stderr)
        return 2

    failed = False
    for count in opts.bots:
        stats, measured, ready, interrupted = run_stage(count, opts)
        problems = report(count, stats, measured, ready, opts)
        failed = bool(problems)
        if failed or interrupted:
            break
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
