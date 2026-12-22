"""The button of the start screen after a change of size; the app is started afresh for every row."""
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


def click_button(pid):
    """Click where the button is drawn; True when one more window is there within 6 s."""
    p = picture(pid)
    n = p[2] // 256
    top = p[1] + p[3] - 240 * n if p[1] < 25 else p[1]
    before = len(windows(pid))
    if not front(pid):
        log("  the app is not in front")
    slow((p[0] + p[2] // 2, int(top + 240 * n * 0.16 + 2 * max(14, 9 * n) + 4 * max(9, 4 * n))))
    end = time.monotonic() + 6
    while time.monotonic() < end and len(windows(pid)) <= before:
        time.sleep(0.2)
    return len(windows(pid)) > before


for turn in (1, 2):
    for sizes in ((), (1,), (1, 2), (3, 2)):
        for v in ("published", "pr3"):
            app = os.path.join(os.environ["W"], v, "LeanNES.app")
            label = "-".join(["start"] + [str(n) for n in sizes])
            step("%s-%d-%s" % (v, turn, label), "round %d" % turn)
            try:
                pid = launch(app=app)
                for n in sizes:
                    menu(pid, "View", "Size %d\u00d7" % n)
                    time.sleep(1.2)
                place = main_window(pid)
                if turn == 1:
                    shot("%s-%s" % (v, label))
                first = click_button(pid)
                second = None if first else click_button(pid)
                log("RESULT round %d, %s, %s, window %s: file window after click 1: %s, after click 2: %s" % (turn, v, label, place, first, second))
                errors()
            except Exception:
                log("step stopped:\n" + traceback.format_exc())
                shot(v + "-stopped")
            stop_started()
log("still running from here:", mine())
