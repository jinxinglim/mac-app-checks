# Runs a program with stdin, stdout and stderr on a new pseudo-terminal (os.openpty) and prints
# its exit code and what it wrote to the terminal.
import os, sys, select, subprocess, time

def run(argv):
    master, slave = os.openpty()
    p = subprocess.Popen(argv, stdin=slave, stdout=slave, stderr=slave, close_fds=True)
    os.close(slave)
    out = b''
    deadline = time.time() + 20
    while time.time() < deadline:
        r, _, _ = select.select([master], [], [], 0.5)
        if r:
            try:
                d = os.read(master, 65536)
            except OSError:
                break
            if not d:
                break
            out += d
        elif p.poll() is not None:
            r, _, _ = select.select([master], [], [], 0.3)
            if not r:
                break
    try:
        rc = p.wait(timeout=10)
    except subprocess.TimeoutExpired:
        p.kill(); rc = p.wait()
    os.close(master)
    return rc, out

if __name__ == '__main__':
    rc, out = run(sys.argv[1:])
    print('pty exit=%d bytes_on_terminal=%d' % (rc, len(out)))
    print('terminal text: %r' % out[:300])
