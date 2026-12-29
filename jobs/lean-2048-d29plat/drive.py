#!/usr/bin/env python3
"""Runs the published macOS app through a list of steps and writes down what it shows and saves.

The saved game is one line: 2048, format 1, best score, score, "keep going", sixteen cells. After every key and
click this script reads it and compares it with a small model of the rules.
"""
import glob
import os
import plistlib
import random
import re
import shutil
import subprocess
import sys
import time
import traceback

OUT, DL, WORK = os.environ["OUT"], os.environ["DL"], os.environ["WORK"]
APPS = os.environ.get("APPS_DIR", "/Applications")
HOME = os.path.expanduser("~")
HELPER = os.path.join(WORK, "bin", "helper")
NAME = "Lean 2048"
APP = os.path.join(APPS, NAME + ".app")
PROGRAM = "Lean2048"
DATA = os.path.join(HOME, "Library", "Application Support", NAME)
GAME = os.path.join(DATA, "game.txt")
ERRORS = os.path.join(WORK, "stderr.txt")
T0 = time.monotonic()
random.seed(2048)

PLAY = "2048 1 5000 100 0 0 2 4 8 2 0 8 0 4 2 0 16 0 4 2 2"
PAIRS = "2048 1 5000 100 0 2 2 2 2 4 4 8 8 2 2 4 8 0 2 0 2"
WIN = "2048 1 20000 18000 0 1024 1024 4 2 8 16 32 4 2 4 8 0 0 2 0 0"
LOSE = "2048 1 5000 4000 0 2 4 8 16 32 64 128 256 2 4 8 16 512 512 64 32"
BIG = "2048 1 3000000 2900000 1 131072 65536 32768 16384 1024 2048 4096 8192 512 256 128 64 0 8 16 32"
OLD = (("game written by 0.1.1 on a Mac", "2048 1 5000 104 0 2 4 8 0 2 8 0 0 4 2 16 2 4 4 0 0"), ("game played with 0.1.1", "2048 1 196 196 0 0 2 0 0 4 8 0 0 4 16 2 0 4 32 4 2"),
       ("won game played on with 0.1.1", "2048 1 21152 21152 1 0 0 0 0 0 0 0 2 2048 2 0 0 4 8 0 0"))
STORE = (("store-1", "2048 1 5260 5260 0 512 2 32 0 16 64 128 2 16 8 2 0 4 0 0 0"),
         ("store-2", "2048 1 0 0 0 0 0 0 0 0 0 0 0 0 0 2 0 0 2 0 0"),
         ("store-3", "2048 1 21152 21152 0 2048 2 0 0 16 128 2 2 8 32 16 2 4 4 8 0"))
GLOW = "2048 1 98000 54000 1 2 4 8 16 32 64 128 256 512 1024 2048 4096 8192 0 0 0"

CODES = {"Left": 123, "Right": 124, "Down": 125, "Up": 126, "a": 0, "s": 1, "d": 2, "w": 13, "h": 4, "j": 38,
         "k": 40, "l": 37, "r": 15}
WAY = {"Left": "left", "a": "left", "h": "left", "Right": "right", "d": "right", "l": "right", "Down": "down",
       "s": "down", "j": "down", "Up": "up", "w": "up", "k": "up"}
NEW_GAME, KEEP_GOING, TRY_AGAIN, TRY_AGAIN_ALONE = (475.6, 140), (229.3, 563), (368.1, 563), (294.5, 563)


# ---------------------------------------------------------------- writing down
def plain(text):
    return re.sub(r"io\.github\.[A-Za-z0-9-]+", "io.github.(owner)", text)


def log(*words):
    print(plain(" ".join(str(w) for w in words)), flush=True)


def step(name, title):
    log("\n=== %s %s [%d s]" % (name, title, time.monotonic() - T0))


def item(name, title):
    """A line before the check of one item of the report."""
    log("=== %s %s [%d s]" % (name, title, time.monotonic() - T0))


def headless(lines, data):
    """The program with --headless, the saved game in the folder data; prints its output."""
    program = os.path.join(APP, "Contents", "MacOS", PROGRAM)
    env = dict(os.environ, LEAN2048_DATA=data)
    code, text = run([program, "--headless"], limit=20, env=env, input=("\n".join(lines) + "\n").encode(), quiet=True)
    log("  headless %s: exit=%s output %r" % (" | ".join(lines[1:]), code, text[-400:]))
    for p in sorted(glob.glob(os.path.join(data, "*"))):
        with open(p, "rb") as f:
            log("    %s: %r" % (os.path.basename(p), f.read()[:120]))


def late(limit):
    """True when the step should be left out because too much time has passed."""
    if time.monotonic() - T0 > limit:
        log("left out: no time")
        return True
    return False


def run(words, limit=30, lines=40, quiet=False, env=None, input=None):
    """Run a command, print it with its output and exit code, return (code, output)."""
    if not quiet:
        log("$ " + " ".join(words).replace(HOME, "~"))
    try:
        p = subprocess.run(words, stdin=subprocess.DEVNULL if input is None else None, input=input, timeout=limit,
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=env)
        code, text = p.returncode, p.stdout.decode("utf-8", "replace").rstrip()
    except subprocess.TimeoutExpired as e:
        code, text = "timeout", (e.stdout or b"").decode("utf-8", "replace").rstrip()
    except OSError as e:
        code, text = "not started", str(e)
    if not quiet:
        rows = text.split("\n") if text else []
        for row in rows[:lines]:
            log("  " + row[:600].replace(HOME, "~"))
        if len(rows) > lines:
            log("  ... %d more lines" % (len(rows) - lines))
        log("exit=%s" % code)
    return code, text


def osa(script, limit=15, quiet=True):
    code, text = run(["osascript", "-e", script], limit=limit, quiet=quiet)
    if quiet and code != 0:
        log("  (script: exit=%s %s | %s)" % (code, text[:200], " ".join(script.split())[-110:]))
    return code, text


shots = [0]


def shot(name, pointer=False, quiet=False):
    shots[0] += 1
    file = "%03d-%s.png" % (shots[0], name)
    code, _ = run(["screencapture", "-x"] + (["-C"] if pointer else []) + [os.path.join(OUT, file)], limit=15, quiet=True)
    if not quiet:
        log("picture %s exit=%s" % (file, code))
    return file


# ---------------------------------------------------------------- the rules, for comparison
def slide(line):
    tiles, result, points, i = [v for v in line if v], [], 0, 0
    while i < len(tiles):
        if i + 1 < len(tiles) and tiles[i] == tiles[i + 1]:
            result.append(2 * tiles[i])
            points += 2 * tiles[i]
            i += 2
        else:
            result.append(tiles[i])
            i += 1
    return result + [0] * (4 - len(result)), points


def turned(board, way):
    if way in ("up", "down"):
        board = [list(c) for c in zip(*board)]
    return [r[::-1] for r in board] if way in ("right", "down") else [list(r) for r in board]


def turned_back(board, way):
    if way in ("right", "down"):
        board = [r[::-1] for r in board]
    return [list(c) for c in zip(*board)] if way in ("up", "down") else board


def slid(board, way):
    lines = [slide(line) for line in turned(board, way)]
    return turned_back([l for l, _ in lines], way), sum(p for _, p in lines)


def is_over(g):
    return all(slid(g["board"], w)[0] == g["board"] for w in ("left", "right", "up", "down"))


def is_won(g):
    return max(max(r) for r in g["board"]) >= 2048 and not g["keep"] and not is_over(g)


def parse(text):
    try:
        n = [int(x) for x in text.split()]
    except (ValueError, AttributeError):
        return None
    if len(n) != 21 or n[:2] != [2048, 1]:
        return None
    return {"best": n[2], "score": n[3], "keep": n[4], "board": [n[5:9], n[9:13], n[13:17], n[17:21]]}


def moves(g, way):
    return not is_over(g) and not is_won(g) and slid(g["board"], way)[0] != g["board"]


def compare(before, after, way):
    """What a move did, next to what the rules say."""
    board, points = slid(before["board"], way)
    if not moves(before, way):
        return "same as before, as the rules say" if after == before else "DIFFERENT: no move was possible"
    new = [(r, c) for r in range(4) for c in range(4) if after["board"][r][c] != board[r][c]]
    good = (len(new) == 1 and board[new[0][0]][new[0][1]] == 0 and after["board"][new[0][0]][new[0][1]] in (2, 4)
            and after["score"] == before["score"] + points and after["keep"] == before["keep"]
            and after["best"] == max(before["best"], after["score"]))
    return "moved as the rules say" if good else "DIFFERENT"


# ---------------------------------------------------------------- the saved game
def text_now():
    try:
        with open(GAME, "rb") as f:
            return f.read().decode("utf-8", "replace")
    except OSError:
        return None


def stamp():
    try:
        s = os.stat(GAME)
        return (s.st_ino, s.st_mtime_ns, s.st_size)
    except OSError:
        return None


def changed(old, limit):
    end = time.monotonic() + limit
    while time.monotonic() < end:
        if stamp() not in (old, None):
            return True
        time.sleep(0.02)
    return False


def folder():
    for p in sorted(glob.glob(os.path.join(DATA, "*")) + glob.glob(os.path.join(DATA, ".*"))):
        if os.path.isdir(p):
            log("  %s: folder" % os.path.basename(p))
        else:
            with open(p, "rb") as f:
                log("  %s: %r" % (os.path.basename(p), f.read()[:300]))


def clean_data():
    if os.path.islink(DATA):
        os.unlink(DATA)
    if os.path.isdir(DATA):
        os.chmod(DATA, 0o755)
        shutil.rmtree(DATA, ignore_errors=True)


def prepare(saved):
    """Stop the app and put a saved game in place."""
    stop_all()
    clean_data()
    if saved is not None:
        os.makedirs(DATA, exist_ok=True)
        with open(GAME, "wb") as f:
            f.write(saved if isinstance(saved, bytes) else saved.encode())


# ---------------------------------------------------------------- the app
def pids():
    _, text = run(["pgrep", "-x", PROGRAM], quiet=True)
    return [int(x) for x in text.split() if x.isdigit()]


def alive(pid):
    return pid in pids()


def gone(pid, limit=6):
    end = time.monotonic() + limit
    while time.monotonic() < end:
        if not alive(pid):
            return True
        time.sleep(0.1)
    return False


def stop_all():
    for signal in ("-TERM", "-KILL"):
        left = pids()
        if not left:
            return
        for p in left:
            run(["kill", signal, str(p)], quiet=True)
        for p in left:
            gone(p, 3)


def windows(pid=None):
    """Windows on the screen: (pid, layer, x, y, w, h, owner, name)."""
    _, text = run([HELPER, "windows"], quiet=True)
    found = []
    for row in text.split("\n"):
        f = row.split("\t")
        if len(f) >= 7:
            try:
                w = tuple(int(x) for x in f[:6]) + (f[6], f[7] if len(f) > 7 else "")
            except ValueError:
                continue
            if pid is None or w[0] == pid:
                found.append(w)
    return found


def main_window(pid):
    if pid is None:
        return None
    mine = [w for w in windows(pid) if w[1] == 0 and w[5] > 200]
    if mine:
        w = max(mine, key=lambda w: w[5])
        return w[2:6]
    return None


def others():
    """Windows of other programs in front, such as a question of the system."""
    mine = pids()
    rows = sorted({(w[6], w[7], w[2:6]) for w in windows() if w[0] not in mine and w[1] < 20 or "Agent" in w[6]
                   or "Notification" in w[6]}, key=str)
    for owner, name, place in rows:
        log("  other window: %s %r %s" % (owner, name, place))


def question():
    """A question of the system in front (for example about an app from the Internet): write it down, answer Open."""
    asks = [w for w in windows() if "CoreServicesUIAgent" in w[6] and w[5] > 60]
    if not asks:
        return False
    time.sleep(1)
    log("question of the system: %s" % (asks,))
    shot("question")
    osa('tell application "System Events" to tell process "CoreServicesUIAgent" to get '
        '{value of static texts of window 1, name of buttons of window 1}', quiet=False)
    code, _ = osa('tell application "System Events" to tell process "CoreServicesUIAgent" to click button '
                  '"Open" of window 1', quiet=False)
    if code != 0:
        osa('tell application "System Events" to key code 36', quiet=False)
    return True


class NoWindow(Exception):
    pass


def close_finder_windows():
    osa('tell application "System Events" to tell process "Finder"\nrepeat with w in (every window)\n'
        'try\nclick (first button of w whose subrole is "AXCloseButton")\nend try\nend repeat\nend tell')
    time.sleep(0.5)
    log("Finder windows left: %d" % len([w for w in windows() if w[6] == "Finder" and w[1] == 0 and w[5] > 100]))


def launch(app=APP, new=False, errors=False, wait=1.5, quiet=False, env=None):
    """Open the app the normal way; return its pid after its window is there."""
    old = set(pids())
    words = ["open"] + (["-n"] if new else [])
    if errors:
        open(ERRORS, "w").close()
        words += ["--stderr", ERRORS]
    for k, v in (env or {}).items():
        words += ["--env", k + "=" + v]
    words += ["-a", app]
    start = time.monotonic()
    opening = subprocess.Popen(words, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    pid = place = None
    asked = False
    while time.monotonic() - start < 20:
        if not asked and time.monotonic() - start > 1:
            asked = question()
        fresh = [p for p in pids() if p not in old] or ([] if new else pids())
        if fresh:
            pid = fresh[-1]
            place = main_window(pid)
            if place:
                break
        time.sleep(0.03)
    try:
        text = opening.communicate(timeout=5)[0].decode("utf-8", "replace").strip()
        code = opening.returncode
    except subprocess.TimeoutExpired:
        opening.kill()
        text, code = "", "still waiting"
    if code != 0:
        log("open exit=%s %s" % (code, text))
    if not quiet or not place:
        log("opened: pid=%s, window after %.2f s, window %s" % (pid, time.monotonic() - start, place))
    if not place:
        others()
        shot("no-window")
        raise NoWindow("no window of the app after 20 s")
    time.sleep(wait)
    return pid


def to_front(pid):
    osa('tell application "System Events" to set frontmost of (first process whose unix id is %d) to true' % pid)
    time.sleep(0.2)


def front_pid():
    _, text = osa('tell application "System Events" to get unix id of (first process whose frontmost is true)')
    return text.strip()


def send(pid, what):
    """Send `key code ...` or `keystroke ...` to the app in front."""
    return osa('tell application "System Events"\n'
               'if unix id of (first process whose frontmost is true) is not %d then\n'
               'set frontmost of (first process whose unix id is %d) to true\ndelay 0.3\nend if\n%s\nend tell'
               % (pid, pid, what))


def place_of(pid, x, y):
    """A point of the picture (in its own pixels) as a point of the screen."""
    w = main_window(pid)
    if not w:
        return None
    scale = w[2] / 580.0
    return (w[0] + x * scale, w[1] + w[3] - 816 * scale + y * scale)


clicker = ["helper"]
JXA = """ObjC.import('CoreGraphics');
function go(t,x,y){var e=$.CGEventCreateMouseEvent(null,t,{x:x,y:y},0);$.CGEventPost(0,e);delay(0.06);}
go(5,%f,%f);go(1,%f,%f);go(2,%f,%f);"""


def click_at(x, y):
    if clicker[0] == "helper":
        return run([HELPER, "click", "%.1f" % x, "%.1f" % y], quiet=True)
    if clicker[0] == "jxa":
        return run(["osascript", "-l", "JavaScript", "-e", JXA % (x, y, x, y, x, y)], quiet=True)
    return run(["cliclick", "c:%d,%d" % (round(x), round(y))], quiet=True)


keyer = ["helper"]


def quick_keys(codes, pause):
    """Press many keys quickly in the program in front; returns the running process."""
    if keyer[0] == "helper":
        words = [HELPER, "keys", str(pause)] + [str(c) for c in codes]
    else:
        words = ["osascript", "-e", 'tell application "System Events"\n%s\nend tell' % "\n".join(
            "key code %d\ndelay %.3f" % (c, pause / 1000.0) for c in codes)]
    return subprocess.Popen(words, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def click(pid, where, front=True):
    if front and front_pid() != str(pid):
        to_front(pid)
    p = place_of(pid, *where)
    if not p:
        log("no window to click")
        return None
    click_at(*p)
    return p


def short(g):
    return "-" if g is None else "best %d score %d keep %d %s" % (
        g["best"], g["score"], g["keep"], "/".join(" ".join(map(str, r)) for r in g["board"]))


counts = {}


def note(verdict):
    counts[verdict] = counts.get(verdict, 0) + 1


def press(pid, key, before=None, quiet=False):
    """Press one key of the game and compare the saved game with the rules. Returns the game afterwards."""
    before = before or parse(text_now())
    if before is None:
        log("no saved game to compare with")
        return None
    way = WAY[key]
    expected = moves(before, way)
    for attempt in (1, 2):
        old = stamp()
        send(pid, "key code %d" % CODES[key])
        if changed(old, 1.5 if expected else 0.5) or not expected:
            break
    if stamp() == old:
        after = before
        verdict = "no change; a move was possible" if expected else "same as before, as the rules say"
    else:
        after = parse(text_now())
        verdict = compare(before, after, way) if after else "file is not a game: %r" % text_now()
    if attempt == 2:
        verdict += " (second press)"
    note(verdict)
    if not quiet or "rules say" not in verdict or attempt == 2:
        log("key %-5s %-5s %s" % (key, way, verdict))
        log("      before: %s" % short(before))
        log("      after:  %s" % short(after))
    return after


def press_until_saved(pid):
    """Press arrows until the app saves; for a game that is not in the file yet."""
    for key in ("Left", "Down", "Right", "Up"):
        old = stamp()
        send(pid, "key code %d" % CODES[key])
        if changed(old, 1.0):
            log("saved after key %s: %r" % (key, text_now()))
            return parse(text_now())
    log("not saved after four arrows")
    return None


def unchanged(pid, label, what, pause=0.6):
    """Something that should not change the game."""
    old = stamp()
    what()
    result = "game changed" if changed(old, pause) else "game same"
    log("%-28s %s; window %s; pid there: %s" % (label, result, main_window(pid), alive(pid)))
    note(result)
    return result == "game same"


def is_new(g, best):
    tiles = [v for r in g["board"] for v in r if v] if g else []
    return bool(g) and g["score"] == 0 and g["keep"] == 0 and len(tiles) == 2 and set(tiles) <= {2, 4} and g["best"] == best


def new_game(pid, label, what, best, limit=1.5):
    old = stamp()
    what()
    if changed(old, limit):
        g = parse(text_now())
        log("%-28s new game: %s; %s" % (label, is_new(g, best), short(g)))
        return True
    log("%-28s game same" % label)
    return False


def menu(pid, title, item):
    return ('tell application "System Events" to tell (first process whose unix id is %d) to click menu item "%s" '
            'of menu 1 of menu bar item "%s" of menu bar 1' % (pid, item, title))


def in_background(script):
    with open(os.path.join(WORK, "background.txt"), "w") as f:
        return subprocess.Popen(["osascript", "-e", script], stdin=subprocess.DEVNULL, stdout=f, stderr=f)


def finish(process, limit=5):
    try:
        process.wait(limit)
    except subprocess.TimeoutExpired:
        process.kill()
        log("  (script: stopped after waiting)")
        return
    if process.returncode != 0:
        with open(os.path.join(WORK, "background.txt")) as f:
            log("  (script: exit=%s %s)" % (process.returncode, f.read()[:200].strip()))


def cpu_seconds(pid):
    _, text = run(["ps", "-o", "cputime=", "-p", str(pid)], quiet=True)
    try:
        total = 0.0
        for part in text.strip().replace("-", ":").split(":"):
            total = total * 60 + float(part)
        return total
    except ValueError:
        return -1.0


def memory(pid):
    _, text = run(["ps", "-o", "rss=", "-p", str(pid)], quiet=True)
    return "%s KB" % text.strip()


# ---------------------------------------------------------------- the steps
def s01():
    step("S01", "system")
    open(os.path.join(WORK, "marker"), "w").close()
    time.sleep(1.1)
    run(["sw_vers"])
    run(["uname", "-m"])
    run([HELPER, "display"])
    run([HELPER, "modes"])
    run(["spctl", "--status"])
    run(["osascript", "-l", "JavaScript", "-e", VISIBLE])
    run(["pgrep", "-x", PROGRAM])
    others()
    shot("desktop")


VISIBLE = ('ObjC.import("AppKit"); var s=$.NSScreen.mainScreen, f=s.frame, v=s.visibleFrame; "screen "+f.size.width+" x "'
           '+f.size.height+", free part: left "+v.origin.x+", top "+(f.size.height-v.origin.y-v.size.height)+", bottom "'
           '+(f.size.height-v.origin.y)+", scale "+s.backingScaleFactor')


def s02():
    step("S02", "files and checksums")
    item("FIRST", "checksums")
    run(["ls", "-l", DL])
    for f in sorted(os.listdir(DL)):
        if f.endswith((".zip", ".dmg")):
            run(["shasum", "-a", "256", os.path.join(DL, f)])
    run(["cat", os.path.join(DL, "SHA256SUMS")])
    run(["/bin/sh", "-c", 'cd "$0" && shasum -a 256 --ignore-missing -c SHA256SUMS', DL])


def bundle_name(app):
    try:
        with open(os.path.join(app, "Contents", "Info.plist"), "rb") as f:
            return plistlib.load(f).get("CFBundleName")
    except (OSError, ValueError):
        return None


def describe_app(app):
    program = os.path.join(app, "Contents", "MacOS", PROGRAM)
    run(["codesign", "--verify", "--deep", "--strict", "--verbose=2", app])
    run(["codesign", "-dv", "--verbose=4", app])
    run(["codesign", "-d", "--entitlements", "-", app])
    run(["spctl", "-a", "-vvv", "-t", "exec", app])
    run(["xcrun", "stapler", "validate", app])
    run(["lipo", "-archs", program])
    for f in [program] + glob.glob(os.path.join(app, "Contents", "Frameworks", "*.dylib")):
        run(["vtool", "-show-build", f])
        run(["otool", "-L", f])
    for k in ("CFBundleName", "CFBundleShortVersionString", "CFBundleVersion", "LSMinimumSystemVersion"):
        run(["plutil", "-extract", k, "raw", os.path.join(app, "Contents", "Info.plist")])
    run([program, "--version"])


def s03():
    step("S03", "the zip: contents and signature")
    item("FIRST", "signature, notarization, version")
    to = os.path.join(WORK, "zip")
    run(["ditto", "-x", "-k", os.path.join(DL, "Lean2048-macos-arm64.zip"), to])
    run(["ls", "-la", to])
    run(["du", "-sk", to])
    describe_app(os.path.join(to, NAME + ".app"))


def s04():
    step("S04", "the disk image: signature, contents, Finder window")
    dmg = os.path.join(DL, "Lean2048-macos-arm64.dmg")
    run(["spctl", "-a", "-vvv", "-t", "open", "--context", "context:primary-signature", dmg])
    run(["xcrun", "stapler", "validate", dmg])
    run(["codesign", "-dv", "--verbose=2", dmg])
    at = os.path.join(WORK, "mnt")
    os.makedirs(at, exist_ok=True)
    run(["hdiutil", "attach", "-nobrowse", "-readonly", "-mountpoint", at, dmg], limit=90)
    run(["ls", "-la", at])
    inside = sorted(p for p in glob.glob(os.path.join(at, "*.app")) if not os.path.islink(p) and bundle_name(p) == NAME)
    log("top level of the disk image:", sorted(os.listdir(at)), "; this app:", [p[len(at) + 1:] for p in inside])
    if inside:
        run(["diff", "-r", inside[0], os.path.join(WORK, "zip", NAME + ".app")])
        run(["xcrun", "stapler", "validate", inside[0]])
        os.makedirs(os.path.join(WORK, "from-dmg"), exist_ok=True)
        run(["ditto", inside[0], os.path.join(WORK, "from-dmg", NAME + ".app")])
        log("copied from the disk image: %s" % bundle_name(os.path.join(WORK, "from-dmg", NAME + ".app")))
    run(["hdiutil", "detach", at], limit=60)
    run(["open", dmg], limit=60)
    time.sleep(7)
    others()
    shot("disk-image-in-finder")
    for v in glob.glob("/Volumes/*2048*"):
        run(["ls", "-la", v])
        run(["hdiutil", "detach", v], limit=60)


def s05():
    step("S05", "first start of a copy with the download mark")
    place = os.path.join(HOME, "Downloads", "app-check")
    shutil.rmtree(place, ignore_errors=True)
    os.makedirs(place)
    archive = os.path.join(place, "Lean2048-macos-arm64.zip")
    shutil.copy(os.path.join(DL, "Lean2048-macos-arm64.zip"), archive)
    mark = "0081;%x;Safari;" % int(time.time())
    run(["xattr", "-w", "com.apple.quarantine", mark, archive])
    run(["open", archive], limit=60)   # unpacked by the system's own program, as with a double click
    app = os.path.join(place, NAME + ".app")
    end = time.monotonic() + 15
    while time.monotonic() < end and not os.path.exists(os.path.join(app, "Contents", "Info.plist")):
        time.sleep(0.5)
    time.sleep(2)
    if not os.path.exists(app):
        log("not unpacked by the system's program; unpacking with ditto")
        run(["ditto", "-x", "-k", archive, place])
    run(["ls", "-la", place])
    run(["xattr", "-l", app])
    code, _ = run(["xattr", "-p", "com.apple.quarantine", app], quiet=True)
    if code != 0:
        log("the app has no mark: setting it")
        run(["xattr", "-r", "-w", "com.apple.quarantine", mark, app])
    run(["spctl", "-a", "-vvv", "-t", "exec", app])
    prepare(None)
    start = time.monotonic()
    opening = subprocess.Popen(["open", app], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                               stderr=subprocess.DEVNULL)
    asked = False
    while time.monotonic() - start < 40:
        mine = pids()
        if mine and main_window(mine[-1]):
            log("window after %.1f s" % (time.monotonic() - start))
            break
        if not asked:
            asked = question()
            if asked:
                log("  asked %.1f s after open" % (time.monotonic() - start))
        time.sleep(0.3)
    log("question shown: %s; open exit=%s" % (asked, opening.poll()))
    time.sleep(2)
    others()
    shot("first-start")
    for p in pids():
        run(["ps", "-o", "pid=,comm=", "-p", str(p)])
        press_until_saved(p)
        shot("first-start-after-a-move")
    folder()
    run(["xattr", "-l", app])
    stop_all()
    if opening.poll() is None:
        opening.kill()
    close_finder_windows()
    shutil.rmtree(place, ignore_errors=True)


def s06():
    step("S06", "copy to Applications and start")
    item("FIRST", "install and start")
    source = os.path.join(WORK, "from-dmg", NAME + ".app")
    if bundle_name(source) != NAME:
        source = os.path.join(WORK, "zip", NAME + ".app")
    log("source:", source.replace(WORK, "WORK"))
    if os.path.exists(APP):
        shutil.rmtree(APP)
    run(["ditto", source, APP])
    log("installed: %s %s" % (bundle_name(APP), os.path.exists(os.path.join(APP, "Contents", "MacOS", PROGRAM))))
    run(["xattr", "-l", APP])
    prepare(None)
    for i in range(3):
        pid = launch(wait=2)
        others()
        shot("start-%d" % (i + 1))
        log("data folder there after opening alone: %s" % os.path.exists(DATA))
        stop_all()
    log("check of keys and clicks:")
    prepare(PLAY)
    pid = launch()
    for label, what in (("key by System Events", lambda: send(pid, "key code 123")),
                        ("key by helper", lambda: quick_keys([125], 0).wait(10)),
                        ("click by helper", lambda: click(pid, NEW_GAME))):
        old = stamp()
        what()
        arrived = changed(old, 2)
        log("  %s: arrived %s" % (label, arrived))
        if label == "key by helper" and not arrived:
            keyer[0] = "script"
    log("in front: game %s" % (front_pid() == str(pid)))


def s06b():
    step("S06B", "games saved by version 0.1.1, opened, played on, opened again")
    item("FIRST", "saved games of 0.1.1")
    for label, text in OLD:
        for turn in (1, 2):
            prepare(text)
            pid = launch(quiet=True, wait=2.6)
            if turn == 1:
                shot("old-game")
            log("%s (%d): %r; file same after opening: %s" % (label, turn, text, text_now() == text))
            g = parse(text)
            for key in ("Left", "Down", "Right", "Up", "Left", "Down"):
                g = press(pid, key, quiet=True) or g
            send(pid, 'keystroke "q" using {command down}')
            log("  after six keys: %s; closed %s; file kept %s" % (short(g), gone(pid), parse(text_now()) == g))
            pid = launch(quiet=True)
            log("  opened again: file kept %s" % (parse(text_now()) == g))
            folder()


def s07():
    step("S07", "window and menus")
    item("MAC-10", "menus and their shortcuts (listed below)")
    prepare(PLAY)
    pid = launch(wait=2)
    shot("playing")
    osa('tell application "System Events" to tell (first process whose unix id is %d) to get {name, frontmost, name of '
        'every window, position of window 1, size of window 1}' % pid, quiet=False)
    osa('tell application "System Events" to tell (first process whose unix id is %d) to get {role, subrole, description, '
        'enabled} of every UI element of window 1' % pid, quiet=False)
    osa('tell application "System Events" to tell (first process whose unix id is %d) to get entire contents of window 1'
        % pid, quiet=False)
    osa("""tell application "System Events" to tell (first process whose unix id is %d)
set out to ""
repeat with b in (menu bar items of menu bar 1)
  set t to name of b
  set out to out & "[" & t & "]" & linefeed
  if t is not "Apple" then
    repeat with m in (menu items of menu 1 of b)
      set n to "(line)"
      set e to ""
      set k to ""
      set q to ""
      try
        if name of m is not missing value then set n to name of m
      end try
      try
        set e to (enabled of m) as text
      end try
      try
        set k to (value of attribute "AXMenuItemCmdChar" of m) as text
      end try
      try
        set q to (value of attribute "AXMenuItemCmdModifiers" of m) as text
      end try
      set out to out & "   " & n & " | enabled " & e & " | key " & k & " " & q & linefeed
    end repeat
  end if
end repeat
return out
end tell""" % pid, limit=60, quiet=False)
    run(["osascript", "-l", "JavaScript", "-e", VISIBLE])
    log("window:", main_window(pid))


def about_check(pid, label, how):
    """The text about the app lies over the board: the first key closes it, the next one plays."""
    before = text_now()
    how()
    time.sleep(1.2)
    shot(label)
    log("%s: windows %s" % (label, [w[2:6] for w in windows(pid)]))
    unchanged(pid, "first key Left", lambda: send(pid, "key code 123"))
    g = parse(before)
    key = next((k for k in ("Down", "Left", "Right", "Up") if moves(g, WAY[k])), "Left") if g else "Left"
    press(pid, key)


def middle_of(pid, what):
    code, text = osa('tell application "System Events" to tell (first process whose unix id is %d) to get {position, size} of %s'
                     % (pid, what))
    try:
        x, y, w, h = [int(v) for v in text.split(",")]
        return x + w / 2, y + h / 2
    except ValueError:
        log("  no place of %s: %s" % (what, text))
        return None


def choose_by_mouse(pid, title, entry, picture):
    """Open a menu with a click and click a line in it."""
    bar = 'menu bar item "%s" of menu bar 1' % title
    p = middle_of(pid, bar)
    if not p:
        return
    click_at(*p)
    time.sleep(0.8)
    shot(picture)
    q = middle_of(pid, 'menu item "%s" of menu 1 of %s' % (entry, bar))
    if q:
        click_at(*q)
    else:
        send(pid, "key code 53")
    time.sleep(0.3)


def s08():
    step("S08", "About from the menu and with F1")
    item("MAC-1", "About chosen through System Events (twice in one session, two starts)")
    for turn in (1, 2):
        prepare(PLAY)
        pid = launch()
        for i in (1, 2):
            about_check(pid, "about-by-system-events-%d-%d" % (turn, i), lambda: osa(menu(pid, NAME, "About " + NAME)))
    item("FIRST", "About chosen with the mouse, and F1")
    about_check(pid, "about-by-mouse", lambda: choose_by_mouse(pid, NAME, "About " + NAME, "menu-app-by-mouse"))
    about_check(pid, "about-by-f1", lambda: send(pid, "key code 122"))
    log("a click closes the text:")
    send(pid, "key code 122")
    time.sleep(0.8)
    unchanged(pid, "click on New Game under the text", lambda: click(pid, NEW_GAME), pause=1)
    new_game(pid, "the same click again", lambda: click(pid, NEW_GAME), 5000)


OTHER_KEYS = [("space", "key code 49"), ("Return", "key code 36"), ("Tab", "key code 48"), ("Escape", "key code 53"),
              ("Delete", "key code 51"), ("x", 'keystroke "x"'), ("1", 'keystroke "1"'), ("z", 'keystroke "z"'),
              ("Shift+Left", "key code 123 using {shift down}"), ("Shift+w", 'keystroke "w" using {shift down}'),
              ("Option+Left", "key code 123 using {option down}"), ("Control+a", 'keystroke "a" using {control down}'),
              ("Command+Left", "key code 123 using {command down}"), ("Command+r", 'keystroke "r" using {command down}'),
              ("F1", "key code 122"), ("Page Down", "key code 121"), ("Home", "key code 115")]
WINDOW_KEYS = [("Command+n", 'keystroke "n" using {command down}'), ("Command+z", 'keystroke "z" using {command down}'),
               ("Command+,", 'keystroke "," using {command down}'), ("Command+?", 'keystroke "?" using {command down}'),
               ("Command+m", 'keystroke "m" using {command down}'), ("Command+w", 'keystroke "w" using {command down}')]


def s09():
    step("S09", "every key")
    item("MAC-6", "move keys, including H J K L")
    for start in (PLAY, PAIRS):
        prepare(start)
        pid = launch()
        for key in ("Left", "Up", "Right", "Down", "a", "w", "d", "s", "h", "k", "l", "j"):
            press(pid, key)
        shot("after-all-keys")
    for label, what in OTHER_KEYS:
        unchanged(pid, label, lambda: send(pid, what))
    item("MAC-10", "Command-N, Command-W, Command-M and others")
    for label, what in WINDOW_KEYS:
        unchanged(pid, label, lambda: send(pid, what), pause=1.2)
        if label in ("Command+,", "Command+?"):
            shot("after-" + re.sub(r"\W+", "-", label))
            send(pid, "key code 53")
        if not alive(pid) or not main_window(pid):
            shot("after-" + re.sub(r"\W+", "-", label))
            pid = launch()
    shot("after-other-keys")
    press(pid, "Left")
    press(pid, "Right")


def s10():
    step("S10", "New Game: key, button, menu, places around the button")

    def drag(a, b):
        p, q = place_of(pid, *a), place_of(pid, *b)
        run([HELPER, "drag"] + ["%.1f" % v for v in p + q], quiet=True)
    for turn in (1, 2):
        prepare(PLAY)
        pid = launch()
        press(pid, "Left")
        item("MAC-6", "key r (turn %d)" % turn)
        new_game(pid, "key r", lambda: send(pid, "key code 15"), 5000)
        press_until_saved(pid)
        for way in ("helper", "jxa") if turn == 1 else clicker[:]:
            clicker[0] = way
            if new_game(pid, "button New Game (%s)" % way, lambda: click(pid, NEW_GAME), 5000):
                break
        press_until_saved(pid)
        item("MAC-1", "menu Game > New Game through System Events, three times (turn %d)" % turn)
        for i in range(3):
            new_game(pid, "menu Game > New Game", lambda: osa(menu(pid, "Game", "New Game")), 5000)
            press_until_saved(pid)
        if turn == 1:
            new_game(pid, "the same with the mouse", lambda: choose_by_mouse(pid, "Game", "New Game", "menu-game-by-mouse"), 5000)
            press_until_saved(pid)
        item("MAC-2", "mouse pressed on the board and let go on New Game, and the other way (turn %d)" % turn)
        unchanged(pid, "press on button, let go away", lambda: drag(NEW_GAME, (100, 180)), pause=1)
        unchanged(pid, "press on board, let go on it", lambda: drag((100, 400), NEW_GAME), pause=1)
        press_until_saved(pid)
        new_game(pid, "press and let go on it", lambda: click(pid, NEW_GAME), 5000)
        press_until_saved(pid)
        item("MAC-9", "click on New Game while another app is in front (turn %d)" % turn)
        osa('tell application "System Events" to set frontmost of process "Finder" to true')
        time.sleep(1.5)
        log("in front: game %s" % (front_pid() == str(pid)))
        unchanged(pid, "first click on New Game", lambda: click(pid, NEW_GAME, front=False), pause=1)
        log("in front after the click: game %s" % (front_pid() == str(pid)))
        new_game(pid, "second click on New Game", lambda: click(pid, NEW_GAME, front=False), 5000)
        press_until_saved(pid)
        if turn == 1:
            for x, y in ((413.5, 122.5), (537.5, 157.5)):
                new_game(pid, "inside the button %s,%s" % (x, y), lambda: click(pid, (x, y)), 5000)
            for x, y in ((407.5, 140), (543.5, 140), (475, 116.5), (475, 163.5), KEEP_GOING, (290, 400)):
                unchanged(pid, "click at %s,%s" % (x, y), lambda: click(pid, (x, y)))
            for where, name in ((NEW_GAME, "pointer-on-button"), ((100, 180), "pointer-beside-button")):
                p = place_of(pid, *where)
                run([HELPER, "move", "%.1f" % p[0], "%.1f" % p[1]], quiet=True)
                time.sleep(0.6)
                shot(name, pointer=True)


def s11():
    step("S11", "pictures during a move")
    prepare(PAIRS)
    pid = launch()
    to_front(pid)
    for code, name in ((123, "left"), (125, "down")):
        before, old = parse(text_now()), stamp()
        quick_keys([code], 0).wait(10)
        for i in range(4):
            shot("move-%s-%d" % (name, i), quiet=True)
        ok = changed(old, 1)
        log("quick key %s: %s" % (name, compare(before, parse(text_now()), name) if ok else "no change"))


def settle(limit=15, quiet=1.5):
    """Wait until the saved game stops changing; the time of the last change after the call."""
    start = last = time.monotonic()
    old = stamp()
    while time.monotonic() - start < limit and time.monotonic() - last < quiet:
        if stamp() != old:
            old, last = stamp(), time.monotonic()
        time.sleep(0.01)
    return last - start


def s12():
    step("S12", "a longer game, every move compared")
    item("MAC-5", "memory before and after 250 keys and 150 quick keys")
    prepare(PLAY)
    pid = launch()
    log("memory at start:", memory(pid))
    counts.clear()
    g, games, best_tile = parse(text_now()), 0, 0
    end = time.monotonic() + 40
    n = 0
    while time.monotonic() < end and n < 250 and alive(pid):
        n += 1
        order = ["Left", "Down"] if n % 2 else ["Down", "Left"]
        key = next((k for k in order + ["Right", "Up"] if moves(g, WAY[k])), "Left") if n % 10 else random.choice(list(WAY))
        g = press(pid, key, quiet=True) or g
        best_tile = max([best_tile] + [v for r in g["board"] for v in r])
        if is_over(g):
            games += 1
            time.sleep(2.2)
            shot("longer-game-over-%d" % games)
            new_game(pid, "Try again", lambda: click(pid, TRY_AGAIN_ALONE), g["best"])
            g = parse(text_now())
    log("keys %d, lost games %d, highest tile %d, %s" % (n, games, best_tile, short(g)))
    log("verdicts:", counts)
    log("memory after:", memory(pid))
    shot("longer-game")
    before = parse(text_now())
    to_front(pid)
    quick_keys([random.choice((123, 124, 125, 126)) for _ in range(150)], 8).wait(60)
    log("150 quick keys: the last change of the saved game %.2f s after the last key" % settle())
    g = parse(text_now())
    log("150 quick keys: before %s" % short(before))
    log("                after  %s" % short(g))
    log("memory after 150 quick keys:", memory(pid))
    item("FIRST", "keys 33 ms and 100 ms apart: when the last one is played")
    for pause in (28, 28, 95, 95):
        send(pid, "key code 15")
        time.sleep(1)
        quick_keys([(123, 126, 124, 125)[i % 4] for i in range(60)], pause).wait(60)
        log("60 keys, %d ms apart: the last change of the saved game %.2f s after the last key" % (pause + 5, settle()))
    for _ in range(2):
        if is_over(parse(text_now()) or g):
            send(pid, "key code 15")
            time.sleep(0.5)
        quick_keys([random.choice((123, 124, 125, 126)) for _ in range(200)], 60).wait(60)
        time.sleep(2.5)
        log("memory after 200 more keys, 60 ms apart:", memory(pid))
    a, t = cpu_seconds(pid), time.monotonic()
    send(pid, "key code 15")
    time.sleep(4)
    log("processor time of one new game: %.2f s" % (cpu_seconds(pid) - a))
    run([HELPER, "hold", "123", "30"], quiet=True)
    run([HELPER, "hold", "125", "30"], quiet=True)
    time.sleep(0.5)
    log("after holding Left and Down: %s" % short(parse(text_now())))
    log("memory after:", memory(pid))
    time.sleep(2)
    shot("after-quick-keys")


def s13():
    step("S13", "winning")
    item("MAC-11", "keys Down, space, Return while You win! is shown")
    for turn in (1, 2):
        prepare(WIN)
        pid = launch()
        g = press(pid, "Left")
        time.sleep(2.5)
        shot("win")
        for label, what in (("Down", "key code 125"), ("space", "key code 49"), ("Return", "key code 36"), ("Tab", "key code 48")):
            unchanged(pid, "key %s with the message" % label, lambda: send(pid, what))
        if turn == 1:
            old = stamp()
            click(pid, KEEP_GOING)
            ok = changed(old, 1.5)
            after = parse(text_now())
            log("Keep going: saved %s, only keep changed: %s; %s" % (
                ok, bool(after) and bool(g) and dict(g, keep=1) == after, short(after)))
            time.sleep(0.5)
            shot("after-keep-going")
            g = press(pid, "Down")
            g = press(pid, "Right")
            send(pid, 'keystroke "q" using {command down}')
            log("closed with Command+q: %s" % gone(pid))
            pid = launch(wait=3)
            shot("opened-after-keep-going")
            press(pid, "Left")
        else:
            send(pid, 'keystroke "q" using {command down}')
            log("closed with Command+q: %s" % gone(pid))
            pid = launch(wait=3)
            shot("opened-with-win-message")
            unchanged(pid, "key Down with the message", lambda: send(pid, "key code 125"))
            new_game(pid, "Try again", lambda: click(pid, TRY_AGAIN), g["best"] if g else 0)
            time.sleep(0.5)
            shot("after-try-again")


def s14():
    step("S14", "losing")
    item("FIRST", "losing and Try again")
    for turn in (1, 2):
        prepare(LOSE)
        pid = launch()
        g = press(pid, "Left")
        time.sleep(2.5)
        shot("over")
        for key in ("Right", "Up", "Down", "Left"):
            unchanged(pid, "key %s with the message" % key, lambda: send(pid, "key code %d" % CODES[key]))
        if turn == 1:
            new_game(pid, "Try again", lambda: click(pid, TRY_AGAIN_ALONE), g["best"] if g else 0)
            time.sleep(0.5)
            shot("after-try-again")
        else:
            send(pid, 'keystroke "q" using {command down}')
            log("closed with Command+q: %s" % gone(pid))
            pid = launch(wait=3)
            shot("opened-after-loss")
            press_until_saved(pid)


def s15():
    step("S15", "ways to close, and opening again")
    item("FIRST", "save and open again")
    ways = [("Command+q", lambda p: send(p, 'keystroke "q" using {command down}')),
            ("menu Quit", lambda p: osa(menu(p, NAME, "Quit " + NAME))),
            ("red button", lambda p: osa('tell application "System Events" to tell (first process whose unix id is %d) to '
                                         'click (first button of window 1 whose subrole is "AXCloseButton")' % p)),
            ("kill -TERM", lambda p: run(["kill", "-TERM", str(p)], quiet=True)),
            ("kill -9", lambda p: run(["kill", "-KILL", str(p)], quiet=True))]
    for turn in (1,):
        for label, quit_it in ways + [("red button with About open", lambda p: (send(p, "key code 122"), time.sleep(0.8), ways[2][1](p)))]:
            prepare(PLAY)
            pid = launch(quiet=True)
            press(pid, "Left", quiet=True)
            g = press(pid, "Up", quiet=True)
            quit_it(pid)
            log("%s: closed %s; saved %s" % (label, gone(pid), short(g)))
            stop_all()
            pid = launch(quiet=True)
            if label == "Command+q":
                shot("opened-after-" + re.sub(r"\W+", "-", label))
            log("   first key after opening again goes on from the saved game:")
            press(pid, "Right")


def s16():
    step("S16", "stopped during play")
    for i in range(6):
        prepare(PLAY)
        pid = launch(quiet=True, wait=1)
        to_front(pid)
        keys = quick_keys([random.choice((123, 125, 124, 126)) for _ in range(400)], 5)
        time.sleep(0.5 + 0.17 * i)
        run(["kill", "-KILL", str(pid)], quiet=True)
        keys.kill()
        gone(pid)
        g = parse(text_now())
        log("%d: file is a game: %s; went on from the prepared game: %s; %s; files: %s" % (
            i + 1, bool(g), text_now() != PLAY, short(g), sorted(os.listdir(DATA))))
        if g and i < 3:
            pid = launch(quiet=True)
            key = next((k for k in ("Left", "Down", "Right", "Up") if moves(g, WAY[k])), None)
            if key:
                press(pid, key)
            else:
                log("   no move was left: a new game is expected")
                press_until_saved(pid)
            shot("opened-after-stop-%d" % (i + 1))


DAMAGED = [("empty", b""), ("other text", b"rubbish"), ("cut short", b"2048 1 5000 100 0 2 4 8"),
           ("a tile with 3", b"2048 1 5000 100 0 3 4 8 2 0 0 0 0 0 0 0 0 0 0 0 0"), ("binary", b"\xff\xfe\x00\x01"),
           ("later format", b"2048 2 5000 100 0 2 4 8 2 0 0 0 0 0 0 0 0 0 0 0 0"),
           ("line end behind the game", PLAY.encode() + b"\r\n")]


def s17():
    step("S17", "a saved game that is damaged")
    item("MAC-8", "damaged saved games: window at start, folder afterwards")
    for turn in (1, 2):
        for label, content in DAMAGED:
            if turn == 2 and label not in ("other text", "a tile with 3", "cut short"):
                continue
            log("--- %s: %r" % (label, content))
            prepare(content)
            pid = launch(errors=True, quiet=True)
            if turn == 1 and label in ("empty", "other text", "cut short", "a tile with 3"):
                shot("damaged-" + label.replace(" ", "-"))
            press_until_saved(pid)
            folder()
            with open(ERRORS) as f:
                log("  stderr: %r" % f.read()[:400])
    item("MAC-8", "two damaged files one after the other")
    prepare(b"first damaged")
    pid = launch(errors=True, quiet=True)
    press_until_saved(pid)
    stop_all()
    with open(GAME, "wb") as f:
        f.write(b"second damaged")
    pid = launch(errors=True, quiet=True)
    shot("damaged-second")
    press_until_saved(pid)
    folder()
    stop_all()
    item("MAC-8", "the line about the saved game, through --headless")
    for label, content in (("other text", b"rubbish"), ("good game", PLAY.encode())):
        data = os.path.join(WORK, "headless-" + label.replace(" ", "-"))
        shutil.rmtree(data, ignore_errors=True)
        os.makedirs(data)
        with open(os.path.join(data, "game.txt"), "wb") as f:
            f.write(content)
        headless(["", "open", "notice"], data)
    log("--- a file of 5 million digits")
    prepare(b"7" * 5000000)
    pid = launch(errors=True, quiet=True)
    press_until_saved(pid)
    log("  files: %s" % [(os.path.basename(p), os.path.getsize(p)) for p in sorted(glob.glob(os.path.join(DATA, "*")))])
    log("--- a folder with the name game.txt")
    prepare(None)
    os.makedirs(GAME)
    pid = launch(errors=True, quiet=True)
    if pid:
        press_until_saved(pid)
    shot("game-txt-is-a-folder")
    folder()
    with open(ERRORS) as f:
        log("  stderr: %r" % f.read()[:400])


def cannot_save(label, pid):
    old = text_now()
    for key in ("Left", "Up", "Left", "Down"):
        send(pid, "key code %d" % CODES[key])
        time.sleep(0.5)
    shot("cannot-save-" + label)
    log("%s: file same as before: %s; windows %s" % (label, text_now() == old, [w[2:6] for w in windows(pid)]))
    with open(ERRORS) as f:
        log("  stderr: %r" % f.read()[:700])
    send(pid, 'keystroke "q" using {command down}')
    log("  closed with Command+q: %s" % gone(pid))


def s18():
    step("S18", "the game cannot be saved: folder without write permission, full disk")
    item("MAC-3", "folder without write permission (pictures after four keys)")
    for turn in (1, 2):
        prepare(PLAY)
        pid = launch(errors=True, quiet=True)
        os.chmod(DATA, 0o555)
        cannot_save("folder-%d" % turn, pid)
        launch(quiet=True)
        shot("cannot-save-folder-%d-opened-again" % turn)
        stop_all()
        os.chmod(DATA, 0o755)
    item("MAC-3", "the line about saving, through --headless, folder without write permission")
    data = os.path.join(WORK, "headless-readonly")
    shutil.rmtree(data, ignore_errors=True)
    os.makedirs(data)
    with open(os.path.join(data, "game.txt"), "w") as f:
        f.write(PLAY)
    os.chmod(data, 0o555)
    headless(["", "open", "key Left 0 0 0 0 0 0", "write", "notice"], data)
    os.chmod(data, 0o755)
    item("MAC-3", "full disk (pictures after four keys)")
    image = os.path.join(WORK, "small")
    run(["hdiutil", "create", "-size", "2m", "-fs", "HFS+", "-volname", "small", image], limit=60)
    at = os.path.join(WORK, "small-mnt")
    os.makedirs(at, exist_ok=True)
    run(["hdiutil", "attach", "-nobrowse", "-mountpoint", at, image + ".dmg"], limit=60)
    if os.path.ismount(at):
        for turn in (1, 2):
            prepare(None)
            for f in glob.glob(os.path.join(at, "*")):
                os.remove(f)
            os.makedirs(os.path.dirname(DATA), exist_ok=True)
            os.symlink(at, DATA)
            with open(GAME, "w") as f:
                f.write(PLAY)
            size, written = 65536, 0
            with open(os.path.join(at, "filler"), "ab", buffering=0) as f:
                while size >= 1 and written < 8000000:
                    try:
                        written += f.write(b"x" * size)
                    except OSError:
                        size //= 2
            run(["df", "-k", at])
            pid = launch(errors=True, quiet=True)
            cannot_save("full-disk-%d" % turn, pid)
            log("  files: %s" % sorted(os.listdir(at)))
            launch(quiet=True)
            shot("cannot-save-full-disk-%d-opened-again" % turn)
            stop_all()
        clean_data()
        run(["hdiutil", "detach", "-force", at], limit=60)


def s19():
    step("S19", "two copies at the same time")
    item("FIRST", "two copies with open -n")
    for turn in (1, 2):
        prepare(PLAY)
        a = launch(quiet=True)
        try:
            b = launch(new=True, quiet=True)
        except NoWindow:
            b = None
        log("pids %s %s; windows %s %s" % (a, b, main_window(a), main_window(b)))
        if not a or not b or a == b:
            log("no second copy")
            continue
        if turn == 1:
            shot("two-copies")
        start = parse(PLAY)
        ga = press(a, "Left", before=start)
        gb = press(b, "Up", before=start)
        ga = press(a, "Down", before=ga)
        log("file after the first copy moved last: the first copy's game: %s" % (parse(text_now()) == ga))
        gb = press(b, "Left", before=gb)
        log("file after the second copy moved last: the second copy's game: %s" % (parse(text_now()) == gb))
        stop_all()
        log("files: %s" % sorted(os.listdir(DATA)))
    log("open -a with one copy running:")
    prepare(PLAY)
    launch(quiet=True)
    run(["open", "-a", APP])
    time.sleep(2)
    log("copies running: %d" % len(pids()))


def s20():
    step("S20", "use of the processor while nothing happens, memory, network")
    item("FIRST", "processor at rest, network")
    for label, start in (("game", PLAY), ("message", WIN)):
        prepare(start)
        pid = launch(quiet=True)
        if label == "message":
            press(pid, "Left", quiet=True)
        time.sleep(5)
        for i in (1, 2) if label == "game" else (1,):
            a, t = cpu_seconds(pid), time.monotonic()
            time.sleep(15)
            b, u = cpu_seconds(pid), time.monotonic()
            log("%s: processor time %.2f s -> %.2f s in %.1f s = %.2f %%" % (label, a, b, u - t, 100 * (b - a) / (u - t)))
        log("memory:", memory(pid))
    run(["lsof", "-nP", "-a", "-i", "-p", str(pid)])
    run(["top", "-l", "2", "-s", "2", "-pid", str(pid), "-stats", "pid,command,cpu,mem,threads,idlew"], lines=60)


def s21():
    step("S21", "window: size, move, minimise, hide, full screen")
    item("MAC-12", "window size: ask for 900 x 900 and 300 x 300, drag the corner, zoom, full screen")
    prepare(PLAY)
    pid = launch()
    one = 'tell application "System Events" to tell (first process whose unix id is %d) to ' % pid
    log("window:", main_window(pid))
    for size in ("{900, 900}", "{300, 300}"):
        osa(one + "set size of window 1 to " + size, quiet=False)
        time.sleep(0.5)
        log("window after asking for %s: %s" % (size, main_window(pid)))
    w = main_window(pid)
    if w:
        run([HELPER, "drag"] + [str(v) for v in (w[0] + w[2] - 1, w[1] + w[3] - 1, w[0] + w[2] + 80, w[1] + w[3] + 50)], quiet=True)
        log("window after dragging its corner:", main_window(pid))
    osa(one + "get {subrole, enabled} of buttons of window 1", quiet=False)
    osa(one + "set position of window 1 to {20, 40}", quiet=False)
    time.sleep(0.5)
    log("window after moving it (control):", main_window(pid))
    new_game(pid, "New Game after moving", lambda: click(pid, NEW_GAME), 5000)
    for how, show in (("minimised", lambda: osa(one + 'set value of attribute "AXMinimized" of window 1 to true')),
                      ("hidden", lambda: send(pid, 'keystroke "h" using {command down}'))):
        show()
        time.sleep(2)
        log("%s: window on the screen: %s" % (how, main_window(pid)))
        run(["open", "-a", APP], quiet=True)
        time.sleep(2)
        log("after opening the app again: window %s" % (main_window(pid),))
        shot(how + "-and-back")
        press_until_saved(pid)
    log("About while minimised:")
    osa(one + 'set value of attribute "AXMinimized" of window 1 to true')
    time.sleep(1.5)
    osa(menu(pid, NAME, "About " + NAME))
    time.sleep(1.5)
    log("windows:", [w[2:6] for w in windows(pid)])
    run(["open", "-a", APP], quiet=True)
    time.sleep(2)
    log("windows after opening the app again:", [w[2:6] for w in windows(pid)])
    shot("about-while-minimised-after")
    unchanged(pid, "first key Left", lambda: send(pid, "key code 123"))
    press_until_saved(pid)
    osa(one + 'set value of attribute "AXFullScreen" of window 1 to true', quiet=False)
    time.sleep(2)
    log("window after asking for full screen:", main_window(pid))
    shot("asked-for-full-screen")


def s22():
    step("S22", "command line")
    item("MAC-7", "options --help, -h, unknown options, a file name")
    program = os.path.join(APP, "Contents", "MacOS", PROGRAM)
    prepare(PLAY)
    cases = [(["--version"], None), (["-v"], None), (["--help"], None), (["-h"], None), (["--version", "extra"], None),
             (["--unknown"], None), (["some file.txt"], None), (["--headless"], b""),
             (["--headless"], (PAIRS + "\nkey Left 0 0 0 0 0 0\nkey Right 0 5 0 0 0 0\n").encode())]
    for words, feed in cases:
        log("$ Lean2048 " + " ".join(words) + (" (with %d bytes of input)" % len(feed) if feed is not None else ""))
        try:
            p = subprocess.Popen([program] + words, stdin=subprocess.PIPE if feed is not None else subprocess.DEVNULL,
                                 stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        except OSError as e:
            log("  not started: %s" % e)
            continue
        seen = None
        try:
            out, err = p.communicate(feed, timeout=4)
            code = p.returncode
        except subprocess.TimeoutExpired:
            seen = main_window(p.pid)
            if words == ["--help"]:
                shot("option-help")
            p.terminate()
            try:
                out, err = p.communicate(timeout=5)
            except subprocess.TimeoutExpired:
                p.kill()
                out, err = p.communicate()
            code = "still running after 4 s"
        log("  stdout %r\n  stderr %r\n  exit=%s; window %s" % (out.decode("utf-8", "replace")[:700],
                                                                  err.decode("utf-8", "replace")[:300], code, seen))
    log("saved game same as before: %s" % (text_now() == PLAY))


def s23():
    step("S23", "other screen sizes")
    item("MAC-4", "screen 1600 x 900 and others: window place and the free part of the screen")
    _, listed = run([HELPER, "modes"], quiet=True)
    sizes = {tuple(int(x) for x in row.split()[:2]) for row in listed.split("\n") if len(row.split()) >= 2}
    for w, h in ((1440, 900), (1600, 900), (800, 600), (1920, 1080)):
        if (w, h) not in sizes:
            log("%d x %d: not offered by this screen" % (w, h))
            continue
        if late(800):
            return
        prepare(PLAY)
        mode = subprocess.Popen([HELPER, "setmode", str(w), str(h)], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                stderr=subprocess.DEVNULL)
        time.sleep(3.5)
        run([HELPER, "display"])
        run(["osascript", "-l", "JavaScript", "-e", VISIBLE])
        pid = launch()
        shot("screen-%dx%d" % (w, h))
        if pid:
            press(pid, "Left")
            new_game(pid, "button New Game", lambda: click(pid, NEW_GAME), 5000)
        stop_all()
        mode.terminate()
        mode.wait()
        time.sleep(2.5)
    run([HELPER, "display"])


def s24():
    step("S24", "pictures of high tiles and scores")
    for label, start in STORE + (("all-colours", GLOW), ("highest-tiles", BIG)):
        prepare(start)
        pid = launch(wait=3)
        shot(label)
        if label.startswith("store"):
            continue
        press(pid, "Right" if label == "all-colours" else "Down")
        time.sleep(0.5)
        shot(label + "-after-a-move")


def s25():
    step("S25", "removal and what is left")
    item("FIRST", "removal")
    prepare(PLAY)
    try:
        pid = launch()
        press(pid, "Left", quiet=True)
        code, _ = osa('tell application "%s" to quit' % NAME, limit=8, quiet=False)
        log("closed by the quit event: %s" % gone(pid))
        others()
        shot("after-quit-event")
    except NoWindow as e:
        log("quit event not tried: %s" % e)
    stop_all()
    bundle = "?"
    try:
        with open(os.path.join(APP, "Contents", "Info.plist"), "rb") as f:
            bundle = plistlib.load(f)["CFBundleIdentifier"]
    except (OSError, KeyError, ValueError):
        pass
    run(["rm", "-rf", APP])
    time.sleep(1)
    run(["find", os.path.join(HOME, "Library"), "-newer", os.path.join(WORK, "marker"), "(", "-iname", "*2048*", "-o",
         "-iname", "*" + bundle + "*", ")", "-not", "-path", "*/CloudStorage/*"], limit=60)
    run(["defaults", "read", bundle])
    folder()
    step("S26", "system reports about the app")
    for place in (os.path.join(HOME, "Library", "Logs", "DiagnosticReports"), "/Library/Logs/DiagnosticReports"):
        found = sorted(glob.glob(os.path.join(place, "*2048*")))
        log(place.replace(HOME, "~"), [os.path.basename(f) for f in found])
        for f in found[:3]:
            with open(f, errors="replace") as a, open(os.path.join(OUT, os.path.basename(f)), "w") as b:
                b.write(plain(a.read()))
    run(["log", "show", "--last", "18m", "--style", "compact", "--predicate",
         'process == "Lean2048" AND messageType >= 16'], limit=60, lines=40)
    clean_data()


STEPS = (s01, s02, s03, s04, s05, s06, s06b, s22, s10, s08, s07, s13, s09, s18, s17, s23, s15, s14, s21, s24, s12, s19, s20)


def main():
    last = sys.argv[1:] == ["last"]   # the removal is a run of its own, so that it always happens
    if last:
        shots[0] = 200
    for each in (s25,) if last else STEPS:
        if not last and time.monotonic() - T0 > 830:
            log("\n=== %s left out: no time" % each.__name__.upper())
            continue
        counts.clear()
        try:
            each()
        except NoWindow as e:
            log("step stopped: %s" % e)
        except Exception:
            log("step stopped:\n" + traceback.format_exc())
        if counts:
            log("counts:", counts)
    log("\ntime used: %d s" % (time.monotonic() - T0))


if __name__ == "__main__":
    main()
