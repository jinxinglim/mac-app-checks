#!/bin/bash
# LeanNES: View > Size on the Mac, with the published app and with changed window scripts (v/*.tcl). Only programs started here are stopped.
OUT=${OUT:-$PWD/out}; DL=${DL:-$PWD}; JOBDIR=${JOBDIR:-$(cd "$(dirname "$0")" && pwd)}
W=$(mktemp -d /tmp/nes-size.XXXXXX); W=$(cd "$W" && pwd -P); T="$W/t"; mkdir -p "$OUT" "$T" "$W/bin"
cp "$JOBDIR"/own/*.nes "$T/"
clang -O1 -Wno-deprecated-declarations -framework ApplicationServices -o "$W/bin/helper" "$JOBDIR/helper.c"; echo "helper: exit=$?"
clang -O1 -Wno-deprecated-declarations -framework ApplicationServices -o "$W/bin/slow" "$JOBDIR/slow.c"; echo "slow: exit=$?"
for v in published pr3; do
  mkdir -p "$W/$v"; ditto -x -k "$DL/LeanNES-macos-arm64.zip" "$W/$v"
  [ $v = published ] && continue
  cp "$JOBDIR/v/$v.tcl" "$W/$v/LeanNES.app/Contents/Resources/window.tcl"
  codesign --force --sign - "$W/$v/LeanNES.app" 2>&1 | tail -1
done
caffeinate -dims -t 900 >/dev/null 2>&1 & CAFF=$!
W="$W" T="$T" OUT="$OUT" DL="$DL" JOBDIR="$JOBDIR" PYTHONUNBUFFERED=1 perl -e 'alarm shift @ARGV; exec @ARGV' 600 python3 "$JOBDIR/sizes.py" </dev/null 2>&1; echo "sizes exit=$?"
kill $CAFF 2>/dev/null
echo "=== END after $SECONDS s"
