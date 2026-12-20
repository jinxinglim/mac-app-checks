#!/bin/bash
# Runs the "Verify it yourself" steps of a certificate page as written, then compares the result with the published manifest.
set -u
C=5579
IMG='verilib/probe-lean-repo-5579@sha256:0a1e4031656c9b5d42865eab3872d944d6e9e5f939ed9d8e24170bfd589f7bec'
cd "$RUNNER_TEMP"; mkdir -p work && cd work
echo "=== system"; uname -a; docker version --format '{{.Server.Version}}'; df -h . | tail -1
echo "=== get script"; curl -fsSL -o verify.sh "https://verilib.org/v2/certificates/$C/public/verify.sh"; echo "exit $?"; sha256sum verify.sh
echo "=== image"; start=$(date +%s); timeout 900 docker pull "$IMG" 2>&1 | tail -3; echo "pull exit ${PIPESTATUS[0]} in $(( $(date +%s)-start )) s"
docker image inspect "$IMG" --format 'created={{.Created}} size={{.Size}} entrypoint={{json .Config.Entrypoint}} cmd={{json .Config.Cmd}} env={{json .Config.Env}}' | cut -c1-1500
echo "=== files in the image (top level and any source-like folders)"
timeout 120 docker run --rm --entrypoint sh "$IMG" -c 'ls -la /; for d in /src /repo /work /workspace /app /code /home; do [ -d "$d" ] && { echo "-- $d"; ls -la "$d" | head -20; }; done; find / -maxdepth 4 -name lakefile.toml -o -maxdepth 4 -name lakefile.lean 2>/dev/null | grep -v "^/proc" | head -10' 2>&1 | head -80
echo "=== DIAGNOSTIC: the page's steps with LC_ALL=C (each network fetch logged with its time; trace in verify-trace.txt)"; start=$(date +%s)
mkdir -p "$RUNNER_TEMP/shim"; REAL=$(command -v curl)
cat > "$RUNNER_TEMP/shim/curl" <<SH
#!/bin/bash
t0=\$(date +%s); "$REAL" --max-time 600 "\$@"; rc=\$?
echo "\$(date -u +%H:%M:%S) curl rc=\$rc \$(( \$(date +%s)-t0 ))s \$*" | cut -c1-400 >> "$OUT/curl-log.txt"; exit \$rc
SH
chmod +x "$RUNNER_TEMP/shim/curl"
PATH="$RUNNER_TEMP/shim:$PATH" LC_ALL=C timeout 9000 bash -x verify.sh --cert-verify-url 'https://verilib.org' "$IMG" 'VERIFICATION_RESULTS' > "$OUT/verify-run.txt" 2> "$OUT/verify-trace.txt"; rc=$?
echo "--- last trace lines"; tail -n 40 "$OUT/verify-trace.txt" | cut -c1-300; echo "--- curl log"; cat "$OUT/curl-log.txt" 2>/dev/null | tail -40
echo "verify.sh exit $rc after $(( $(date +%s)-start )) s"; tail -c 4000 "$OUT/verify-run.txt"
grep -n -i -E 'clon|git |commit|fetch|checkout|repo_url|branch' "$OUT/verify-run.txt" | head -30
echo "=== compare with the published manifest"
curl -fsSL -o published.json "https://verilib.org/v2/certificates/$C/public/manifest.json"; echo "fetch exit $?"
ls -la VERIFICATION_RESULTS 2>&1 | head -20
if [ -f VERIFICATION_RESULTS/manifest.json ]; then
  cp VERIFICATION_RESULTS/manifest.json "$OUT/reproduced.json"; cp published.json "$OUT/published.json"
  sha256sum VERIFICATION_RESULTS/manifest.json published.json
  python3 - <<'PY'
import json
a=json.load(open('VERIFICATION_RESULTS/manifest.json')); b=json.load(open('published.json'))
print('identical JSON:', a==b)
def keys(o,p=''):
    if isinstance(o,dict):
        for k,v in o.items(): yield from keys(v,p+'/'+k)
    else: yield p,o
da=dict(keys(a)); db=dict(keys(b)); diff=[k for k in sorted(set(da)|set(db)) if da.get(k)!=db.get(k)]
print('differing leaves:', len(diff)); [print(' ',k, str(da.get(k))[:100], '|', str(db.get(k))[:100]) for k in diff[:40]]
PY
else echo "no manifest.json produced"; fi
