#!/usr/bin/env python3
# Runs the cases of cases.json with one aid-lean binary and records, for each case, the exit
# code, the time and the SHA-256 of the output. Works with Python 3.6 or later.
#   runner.py cases CASES_JSON IN_DIR WORK_DIR OUT_DIR AID_BINARY
#   runner.py exec LIMIT_SECONDS LOG_FILE CWD command ...   (own process group, stopped after LIMIT)
#   runner.py compare RESULTS_A RESULTS_B                    (cases whose output hash differs)
import hashlib, json, os, shutil, signal, subprocess, sys, time


def sha(b):
    return hashlib.sha256(b).hexdigest()


def stop_group(p):
    for sig, wait in ((signal.SIGTERM, 10), (signal.SIGKILL, 10)):
        try:
            os.killpg(p.pid, sig)
        except Exception:
            pass
        try:
            p.wait(timeout=wait)
            return
        except Exception:
            pass


def cmd_exec(limit, log, cwd, argv):
    t = time.time()
    limited = False
    with open(log, 'ab') as lf:
        try:
            p = subprocess.Popen(argv, cwd=cwd, stdout=lf, stderr=subprocess.STDOUT,
                                 stdin=subprocess.DEVNULL, start_new_session=True)
        except Exception as e:
            lf.write(('could not start: %s\n' % e).encode())
            print('exit=start-error seconds=0 (%s)' % e)
            return 127
        try:
            rc = p.wait(timeout=limit)
        except subprocess.TimeoutExpired:
            limited = True
            stop_group(p)
            rc = p.returncode
            lf.write(('\n[time limit of %d s reached; stopped]\n' % limit).encode())
    secs = time.time() - t
    print('exit=%s seconds=%.0f%s' % (rc, secs, ' TIME-LIMIT' if limited else ''))
    sys.stdout.flush()
    return 124 if limited else (rc if isinstance(rc, int) and rc >= 0 else 128 + abs(rc or 0))


def first_line(b, n=200):
    s = b.decode('utf-8', 'replace').strip().splitlines()
    return (s[0][:n] if s else '').replace('\t', ' ')


def strip_eol(b):
    if b.endswith(b'\r\n'):
        return b[:-2]
    if b.endswith(b'\n'):
        return b[:-1]
    return b


def cmd_cases(cases_json, in_dir, work, out, aid):
    with open(cases_json, encoding='ascii') as f:
        m = json.load(f)
    os.makedirs(out, exist_ok=True)
    if os.path.exists(work):
        shutil.rmtree(work)
    os.makedirs(work)
    shutil.copytree(in_dir, os.path.join(work, 'in'))
    J = lambda rel: os.path.join(work, *rel.split('/'))
    for s in m['setup']:
        try:
            if s['op'] == 'mkdir':
                os.makedirs(J(s['dst']), exist_ok=True)
            elif s['op'] == 'copydir':
                os.makedirs(J(s['dst']), exist_ok=True)
                for fn in os.listdir(J(s['src'])):
                    shutil.copyfile(os.path.join(J(s['src']), fn), os.path.join(J(s['dst']), fn))
            elif s['op'] == 'copyfile':
                shutil.copyfile(J(s['src']), J(s['dst']))
            elif s['op'] == 'repeat':
                with open(J(s['src']), 'rb') as f:
                    data = f.read() * s['times']
                with open(J(s['dst']), 'wb') as f:
                    f.write(data)
                print('setup: %s sha256 %s (%d bytes)' % (s['dst'], sha(data), len(data)))
        except Exception as e:
            print('setup: %s %s: %s' % (s['op'], s['dst'], e))
    # the input files are the same bytes on every system
    sums = os.path.join(os.path.dirname(os.path.abspath(cases_json)), 'inputs.sha256')
    bad = 0; n = 0
    if os.path.exists(sums):
        for line in open(sums, encoding='ascii'):
            h, rel = line.rstrip('\n').split('  ', 1)
            n += 1
            try:
                with open(J(rel), 'rb') as f:
                    if sha(f.read()) != h:
                        bad += 1; print('input differs: ' + rel)
            except Exception as e:
                bad += 1; print('input missing: %s (%s)' % (rel, e))
    print('inputs: %d files, %d differ from inputs.sha256' % (n, bad))
    print('binary: %s' % aid)
    if os.path.exists(aid):
        with open(aid, 'rb') as f:
            print('binary sha256 %s' % sha(f.read()))
    else:
        print('binary not found; cases not run')
        return 1
    outs = {}
    rows = []
    for c in m['cases']:
        print('=== %s %s' % (c['id'], c['what']))
        env = dict(os.environ)
        if c['tz'] == 'unset':
            env.pop('TZ', None)
        else:
            env['TZ'] = c['tz']
        argv = [aid] + c['args']
        stdin = open(J(c['stdin']), 'rb') if c['stdin'] else subprocess.DEVNULL
        t = time.time(); limited = False
        try:
            p = subprocess.Popen(argv, cwd=J(c['cwd']) if c['cwd'] != '.' else work, env=env, stdin=stdin,
                                 stdout=subprocess.PIPE, stderr=subprocess.PIPE, start_new_session=True)
            try:
                o, e = p.communicate(timeout=c['timeout'])
            except subprocess.TimeoutExpired:
                limited = True
                stop_group(p)
                o, e = p.communicate()
            rc = p.returncode
        except Exception as ex:
            o, e, rc = b'', ('could not start: %s' % ex).encode(), 'start-error'
        secs = time.time() - t
        if c['stdin']:
            stdin.close()
        outs[c['id']] = o
        if c['save']:
            with open(os.path.join(out, c['id'] + '.out'), 'wb') as f:
                f.write(o)
        with open(os.path.join(out, c['id'] + '.err'), 'wb') as f:
            f.write(e)
        code = rc
        if isinstance(rc, int) and rc < 0:
            code = 'signal %d' % -rc
        if limited:
            code = 'time limit %d s' % c['timeout']
        print('exit %s, %.3f s, stdout %d bytes sha256 %s, without CR %s, stderr %d bytes'
              % (code, secs, len(o), sha(o), sha(o.replace(b'\r', b'')), len(e)))
        if o:
            print('stdout: ' + first_line(o, 160))
        if e:
            print('stderr: ' + first_line(e))
        rows.append([c['id'], str(code), '%.3f' % secs, 'yes' if c['cmp'] else 'no', str(len(o)), sha(o),
                     sha(o.replace(b'\r', b'')), str(len(e)), sha(e), first_line(e)])
        sys.stdout.flush()
    with open(os.path.join(out, 'results.tsv'), 'w', encoding='utf-8') as f:
        f.write('id\texit\tseconds\tcomparable\tout_bytes\tout_sha256\tout_sha256_without_cr\terr_bytes\terr_sha256\terr_first_line\n')
        for r in rows:
            f.write('\t'.join(r) + '\n')
    crows = []
    for k in m['checks']:
        a = outs.get(k['a'])
        res = 'not run'
        if a is not None:
            got = a
            if k['line'] is not None and k['b'] is None:
                parts = a.split(b'\n')
                got = parts[k['line']] if k['line'] < len(parts) else None
            else:
                got = strip_eol(a) if k['line'] is not None or k['file'] else a
            if k['file']:
                with open(J('in/' + k['file']), 'rb') as f:
                    want = f.read()
            elif k['b'] in outs:
                b = outs[k['b']]
                if k['line'] is not None:
                    parts = b.split(b'\n')
                    want = parts[k['line']] if k['line'] < len(parts) else None
                else:
                    want = b
            else:
                want = None
            if got is None or want is None:
                res = 'not run'
            elif got == want:
                res = 'same'
            elif got.replace(b'\r', b'') == want.replace(b'\r', b''):
                res = 'same without CR'
            else:
                res = 'different'
        print('--- %s %s: %s' % (k['id'], k['what'], res))
        crows.append([k['id'], k['what'], res])
    with open(os.path.join(out, 'checks.tsv'), 'w', encoding='utf-8') as f:
        f.write('id\twhat\tresult\n')
        for r in crows:
            f.write('\t'.join(r) + '\n')
    return 0


def cmd_compare(a, b):
    def load(p):
        d = {}
        with open(p, encoding='utf-8') as f:
            next(f)
            for line in f:
                r = line.rstrip('\n').split('\t')
                d[r[0]] = r
        return d
    A, B = load(a), load(b)
    n = 0; diff = 0
    for k in A:
        if k in B and A[k][3] == 'yes':
            n += 1
            if A[k][1] != B[k][1] or A[k][5] != B[k][5]:
                diff += 1
                print('differs: %s exit %s/%s sha256 %s/%s' % (k, A[k][1], B[k][1], A[k][5][:12], B[k][5][:12]))
    print('compared %d comparable cases: %d differ' % (n, diff))
    return 0


if __name__ == '__main__':
    mode = sys.argv[1]
    if mode == 'exec':
        sys.exit(cmd_exec(int(sys.argv[2]), sys.argv[3], sys.argv[4], sys.argv[5:]))
    if mode == 'cases':
        sys.exit(cmd_cases(*sys.argv[2:7]))
    if mode == 'compare':
        sys.exit(cmd_compare(sys.argv[2], sys.argv[3]))
