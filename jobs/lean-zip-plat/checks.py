#!/usr/bin/env python3
# Command-line checks for leanzip. Usage: checks.py <round> <workdir> <part>
import os, sys, subprocess, time, hashlib, zlib, gzip, struct, random, shutil, signal, threading, unicodedata

LZ = os.environ['LZ']
ROUND, W, PART = sys.argv[1], sys.argv[2], sys.argv[3]
os.makedirs(W, exist_ok=True); os.chdir(W)
RSS_UNIT = 1 if sys.platform == 'darwin' else 1024

def head(s): print(f'\n=== R{ROUND} {s}', flush=True)
def note(s): print('  ' + s, flush=True)
def result(s): print(f'RESULT R{ROUND} {s}', flush=True)
def sha(p):
    try:
        h = hashlib.sha256()
        with open(p, 'rb') as f:
            for b in iter(lambda: f.read(1 << 20), b''): h.update(b)
        return h.hexdigest()[:16]
    except Exception as e: return 'none'
def shab(b): return hashlib.sha256(b).hexdigest()[:16]
def clip(b, n=400):
    s = b.decode('utf-8', 'backslashreplace') if isinstance(b, bytes) else str(b)
    s = s.replace('\n', ' / ')
    return s if len(s) <= n else s[:n] + '...'
def shq(a):
    if isinstance(a, bytes): a = a.decode('utf-8', 'backslashreplace')
    if a == LZ: return 'leanzip'
    if len(a) > 90: a = a[:40] + f'...({len(a)} chars)...' + a[-30:]
    return a if a and all(c.isalnum() or c in '-_./=:,+' for c in a) else repr(a)

def run(argv, cwd=None, timeout=120, inp=None, show=400, quiet=False):
    t0 = time.time()
    p = subprocess.Popen(list(argv), cwd=cwd or W, stdin=subprocess.PIPE if inp is not None else subprocess.DEVNULL,
                         stdout=subprocess.PIPE, stderr=subprocess.PIPE, start_new_session=True)
    bufs = {}
    def reader(name, f): bufs[name] = f.read()
    ts = [threading.Thread(target=reader, args=('o', p.stdout)), threading.Thread(target=reader, args=('e', p.stderr))]
    for t in ts: t.start()
    if inp is not None:
        try: p.stdin.write(inp); p.stdin.close()
        except Exception: pass
    killed = []
    def killer():
        try: os.killpg(p.pid, signal.SIGKILL); killed.append(1)
        except Exception: pass
    tm = threading.Timer(timeout, killer); tm.start()
    _, status, ru = os.wait4(p.pid, 0)
    tm.cancel()
    for t in ts: t.join()
    p.returncode = os.waitstatus_to_exitcode(status)
    rc = 'TIMEOUT' if killed else p.returncode
    dt = time.time() - t0
    rss = ru.ru_maxrss * RSS_UNIT // (1 << 20)
    out, err = bufs.get('o', b''), bufs.get('e', b'')
    if not quiet:
        print(f'$ {" ".join(shq(a) for a in argv)}\n  exit={rc} {dt:.2f}s peak={rss}MB', flush=True)
        if out: print('  stdout: ' + clip(out, show), flush=True)
        if err: print('  stderr: ' + clip(err, show), flush=True)
    return rc, out, err, dt, rss

def mk(name, data):
    with open(name, 'wb') as f: f.write(data)
def rd(name):
    with open(name, 'rb') as f: return f.read()
def rm(*names):
    for n in names:
        try:
            if os.path.isdir(n) and not os.path.islink(n): shutil.rmtree(n)
            else: os.remove(n)
        except Exception: pass
def size(n):
    try: return os.path.getsize(n)
    except Exception: return 'none'

rnd = random.Random(20261217)
README = os.path.join(os.path.dirname(LZ), 'README.txt')

def part_main():
    head('data')
    binary = rd(LZ); text = rd(README)
    data = {'empty': b'', 'one': b'A', 'text': text, 'zeros': bytes(10000000), 'random': rnd.randbytes(3000000), 'program': binary, 'mixed1m': binary[:1000000]}
    for n, b in data.items(): mk(n, b)
    note(' '.join(f'{n}={len(b)}' for n, b in data.items()))

    head('short form and gzip')
    for n, b in data.items():
        rc, out, err, dt, rss = run([LZ, n], quiet=True)
        g = subprocess.run(['gzip', '-dc', n + '.gz'], capture_output=True)
        os.rename(n, n + '.orig')
        rc2, out2, err2, dt2, rss2 = run([LZ, '-d', n + '.gz'], quiet=True)
        result(f'short {n}: compress exit {rc} {dt:.1f}s peak {rss}MB, gzip -dc same {g.stdout == b} (exit {g.returncode}), '
               f'unpack exit {rc2} {dt2:.1f}s, same {sha(n) == shab(b)}, .gz kept {os.path.exists(n + ".gz")}, stdout {clip(out, 100)}')
        if err or err2: note('stderr: ' + clip(err + err2, 200))
        rm(n + '.orig', n + '.gz')

    head('formats and levels (long form), read back with python zlib')
    wb = {'gzip': 31, 'zlib': 15, 'raw': -15}
    for n in ['text', 'mixed1m']:
        b = data[n]; mk(n, b)
        for fmt in ['gzip', 'zlib', 'raw']:
            row = []
            for lv in [0, 1, 6, 9, 10]:
                o = f'{n}.{fmt}.{lv}'
                rc, out, err, dt, rss = run([LZ, 'compress', '--format', fmt, '--level', str(lv), n, o], quiet=True, timeout=300)
                try: ok = zlib.decompress(rd(o), wb[fmt]) == b
                except Exception as e: ok = 'ERR'
                rc2, _, _, _, _ = run([LZ, 'decompress', o, o + '.back'], quiet=True)
                row.append(f'L{lv}:{rc}/{size(o)}/{dt:.1f}s/py={ok}/back={rc2},{sha(o + ".back") == shab(b)}')
                rm(o, o + '.back')
            result(f'levels {n} {fmt}: ' + ' '.join(row))

    head('files from other programs')
    src = data['mixed1m']; txt = data['text']; mk('m', src); mk('t', txt)
    cases = []
    for lv in ['-1', '-9']:
        subprocess.run(f'gzip {lv} -c m > m{lv}.gz', shell=True); cases.append((f'm{lv}.gz', src))
    subprocess.run('gzip -c t > tname.gz', shell=True); cases.append(('tname.gz', txt))
    for lv in [0, 1, 9]:
        mk(f'm.py{lv}.zz', zlib.compress(src, lv)); cases.append((f'm.py{lv}.zz', src))
        c = zlib.compressobj(lv, zlib.DEFLATED, -15); mk(f'm.py{lv}.raw', c.compress(src) + c.flush()); cases.append((f'm.py{lv}.raw', src))
    with gzip.GzipFile('m.pyname.gz', 'wb', mtime=1234567890) as f: f.write(src)
    cases.append(('m.pyname.gz', src))
    if shutil.which('ditto'):
        subprocess.run('mkdir -p dz && cp t dz/ && ditto -c -k --keepParent dz dz.zip', shell=True)
    for n, want in cases:
        rc, out, err, dt, rss = run([LZ, 'decompress', n, n + '.out'], quiet=True)
        result(f'other program {n}: exit {rc}, same {sha(n + ".out") == shab(want)} {clip(err, 120)}')
        rm(n + '.out', n)
    if os.path.exists('dz.zip'):
        run([LZ, '-d', 'dz.zip']); run([LZ, 'decompress', 'dz.zip', 'dz.out']); rm('dz', 'dz.zip', 'dz.out')
    os.makedirs('tree/sub', exist_ok=True); mk('tree/a.txt', txt); mk('tree/sub/b.bin', src[:50000])
    subprocess.run('tar czf tree.tgz tree && tar cf tree3.tar tree', shell=True)
    run([LZ, '-d', 'tree.tgz']); r = subprocess.run('tar tf tree.tar', shell=True, capture_output=True)
    result(f'tar czf then leanzip -d: tar tf exit {r.returncode}: {clip(r.stdout, 120)}')
    run([LZ, 'tree3.tar']); r = subprocess.run('mkdir -p x3 && tar xzf tree3.tar.gz -C x3 && cmp x3/tree/a.txt tree/a.txt && cmp x3/tree/sub/b.bin tree/sub/b.bin', shell=True, capture_output=True)
    result(f'leanzip then tar xzf: exit {r.returncode} {clip(r.stderr, 120)}')
    rm('tree', 'tree.tgz', 'tree.tar', 'tree3.tar', 'tree3.tar.gz', 'x3', 'm', 't')

    head('several members and data after the end')
    a, b2 = b'first member\n' * 100, b'second member\n' * 50
    ga, gb = gzip.compress(a, mtime=0), gzip.compress(b2, mtime=0)
    for n, blob in {'ab': ga + gb, 'a-zeros': ga + bytes(512), 'a-junk': ga + b'JUNK'}.items():
        mk(n + '.gz', blob); g = subprocess.run(['gzip', '-dc', n + '.gz'], capture_output=True)
        rc, out, err, dt, rss = run([LZ, '-d', n + '.gz'], quiet=True)
        result(f'members {n}: exit {rc}, output {size(n)} bytes, same as gzip -dc {sha(n) == shab(g.stdout)} (gzip exit {g.returncode}) {clip(err, 100)}')
        rm(n, n + '.gz')

    head('files with changed bytes')
    good = gzip.compress(src, mtime=0); L = len(good)
    def flip(b, i, x=1): b = bytearray(b); b[i] ^= x; return bytes(b)
    dm = {'cut5': good[:5], 'cut20': good[:20], 'cut-half': good[:L // 2], 'cut-trailer': good[:L - 4], 'crc': flip(good, L - 8),
          'size-field': flip(good, L - 2), 'body': flip(good, L // 2, 16), 'empty': b'', 'plain-text': txt}
    for n, blob in dm.items():
        mk(f'd-{n}.gz', blob); g = subprocess.run(['gzip', '-t', f'd-{n}.gz'], capture_output=True)
        rc, out, err, dt, rss = run([LZ, '-d', f'd-{n}.gz'], quiet=True)
        result(f'changed {n}: exit {rc}, output {size("d-" + n)}, gzip -t exit {g.returncode} | {clip(err, 160)}')
        rm(f'd-{n}', f'd-{n}.gz')

    head('file names')
    nfc = unicodedata.normalize('NFC', 'Café résumé.txt'); nfd = unicodedata.normalize('NFD', 'Crème brûlée.txt')
    names = ['with space.txt', nfc, nfd, '日本語 \U0001f389.txt', 'a' * 251, 'b' * 252, 'c' * 253, '文' * 83, '-dash.txt', 'compress', 'x.GZ.txt']
    for nm in names:
        try: mk(nm, txt)
        except Exception as e: note(f'cannot create {shq(nm)}: {e}'); continue
        rc, out, err, dt, rss = run([LZ, nm], quiet=True)
        made = os.path.exists(nm + '.gz'); rc2 = '-'; same = '-'
        if made:
            os.rename(nm, 'orig.tmp'); rc2, _, err2, _, _ = run([LZ, '-d', nm + '.gz'], quiet=True); same = sha(nm) == shab(txt); rm('orig.tmp')
        result(f'name {shq(nm)} ({len(nm.encode())} bytes): compress exit {rc}, .gz made {made}, unpack exit {rc2}, same {same} | {clip(out, 120)} | {clip(err, 160)}')
        for x in os.listdir('.'):
            rm(x)
    for nm in ['./-dash.txt', './compress']:
        mk(nm, txt); rc, out, err, dt, rss = run([LZ, nm], quiet=True); result(f'name {nm}: exit {rc}, .gz made {os.path.exists(nm + ".gz")}'); rm(nm, nm + '.gz')
    for nm in ['x.GZ', 'y.tgz', '.gz']:
        mk(nm, gzip.compress(txt)); rc, out, err, dt, rss = run([LZ, '-d', nm], quiet=True); result(f'unpack name {nm}: exit {rc}, files now {sorted(os.listdir("."))} | {clip(err, 140)}')
        for x in os.listdir('.'): rm(x)

    head('existing files and folders without write permission')
    mk('e.txt', txt); mk('e.txt.gz', b'old'); h0 = sha('e.txt.gz')
    run([LZ, 'e.txt']); result(f'existing .gz without -f: unchanged {sha("e.txt.gz") == h0}')
    run([LZ, '-f', 'e.txt']); result(f'existing .gz with -f: replaced {sha("e.txt.gz") != h0}')
    mk('o1', b'one'); mk('o2', b'two'); mk('o3', b'three'); mk('o2.gz', b'x')
    run([LZ, 'o1', 'o2', 'o3']); result(f'three files, second exists: o1.gz {os.path.exists("o1.gz")}, o3.gz {os.path.exists("o3.gz")}')
    mk('bad.gz', good[:100]); mk('bad', b'keep me'); run([LZ, '-d', '-f', 'bad.gz']); result(f'-d -f with a cut file keeps the old output {rd("bad") == b"keep me"}')
    os.makedirs('ro', exist_ok=True); mk('ro/f.txt', txt); os.chmod('ro', 0o555)
    run([LZ, 'ro/f.txt']); run([LZ, 'compress', 'ro/f.txt', 'ro/x']); os.chmod('ro', 0o755)
    mk('noread.txt', txt); os.chmod('noread.txt', 0); run([LZ, 'noread.txt']); os.chmod('noread.txt', 0o644)
    os.makedirs('adir', exist_ok=True); run([LZ, 'adir'])
    run([LZ, 'missing.txt']); run([LZ, '-d', 'missing.gz'])
    for x in os.listdir('.'): rm(x)

    head('options')
    mk('a.txt', txt)
    for a in [['-df', 'a.txt.gz'], ['--level'], ['--level', '11', 'a.txt'], ['--level', 'x', 'a.txt'], ['--format', 'zlib', 'a.txt'], ['compress', 'a.txt'], ['-'], ['--', 'a.txt']]:
        rm('a.txt.gz'); run([LZ] + a, show=300)
    for x in os.listdir('.'): rm(x)

    head('size limit')
    b = random.Random(7).randbytes(1000000); mk('l.gz', gzip.compress(b, mtime=0))
    for ms in ['1000000', '999999', '0']:
        rc, out, err, dt, rss = run([LZ, '-d', '-f', '--max-size', ms, 'l.gz'], quiet=True); result(f'limit {ms} for 1000000 bytes: exit {rc}, output {size("l")} | {clip(err, 120)}'); rm('l')
    rm('l.gz')
    subprocess.run('head -c 200000000 /dev/zero | gzip -9 > z200.gz', shell=True); note(f'z200.gz {size("z200.gz")}')
    rc, out, err, dt, rss = run([LZ, '-d', 'z200.gz'], timeout=600); result(f'200 MB of zeros: exit {rc}, output {size("z200")}, {dt:.1f}s, peak {rss}MB'); rm('z200', 'z200.gz')
    subprocess.run('head -c 1073741825 /dev/zero | gzip -1 > z1g.gz', shell=True); note(f'z1g.gz {size("z1g.gz")}')
    rc, out, err, dt, rss = run([LZ, '-d', 'z1g.gz'], timeout=600); result(f'1 GiB + 1 byte, default limit: exit {rc}, output {size("z1g")}, {dt:.1f}s, peak {rss}MB'); rm('z1g')
    rm('z1g', 'z1g.gz')

def part_big():
    head('large file (300 MB)')
    base = rd(LZ)[:1 << 20]
    h = hashlib.sha256()
    with open('big.bin', 'wb') as f:
        for i in range(300):
            k = (i * 4099) % len(base); blk = ((b'block %08d ' % i) + base[k:] + base[:k])[:1 << 20]; f.write(blk); h.update(blk)
    want = h.hexdigest()[:16]
    rc, out, err, dt, rss = run([LZ, 'big.bin'], timeout=900); result(f'compress 300 MB: exit {rc}, {dt:.1f}s, peak {rss}MB, size {size("big.bin.gz")}')
    g = subprocess.run('gzip -dc big.bin.gz | shasum -a 256', shell=True, capture_output=True); result(f'gzip reads it: {g.stdout[:16].decode() == want}')
    os.rename('big.bin', 'big.orig')
    rc, out, err, dt, rss = run([LZ, '-d', 'big.bin.gz'], timeout=900); result(f'unpack 300 MB: exit {rc}, {dt:.1f}s, peak {rss}MB, same {sha("big.bin") == want}')
    t0 = time.time(); subprocess.run('gzip -6 -c big.orig > g.gz', shell=True); note(f'gzip -6 for comparison: {time.time() - t0:.1f}s, size {size("g.gz")}')
    rm('big.bin', 'big.orig', 'big.bin.gz', 'g.gz')

def run_part(fname):
    import inspect, textwrap, traceback
    src = inspect.getsource(globals()[fname])
    body = textwrap.dedent('\n'.join(src.splitlines()[1:]))
    chunks, cur = [], []
    for line in body.splitlines():
        if line.startswith('head(') and cur:
            chunks.append('\n'.join(cur)); cur = []
        cur.append(line)
    chunks.append('\n'.join(cur))
    ns = dict(globals())
    for c in chunks:
        try:
            exec(compile(c, '<' + fname + '>', 'exec'), ns)
        except Exception:
            print('SCRIPT ERROR in section ' + c.splitlines()[0][:80], flush=True)
            traceback.print_exc(limit=4, file=sys.stdout)
        finally:
            try: os.chdir(W)
            except Exception: pass

run_part({'main': 'part_main', 'big': 'part_big'}[PART])
print(f'\n=== R{ROUND} part {PART} finished', flush=True)
