#!/bin/bash
# LeanAID (aid-lean) on macOS, built from source.
# Installs elan with its official installer, clones https://github.com/Beneficial-AI-Foundation/LeanAID
# at commit a54fa69, runs the build steps of its README (lake build, aid-lean selftest, lake test),
# runs the cases of cases.json with aid-lean twice (runner.py, beside this script), then the
# README's "Compare with oref0" steps with reduced counts. Keeps going after a failure.
# Run time: up to about 45 minutes. Results: $OUT (log.txt, steps.tsv, logs/, run1/, run2/).
set -u
export OUT="${OUT:-$PWD/out}"
JOBDIR="${JOBDIR:-$(cd "$(dirname "$0")" && pwd)}"
mkdir -p "$OUT/logs"
T0=$(date +%s)
LIMIT_ALL=$((44 * 60))
W=$(mktemp -d /tmp/leanaid-check.XXXXXX)
REPO="$W/LeanAID"
URL=https://github.com/Beneficial-AI-Foundation/LeanAID
COMMIT=a54fa69
OREF0_URL=https://github.com/openaps/oref0
OREF0_COMMIT=88cf032aa74ff25f69464a7d9cd601ee3940c0b3
PY=python3
R="$JOBDIR/runner.py"
AID="$REPO/.lake/build/bin/aid-lean"
export PATH="$HOME/.elan/bin:$PATH"
printf 'step\texit\tseconds\n' > "$OUT/steps.tsv"

left() { echo $(( LIMIT_ALL - ($(date +%s) - T0) )); }
# cap WANT RESERVE: WANT seconds, or less so that RESERVE seconds stay for the steps after it
cap() { local w=$1 l; l=$(( $(left) - $2 )); [ "$l" -lt "$w" ] && w=$l; [ "$w" -lt 30 ] && w=30; echo "$w"; }
# step NAME LIMIT DIR command ...: output in logs/NAME.log, then exit code and seconds
step() {
  local name=$1 lim=$2 dir=$3 res rc; shift 3
  echo; echo "=== $name"
  echo "\$ (cd ${dir/#$W/\$W} && $*)"
  echo "limit $lim s, minute $(( ($(date +%s) - T0) / 60 ))"
  res=$($PY "$R" exec "$lim" "$OUT/logs/$name.log" "$dir" "$@"); rc=$?
  echo "$res"
  tail -n 12 "$OUT/logs/$name.log" | cut -c1-300
  printf '%s\t%s\t%s\n' "$name" "$rc" "$(echo "$res" | sed -n 's/.*seconds=\([0-9]*\).*/\1/p')" >> "$OUT/steps.tsv"
  return $rc
}
build_summary() { # lake's progress lines in a log
  local f=$1
  echo "lines with Built: $(grep -c 'Built' "$f")  with warnings: $(grep -c 'with warnings' "$f")  with error: $(grep -ci 'error' "$f")"
  $PY - "$f" <<'EOF'
import re, sys
rows = []
for l in open(sys.argv[1], encoding='utf-8', errors='replace'):
    m = re.search(r'Built (\S+).*\((?:(\d+)m )?([\d.]+)(ms|s)\)', l)
    if m:
        s = float(m.group(3)) / (1000 if m.group(4) == 'ms' else 1) + 60 * int(m.group(2) or 0)
        rows.append((s, m.group(1)))
rows.sort(reverse=True)
print('modules built: %d, sum of their times %.0f s; slowest:' % (len(rows), sum(r[0] for r in rows)))
for s, n in rows[:8]:
    print('  %7.1f s  %s' % (s, n))
EOF
}

{
echo "=== M00 system"
sw_vers 2>&1; uname -m
echo "cpu: $(sysctl -n machdep.cpu.brand_string), $(sysctl -n hw.ncpu) cores, $(( $(sysctl -n hw.memsize) / 1073741824 )) GB"
df -h /tmp | tail -1
for t in git curl python3 node npm perl shasum clang elan lake; do printf '%-8s %s\n' "$t" "$(command -v $t || echo none)"; done
git --version; python3 --version; echo "node $(node --version 2>&1)"; clang --version 2>&1 | head -1
echo "TZ=${TZ:-unset}; date: $(date)"

echo; echo "=== M01 elan (official installer)"
if command -v elan >/dev/null 2>&1; then
  echo "elan already present: $(command -v elan)"
else
  step M01-elan-install 300 "$W" bash -c 'curl https://raw.githubusercontent.com/leanprover/elan/master/elan-init.sh -sSf | sh -s -- -y --default-toolchain none'
fi
export PATH="$HOME/.elan/bin:$PATH"
elan --version

step M02-clone 300 "$W" git clone "$URL" "$REPO"
step M02-checkout 60 "$REPO" git -c advice.detachedHead=false checkout "$COMMIT"
echo "HEAD $(git -C "$REPO" rev-parse HEAD), origin/main $(git -C "$REPO" rev-parse origin/main)"
cat "$REPO/lean-toolchain"

step M03-toolchain 900 "$REPO" lake --version
(cd "$REPO" && lean --version)

# README "Build and check", line 1
step M04-lake-build "$(cap 1560 720)" "$REPO" lake build
build_summary "$OUT/logs/M04-lake-build.log"
ls -la "$REPO/.lake/build/bin" 2>&1
if [ ! -x "$AID" ]; then
  step M05-lake-build-aid-lean "$(cap 1200 300)" "$REPO" lake build aid-lean
  build_summary "$OUT/logs/M05-lake-build-aid-lean.log"
fi

# README "Build and check", line 3
step M06-selftest 300 "$REPO" .lake/build/bin/aid-lean selftest
cat "$OUT/logs/M06-selftest.log"

echo; echo "=== M07 the binary"
ls -la "$AID"; file "$AID"; shasum -a 256 "$AID"; otool -L "$AID"; codesign -dv "$AID" 2>&1 | head -5
mkdir -p "$W/copy" && cp "$AID" "$W/copy/aid-lean"
(cd "$W/copy" && env -i PATH=/usr/bin:/bin HOME="$W/copy" ./aid-lean selftest; echo "copy outside the repository, empty environment: exit=$?")

echo; echo "=== M08 cases (cases.json), two passes from fresh folders"
step M08-cases-run1 "$(cap 900 420)" "$W" $PY "$R" cases "$JOBDIR/cases.json" "$JOBDIR/in" "$W/run1" "$OUT/run1" "$AID"
step M08-cases-run2 "$(cap 900 360)" "$W" $PY "$R" cases "$JOBDIR/cases.json" "$JOBDIR/in" "$W/run2" "$OUT/run2" "$AID"
$PY "$R" compare "$OUT/run1/results.tsv" "$OUT/run2/results.tsv"
grep -h '^---' "$OUT/logs/M08-cases-run1.log" | cut -c1-200

# README "Build and check", line 2
step M09-lake-test "$(cap 900 60)" "$REPO" lake test

# README "Compare with oref0" (reduced counts)
if [ "$(left)" -gt 420 ]; then
  echo; echo "=== M10 Node 24"
  NODE_MAJOR=$(node --version 2>/dev/null | sed -n 's/^v\([0-9]*\).*/\1/p')
  echo "node on PATH: $(node --version 2>&1)"
  if [ "${NODE_MAJOR:-0}" != 24 ]; then
    ARCH=arm64; [ "$(uname -m)" = x86_64 ] && ARCH=x64
    step M10-node24 300 "$W" bash -c 'curl -fsSLO https://nodejs.org/dist/latest-v24.x/SHASUMS256.txt && f=$(grep -o "node-v24[^ ]*-darwin-'$ARCH'.tar.gz" SHASUMS256.txt | head -1) && echo "$f" && curl -fsSLO "https://nodejs.org/dist/latest-v24.x/$f" && grep " $f\$" SHASUMS256.txt | shasum -a 256 -c - && tar xzf "$f"'
    ND=$(ls -d "$W"/node-v24*-darwin-*/ 2>/dev/null | head -1)
    [ -n "$ND" ] && export PATH="${ND%/}/bin:$PATH"
  fi
  echo "node $(node --version 2>&1), npm $(npm --version 2>&1)"
  step M10-oref0-clone 300 "$REPO" git clone "$OREF0_URL" vendor/oref0
  step M10-oref0-checkout 60 "$REPO/vendor/oref0" git -c advice.detachedHead=false checkout "$OREF0_COMMIT"
  step M10-npm-install "$(cap 600 240)" "$REPO/vendor/oref0" npm install --no-save
  step M11-check-sh "$(cap 600 120)" "$REPO" bash scripts/check.sh
  [ "$(left)" -gt 150 ] && step M12-regress 120 "$REPO" env TZ=UTC node scripts/difftest/regress.js
  if [ "$(left)" -gt 120 ]; then
    echo; echo "=== M13 one decision on oref0's example files, aid-lean and oref0-determine-basal"
    mkdir -p "$OUT/oref0-example"
    EXA=(iob.json temp_basal.json glucose.json profile.json --auto-sens autosens.json --meal meal.json --currentTime 1527924300000)
    (cd "$REPO/vendor/oref0/examples" && TZ=UTC "$AID" determine-basal "${EXA[@]}" > "$OUT/oref0-example/aid-lean.json" 2> "$OUT/oref0-example/aid-lean.err"; echo "aid-lean exit=$?")
    (cd "$REPO/vendor/oref0/examples" && TZ=UTC node ../bin/oref0-determine-basal.js "${EXA[@]}" > "$OUT/oref0-example/oref0.json" 2> "$OUT/oref0-example/oref0.err"; echo "oref0 exit=$?")
    shasum -a 256 "$OUT/oref0-example/"*.json
    $PY -c 'import json,sys; a,b=(json.load(open(p)) for p in sys.argv[1:3]); print("parsed JSON equal:", a==b); print("bytes equal:", open(sys.argv[1],"rb").read()==open(sys.argv[2],"rb").read())' "$OUT/oref0-example/aid-lean.json" "$OUT/oref0-example/oref0.json"
    cut -c1-400 "$OUT/oref0-example/aid-lean.json"
  fi
  [ "$(left)" -gt 150 ] && step M14-findings 120 "$REPO" node scripts/findings/run.js
  [ "$(left)" -gt 300 ] && step M15-difftest-2000 "$(cap 600 120)" "$REPO" env TZ=UTC node scripts/difftest/run.js 2000 7
  if [ "$(left)" -gt 300 ]; then
    step M16-fixes-apply 120 "$REPO" bash scripts/fixes/apply.sh
    step M16-fixes-test "$(cap 300 90)" "$REPO" env TZ=UTC node scripts/fixes/test.js
  fi
  [ "$(left)" -gt 300 ] && step M17-iobtest-300 "$(cap 600 90)" "$REPO" env TZ=UTC node scripts/difftest/iob.js 300 1
else
  echo "=== M10 to M17 left out: $(left) s left"
fi

# a second clone in a folder whose name has a space and accented letters
if [ "$(left)" -gt 600 ]; then
  P2="$HOME/"$'Projets \xc3\xa9t\xc3\xa9'"/Lean AID"
  mkdir -p "$(dirname "$P2")"
  step M18-clone-accented-path 300 "$HOME" git clone "$URL" "$P2"
  step M18-checkout 60 "$P2" git -c advice.detachedHead=false checkout "$COMMIT"
  step M18-lake-build-aid-lean "$(cap 1200 60)" "$P2" lake build aid-lean
  step M18-selftest 300 "$P2" .lake/build/bin/aid-lean selftest
  (cd "$W/run1/in" && TZ=UTC "$P2/.lake/build/bin/aid-lean" determine-basal db/t-flat/iob.json db/t-flat/currenttemp.json db/t-flat/glucose.json db/t-flat/profile.json --auto-sens db/t-flat/autosens.json --meal db/t-flat/meal.json --currentTime 1795003200000 | shasum -a 256; echo "exit=${PIPESTATUS[0]}")
  echo "D02 of run1: $(awk -F"\t" '$1=="D02"{print $6}' "$OUT/run1/results.tsv")"
else
  echo "=== M18 left out: $(left) s left"
fi

echo; echo "=== M19 state of the clone"
git -C "$REPO" status --short | head -30
du -sh "$REPO/.lake" 2>/dev/null
echo; echo "=== steps"
column -t -s "$(printf '\t')" "$OUT/steps.tsv" 2>/dev/null || cat "$OUT/steps.tsv"
echo "=== END after $(( $(date +%s) - T0 )) s"
} 2>&1 | tee "$OUT/log.txt"
