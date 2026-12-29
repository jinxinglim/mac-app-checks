#!/bin/bash
# Builds a public Lean library from source, builds the programs of its tutorial and a few small ones, and uses them.
# Keeps going after a failure. Output: $OUT/mac.txt, $OUT/*.png, $OUT/logs/*.
export OUT="${OUT:-$PWD/out}" JOBDIR="${JOBDIR:-$(cd "$(dirname "$0")" && pwd)}"
export WORK=$(mktemp -d /tmp/app-check.XXXXXX); WORK=$(cd "$WORK" && pwd -P)
export PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 LANG=en_US.UTF-8
LIMIT="${LIMIT:-2370}"
mkdir -p "$OUT/logs" "$WORK/bin"
{
echo "=== S00 helper"
clang -O1 -Wall -Wno-deprecated-declarations -framework ApplicationServices -o "$WORK/bin/helper" "$JOBDIR/helper.c"; echo "exit=$?"
caffeinate -dims -t 2700 >/dev/null 2>&1 &
CAFF=$!
python3 "$JOBDIR/drive.py" &
MAIN=$!
i=0
while [ $i -lt "$LIMIT" ] && kill -0 $MAIN 2>/dev/null; do sleep 2; i=$((i+2)); done
if kill -0 $MAIN 2>/dev/null; then echo "=== TIME LIMIT"; kill $MAIN; sleep 2; kill -9 $MAIN 2>/dev/null; fi
wait $MAIN; echo "steps exit=$?"
pkill -f "$WORK/"; pkill -x osascript; pkill -x lake; kill $CAFF 2>/dev/null
echo "=== END after $SECONDS s"
} 2>&1 | tee "$OUT/mac.txt"
exit 0
