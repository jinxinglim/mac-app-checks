#!/usr/bin/env python3
"""Opens the published LeanNES app and goes through its window, menus and keys; writes down what is on the screen.

The game file is test-program.nes, the test program of the project's release build (one colour, not a game). With a
folder "own" beside the script two more are used: pad8.nes shows one colour per button of the control pad, cycle64.nes
another colour every 64 frames (0.939 changes a second at the speed of the console). Keys and clicks are sent only while
the app is in front, and only programs started here are stopped, by their process number.
"""
import glob
import os
import re
import shutil
import struct
import subprocess
import time
import traceback
import zlib

W, T, OUT, DL = (os.environ[k] for k in ("W", "T", "OUT", "DL"))
LIMIT = float(os.environ.get("WINDOW_LIMIT", "560"))
APPS = os.environ.get("APPS_DIR", "/Applications")
HOME = os.path.expanduser("~")
HELPER = os.path.join(W, "bin", "helper")
NAME = "LeanNES"
APP = os.path.join(APPS, NAME + ".app")
ERRORS = os.path.join(W, "app-stderr.txt")
T0 = time.monotonic()
OWN = os.path.isdir(os.path.join(os.environ["JOBDIR"], "own"))
GAME = os.path.join(T, "pad8.nes" if OWN else "test-program.nes")
MOVING = os.path.join(T, "cycle64.nes" if OWN else "test-program.nes")
current = [None]   # the process number of the app that gets the keys
COLOURS = {"A": (97, 224, 43), "B": (98, 178, 255), "Select": (0, 44, 123), "Start": (176, 48, 42), "Up": (191, 185, 0),
           "Down": (152, 29, 204), "Left": (255, 255, 255), "Right": (98, 98, 98), "none": (0, 0, 0)}
KEYS = [("x", 7, "A"), ("z", 6, "B"), ("Tab", 48, "Select"), ("right Shift", 60, "Select"), ("Return", 36, "Start"),
        ("Enter on the number pad", 76, "Start"), ("Up", 126, "Up"), ("Down", 125, "Down"), ("Left", 123, "Left"),
        ("Right", 124, "Right")]


def log(*words):
    print(" ".join(str(w) for w in words).replace(HOME, "~"), flush=True)


def step(name, title):
    log("\n--- %s %s [%d s]" % (name, title, time.monotonic() - T0))


def run(words, limit=20, lines=40, quiet=False):
    if not quiet:
        log("$ " + " ".join(words))
    try:
        p = subprocess.run(words, stdin=subprocess.DEVNULL, timeout=limit, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        code, text = p.returncode, p.stdout.decode("utf-8", "replace").rstrip()
    except subprocess.TimeoutExpired as e:
        code, text = "timeout", (e.stdout or b"").decode("utf-8", "replace").rstrip()
    except OSError as e:
        code, text = "not started", str(e)
    if not quiet:
        for row in text.split("\n")[:lines] if text else []:
            log("  " + row[:500])
        log("exit=%s" % code)
    return code, text


def osa(script, limit=15, quiet=True):
    code, text = run(["osascript", "-e", script], limit=limit, quiet=True)
    if quiet and code == 0:
        return code, text
    log("  script exit=%s: %s" % (code, text[:1500]))
    return code, text


def one(pid):
    return 'tell application "System Events" to tell (first process whose unix id is %d) to ' % pid


shots = [0]


def shot(name):
    shots[0] += 1
    file = "w%02d-%s.png" % (shots[0], name)
    code, _ = run(["screencapture", "-x", os.path.join(OUT, file)], quiet=True)
    log("picture %s exit=%s" % (file, code))


# ---------------------------------------------------------------- processes and windows
def pids():
    _, text = run(["pgrep", "-x", NAME], quiet=True)
    return [int(x) for x in text.split() if x.isdigit()]


BEFORE = set(pids())
started = []


def remember(pid):
    if pid not in started and pid not in BEFORE:
        started.append(pid)
        with open(os.path.join(W, "started-pids"), "a") as f:
            f.write("%d\n" % pid)


def mine():
    return [p for p in pids() if p in started]


def gone(pid, limit=6):
    end = time.monotonic() + limit
    while time.monotonic() < end:
        if pid not in pids():
            return True
        time.sleep(0.1)
    return False


def stop_started():
    for signal in ("-TERM", "-KILL"):
        for p in mine():
            run(["kill", signal, str(p)], quiet=True)
            gone(p, 3)


def windows(pid=None):
    _, text = run([HELPER, "windows"], quiet=True)
    found = []
    for row in text.split("\n"):
        f = row.split("\t")
        try:
            w = tuple(int(x) for x in f[:6]) + (f[6], f[7] if len(f) > 7 else "")
        except (ValueError, IndexError):
            continue
        if pid is None or w[0] == pid:
            found.append(w)
    return found


def main_window(pid):
    all_ = [w for w in windows(pid) if w[1] == 0 and w[5] > 200 and w[4] % 256 == 0]
    return max(all_, key=lambda w: w[5])[2:6] if all_ else None


def picture(pid):
    """Place of the picture of the console on the screen: x, y, width, height."""
    w = main_window(pid)
    if not w:
        return None
    k = w[2] // 256
    return (w[0], w[1] + w[3] - 240 * k, 256 * k, 240 * k)


def title(pid):
    code, text = osa(one(pid) + "get name of window 1")
    return text if code == 0 else "?"


def front(pid):
    """Bring the app to the front; True when it is there."""
    for _ in range(3):
        code, text = osa('tell application "System Events" to get unix id of (first process whose frontmost is true)')
        if code == 0 and text.strip() == str(pid):
            return True
        osa(one(pid) + "set frontmost to true")
        time.sleep(0.4)
    return False


def ready():
    """Keys and clicks go to the program in front, so they are sent only when that is the app."""
    if current[0] and front(current[0]):
        return True
    log("  the app is not in front: key or click left out")
    return False


def question():
    """A question of the system about an app from the Internet: write it down, answer Open."""
    if not [w for w in windows() if "CoreServicesUIAgent" in w[6] and w[5] > 60]:
        return False
    time.sleep(1)
    shot("question")
    agent = 'tell application "System Events" to tell process "CoreServicesUIAgent" to '
    osa(agent + "get {value of static texts of window 1, name of buttons of window 1}", quiet=False)
    osa(agent + 'click button "Open" of window 1', quiet=False)
    return True


def launch(app=APP, file=None, wait=1.0, limit=30):
    """Open the app the normal way (`open -a`, with a file if given); return the process number and the window time."""
    old = set(pids())
    open(ERRORS, "w").close()
    words = ["open", "--stderr", ERRORS, "-a", app] + ([file] if file else [])
    start = time.monotonic()
    opening = subprocess.Popen(words, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    pid = place = None
    asked = False
    while time.monotonic() - start < limit:
        if not asked and time.monotonic() - start > 1:
            asked = question()
        new = [p for p in pids() if p not in old]
        if new:
            pid = new[-1]
            remember(pid)
            place = main_window(pid)
            if place:
                break
        time.sleep(0.05)
    seconds = time.monotonic() - start
    try:
        text = opening.communicate(timeout=5)[0].decode("utf-8", "replace").strip()
    except subprocess.TimeoutExpired:
        opening.kill()
        text = "still waiting"
    log("open%s: exit=%s %s| process %s, window after %.2f s, window %s, question of the system: %s" % (
        " with a file" if file else "", opening.returncode, text, pid, seconds, place, asked))
    if not place:
        for w in windows():
            if w[5] > 60 and w[1] < 30:
                log("  on the screen:", w[1:])
        shot("no-window")
        raise RuntimeError("no window of the app")
    time.sleep(wait)
    current[0] = pid
    front(pid)
    if file:
        opened(pid, file)
    return pid


def opened(pid, file):
    """Is the file open? If not, open it with Command+O."""
    name = os.path.splitext(os.path.basename(file))[0]
    end = time.monotonic() + 3
    while time.monotonic() < end:
        if name in title(pid) or len(windows(pid)) > 1:   # its name in the title, or a message about it
            return
        time.sleep(0.3)
    log("  the file is not open yet (title %r); opening it with Command+O" % title(pid))
    command("o")
    time.sleep(1.5)
    choose_file(file)


def give(pid, file, wait=1.2):
    """Hand a file to the running app, as with Open With."""
    run(["open", "-a", APP, file], quiet=True)
    time.sleep(wait)
    opened(pid, file)


def errors():
    try:
        with open(ERRORS, errors="replace") as f:
            log("  stderr of the app: %r" % f.read()[:500])
    except OSError as e:
        log("  stderr of the app: %s" % e)


# ---------------------------------------------------------------- colours on the screen
def png_pixel(path):
    with open(path, "rb") as f:
        d = f.read()
    pos, data = 8, b""
    while pos + 12 <= len(d):
        n = struct.unpack(">I", d[pos:pos + 4])[0]
        kind, body = d[pos + 4:pos + 8], d[pos + 8:pos + 8 + n]
        if kind == b"IHDR":
            depth, ctype = body[8], body[9]
        elif kind == b"IDAT":
            data += body
        pos += 12 + n
    step_ = {2: 3, 6: 4}[ctype] * depth // 8
    row = zlib.decompress(data)[:1 + step_]   # the first pixel: every filter leaves it as it is in the first row
    return tuple(row[1 + i * depth // 8] for i in range(3))


def colour(pid, place=None):
    p = place or picture(pid)
    if not p:
        return None
    file = os.path.join(W, "pixel.png")
    run(["screencapture", "-x", "-t", "png", "-R", "%d,%d,2,2" % (p[0] + p[2] // 2, p[1] + p[3] * 8 // 10), file], quiet=True)
    try:
        return png_pixel(file)
    except (OSError, KeyError, zlib.error, struct.error, IndexError, UnboundLocalError):
        return None


def button_of(c):
    if c is None:
        return "?"
    return min(COLOURS, key=lambda k: sum((a - b) ** 2 for a, b in zip(COLOURS[k], c)))


def changes(pid, seconds):
    """Changes of the colour in a second, and pictures read in a second."""
    place, n, reads, last = picture(pid), 0, 0, None
    first = when = None
    start = time.monotonic()
    while time.monotonic() - start < seconds:
        c = colour(pid, place)
        reads += 1
        if last is not None and c is not None and max(abs(a - b) for a, b in zip(c, last)) > 6:
            n += 1
            when = time.monotonic()
            first = first or when
        last = c or last
    rate = (n - 1) / (when - first) if n > 2 else n / seconds
    return rate, n, reads / seconds


def cpu(pid, seconds):
    def used():
        _, text = run(["ps", "-o", "cputime=", "-p", str(pid)], quiet=True)
        total = 0.0
        for part in text.strip().replace("-", ":").split(":"):
            total = total * 60 + float(part or 0)
        return total
    a = used()
    time.sleep(seconds)
    return 100 * (used() - a) / seconds


def memory(pid):
    return run(["ps", "-o", "rss=", "-p", str(pid)], quiet=True)[1].strip() + " KB"


# ---------------------------------------------------------------- keys and menus
def key(code, wait=0.4):
    if ready():
        run([HELPER, "keys", "20", str(code)], quiet=True)
    time.sleep(wait)


def command(letter, more=""):
    if not ready():
        return
    osa('tell application "System Events" to keystroke "%s" using {command down%s}' % (letter, more))


def click_at(x, y):
    if ready():
        run([HELPER, "click", "%d" % x, "%d" % y], quiet=True)


def menu(pid, bar, item, wait=0.6):
    """Choose a menu item; does not wait for a dialog that it opens."""
    p = subprocess.Popen(["osascript", "-e", one(pid) + 'click menu item "%s" of menu 1 of menu bar item "%s" of menu bar 1'
                          % (item, bar)], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    try:
        _, err = p.communicate(timeout=4)
        if p.returncode != 0:
            log("  menu %s > %s: exit=%s %s" % (bar, item, p.returncode, err.decode("utf-8", "replace").strip()[:200]))
    except subprocess.TimeoutExpired:
        p.kill()
        p.communicate()
    time.sleep(wait)


def list_menus(pid):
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
        set q to (value of attribute "AXMenuItemMarkChar" of m) as text
      end try
      set out to out & "   " & n & " | enabled " & e & " | key " & k & " | mark " & q & linefeed
    end repeat
  end if
end repeat
return out
end tell""" % pid, limit=60, quiet=False)


def dialog(pid, name):
    """Write down the text of an open message and close it with Return."""
    log("  windows:", [w[2:6] for w in windows(pid)])
    osa('tell application "System Events" to tell (first process whose unix id is %d)\nset out to {}\n'
        'try\nset end of out to value of static texts of sheet 1 of window 1\nend try\n'
        'try\nset end of out to name of buttons of sheet 1 of window 1\nend try\n'
        'try\nset end of out to value of static texts of every window\nend try\n'
        'try\nset end of out to name of buttons of every window\nend try\nreturn out\nend tell' % pid, quiet=False)
    shot(name)
    key(36, 0.8)
    left = [w[2:6] for w in windows(pid)]
    log("  windows after Return:", left)
    if len(left) > 1:
        key(53, 0.8)
        log("  windows after Escape:", [w[2:6] for w in windows(pid)])


def pause_mark(pid):
    code, text = osa(one(pid) + 'get value of attribute "AXMenuItemMarkChar" of menu item "Pause" of menu 1 of menu bar item '
                     '"Game" of menu bar 1')
    return "checked" if code == 0 and text.strip() not in ("", "missing value") else "not checked"


def quick(pid, label):
    """Do keys reach the app? With pad8.nes the keys x, Return and Left, otherwise P (Pause is checked in the menu)."""
    if not ready():
        return
    row = []
    if OWN:
        for name, code, want in (("x", 7, "A"), ("Return", 36, "Start"), ("Left", 123, "Left")):
            run([HELPER, "down", str(code)], quiet=True)
            time.sleep(0.35)
            got = button_of(colour(pid))
            run([HELPER, "up", str(code)], quiet=True)
            time.sleep(0.2)
            row.append("%s: %s" % (name, "yes" if got == want else got))
    else:
        c = colour(pid)
        marks = [pause_mark(pid)]
        for _ in (1, 2):
            key(35, 0.5)
            marks.append(pause_mark(pid))
        row = ["colour %s" % (c,), "Pause before, after P, after P again: " + ", ".join(marks)]
    log("  %s: title %r; keys: %s" % (label, title(pid), ", ".join(row)))


# ---------------------------------------------------------------- the steps
def w01():
    step("W01", "screen, and programs named LeanNES that ran before")
    run([HELPER, "display"])
    log("running before:", sorted(BEFORE))
    shot("desktop")


def w02():
    step("W02", "the disk image in the Finder")
    old = set(os.listdir("/Volumes")) if os.path.isdir("/Volumes") else set()
    run(["open", os.path.join(DL, "LeanNES-macos-arm64.dmg")])
    time.sleep(6)
    new = sorted(set(os.listdir("/Volumes")) - old) if os.path.isdir("/Volumes") else []
    log("new volumes:", new)
    shot("disk-image")
    for v in new:
        run(["ls", "-la", os.path.join("/Volumes", v)])
        run(["hdiutil", "detach", os.path.join("/Volumes", v)], limit=40)


def w03():
    step("W03", "first start of a copy with the download mark")
    place = os.path.join(HOME, "Downloads", "app-check-%d" % os.getpid())
    os.makedirs(place)
    try:
        archive = os.path.join(place, "LeanNES-macos-arm64.zip")
        shutil.copy(os.path.join(DL, "LeanNES-macos-arm64.zip"), archive)
        mark = "0081;%x;Safari;" % int(time.time())
        run(["xattr", "-w", "com.apple.quarantine", mark, archive])
        run(["open", archive])   # unpacked by the system's own program, as with a double click
        app = os.path.join(place, NAME + ".app")
        end = time.monotonic() + 15
        while time.monotonic() < end and not os.path.exists(os.path.join(app, "Contents", "Info.plist")):
            time.sleep(0.5)
        time.sleep(2)
        if not os.path.exists(app):
            log("not unpacked by the system's program; unpacking with ditto")
            run(["ditto", "-x", "-k", archive, place])
        if run(["xattr", "-p", "com.apple.quarantine", app])[0] != 0:
            run(["xattr", "-r", "-w", "com.apple.quarantine", mark, app])
        run(["spctl", "-a", "-vv", "-t", "exec", app])
        pid = launch(app, wait=2, limit=45)
        log("title %r" % title(pid))
        run(["ps", "-o", "comm=", "-p", str(pid)])
        shot("first-start")
        command("q")
        log("closed with Command+Q:", gone(pid))
    finally:
        stop_started()
        shutil.rmtree(place, ignore_errors=True)


def w04():
    step("W04", "copy to Applications, start, menus")
    if os.path.exists(APP):
        log("an app with this name is there already; it is left as it is")
    else:
        run(["ditto", os.path.join(W, "dmg", NAME + ".app"), APP])
        open(os.path.join(W, "copied-to-applications"), "w").close()
    for i in (1, 2):
        pid = launch(wait=1.5)
        log("title %r, memory %s" % (title(pid), memory(pid)))
        if i == 1:
            shot("start-screen")
            list_menus(pid)
            errors()
        command("q")
        log("closed with Command+Q:", gone(pid))
        stop_started()


def choose_file(path):
    command("g", ", shift down")
    time.sleep(1.2)
    if ready():
        osa('tell application "System Events" to keystroke "%s"' % path)
    time.sleep(0.8)
    key(36, 1.2)
    key(36, 1.5)


def w05():
    step("W05", "open a file: Command+O, the button of the start screen, the menu")
    pid = launch()
    command("o")
    time.sleep(1.5)
    shot("open-dialog")
    choose_file(GAME)
    quick(pid, "Command+O")
    shot("game-open")
    stop_started()
    pid = launch()
    p = picture(pid)
    click_at(p[0] + p[2] // 2, p[1] + 149 * p[2] // 512)
    time.sleep(1.5)
    log("windows after a click on the button:", [w[2:6] for w in windows(pid)])
    choose_file(GAME)
    quick(pid, "button")
    menu(pid, "File", "Open Game…", 1.5)
    choose_file(os.path.join(T, "test-program.nes"))
    log("menu File > Open Game: title %r, colour %s" % (title(pid), colour(pid)))
    shot("test-program")
    stop_started()


def w06():
    step("W06", "every key of the control pad (pad8.nes)")
    if not OWN:
        log("left out: needs pad8.nes; a key held for 3 s is looked at instead")
        pid = launch(file=GAME, wait=1.5)
        if ready():
            run([HELPER, "hold", "6", "80"], quiet=True)
            shot("held-z")
        quick(pid, "after z was held")
        errors()
        stop_started()
        return
    pid = launch(file=GAME, wait=1.5)
    log("title %r; no key: %s %s" % (title(pid), colour(pid), button_of(colour(pid))))
    for turn in (1, 2):
        for name, code, want in KEYS:
            if not ready():
                continue
            run([HELPER, "down", str(code)], quiet=True)
            time.sleep(0.4)
            a = colour(pid)
            time.sleep(0.3)
            b = colour(pid)
            run([HELPER, "up", str(code)], quiet=True)
            time.sleep(0.3)
            c = colour(pid)
            good = (button_of(a), button_of(b), button_of(c)) == (want, want, "none")
            log("  %d %-24s wanted %-6s held %s %s, later %s, released %s: %s" % (
                turn, name, want, a, button_of(a), button_of(b), button_of(c), "as expected" if good else "DIFFERENT"))
    for name, code in (("z", 6), ("x", 7)):
        if not ready():
            continue
        run([HELPER, "down", str(code)], quiet=True)
        time.sleep(0.5)
        for _ in range(3):
            run([HELPER, "hold", str(code), "15"], quiet=True)
            run([HELPER, "down", str(code)], quiet=True)
        log("  %s held for about 3 s: windows %s" % (name, [w[2:6] for w in windows(pid)]))
        shot("held-" + name)
        run([HELPER, "up", str(code)], quiet=True)
        time.sleep(0.4)
        log("  released: %s" % button_of(colour(pid)))
    errors()
    stop_started()


def w07():
    step("W07", "speed: changes of the colour (0.939 a second at the speed of the console)")
    pid = launch(file=MOVING, wait=2)
    for n in (2, 1, 3):
        menu(pid, "View", "Size %d×" % n)
        if OWN:
            log("  size %d: %.3f changes a second (%d seen, %.1f pictures read a second)" % ((n,) + changes(pid, 16)))
        log("  size %d: processor %.0f %%; memory %s; colour %s" % (n, cpu(pid, 6), memory(pid), colour(pid)))
    menu(pid, "View", "Size 2×")
    for label, act in (("key P", lambda: key(35)), ("menu Game > Pause", lambda: menu(pid, "Game", "Pause"))):
        front(pid)
        act()
        log("  %s: Pause %s; %s changes in 4 s" % (label, pause_mark(pid), changes(pid, 4)[1] if OWN else "-"))
        shot("paused-" + label.split()[0])
        act()
        log("  %s again: Pause %s; %s changes in 4 s" % (label, pause_mark(pid), changes(pid, 4)[1] if OWN else "-"))
    for label, act in (("key R", lambda: key(15, 0)), ("menu Game > Reset", lambda: menu(pid, "Game", "Reset", 0))):
        time.sleep(1.5)
        front(pid)
        before = colour(pid)
        act()
        log("  %s: colour before %s, soon after %s (cycle64.nes: white is the first colour after a reset)" % (label, before, colour(pid)))
    menu(pid, "Game", "Sound")
    list_menus(pid)
    menu(pid, "Game", "Sound")
    log("  memory %s" % memory(pid))
    errors()
    stop_started()


def w08():
    step("W08", "View > Size with a game and on the start screen")
    pid = launch(file=GAME)
    for n in (1, 3, 4, 2):
        menu(pid, "View", "Size %d×" % n)
        log("  game, size %d: window %s" % (n, main_window(pid)))
        quick(pid, "size %d" % n)
    stop_started()
    for turn in (1, 2):
        pid = launch()
        for n in (1, 3):
            menu(pid, "View", "Size %d×" % n)
            log("  start screen, size %d: window %s" % (n, main_window(pid)))
            shot("start-screen-%d-size-%d" % (turn, n))
        errors()
        command("o")
        time.sleep(1.5)
        choose_file(GAME)
        quick(pid, "Command+O after that")
        stop_started()
    for turn in (1, 2):
        pid = launch()
        p = picture(pid)
        click_at(p[0] + p[2] // 2, p[1] + 149 * p[2] // 512)
        time.sleep(1.2)
        key(53, 0.8)
        for n in (1, 3):
            menu(pid, "View", "Size %d×" % n)
        command("o")
        time.sleep(1.5)
        log("  %d button, Escape, size 1, size 3, Command+O: windows %s" % (turn, [w[2:6] for w in windows(pid)]))
        key(53, 0.8)
        command("q")
        log("  then Command+Q: closed %s" % gone(pid))
        stop_started()


def w09():
    step("W09", "Help > Keys and About LeanNES")
    pid = launch(file=GAME)
    for turn in (1, 2):
        menu(pid, "Help", "Keys", 1)
        dialog(pid, "keys-%d" % turn)
        menu(pid, NAME, "About " + NAME, 1)
        dialog(pid, "about-%d" % turn)
        quick(pid, "after both")
    stop_started()


def w10():
    step("W10", "files that are not games, a name with other letters")
    pid = launch(file=os.path.join(T, "text.nes"))
    dialog(pid, "text-file")
    give(pid, GAME)
    quick(pid, "a game afterwards")
    for f in ("trunc.nes", "empty.nes", "mapper255.nes"):
        give(pid, os.path.join(T, f))
        log("  %s:" % f)
        dialog(pid, f.split(".")[0])
    quick(pid, "the game goes on")
    named = os.path.join(T, "spiel ü 图.nes")
    shutil.copy(GAME, named)
    give(pid, named)
    quick(pid, "name with other letters")
    errors()
    stop_started()


def w11():
    step("W11", "ways to close; minimise and come back")
    ways = [("menu Quit", lambda p: menu(p, NAME, "Quit " + NAME)),
            ("red button", lambda p: osa(one(p) + 'click (first button of window 1 whose subrole is "AXCloseButton")')),
            ("Command+Q", lambda p: command("q"))]
    for label, act in ways:
        pid = launch(file=GAME)
        act(pid)
        log("  %s: closed %s" % (label, gone(pid)))
        stop_started()
    pid = launch(file=MOVING)
    osa(one(pid) + 'set value of attribute "AXMinimized" of window 1 to true')
    time.sleep(2)
    log("  minimised: window on the screen %s" % (main_window(pid),))
    run(["open", "-a", APP], quiet=True)
    time.sleep(2)
    log("  opened again: window %s, processes %d, colour %s" % (main_window(pid), len(mine()), colour(pid)))
    shot("after-minimise")
    stop_started()


def main():
    for each in (w01, w03, w04, w05, w06, w07, w08, w09, w10, w11, w02):
        if time.monotonic() - T0 > LIMIT - 60:
            step(each.__name__.upper(), "left out: no time")
            continue
        try:
            each()
        except Exception:
            log("step stopped:\n" + traceback.format_exc())
            shot("step-stopped")
            stop_started()
    stop_started()
    log("\nwindow steps: %d s, started %d times, still running from here: %s" % (time.monotonic() - T0, len(started), mine()))


if __name__ == "__main__":
    main()
