#!/bin/bash
# Runs the steps of drive.py on the published macOS files. Keeps going after a failure.
export OUT="${OUT:-$PWD/out}" DL="${DL:-$PWD}" JOBDIR="${JOBDIR:-$(cd "$(dirname "$0")" && pwd)}"
export WORK=$(mktemp -d /tmp/app-check.XXXXXX)
export PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
LIMIT="${LIMIT:-1030}"
mkdir -p "$OUT" "$WORK/bin"
{
echo "=== S00 helper"
clang -O1 -Wall -Wno-deprecated-declarations -framework ApplicationServices -o "$WORK/bin/helper" "$JOBDIR/helper.c"; echo "exit=$?"
caffeinate -dims -t 1500 >/dev/null 2>&1 &
CAFF=$!
python3 "$JOBDIR/drive.py" &
MAIN=$!
i=0
while [ $i -lt "$LIMIT" ] && kill -0 $MAIN 2>/dev/null; do sleep 2; i=$((i+2)); done
if kill -0 $MAIN 2>/dev/null; then echo "=== TIME LIMIT"; kill $MAIN; fi
wait $MAIN; echo "steps exit=$?"
pkill -f "$WORK/bin/helper"; pkill -x osascript
python3 "$JOBDIR/drive.py" last; echo "last step exit=$?"
pkill -x Lean2048; pkill -f "$WORK/bin/helper"; kill $CAFF 2>/dev/null
rm -rf "$WORK"
echo "=== END"
} 2>&1 | tee "$OUT/mac.txt"
