#!/bin/bash
# Version and message checks for the published macOS files. Keeps going after a failure.
WORK=$(mktemp -d /tmp/leangrep-check.XXXXXX)
MNT="$WORK/mnt"
mkdir -p "$OUT" "$MNT" "$WORK/dmg" "$WORK/zip" "$WORK/rg" "$WORK/data/src"
RG_VERSION=15.2.0
RG_NAME="ripgrep-$RG_VERSION-aarch64-apple-darwin"
RG_URL="https://github.com/BurntSushi/ripgrep/releases/download/$RG_VERSION/$RG_NAME.tar.gz"
RG_SHA=3750b2e93f37e0c692657da574d7019a101c0084da05a790c83fd335bad973e4

run() { echo "\$ $*"; "$@" </dev/null 2>&1; echo "exit=$?"; }

{
echo "=== SETUP system"
sw_vers; uname -m
ls -l "$DL"

echo "=== SETUP checksums"
(cd "$DL" && shasum -a 256 leangrep-macos-arm64.dmg leangrep-macos-arm64.zip)

echo "=== SETUP copy from the disk image"
hdiutil attach -nobrowse -readonly -mountpoint "$MNT" "$DL/leangrep-macos-arm64.dmg" >/dev/null 2>&1; echo "exit=$?"
ls -la "$MNT"
D=$(find "$MNT" -type f -name leangrep 2>/dev/null | head -1)
echo "found: ${D#$MNT/}"
if [ -n "$D" ]; then cp "$D" "$WORK/dmg/leangrep"; echo "exit=$?"; fi
hdiutil detach "$MNT" >/dev/null 2>&1; echo "exit=$?"

echo "=== SETUP unpack the zip"
ditto -x -k "$DL/leangrep-macos-arm64.zip" "$WORK/zip"; echo "exit=$?"
Z="$WORK/zip/leangrep/bin/leangrep"
shasum -a 256 "$WORK/dmg/leangrep" "$Z"

echo "=== SETUP ripgrep $RG_VERSION"
curl -fsSL --retry 3 --max-time 180 -o "$WORK/rg.tar.gz" "$RG_URL"; echo "exit=$?"
GOT=$(shasum -a 256 "$WORK/rg.tar.gz" 2>/dev/null | cut -d' ' -f1)
echo "sha256 $GOT"
RG=""
if [ "$GOT" = "$RG_SHA" ]; then
  tar xzf "$WORK/rg.tar.gz" -C "$WORK/rg"; echo "exit=$?"
  RG="$WORK/rg/$RG_NAME/rg"
  run "$RG" --version
else
  echo "ripgrep not available: its runs are skipped"
fi

echo "=== SETUP test folder"
cd "$WORK/data" || echo "no test folder"
echo 'first TODO line' > src/b.txt; sleep 2
echo 'second TODO line' > src/a.txt; sleep 2
echo 'third TODO line' > src/c.txt
stat -f '%N created %SB' src/a.txt src/b.txt src/c.txt

echo "=== MAC-1 version (disk image)"
run "$WORK/dmg/leangrep" --version
run "$WORK/dmg/leangrep" -V
echo "=== MAC-1 version (zip)"
run "$Z" --version

echo "=== MAC-2 sort created: leangrep (disk image)"
run "$WORK/dmg/leangrep" --sort created TODO src
run "$WORK/dmg/leangrep" --sortr created TODO src
echo "=== MAC-2 sort created: leangrep (zip)"
run "$Z" --sort created TODO src
echo "=== MAC-2 flag -P: leangrep"
run "$Z" -P TODO src
echo "=== MAC-2 sort created: ripgrep"
if [ -n "$RG" ]; then run "$RG" --sort created TODO src; run "$RG" --sortr created TODO src; else echo skipped; fi

echo "=== MAC-3 pattern file is a folder: leangrep (disk image)"
run "$WORK/dmg/leangrep" -f src TODO
echo "=== MAC-3 pattern file is a folder: leangrep (zip)"
run "$Z" -f src TODO
echo "=== MAC-3 pattern file is a folder: ripgrep"
if [ -n "$RG" ]; then run "$RG" -f src TODO; else echo skipped; fi

echo "=== SETUP ordinary search still works"
run "$Z" -n TODO src

cd /; rm -rf "$WORK"
echo "=== END"
} 2>&1 | tee "$OUT/mac.txt"
