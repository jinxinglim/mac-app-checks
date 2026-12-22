#!/usr/bin/env python3
"""A few more steps with the window of LeanNES: menus chosen with the pointer, sizes with a game, reset, ways to close."""
import time
import traceback

import window as w


def numbers(pid, what):
    code, text = w.osa(w.one(pid) + "get {position, size} of " + what)
    try:
        x, y, a, b = (int(v) for v in text.replace("{", "").replace("}", "").split(","))
    except ValueError:
        w.log("  no place for", what, code, text[:120])
        return None
    return x + a // 2, y + b // 2


def pick(pid, bar, item, wait=0.8):
    """Choose a menu item with the pointer."""
    p = numbers(pid, 'menu bar item "%s" of menu bar 1' % bar)
    if not p:
        return
    w.click_at(*p)
    time.sleep(0.7)
    q = numbers(pid, 'menu item "%s" of menu 1 of menu bar item "%s" of menu bar 1' % (item, bar))
    if q:
        w.run([w.HELPER, "click", "%d" % q[0], "%d" % q[1]], quiet=True)
    time.sleep(wait)


def pause():
    w.step("P1", "Game > Pause with the pointer, without and after a key")
    for keys in (0, 1, 0, 1, 1):
        pid = w.launch(file=w.MOVING)
        if keys:
            w.key(7)
        row = []
        for _ in (1, 2, 3):
            pick(pid, "Game", "Pause")
            row.append("%s, %d changes in 4 s" % (w.pause_mark(pid), w.changes(pid, 4)[1]))
        w.log("  keys before: %d; Pause after choosing it once, twice, three times: %s" % (keys, " | ".join(row)))
        w.shot("pointer-pause-keys-%d" % keys)
        w.stop_started()


def sizes():
    w.step("P2", "View > Size with a game, with the pointer, no key before")
    for turn in (1, 2):
        pid = w.launch(file=w.GAME)
        for n in (1, 3, 4, 2):
            pick(pid, "View", "Size %d×" % n)
            w.log("  size %d: window %s" % (n, w.main_window(pid)))
            w.shot("game-%d-size-%d" % (turn, n))
        w.stop_started()


def reset():
    w.step("P3", "reset while the game runs (white is the first colour of cycle64.nes)")
    pid = w.launch(file=w.MOVING, wait=2.5)
    for label, act in (("menu", lambda: pick(pid, "Game", "Reset", 0)), ("key R", lambda: w.key(15, 0)), ("key R", lambda: w.key(15, 0))):
        before = w.colour(pid)
        act()
        w.log("  %s: colour before %s, soon after %s" % (label, before, w.colour(pid)))
        time.sleep(2.5)
    w.stop_started()


def close():
    w.step("P4", "button of the start screen, Escape, sizes, Command+Q")
    for turn in (1, 2):
        pid = w.launch()
        p = w.picture(pid)
        w.click_at(p[0] + p[2] // 2, p[1] + 149 * p[2] // 512)
        time.sleep(1.5)
        w.key(53, 1.5)
        w.log("  windows after Escape:", [x[2:6] for x in w.windows(pid)])
        for n in (1, 2):
            pick(pid, "View", "Size %d×" % n)
        w.log("  windows after two sizes:", [x[2:6] for x in w.windows(pid)])
        w.command("q")
        w.log("  Command+Q: closed %s" % w.gone(pid))
        w.stop_started()


for each in (pause, sizes, reset, close):
    try:
        each()
    except Exception:
        w.log("step stopped:\n" + traceback.format_exc())
        w.stop_started()
w.stop_started()
w.log("\nstarted %d times, still running from here: %s" % (len(w.started), w.mine()))
