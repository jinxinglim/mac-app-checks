#!/bin/bash
# A few more steps with the window of the published LeanNES 1.0.0 for macOS. No network.
OUT=${OUT:-$PWD/out}; DL=${DL:-$PWD}; JOBDIR=${JOBDIR:-$(cd "$(dirname "$0")" && pwd)}
W=$(mktemp -d /tmp/nes-check.XXXXXX); W=$(cd "$W" && pwd -P); T="$W/t"
mkdir -p "$OUT" "$T" "$W/bin" "$W/mnt"
sw_vers; (cd "$DL" && shasum -a 256 LeanNES-macos-arm64.dmg)
cp "$JOBDIR/test-program.nes" "$JOBDIR"/own/*.nes "$T/"
hdiutil attach -nobrowse -readonly -mountpoint "$W/mnt" "$DL/LeanNES-macos-arm64.dmg" >/dev/null; echo "attach exit=$?"
if [ -e /Applications/LeanNES.app ]; then echo "LeanNES.app is there already: nothing done"; hdiutil detach "$W/mnt"; exit 0; fi
ditto "$W/mnt/LeanNES.app" /Applications/LeanNES.app; echo "copy exit=$?"
hdiutil detach "$W/mnt" >/dev/null; echo "detach exit=$?"
clang -O1 -Wno-deprecated-declarations -framework ApplicationServices -o "$W/bin/helper" "$JOBDIR/helper.c"; echo "helper exit=$?"
W="$W" T="$T" OUT="$OUT" DL="$DL" JOBDIR="$JOBDIR" PYTHONUNBUFFERED=1 perl -e 'alarm shift @ARGV; exec @ARGV' 600 python3 "$JOBDIR/steps.py" </dev/null 2>&1; echo "steps exit=$?"
# stop only what these steps started
if [ -f "$W/started-pids" ]; then
  while read -r p; do if [ "$(ps -o ucomm= -p "$p" | tr -d ' ')" = LeanNES ]; then kill "$p"; echo "stopped $p"; fi; done < "$W/started-pids"
fi
rm -rf /Applications/LeanNES.app; echo "END"
