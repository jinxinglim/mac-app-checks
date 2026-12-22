"""View > Size on the Mac: the window's size after every choice, in a game and on the start screen."""
import os
import sys
import time
import traceback
sys.path.insert(0, os.environ["JOBDIR"])
from window import *   # the helpers of the longer test; its steps run only when it is started itself
import window as w_


def sizes(pid, order, where):
    good = 0
    for n in order:
        menu(pid, "View", "Size %d×" % n)
        time.sleep(1.4)
        place = main_window(pid)
        ok = bool(place) and place[2] == 256 * n
        good += ok
        log("  %s, size %d: window %s %s" % (where, n, place, "right" if ok else "WRONG"))
    log("RESULT %s: %d of %d sizes right" % (where, good, len(order)))


def dialog_opens(pid):
    p = picture(pid)
    n = p[2] // 256
    before = len(windows(pid))
    big, small = max(14, 9 * n), max(9, 4 * n)
    click_at(p[0] + p[2] // 2, int(p[1] + 240 * n * 0.16 + 2 * big + 4 * small))
    time.sleep(1.5)
    found = len(windows(pid)) > before
    if found:
        key(53, 0.8)
    return found


def place_low(pid, y):
    osa(one(pid) + "set position of window 1 to {200, %d}" % y)
    time.sleep(0.8)
    log("  window put low on the screen: %s" % (main_window(pid),))


run(["system_profiler", "SPDisplaysDataType"], lines=20)
for turn in (1, 2):
    for v in ("published", "pr2"):
        app = os.path.join(os.environ["W"], v, "LeanNES.app")
        step("%s-%d" % (v, turn), "round %d" % turn)
        try:
            pid = launch(app=app, file=GAME)
            sizes(pid, (1, 3, 2, 1, 4, 1, 2), v + " round %d, in a game" % turn)
            quick(pid, "after that")
            menu(pid, "View", "Size 1×")
            time.sleep(1)
            place_low(pid, 380)
            sizes(pid, (2,), v + " round %d, in a game, window low on the screen (size 2 fits the screen)" % turn)
            shot(v + "-low-size-2")
            quick(pid, "after that")
            errors()
            stop_started()
            pid = launch(app=app)
            sizes(pid, (1, 3), v + " round %d, start screen" % turn)
            shot(v + "-start-size-3")
            sizes(pid, (2,), v + " round %d, start screen" % turn)
            log("RESULT %s round %d: the button opens the file window at size 2: %s" % (v, turn, dialog_opens(pid)))
            osa(one(pid) + "set size of window 1 to {700, 600}")
            time.sleep(0.6)
            log("  resized by hand (should not change): %s" % (main_window(pid),))
            errors()
        except Exception:
            log("step stopped:\n" + traceback.format_exc())
            shot(v + "-stopped")
        stop_started()
log("still running from here:", mine())
