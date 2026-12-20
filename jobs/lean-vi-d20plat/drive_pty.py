#!/usr/bin/env python3
"""Fallback driver (standard library only), same scenarios as drive.exp.
Usage: python3 drive_pty.py SCENARIO PROGRAM WORKDIR LOGFILE"""
import os, sys, pty, time, select, signal, struct, fcntl, termios
scen, prog, wd, logf = sys.argv[1:5]
os.chdir(wd)
vi = os.path.join(os.path.dirname(prog), 'vi')
view = os.path.join(os.path.dirname(prog), 'view')
raw = bytearray()
gone = [False]

def spawn(argv):
    pid, fd = pty.fork()
    if pid == 0:
        try:
            fcntl.ioctl(0, termios.TIOCSWINSZ, struct.pack('HHHH', 24, 80, 0, 0))
        except Exception:
            pass
        os.environ['TERM'] = 'xterm'
        os.execv(argv[0], argv)
    return pid, fd

def drain(fd, secs):
    end = time.time() + secs
    while time.time() < end and not gone[0]:
        r, _, _ = select.select([fd], [], [], 0.2)
        if r:
            try:
                d = os.read(fd, 65536)
            except OSError:
                d = b''
            if not d:
                gone[0] = True
                return
            raw.extend(d)

def typ(fd, s):
    if gone[0]:
        print('program had ended before sending', repr(s)); return
    try:
        for ch in s:
            os.write(fd, ch.encode()); time.sleep(0.01)
    except OSError as e:
        print('send failed', e); gone[0] = True; return
    print('sent', repr(s)); drain(fd, 1.0)

def finish(name, pid, fd):
    end = time.time() + 20
    st = None
    while time.time() < end:
        p, s = os.waitpid(pid, os.WNOHANG)
        if p:
            st = s; break
        drain(fd, 0.5); time.sleep(0.1)
    if st is None:
        print(f'RESULT {name}: still running after 20 s'); os.kill(pid, 9); _, st = os.waitpid(pid, 0)
    if os.WIFSIGNALED(st):
        n = os.WTERMSIG(st); print(f'RESULT {name}: ended by signal {n} ({signal.Signals(n).name})')
    else:
        print(f'RESULT {name}: exit status {os.WEXITSTATUS(st)}')
    open(logf, 'wb').write(bytes(raw))

def wf(name, text):
    open(name, 'w').write(text)

def run(argv, keys, name):
    pid, fd = spawn(argv); drain(fd, 2)
    for k in keys:
        if k is None:
            drain(fd, 1)
        else:
            typ(fd, k)
    finish(name, pid, fd)

if scen == 'report-steps':
    wf('b.txt', 'one\ntwo\nthree\n')
    run([prog, 'b.txt'], ['1d\r', '$a\r', 'unsaved line\r', '.\r', '0,$m0\r', '1,$p\r', 'w b.out\r', 'q!\r'], scen)
elif scen == 'report-steps-m-dollar':
    wf('b3.txt', 'one\ntwo\nthree\n')
    run([prog, 'b3.txt'], ['1d\r', '$a\r', 'unsaved line\r', '.\r', '0,$m$\r', 'w\r', 'q\r'], scen)
elif scen == 'empty-buffer':
    wf('e2.txt', 'a\nb\n')
    run([prog, 'e2.txt'], ['1,$d\r', 'm0\r', 'q!\r'], scen)
elif scen == 'vi-control':
    wf('c.txt', 'one\ntwo\nthree\n')
    run([vi, 'c.txt'], [':0,$m$\r', None, ':q!\r'], scen)
elif scen == 'hangup-control':
    wf('h.txt', 'one\ntwo\nthree\n'); pid, fd = spawn([prog, 'h.txt']); drain(fd, 2)
    for k in ['1d\r', '$a\r', 'unsaved line\r', '.\r']: typ(fd, k)
    print('sending SIGHUP'); os.kill(pid, signal.SIGHUP); drain(fd, 3)
    finish(scen, pid, fd)
elif scen == 'vi-new':
    if os.path.exists('n.txt'): os.remove('n.txt')
    run([vi, 'n.txt'], ['i', 'hello from vi\x1b', ':wq\r'], scen)
elif scen == 'vi-reopen':
    run([vi, 'n.txt'], ['A', ' and again\x1b', 'o', 'second line\x1b', ':s/hello/HELLO/\r', ':wq\r'], scen)
elif scen == 'view-ro':
    wf('v.txt', 'read only view\n')
    run([view, 'v.txt'], ['x', ':w\r', None, ':q!\r'], scen)
elif scen == 'preserve':
    wf('p.txt', 'first\n')
    run([prog, 'p.txt'], ['$a\r', 'kept by preserve\r', '.\r', 'preserve\r', None, None, 'q!\r'], scen)
elif scen == 'plain-start':
    wf('s0.txt', 'one\ntwo\n')
    run([prog, 's0.txt'], [None, 'q\r'], scen)
elif scen == 'plain-start-vi':
    wf('s0.txt', 'one\ntwo\n')
    run([vi, 's0.txt'], [None, ':q\r'], scen)
elif scen == 'big-vi':
    pid, fd = spawn([vi, 'vil.txt']); drain(fd, 20)
    typ(fd, ':w\r'); drain(fd, 15)
    typ(fd, ':w!\r'); drain(fd, 15)
    typ(fd, ':q!\r')
    finish(scen, pid, fd)
else:
    print('unknown scenario', scen)
