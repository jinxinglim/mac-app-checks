#!/usr/bin/env python3
"""Builds lean-gtk from source on macOS as docs/tutorial.md describes, makes the tutorial's programs and a board with
one control of each kind, uses them with made key presses and clicks, and writes down what they show."""
import glob
import os
import re
import shutil
import signal
import subprocess
import sys
import threading
import time
import traceback

OUT, WORK, JOB = os.environ["OUT"], os.environ["WORK"], os.environ["JOBDIR"]
HOME = os.path.expanduser("~")
HELPER = os.path.join(WORK, "bin", "helper")
LIB = os.path.join(WORK, "lean-gtk")          # the two folders side by side, as in the tutorial
BOOK = os.path.join(WORK, "notebook")
REPO = "https://github.com/Beneficial-AI-Foundation/lean-gtk"
PIN = "ec6d5ed704dc84cfdf031067973e1f658593cac9"
T0 = time.monotonic()
END = 1980
os.environ["PATH"] = os.path.join(HOME, ".elan", "bin") + ":" + os.environ["PATH"]


def now():
    return time.monotonic() - T0


def log(*words):
    print(" ".join(str(w) for w in words).replace(HOME, "~"), flush=True)


def step(name, title):
    log("\n=== %s %s [%d s]" % (name, title, now()))


def kill_tree(p):
    for s in (signal.SIGTERM, signal.SIGKILL):
        try:
            os.killpg(p.pid, s)
        except (OSError, ProcessLookupError):
            return
        time.sleep(1)


def run(words, limit=30, lines=40, quiet=False, cwd=None, env=None, name=None, tail=False):
    """Run a command in a process group of its own, print output and exit code; return (code, output)."""
    if not quiet:
        log("$ " + (words if isinstance(words, str) else " ".join(words)))
    start = time.monotonic()
    limit = max(5, min(limit, END + 20 - now()))
    path = os.path.join(OUT, "logs", (name or "last") + ".txt")
    e = dict(os.environ)
    e.update(env or {})
    try:
        with open(path, "wb") as f:
            p = subprocess.Popen(words, shell=isinstance(words, str), stdin=subprocess.DEVNULL, stdout=f, stderr=subprocess.STDOUT,
                                 cwd=cwd, env=e, start_new_session=True)
            try:
                code = p.wait(limit)
            except subprocess.TimeoutExpired:
                kill_tree(p)
                code = "stopped after %d s" % limit
    except OSError as x:
        code = "not started: %s" % x
    with open(path, "rb") as f:
        text = f.read().decode("utf-8", "replace").rstrip()
    if not quiet:
        rows = text.split("\n") if text else []
        shown = rows[-lines:] if tail else rows[:lines]
        if tail and len(rows) > lines:
            log("  ... %d lines before" % (len(rows) - lines))
        for r in shown:
            log("  " + r[:500])
        if not tail and len(rows) > lines:
            log("  ... %d more lines" % (len(rows) - lines))
        log("exit=%s time=%.1f s" % (code, time.monotonic() - start))
    return code, text


def osa(script, limit=15, quiet=True):
    code, text = run(["osascript", "-e", script], limit=limit, quiet=True)
    if code != 0:
        log("  (script exit=%s %s | %s)" % (code, text[:200], " ".join(script.split())[-120:]))
    elif not quiet:
        log("  " + text[:1500])
    return code, text


shots = [0]


def shot(name):
    shots[0] += 1
    file = "%03d-%s.png" % (shots[0], name)
    code, _ = run(["screencapture", "-x", os.path.join(OUT, file)], limit=15, quiet=True)
    log("picture %s exit=%s" % (file, code))


# ---------------------------------------------------------------- windows, keys, pointer
def windows(pid=None):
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


class App:
    """A program started from a shell, as the tutorial does; size is that of its content."""

    def __init__(self, path, size, env=None):
        self.path, self.name, self.size, self.bar = path, os.path.basename(path), size, 0
        self.log = os.path.join(OUT, "logs", "run-%s-%d.txt" % (self.name, int(now())))
        e = dict(os.environ)
        e.update(env or {})
        start = time.monotonic()
        self.file = open(self.log, "wb")
        self.p = subprocess.Popen([path], stdin=subprocess.DEVNULL, stdout=self.file, stderr=subprocess.STDOUT, cwd=os.path.dirname(path), env=e)
        self.pid = self.p.pid
        while time.monotonic() - start < 20 and self.p.poll() is None and not self.place():
            time.sleep(0.03)
        w = self.place()
        log("started %s: window after %.2f s, place %s, ended: %s" % (self.name, time.monotonic() - start, w, self.p.poll()))
        if w:
            self.bar = w[3] - size[1]
            log("  content expected %dx%d, window %dx%d, title bar %d" % (size[0], size[1], w[2], w[3], self.bar))
        time.sleep(1)
        self.front()

    def place(self):
        mine = [w for w in windows(self.pid) if w[1] == 0 and w[5] > 60]
        return max(mine, key=lambda w: w[5] * w[4])[2:6] if mine else None

    def alive(self):
        return self.p.poll() is None

    def front(self):
        osa('tell application "System Events" to set frontmost of (first process whose unix id is %d) to true' % self.pid)
        time.sleep(0.3)

    def at(self, x, y):
        w = self.place() or (0, 0, 0, 0)
        return (w[0] + x, w[1] + self.bar + y)

    def click(self, x, y):
        run([HELPER, "click", "%.1f" % self.at(x, y)[0], "%.1f" % self.at(x, y)[1]], quiet=True)
        time.sleep(0.25)

    def drag(self, x0, y0, x1, y1):
        a, b = self.at(x0, y0), self.at(x1, y1)
        run([HELPER, "drag"] + ["%.1f" % v for v in a + b], quiet=True)
        time.sleep(0.3)

    def tell(self, what, quiet=True, limit=15):
        return osa('tell application "System Events" to tell (first process whose unix id is %d)\n%s\nend tell' % (self.pid, what), quiet=quiet, limit=limit)

    def output(self):
        with open(self.log, "rb") as f:
            text = f.read().decode("utf-8", "replace").strip()
        log("  output of %s: %s" % (self.name, text[:1500] or "(nothing)"))

    def wait(self, how, limit=10):
        start = time.monotonic()
        try:
            code = self.p.wait(limit)
            log("%s: ended after %.2f s, exit=%s" % (how, time.monotonic() - start, code))
        except subprocess.TimeoutExpired:
            log("%s: still running after %d s" % (how, limit))
            run(["sample", str(self.pid), "1", "-mayDie"], limit=20, lines=60, name="sample-%s" % self.name)
            shot("still-running-%s" % self.name)
            self.p.kill()
            self.p.wait()
        self.output()

    def stop(self):
        if self.alive():
            self.p.kill()
            self.p.wait()


def keys(what):
    osa('tell application "System Events" to %s' % what)
    time.sleep(0.25)


def text(s):
    run([HELPER, "text", s], quiet=True, limit=30)
    time.sleep(0.3)


def pb(s=None):
    if s is None:
        return subprocess.run(["pbpaste"], stdout=subprocess.PIPE, timeout=10).stdout.decode("utf-8", "replace")
    subprocess.run(["pbcopy"], input=s.encode(), timeout=10)


def usage(app, label, seconds=8):
    def cpu():
        _, t = run(["ps", "-o", "cputime=", "-p", str(app.pid)], quiet=True)
        v = 0.0
        for part in t.strip().replace("-", ":").split(":"):
            try:
                v = v * 60 + float(part)
            except ValueError:
                return -1
        return v
    a = cpu()
    time.sleep(seconds)
    b = cpu()
    _, rss = run(["ps", "-o", "rss=", "-p", str(app.pid)], quiet=True)
    log("%s: CPU time %.2f s in %d s, resident memory %s KB" % (label, b - a, seconds, rss.strip()))


def late(limit):
    if now() > limit:
        log("left out: no time (%d s)" % now())
        return True
    return False


built = {}


def make(source, target):
    """The tutorial's command: run from the lean-gtk folder."""
    out = os.path.join(BOOK, target)
    code, _ = run(["scripts/macos-lean.sh", "--driver", os.path.relpath(source, LIB), os.path.relpath(out, LIB)], cwd=LIB, limit=400,
                  name="make-" + target, tail=True, lines=15)
    built[target] = code == 0 and os.path.exists(out)
    log("made %s: %s, %s bytes" % (target, built[target], os.path.getsize(out) if os.path.exists(out) else "-"))
    return built[target]


# ---------------------------------------------------------------- the steps
def s01():
    step("S01", "system")
    for c in (["sw_vers"], ["uname", "-m"], ["sysctl", "-n", "hw.ncpu", "hw.memsize", "machdep.cpu.brand_string"], ["df", "-h", "/tmp"], ["xcode-select", "-p"],
              ["xcrun", "--sdk", "macosx", "--show-sdk-version"], ["cc", "--version"], ["python3", "--version"], ["git", "--version"], ["which", "elan"],
              [HELPER, "display"]):
        run(c, lines=6)
    run(["defaults", "read", "-g", "ApplePressAndHoldEnabled"])
    run(["defaults", "read", "com.apple.HIToolbox", "AppleSelectedInputSources"])
    shot("desktop")


def s02():
    step("S02", "elan and the repository")
    run("curl https://elan.lean-lang.org/elan-init.sh -sSf | sh -s -- -y --default-toolchain none", limit=120, name="elan")
    if not os.path.exists(os.path.join(HOME, ".elan", "bin", "lake")):
        run("curl -sSfL https://github.com/leanprover/elan/releases/latest/download/elan-aarch64-apple-darwin.tar.gz -o %s/elan.tgz && tar -xzf %s/elan.tgz -C %s && "
            "%s/elan-init -y --default-toolchain none" % ((WORK,) * 4), limit=120, name="elan2")
    run(["elan", "--version"])
    run(["git", "clone", REPO, LIB], limit=180)
    run(["git", "checkout", "--detach", PIN], cwd=LIB, lines=4)
    code, head = run(["git", "rev-parse", "HEAD"], cwd=LIB)
    log("CONTROL commit is the one asked for: %s" % (head.strip() == PIN))
    os.makedirs(BOOK, exist_ok=True)
    for f in glob.glob(os.path.join(JOB, "tut", "*")) + glob.glob(os.path.join(JOB, "prog", "*")):
        shutil.copy(f, BOOK)
    shutil.copy(os.path.join(LIB, "lean-toolchain"), BOOK)
    shutil.copy(os.path.join(BOOK, "Main6.lean"), os.path.join(BOOK, "Main.lean"))
    run(["lean", "--version"], cwd=LIB, limit=300)


def s03():
    step("S03", "build: what the macOS script links (the library as an archive)")
    # The control in TextEdit needs no library, so it runs while the first files compile.
    done = []
    side = threading.Thread(target=lambda: done.append(s08()))
    side.start()
    code, _ = run(["lake", "build", "LeanGtk:static"], cwd=LIB, limit=1560, name="lake-build-static", tail=True, lines=8)
    side.join(60)
    if code != 0:
        run(["lake", "build", "LeanGtk:static"], cwd=LIB, limit=300, name="lake-build-static-2", tail=True, lines=30)
    run("ls -la .lake/build/lib/*.a; du -sh .lake", cwd=LIB)


def s04():
    step("MAC-HELLO", "tutorial step 1: Mac.lean, the literal command")
    if not make(os.path.join(BOOK, "Mac.lean"), "hello"):
        return
    exe = os.path.join(BOOK, "hello")
    run(["file", exe])
    run("otool -l '%s' | grep -A4 LC_BUILD_VERSION; otool -L '%s'; codesign -dv '%s'" % (exe, exe, exe), lines=30)
    for turn in (1, 2):
        log("-- start %d" % turn)
        a = App(exe, (420, 480))
        shot("hello-%d" % turn)
        if turn == 1:
            a.tell("get name of every menu bar item of menu bar 1", quiet=False)
            a.tell("get name of every menu item of menu 1 of menu bar item 2 of menu bar 1", quiet=False)
            a.tell("get {name, position, size} of every window", quiet=False)
            a.tell("click menu item 1 of menu 1 of menu bar item 2 of menu bar 1")
            time.sleep(1.5)
            shot("hello-about")
            a.tell("get name of every window", quiet=False)
            keys('keystroke "w" using command down')
            a.front()
            usage(a, "idle")
            keys('keystroke "h" using command down')
            time.sleep(1)
            log("after Command+H, visible window: %s" % (a.place(),))
            a.front()
            time.sleep(1)
            log("after coming back: %s" % (a.place(),))
            keys('keystroke "q" using command down')
            a.wait("Command+Q")
        else:
            a.tell('click (first button of window 1 whose subrole is "AXCloseButton")')
            a.wait("close button")


def s05():
    step("MAC-CHECK", "CONTROL tutorial step 7: lake exe check, without a window")
    run(["lake", "exe", "check"], cwd=BOOK, limit=300, name="check", tail=True, lines=10)
    f = os.path.join(BOOK, "notebook.png")
    if os.path.exists(f):
        shutil.copy(f, os.path.join(OUT, "check-notebook.png"))
        run(["shasum", "-a", "256", f])


FIELD, ADD, DARK = (180, 81), (376, 81), (358, 37)


def book(target, turn, deep):
    a = App(os.path.join(BOOK, target), (420, 480))
    if not a.place():
        a.output()
        a.stop()
        return
    n = "%s-%d" % (target, turn)
    log("typing 360 and Add")
    a.click(*FIELD)
    text("360")
    a.click(*ADD)
    time.sleep(1)
    shot(n + "-360")
    log("clipboard: 91 is put there by pbcopy, then Command+V in the field")
    pb("91")
    a.click(*FIELD)
    keys('keystroke "v" using command down')
    time.sleep(0.8)
    shot(n + "-after-paste")
    log("typing 2024, Command+A, Command+C; pbpaste")
    keys('keystroke "a" using command down')
    text("2024")
    keys('keystroke "a" using command down')
    keys('keystroke "c" using command down')
    time.sleep(0.5)
    shot(n + "-2024-selected")
    log("pbpaste gives %r (it was '91' before the copy)" % pb())
    keys('keystroke "x" using command down')
    time.sleep(0.5)
    shot(n + "-after-cut")
    log("pbpaste after Command+X gives %r" % pb())
    keys('keystroke "z" using command down')
    time.sleep(0.4)
    shot(n + "-after-undo")
    if deep:
        keys('keystroke "a" using command down')
        text("9223372036854775783")
        a.click(*ADD)
        time.sleep(0.5)
        log("typing while the program computes")
        a.click(*FIELD)
        text("97")
        shot(n + "-computing")
        a.click(*ADD)
        time.sleep(1.2)
        shot(n + "-97-added")
        a.click(*DARK)
        time.sleep(0.6)
        shot(n + "-dark")
        log("window made larger and smaller")
        for size in ((700, 640), (230, 200), (420, 508)):
            a.tell("set size of window 1 to {%d, %d}" % size)
            time.sleep(0.8)
            log("  asked %s, window %s" % (size, a.place()))
            shot(n + "-size-%d" % size[0])
        end = time.monotonic() + 45
        while time.monotonic() < end:
            time.sleep(5)
        shot(n + "-45-s-later")
        log("removing the first row")
        a.click(382, 129)
        time.sleep(0.8)
        shot(n + "-row-removed")
        a.tell("get {role, name} of every UI element of window 1", quiet=False)
    else:
        keys('keystroke "a" using command down')
        text("9223372036854775783")
        a.click(*ADD)
        time.sleep(0.3)
        a.tell("get {role, name} of every UI element of window 1", quiet=False)
        log("closing while the program computes")
    keys('keystroke "q" using command down')
    a.wait("Command+Q", 40)


def s06():
    step("MAC-BOOK", "tutorial step 6 as one file with the main of step 1")
    if make(os.path.join(BOOK, "Mac6.lean"), "factors"):
        book("factors", 1, True)
    step("MAC-BOOK-STATS", "the same program, which prints its statistics at the end")
    if make(os.path.join(BOOK, "Mac6Stats.lean"), "factorstats"):
        book("factorstats", 1, False)
        book("factorstats", 2, False)


def s07():
    step("MAC-BOOK-SERVICES", "CONTROL the same program with services := {pasteboard := true, accessibility := true}")
    if make(os.path.join(BOOK, "Mac6Services.lean"), "factorservices"):
        book("factorservices", 1, False)
        book("factorservices", 2, False)


ACCENTS = "Grüße é ñ 日本 🙂 שלום"


def accents_option():
    run([HELPER, "combo", "14", "4"], quiet=True)
    time.sleep(0.2)
    run([HELPER, "combo", "14", "0"], quiet=True)
    time.sleep(0.4)


def s08():
    step("MAC-TEXTEDIT", "CONTROL the same input in TextEdit")
    f = os.path.join(WORK, "control.txt")
    open(f, "w").close()
    run(["open", "-a", "TextEdit", f])
    time.sleep(3)

    def value():
        return osa('tell application "System Events" to tell process "TextEdit" to get value of text area 1 of scroll area 1 of window 1')[1]
    accents_option()
    log("Option+E, E: %r" % value())
    text(ACCENTS)
    log("Unicode key events: %r" % value())
    keys('keystroke "é"')
    log("keystroke: %r" % value())
    keys('keystroke "a" using command down')
    pb(ACCENTS)
    keys('keystroke "v" using command down')
    log("after Command+V: %r" % value())
    run([HELPER, "hold", "0", "20"], quiet=True)
    time.sleep(0.6)
    log("the A key held for a second: %r" % value())
    shot("textedit")
    run(["pkill", "-9", "-x", "TextEdit"], quiet=True)


LINE, NOTE, SECRET, PRESS, DROP = (250, 80), (250, 115), (250, 150), (341, 190), (210, 251)


class Board(App):
    def __init__(self, turn, exe):
        self.record = os.path.join(OUT, "logs", "board-%s.log" % turn)
        self.seen = 0
        super().__init__(exe, (440, 420), {"BOARD_LOG": self.record})

    def news(self, label, wait=0.5):
        time.sleep(wait)
        try:
            with open(self.record, encoding="utf-8", errors="replace") as f:
                rows = f.read().split("\n")[:-1]
        except OSError:
            rows = []
        new, self.seen = rows[self.seen:], len(rows)
        log("%s -> %s" % (label, " | ".join(new[-12:]) if new else "(no message)"))
        return new

    def panel(self, label, path):
        time.sleep(1.8)
        shot(label)
        keys('keystroke "g" using {command down, shift down}')
        time.sleep(1.2)
        keys('keystroke "%s"' % path)
        time.sleep(0.8)
        keys("key code 36")
        time.sleep(1.2)
        shot(label + "-path")
        keys("key code 36")
        time.sleep(1.2)

    def bar_click(self, title, item=None):
        """Open a menu of the menu bar with the pointer; choose an item with the pointer."""
        _, p = self.tell('get {position, size} of menu bar item "%s" of menu bar 1' % title)
        n = [float(v) for v in re.findall(r"-?\d+", p)]
        if len(n) < 4:
            log("  no place for the menu %s: %s" % (title, p))
            return
        run([HELPER, "click", str(n[0] + n[2] / 2), str(n[1] + n[3] / 2)], quiet=True)
        time.sleep(0.8)
        if item:
            _, p = self.tell('get {position, size} of menu item "%s" of menu 1 of menu bar item "%s" of menu bar 1' % (item, title))
            n = [float(v) for v in re.findall(r"-?\d+", p)]
            shot("menu-%s" % title)
            if len(n) >= 4:
                run([HELPER, "click", str(n[0] + 40), str(n[1] + n[3] / 2)], quiet=True)


def finder_drop(b, turn):
    folder = os.path.join(WORK, "drops%d" % turn)
    os.makedirs(folder, exist_ok=True)
    name = "drop-é-%d.txt" % turn
    with open(os.path.join(folder, name), "w") as f:
        f.write("x")
    b.tell("set position of window 1 to {10, 40}")
    run(["open", folder], quiet=True)
    time.sleep(2.5)
    osa('tell application "System Events" to tell process "Finder"\nset position of window 1 to {540, 60}\nset size of window 1 to {470, 320}\nend tell')
    time.sleep(1)
    _, p = osa('''tell application "System Events" to tell process "Finder"
set r to ""
repeat with e in (entire contents of window 1)
try
set t to ""
try
set t to (name of e) as text
end try
try
if t is "" or t is "missing value" then set t to (value of e) as text
end try
if t starts with "drop-" then
set {x, y} to position of e
set {w, h} to size of e
set r to r & (role of e) & "," & x & "," & y & "," & w & "," & h & ";"
end if
end try
end repeat
return r
end tell''', limit=40)
    log("  the file in the Finder: %s" % p)
    shot("finder-%d" % turn)
    m = re.findall(r"(\w+),(-?\d+),(-?\d+),(\d+),(\d+);", p)
    if m:
        pick = next((x for x in m if x[0] == "AXImage"), m[0])
        x, y, w, h = (int(v) for v in pick[1:])
        start = (x + w / 2, y + min(h / 2, 30))
    else:
        start = (540 + 210, 60 + 110)
        log("  place not found, a guess is used")
    b.news("before the drop")
    for label, spot in (("over the drop area", DROP), ("over the heading, which takes no files", (300, 37))):
        to = b.at(*spot)
        picture = os.path.join(OUT, "during-drag-%d-%s.png" % (turn, "area" if spot == DROP else "heading"))
        run([HELPER, "carry"] + ["%.1f" % v for v in start + to] + ["screencapture -x -C '%s'" % picture], quiet=True, limit=40)
        b.news("a file let go " + label, 1)
        shot("drop-%d" % turn)
    osa('tell application "System Events" to tell process "Finder" to click (first button of window 1 whose subrole is "AXCloseButton")')


def board(turn):
    exe = os.path.join(BOOK, "board")
    b = Board(turn, exe)
    if not b.place():
        b.output()
        b.stop()
        return
    b.news("start")
    shot("board-%d" % turn)
    log("-- text")
    b.click(*LINE)
    accents_option()
    b.news("Option+E, E in Line")
    text(ACCENTS)
    b.news("Unicode key events in Line")
    keys('keystroke "é"')
    b.news("keystroke in Line")
    shot("board-%d-accents" % turn)
    keys('keystroke "a" using command down')
    pb(ACCENTS + "\nsecond line")
    keys('keystroke "v" using command down')
    b.news("Command+V of two lines into Line")
    keys('keystroke "a" using command down')
    keys('keystroke "c" using command down')
    time.sleep(0.4)
    log("Command+C: pbpaste gives %r" % pb())
    keys('keystroke "x" using command down')
    b.news("Command+X")
    keys('keystroke "z" using command down')
    b.news("Command+Z")
    keys('keystroke "z" using {command down, shift down}')
    b.news("Shift+Command+Z")
    pb("plain")
    keys('keystroke "a" using command down')
    keys('keystroke "v" using command down')
    b.news("Command+A, Command+V of 'plain'")
    keys('keystroke "c" using {command down, shift down}')
    b.news("the program's own copy command, Shift+Command+C")
    log("pbpaste gives %r" % pb())
    keys('keystroke "v" using {command down, shift down}')
    b.news("the program's own read command, Shift+Command+V")
    run([HELPER, "hold", "0", "20"], quiet=True)
    b.news("the A key held for a second")
    shot("board-%d-held-key" % turn)
    keys("key code 53")
    log("-- secret")
    b.click(*SECRET)
    text("aé1")
    b.news("text in Secret")
    keys('keystroke "a" using command down')
    pb("before")
    keys('keystroke "c" using command down')
    time.sleep(0.3)
    log("Command+C in Secret: pbpaste gives %r" % pb())
    shot("board-%d-secret" % turn)
    log("-- keys, slider, button")
    keys("key code 48 using shift down")
    keys("key code 48")
    keys("key code 48")
    b.news("Shift+Tab, Tab, Tab")
    keys("key code 124")
    b.news("Right arrow (focus on the slider?)")
    keys("key code 48")
    keys("key code 49")
    b.news("Tab, Space (focus on the button?)")
    shot("board-%d-focus" % turn)
    b.drag(131, 190, 220, 190)
    b.news("slider dragged")
    b.click(*PRESS)
    b.news("button clicked")
    keys("key code 96")
    b.news("F5")
    log("-- menu bar")
    b.tell("get name of every menu bar item of menu bar 1", quiet=False)
    b.tell('get {name, enabled} of every menu item of menu 1 of menu bar item "File" of menu bar 1', quiet=False)
    b.tell('get {name, enabled} of every menu item of menu 1 of menu bar item "Edit" of menu bar 1', quiet=False)
    b.tell('click menu item "Open…" of menu 1 of menu bar item "File" of menu bar 1')
    b.news("File > Open… by script, without key or pointer", 1.5)
    shot("board-%d-open-by-script" % turn)
    keys("key code 53")
    b.news("Escape", 1)
    target = os.path.join(WORK, "choose me %d.txt" % turn)
    open(target, "w").close()
    b.bar_click("File", "Open…")
    b.panel("board-%d-open" % turn, target)
    b.news("File > Open… with the pointer, a .txt file chosen", 1)
    keys('keystroke "o" using command down')
    time.sleep(1.8)
    keys("key code 53")
    b.news("Command+O, Escape", 1)
    keys('keystroke "s" using command down')
    time.sleep(1.8)
    shot("board-%d-save" % turn)
    keys('keystroke "saved%d"' % turn)
    time.sleep(0.4)
    keys("key code 36")
    b.news("Command+S, a name without extension, Return", 1.5)
    shot("board-%d-after-save" % turn)
    keys('keystroke "d" using command down')
    b.panel("board-%d-folder" % turn, WORK)
    b.news("Command+D, a folder chosen", 1)
    shot("board-%d-after-panels" % turn)
    b.tell("click menu item 1 of menu 1 of menu bar item 2 of menu bar 1")
    b.news("About")
    log("-- files dropped from the Finder")
    finder_drop(b, turn)
    b.front()
    log("-- dark mode of the system")
    for on in ("true", "false"):
        osa('tell application "System Events" to tell appearance preferences to set dark mode to %s' % on)
        b.news("dark mode %s" % on, 2)
        shot("board-%d-dark-%s" % (turn, on))
    log("-- accessibility")
    b.tell("get {role, name, value} of every UI element of window 1", quiet=False, limit=30)
    b.tell('get {role, name} of entire contents of window 1', quiet=False, limit=30)
    b.tell('click (first button of (entire contents of window 1) whose name is "Press")', limit=30)
    b.news("the button pressed through accessibility", 1)
    log("-- full screen")
    keys('keystroke "b" using command down')
    b.news("Command+B", 3)
    shot("board-%d-full" % turn)
    log("  window %s" % (b.place(),))
    keys('keystroke "b" using command down')
    b.news("Command+B again", 3)
    log("  window %s" % (b.place(),))
    b.tell('click (first button of window 1 whose subrole is "AXFullScreenButton")')
    b.news("the green button", 3)
    log("  window %s" % (b.place(),))
    b.front()
    keys('keystroke "f" using {control down, command down}')
    b.news("Control+Command+F", 3)
    log("  window %s" % (b.place(),))
    shot("board-%d-after-full" % turn)
    log("-- minimise, least size")
    b.tell('set value of attribute "AXMinimized" of window 1 to true')
    time.sleep(1.5)
    log("  minimised: %s" % (b.place(),))
    b.tell('set value of attribute "AXMinimized" of window 1 to false')
    time.sleep(1.5)
    b.tell("set size of window 1 to {100, 100}")
    time.sleep(0.8)
    log("  asked 100x100, least content 300x260: %s" % (b.place(),))
    shot("board-%d-least" % turn)
    b.tell("set size of window 1 to {440, 448}")
    time.sleep(0.8)
    log("-- several lines")
    b.click(*NOTE)
    text("one")
    keys("key code 36")
    text("two")
    b.news("'one', Return, 'two' in Note")
    shot("board-%d-note" % turn)
    usage(b, "idle", 6)
    b.tell('click (first button of window 1 whose subrole is "AXCloseButton")')
    b.wait("close button")
    b.news("at the end")


def s09():
    step("MAC-BOARD", "a board with one control of each kind, menus, dialogs, drops, appearance, full screen")
    if make(os.path.join(BOOK, "BoardMac.lean"), "board"):
        board_round(1)


def board_round(turn):
    if built.get("board") and not late(2150):
        log("\n=== MAC-BOARD-%d round %d [%d s]" % (turn, turn, now()))
        board(turn)


def s09b():
    board_round(2)


def s10():
    step("MAC-SOUND", "sound: the library's sound board in a macOS window")
    if make(os.path.join(BOOK, "SoundMac.lean"), "soundboard"):
        for turn in (1, 2):
            a = App(os.path.join(BOOK, "soundboard"), (486, 324))
            shot("sound-%d-start" % turn)
            for c in (18, 19, 20, 21, 23, 22):     # keys 1 to 6
                run([HELPER, "keys", "150", str(c)], quiet=True)
            a.click(300, 226)
            time.sleep(1)
            shot("sound-%d-drone" % turn)
            a.click(430, 291)
            time.sleep(0.5)
            shot("sound-%d-stopped" % turn)
            keys('keystroke "q" using command down')
            a.wait("Command+Q", 15)


def s11():
    step("MAC-SOUND-SCRIPT", "scripts/macos-sound.sh")
    run(["scripts/macos-sound.sh"], cwd=LIB, limit=240, name="macos-sound", lines=80, tail=True)


def s12():
    step("MAC-SMOKE", "scripts/macos-smoke.sh")
    run(["scripts/macos-smoke.sh"], cwd=LIB, limit=300, name="macos-smoke", lines=60, tail=True)
    shot("after-smoke")


def s13():
    step("MAC-MODULES", "docs/migration/nes-lean.md: a macOS program with a module of its own")
    x = os.path.join(WORK, "x")
    os.makedirs(x, exist_ok=True)
    env = {"LEAN_PATH": x}
    run("lake env lean -R '%s' -o %s/Notebook.olean -c %s/Notebook.c '%s/Notebook.lean' && lake env leanc -c %s/Notebook.c -o %s/Notebook.o && "
        "lake env lean -R '%s' -c %s/Root.c '%s/MainModules.lean'" % (BOOK, x, x, BOOK, x, x, BOOK, x, BOOK), cwd=LIB, env=env, limit=120, name="modules-c")
    run('scripts/macos-lean.sh %s/Root.c %s/modular %s/Notebook.o "$(lake query LeanGtk:static)"' % (x, x, x), cwd=LIB, limit=200, name="modules-link")
    if os.path.exists(os.path.join(x, "modular")):
        for turn in (1, 2):
            a = App(os.path.join(x, "modular"), (420, 480))
            shot("modular-%d" % turn)
            keys('keystroke "q" using command down')
            a.wait("Command+Q")


def s14():
    step("MAC-BUILD-ALL", "lake build, the first command of the tutorial for macOS")
    if late(2200):
        return
    code, _ = run(["lake", "build"], cwd=LIB, limit=min(700, END - now() - 30), name="lake-build", tail=True, lines=8)
    exe = os.path.join(LIB, ".lake", "build", "bin", "demo-hello")
    if os.path.exists(exe):
        run([exe], limit=15, env={"DISPLAY": ""})
    run(["lake", "env", "printenv", "DISPLAY"], cwd=LIB, quiet=True)
    run(["git", "status", "--short"], cwd=LIB)
    run("du -sh .lake", cwd=LIB)



def rounds(name, title, body):
    for turn in (1, 2):
        log("\n=== %s-%d %s [%d s]" % (name, turn, title, now()))
        try:
            body(turn)
        except Exception:
            log(traceback.format_exc())


def held(turn):
    """How long the pointer's button is held on a button of the program, against the message that comes."""
    b = Board("held-%d" % turn, os.path.join(BOOK, "board"))
    b.news("start")
    for ms in (20, 50, 100, 150, 200, 300, 400, 600, 1000, 50):
        x, y = b.at(*PRESS)
        run([HELPER, "move", "%.1f" % (x - 60), "%.1f" % (y + 120)], quiet=True)
        _, real = run([HELPER, "press", "%.1f" % x, "%.1f" % y, str(ms)], quiet=True)
        b.news("held %s ms" % real.strip(), 0.7)
    keys('keystroke "q" using command down')
    b.wait("Command+Q")


def held_control():
    step("MAC-HELD-CONTROL", "CONTROL the same presses on a button of AppKit")
    script = os.path.join(WORK, "box.js")
    with open(script, "w") as f:
        f.write(r"""
ObjC.import('Cocoa');
var app = $.NSApplication.sharedApplication; app.setActivationPolicy(0);
var n = 0, win = $.NSWindow.alloc.initWithContentRectStyleMaskBackingDefer($.NSMakeRect(100, 300, 300, 120), 3, 2, false);
win.title = 'Control 0';
ObjC.registerSubclass({name: 'Hit', methods: {'hit:': {types: ['void', ['id']], implementation: function (s) { n++; win.title = 'Control ' + n; }}}});
var target = $.Hit.alloc.init, b = $.NSButton.alloc.initWithFrame($.NSMakeRect(80, 40, 140, 40));
b.title = 'Press'; b.bezelStyle = 1; b.target = target; b.action = 'hit:'; win.contentView.addSubview(b);
win.makeKeyAndOrderFront(null); app.activateIgnoringOtherApps(true); app.run;
""")
    p = subprocess.Popen(["osascript", "-l", "JavaScript", script], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    time.sleep(3)
    w = [x for x in windows(p.pid) if x[1] == 0 and x[5] > 60]
    log("window: %s" % (w,))
    if w:
        x, y = w[0][2] + 150, w[0][3] + w[0][5] - 60
        for ms in (50, 300, 600, 1000):
            _, real = run([HELPER, "press", str(x), str(y), str(ms)], quiet=True)
            time.sleep(0.6)
            _, t = osa('tell application "System Events" to get name of window 1 of (first process whose unix id is %d)' % p.pid)
            log("held %s ms: %s" % (real.strip(), t))
        shot("control-button")
    p.kill()


def quit_request(turn):
    """An app bundle, opened as from the Finder, and the quit request of another program."""
    app = os.path.join(WORK, "Board.app")
    if turn == 1:
        os.makedirs(os.path.join(app, "Contents", "MacOS"), exist_ok=True)
        shutil.copy(os.path.join(BOOK, "board"), os.path.join(app, "Contents", "MacOS", "board"))
        with open(os.path.join(app, "Contents", "Info.plist"), "w") as f:
            f.write('<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">'
                    '<plist version="1.0"><dict><key>CFBundleExecutable</key><string>board</string><key>CFBundleIdentifier</key><string>org.example.board</string>'
                    '<key>CFBundleName</key><string>Board</string><key>CFBundlePackageType</key><string>APPL</string></dict></plist>')
    run(["open", "-a", app])
    time.sleep(4)
    _, before = run(["pgrep", "-f", "Board.app/Contents/MacOS/board"], quiet=True)
    log("running: %s" % before)
    shot("app-%d" % turn)
    start = time.monotonic()
    run(["osascript", "-e", 'tell application "%s" to quit' % app], limit=60)
    for _ in range(50):
        _, after = run(["pgrep", "-f", "Board.app/Contents/MacOS/board"], quiet=True)
        if not after.strip():
            break
        time.sleep(0.1)
    log("still running %.1f s after the request: %r" % (time.monotonic() - start, after))
    run(["pkill", "-9", "-f", "Board.app/Contents/MacOS/board"], quiet=True)
    if turn == 2:
        run(["open", "-a", "TextEdit", os.path.join(BOOK, "lakefile.toml")])
        time.sleep(3)
        log("CONTROL the same request to TextEdit")
        run(["osascript", "-e", 'tell application "TextEdit" to quit'], limit=60)


def rest(turn):
    """What the first run did not reach: a row of a menu with the pointer, a file in the open panel, sizes, the close button."""
    b = Board("rest-%d" % turn, os.path.join(BOOK, "board"))
    b.news("start")
    target = os.path.join(WORK, "choose me %d.txt" % turn)
    open(target, "w").close()
    b.tell("get name of every menu item of menu 1 of menu bar item 5 of menu bar 1", quiet=False)
    b.bar_click("File")
    _, p = b.tell("get {position, size} of menu item 1 of menu 1 of menu bar item 3 of menu bar 1")
    n = [float(v) for v in re.findall(r"-?\d+", p)]
    log("place of the first row: %s" % p)
    if len(n) >= 4:
        run([HELPER, "click", str(n[0] + 40), str(n[1] + n[3] / 2)], quiet=True)
    b.panel("rest-%d-open" % turn, target)
    b.news("File > Open with the pointer, a .txt file chosen", 1)
    b.tell("click menu item 1 of menu 1 of menu bar item 3 of menu bar 1")
    b.news("the same row by a script", 2)
    shot("rest-%d-by-script" % turn)
    keys("key code 53")
    b.news("Escape", 1)
    b.click(*NOTE)
    text("one")
    keys("key code 36")
    text("two")
    b.news("'one', Return, 'two' in Note")
    b.tell('set value of attribute "AXMinimized" of window 1 to true')
    time.sleep(1.5)
    log("  minimised: %s" % (b.place(),))
    b.tell('set value of attribute "AXMinimized" of window 1 to false')
    time.sleep(1.5)
    b.tell("set size of window 1 to {100, 100}")
    time.sleep(0.8)
    log("  asked 100x100, least content 300x260: %s" % (b.place(),))
    shot("rest-%d-least" % turn)
    b.tell("get {role, name} of every UI element of group 1 of window 1", quiet=False, limit=30)
    b.tell('click (first button of window 1 whose subrole is "AXCloseButton")')
    b.wait("close button")
    b.news("at the end")


def speed():
    step("MAC-SPEED", "one function compiled as the script does it, and with the flags of Lake")
    run("lake env lean -R '%s' -c %s/speed.c '%s/Speed.lean' && lake env leanc -c %s/speed.c -o %s/a.o && lake env leanc %s/a.o -o %s/slow && "
        "lake env leanc -O3 -DNDEBUG -c %s/speed.c -o %s/b.o && lake env leanc %s/b.o -o %s/fast" % ((BOOK, WORK, BOOK) + (WORK,) * 8), cwd=LIB, limit=120, name="speed-build")
    for turn in (1, 2):
        for which in ("slow", "fast"):
            run([os.path.join(WORK, which)], limit=120)


for f in (s01, s02, s03):
    try:
        f()
    except Exception:
        log(traceback.format_exc())
speed()
if make(os.path.join(BOOK, "BoardMac.lean"), "board"):
    rounds("MAC-HELD", "a button held for 20 ms to 1 s", held)
    try:
        held_control()
    except Exception:
        log(traceback.format_exc())
    rounds("MAC-QUIT", "a quit request of another program", quit_request)
    rounds("MAC-REST", "menu row, open panel, sizes", rest)
log("\n=== STEPS DONE [%d s]" % now())
