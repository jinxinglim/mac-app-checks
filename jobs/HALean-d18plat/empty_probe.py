"""Send init, then an empty line, then a tick to the engine over a pipe kept open; report which got a reply."""
import os, select, subprocess, sys, time, json
exe = sys.argv[1]
p = subprocess.Popen([exe], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
def send(b): p.stdin.write(b); p.stdin.flush()
def reply(timeout):
    r, _, _ = select.select([p.stdout], [], [], timeout)
    return p.stdout.readline().decode("utf-8", "replace").rstrip("\n") if r else None
init = {"type": "init", "now": 1700000000000, "tz": 0, "automations": [], "states": []}
send((json.dumps(init) + "\n").encode()); print("init  ->", reply(60))
t = time.time(); send(b"\n"); r = reply(5); print("empty ->", repr(r), f"(waited {time.time() - t:.1f} s)")
send(b'{"type":"tick","now":1700000001000,"tz":0}\n'); print("tick  ->", reply(30))
r2 = reply(2); print("extra line after tick:", repr(r2))
p.stdin.close(); p.wait(10); print("engine exit", p.returncode)
