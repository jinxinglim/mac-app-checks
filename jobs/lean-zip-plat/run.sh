#!/bin/bash
# First run of the published macOS download of leanzip (a command-line program). About 12 minutes.
# Each step prints "=== Mnn <what>" and its exit codes; a failing step does not stop the others.
W=$(mktemp -d /tmp/lzcheck.XXXXXX); W=$(cd "$W" && pwd -P)
ZIP="$DL/leanzip-macos-arm64.zip"
WANT=f7696debac00c870491754700bd0722d86f96d46295f41bf3a66974c095399db
lim() { perl -e 'alarm shift @ARGV; exec @ARGV or exit 127' "$@"; }
shot() { screencapture -x "$OUT/$1.png"; echo "picture $1.png exit=$?"; }
PY=$(command -v python3)

echo "=== M00 system"
sw_vers; uname -m; sysctl -n hw.memsize; df -h "$W" | tail -1; echo "python: $PY $($PY --version 2>&1)"; gzip --version 2>&1 | head -1
ls -la "$DL"

echo "=== M01 checksum"
GOT=$(shasum -a 256 "$ZIP" | cut -d' ' -f1); echo "sha256 $GOT"; [ "$GOT" = "$WANT" ] && echo "matches the published value" || echo "DIFFERENT from $WANT"
if [ -f "$DL/SHA256SUMS" ]; then cat "$DL/SHA256SUMS"; (cd "$DL" && grep ' leanzip-macos-arm64.zip$' SHA256SUMS | shasum -a 256 -c - 2>&1); echo "exit=$?"; fi
command -v gpg >/dev/null && echo "gpg present" || echo "gpg not installed"

echo "=== M02 unpack (unzip and ditto) and signature"
mkdir -p "$W/u" "$W/d"
unzip -q "$ZIP" -d "$W/u"; echo "unzip exit=$?"
ditto -x -k "$ZIP" "$W/d"; echo "ditto exit=$?"
(cd "$W/u" && find . -type f | sort | xargs shasum -a 256) > "$W/u.sum"; (cd "$W/d" && find . -type f | sort | xargs shasum -a 256) > "$W/d.sum"
cat "$W/u.sum"; cmp "$W/u.sum" "$W/d.sum" && echo "unzip and ditto give the same files"
B="$W/u/leanzip/leanzip"
ls -l "$B"; file "$B"; lipo -archs "$B"
otool -L "$B"
otool -l "$B" | grep -A4 LC_BUILD_VERSION | head -6
codesign -dvvv "$B" 2>&1 | grep -v -E '^(Hash|CandidateCDHash|CDHash)' ; echo "codesign -d exit=$?"
codesign --verify --strict --verbose=4 "$B" 2>&1; echo "codesign --verify exit=$?"
spctl -a -vvv -t execute "$B" 2>&1; echo "spctl execute exit=$?"
spctl -a -vvv -t install "$B" 2>&1; echo "spctl install exit=$?"
if command -v syspolicy_check >/dev/null; then lim 120 syspolicy_check distribution "$B" 2>&1 | tail -15; echo "syspolicy_check exit=${PIPESTATUS[0]}"; fi
xcrun stapler validate "$B" 2>&1 | tail -2; echo "stapler exit=$?"
echo "README.txt:"; cat "$W/u/leanzip/README.txt"

echo "=== M03 first start of a copy marked as downloaded by a browser"
mkdir -p "$W/q"; cp "$ZIP" "$W/q/dl.zip"
xattr -w com.apple.quarantine "0081;$(printf %x $(date +%s));Safari;" "$W/q/dl.zip"; xattr -l "$W/q/dl.zip"
ditto -x -k "$W/q/dl.zip" "$W/q"; echo "ditto exit=$?"
if xattr -p com.apple.quarantine "$W/q/leanzip/leanzip" >/dev/null 2>&1; then echo "quarantine carried over by ditto"; else
  echo "no quarantine after ditto; setting it on the program itself"; xattr -w com.apple.quarantine "0081;$(printf %x $(date +%s));Safari;" "$W/q/leanzip/leanzip"; fi
xattr -l "$W/q/leanzip/leanzip"
lim 60 "$W/q/leanzip/leanzip" --version; echo "exit=$?"
sleep 3; shot m03-after-first-start
lim 60 "$W/q/leanzip/leanzip" --self-test; echo "exit=$?"
xattr -l "$W/q/leanzip/leanzip"
osascript -e 'tell application "System Events" to get name of every process whose visible is true' 2>&1

echo "=== M04 basic commands"
for a in --version --help -h --self-test ""; do echo "\$ leanzip $a"; lim 60 "$B" $a; echo "exit=$?"; done
echo "\$ leanzip --help (to a full pipe)"; lim 20 "$B" --help | head -c 1 >/dev/null; echo "exit=${PIPESTATUS[0]}"
echo "--- time for five runs of --version"; for i in 1 2 3 4 5; do /usr/bin/time -p "$B" --version 2>&1 | tr '\n' ' '; echo; done

echo "=== M05 writing to a small disk image that is full"
S="$W/s"; T="$W/mnt"; mkdir -p "$S" "$T"
cp "$W/u/leanzip/README.txt" "$S/t.txt"; "$B" compress "$S/t.txt" "$S/x.gz"; echo "prepare exit=$?"
hdiutil create -size 2m -fs HFS+ -volname LZSMALL "$W/small.dmg"; echo "create exit=$?"
[ -f "$W/small.dmg" ] || { hdiutil create -size 2m -fs MS-DOS -volname LZSMALL "$W/small.dmg"; echo "create (FAT) exit=$?"; }
hdiutil attach -nobrowse -mountpoint "$T" "$W/small.dmg"; echo "attach exit=$?"
df -k "$T" | tail -1
fillup() { dd if=/dev/zero of="$T/fill" bs=4096 2>/dev/null; dd if=/dev/zero of="$T/fill2" bs=512 2>/dev/null; df -k "$T" | tail -1; }
for r in 1 2; do
  echo "--- round $r"
  rm -f "$T"/* 2>/dev/null; fillup
  lim 60 "$B" compress "$S/t.txt" "$T/out.gz"; echo "compress onto the full image: exit=$?"; ls -l "$T/out.gz"; gzip -t "$T/out.gz"; echo "gzip -t exit=$?"
  rm -f "$T"/* 2>/dev/null; fillup
  lim 60 "$B" decompress "$S/x.gz" "$T/out"; echo "decompress onto the full image: exit=$?"; ls -l "$T/out"
  rm -f "$T"/* 2>/dev/null; cp "$S/t.txt" "$T/t.txt"; fillup
  (cd "$T" && lim 60 "$B" t.txt); echo "short form on the full image: exit=$?"; ls -l "$T/t.txt.gz" 2>&1
  (cd "$T" && gzip -k t.txt); echo "gzip -k on the full image: exit=$?"; ls -l "$T/t.txt.gz" 2>&1
  rm -f "$T"/* 2>/dev/null; head -c 3000000 /dev/zero | gzip > "$T/z.gz"; printf 'keep this\n' > "$T/z"
  (cd "$T" && lim 60 "$B" -d -f z.gz); echo "-d -f of 3 MB on a 2 MB image: exit=$?"; ls -l "$T/z"; head -c 10 "$T/z" | od -c | head -1
  rm -f "$T/z"; (cd "$T" && lim 60 "$B" decompress z.gz out); echo "decompress of 3 MB: exit=$?"; ls -l "$T/out" 2>&1
  rm -f "$T/out"; (cd "$T" && gzip -dk z.gz); echo "gzip -dk of 3 MB: exit=$?"; ls -l "$T/z" 2>&1
done
hdiutil detach "$T"; echo "detach exit=$?"; rm -f "$W/small.dmg"

for r in 1 2; do
  echo; echo "######## round $r"
  LZ="$B" lim 330 "$PY" -I "$JOBDIR/checks.py" $r "$W/r$r" main; echo "checks exit=$?"
  rm -rf "$W/r$r"
done
echo "=== M20 large file"
LZ="$B" lim 240 "$PY" -I "$JOBDIR/checks.py" 1 "$W/big" big; echo "checks exit=$?"
rm -rf "$W/big"

echo "=== M99 remove"
ls -la ~/Library/Application\ Support 2>/dev/null | grep -i -E 'lean|zip' ; ls -la ~/Library/Preferences 2>/dev/null | grep -i -E 'lean|zip'; echo "(no entries above means none)"
rm -rf "$W"; [ -e "$W" ] && echo "folder still there" || echo "test folder removed"
echo "=== END"
