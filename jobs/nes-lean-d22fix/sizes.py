"""Menus with slow clicks of the pointer before and after a key, and the button of the start screen after a change of size."""
import os
import sys
import time
import traceback
sys.path.insert(0, os.environ["JOBDIR"])
from window import *   # the helpers of the longer test; its steps run only when it is started itself
SLOW = os.path.join(W, "bin", "slow")


def middle(pid, what):
    code, text = osa(one(pid) + "get {position, size} of " + what)
    v = [int(x) for x in re.findall(r"-?\d+", text)] if code == 0 else []
    return (v[0] + v[2] // 2, v[1] + v[3] // 2) if len(v) == 4 else None


def slow(p):
    run([SLOW, "%d" % p[0], "%d" % p[1]], quiet=True)


def pick(pid, bar, item):
    front(pid)
    a = middle(pid, 'menu bar item "%s" of menu bar 1' % bar)
    slow(a)
    time.sleep(0.8)
    b = middle(pid, 'menu item "%s" of menu 1 of menu bar item "%s" of menu bar 1' % (item, bar))
    slow(b)
    time.sleep(1.2)


def button(pid, label, picture_name=None):
    p = picture(pid)
    n = p[2] // 256
    top = p[1] + p[3] - 240 * n if p[1] < 25 else p[1]
    before = len(windows(pid))
    front(pid)
    slow((p[0] + p[2] // 2, int(top + 240 * n * 0.16 + 2 * max(14, 9 * n) + 4 * max(9, 4 * n))))
    end = time.monotonic() + 6
    while time.monotonic() < end and len(windows(pid)) <= before:
        time.sleep(0.2)
    found = len(windows(pid)) > before
    if picture_name:
        shot(picture_name)
    log("RESULT %s: the button opens the file window: %s" % (label, found))
    if found:
        time.sleep(1)
        osa(one(pid) + 'click button "Cancel" of window 1')
        time.sleep(1)
        log("  windows after Cancel: %d" % len(windows(pid)))


for turn in (1, 2):
    for v in ("published", "pr3"):
        app = os.path.join(os.environ["W"], v, "LeanNES.app")
        step("%s-%d" % (v, turn), "round %d" % turn)
        name = "%s round %d" % (v, turn)
        try:
            pid = launch(app=app, file=MOVING)
            pick(pid, "Game", "Pause")
            log("RESULT %s: Pause by pointer, no key before: %s, %d changes in 3 s" % (name, pause_mark(pid), changes(pid, 3)[1]))
            pick(pid, "Game", "Pause")
            log("RESULT %s: Pause again: %s, %d changes in 3 s" % (name, pause_mark(pid), changes(pid, 3)[1]))
            key(7)
            pick(pid, "Game", "Pause")
            log("RESULT %s: Pause by pointer right after the key X: %s, %d changes in 3 s" % (name, pause_mark(pid), changes(pid, 3)[1]))
            if turn == 1:
                shot(v + "-pause-after-key")
            key(7)
            pick(pid, "View", "Size 1×")
            log("RESULT %s: Size 1 by pointer right after the key X: window %s" % (name, main_window(pid)))
            errors()
            stop_started()
            pid = launch(app=app)
            button(pid, name + ", size as started")
            for n in (1, 2):
                menu(pid, "View", "Size %d×" % n)
                time.sleep(1.2)
                button(pid, name + ", after choosing size %d" % n, "%s-button-size-%d" % (v, n) if turn == 1 else None)
            errors()
        except Exception:
            log("step stopped:\n" + traceback.format_exc())
            shot(v + "-stopped")
        stop_started()
log("still running from here:", mine())
