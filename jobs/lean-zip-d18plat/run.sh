#!/bin/bash
# First run of the published macOS downloads of leanzip (a command-line program): .dmg and .zip. About 10 minutes.
# Each step prints "=== Mnn <what>" and its exit codes; a failing step does not stop the others.
W=$(mktemp -d /tmp/lzcheck.XXXXXX); W=$(cd "$W" && pwd -P)
ZIP="$DL/leanzip-macos-arm64.zip"; DMG="$DL/leanzip-macos-arm64.dmg"; UZIP="$DL/leanzip-macos-arm64-unsigned.zip"
WANT_ZIP=b9b0582d8fa02db952fbfdbac85ef08f97c3e3f9ce9ca51080b6a7eb12d63b15
WANT_DMG=3ce45b4185f7352326914edb39a95b5cbad5fe1ddd3412ceec0fff509d674abc
WANT_UZIP=c76e167222acc8c0e7ce1e8d35538918151106938ce85c8024ef9d739e023ff4
lim() { perl -e 'alarm shift @ARGV; exec @ARGV or exit 127' "$@"; }
shot() { screencapture -x "$OUT/$1.png"; echo "picture $1.png exit=$?"; }
sz() { if [ -e "$1" ]; then echo "$1 size $(stat -f %z "$1")"; else echo "$1 absent"; fi; }
PY=$(command -v python3)
TXT="$JOBDIR/t2414.txt"

echo "=== M00 system"
sw_vers; uname -m; sysctl -n hw.memsize; df -h "$W" | tail -1; echo "python: $PY $($PY --version 2>&1)"; gzip --version 2>&1 | head -1
ls -la "$DL"

echo "=== M01 checksums"
for pair in "$ZIP:$WANT_ZIP" "$DMG:$WANT_DMG" "$UZIP:$WANT_UZIP"; do
  f=${pair%%:*}; want=${pair##*:}
  if [ -f "$f" ]; then got=$(shasum -a 256 "$f" | cut -d' ' -f1); echo "$(basename "$f") sha256 $got"; [ "$got" = "$want" ] && echo "  matches the published value" || echo "  DIFFERENT from $want"; else echo "$(basename "$f") not in the download folder"; fi
done
if [ -f "$DL/SHA256SUMS" ]; then cat "$DL/SHA256SUMS"; (cd "$DL" && shasum -a 256 -c --ignore-missing SHA256SUMS 2>&1); echo "shasum -c --ignore-missing exit=$?"; fi
if command -v gpg >/dev/null; then
  echo "gpg present: $(gpg --version | head -1)"
  export GNUPGHOME="$W/gnupg"; mkdir -p "$GNUPGHOME"; chmod 700 "$GNUPGHOME"
  lim 30 curl -fsS -o "$W/key.asc" https://verilib.org/v2/releases/keys/D53A2B2E95089C5D4633AE7BB409C3B5D0144D7D.asc; echo "key download exit=$?"
  if [ -s "$W/key.asc" ]; then gpg --batch --import "$W/key.asc" 2>&1 | tail -3; (cd "$DL" && gpg --batch --verify SHA256SUMS.asc SHA256SUMS 2>&1); echo "gpg --verify exit=$?"; fi
  unset GNUPGHOME
else echo "gpg not installed"; fi

echo "=== M02 the .dmg: signature, open it with a download mark, copy the leanzip folder"
codesign -dvvv "$DMG" 2>&1 | grep -v -E '^(Hash|CandidateCDHash|CDHash)'; echo "codesign -d exit=$?"
spctl -a -vvv -t open --context context:primary-signature "$DMG" 2>&1; echo "spctl open exit=$?"
xcrun stapler validate "$DMG" 2>&1 | tail -2; echo "stapler exit=$?"
lim 120 hdiutil verify "$DMG" 2>&1 | tail -2; echo "hdiutil verify exit=$?"
mkdir -p "$W/q" "$W/dm" "$W/home"; cp "$DMG" "$W/q/dl.dmg"
xattr -w com.apple.quarantine "0081;$(printf %x $(date +%s));Safari;" "$W/q/dl.dmg"; xattr -l "$W/q/dl.dmg"
yes | lim 120 hdiutil attach -nobrowse -readonly -mountpoint "$W/dm" "$W/q/dl.dmg" | tail -3; echo "attach exit=${PIPESTATUS[1]}"
ls -la "$W/dm" "$W/dm/leanzip" 2>&1
ditto "$W/dm/leanzip" "$W/home/leanzip"; echo "copy exit=$?"
I="$W/home/leanzip/leanzip"
xattr -l "$I"
ls -la "$W/home/leanzip"
echo "--- first start of the copied program (download mark kept by the copy)"
lim 60 "$I" --version; echo "exit=$?"
sleep 3; shot m02-after-first-start-from-dmg
lim 60 "$I" --self-test; echo "exit=$?"
codesign --verify --strict --verbose=2 "$I" 2>&1; echo "codesign --verify exit=$?"
spctl -a -vvv -t install "$I" 2>&1; echo "spctl install exit=$?"
osascript -e 'tell application "System Events" to get name of every process whose visible is true' 2>&1
echo "--- the page's example"
mkdir -p "$W/ex" && cd "$W/ex" && head -c 3000000 "$I" > mybigfile.dat && shasum -a 256 mybigfile.dat
lim 60 "$I" mybigfile.dat; echo "exit=$?"
mv mybigfile.dat mybigfile.orig; lim 60 "$I" -d mybigfile.dat.gz; echo "exit=$?"
cmp mybigfile.dat mybigfile.orig && echo "unpacked file equals the original"; cd "$W"; rm -rf "$W/ex"

echo "=== M03 the .zip: unpack (unzip and ditto), signature, compare with the .dmg"
mkdir -p "$W/u" "$W/d"
unzip -q "$ZIP" -d "$W/u"; echo "unzip exit=$?"
ditto -x -k "$ZIP" "$W/d"; echo "ditto exit=$?"
(cd "$W/u" && find . -type f | sort | xargs shasum -a 256) > "$W/u.sum"; (cd "$W/d" && find . -type f | sort | xargs shasum -a 256) > "$W/d.sum"
cat "$W/u.sum"; cmp "$W/u.sum" "$W/d.sum" && echo "unzip and ditto give the same files"
(cd "$W/home" && find . -type f | sort | xargs shasum -a 256) > "$W/h.sum"; diff "$W/u.sum" "$W/h.sum" && echo "the .dmg holds the same files as the .zip"
B="$W/u/leanzip/leanzip"
ls -l "$B"; file "$B"; lipo -archs "$B"; otool -L "$B"
codesign -dvvv "$B" 2>&1 | grep -E '^(Identifier|Authority|TeamIdentifier|Timestamp|Runtime)'; echo "codesign -d exit=$?"
codesign --verify --strict --verbose=2 "$B" 2>&1; echo "codesign --verify exit=$?"
spctl -a -vvv -t install "$B" 2>&1; echo "spctl install exit=$?"
mkdir -p "$W/qz"; cp "$ZIP" "$W/qz/dl.zip"; xattr -w com.apple.quarantine "0081;$(printf %x $(date +%s));Safari;" "$W/qz/dl.zip"
ditto -x -k "$W/qz/dl.zip" "$W/qz"; echo "ditto exit=$?"
xattr -p com.apple.quarantine "$W/qz/leanzip/leanzip" >/dev/null 2>&1 && echo "download mark carried over by ditto" || { echo "no mark after ditto; setting it on the program"; xattr -w com.apple.quarantine "0081;$(printf %x $(date +%s));Safari;" "$W/qz/leanzip/leanzip"; }
lim 60 "$W/qz/leanzip/leanzip" --version; echo "exit=$?"
sleep 2; shot m03-after-first-start-from-zip
echo "README.txt:"; cat "$W/u/leanzip/README.txt"

[ -x "$I" ] || { echo "the copy from the .dmg is not there; using the program from the .zip"; I="$B"; }

echo "=== M04 basic commands"
for a in --version --help -h --self-test ""; do echo "\$ leanzip $a"; lim 60 "$I" $a; echo "exit=$?"; done
echo "--- time for five runs of --version"; for i in 1 2 3 4 5; do /usr/bin/time -p "$I" --version 2>&1 | tr '\n' ' '; echo; done

echo "=== M05 writing to a small disk image that is full"
S="$W/s"; T="$W/mnt"; mkdir -p "$S" "$T"
cp "$TXT" "$S/t.txt"; "$I" compress "$S/t.txt" "$S/x.gz"; echo "prepare exit=$?"; sz "$S/t.txt"; sz "$S/x.gz"
hdiutil create -size 2m -fs HFS+ -volname LZSMALL "$W/small.dmg"; echo "create exit=$?"
hdiutil attach -nobrowse -mountpoint "$T" "$W/small.dmg"; echo "attach exit=$?"
df -k "$T" | tail -1
fillup() { dd if=/dev/zero of="$T/fill" bs=4096 2>/dev/null; dd if=/dev/zero of="$T/fill2" bs=512 2>/dev/null; df -k "$T" | tail -1; }
for r in 1 2; do
  echo "--- round $r"
  rm -f "$T"/* 2>/dev/null; fillup
  lim 60 "$I" compress "$S/t.txt" "$T/out.gz"; echo "compress onto the full image: exit=$?"; sz "$T/out.gz"
  rm -f "$T"/* 2>/dev/null; fillup
  lim 60 "$I" decompress "$S/x.gz" "$T/out"; echo "decompress onto the full image: exit=$?"; sz "$T/out"
  rm -f "$T"/* 2>/dev/null; cp "$S/t.txt" "$T/t.txt"; printf 'OLD COPY\n' | gzip > "$T/t.txt.gz"; fillup
  (cd "$T" && lim 60 "$I" -f t.txt); echo "-f over an existing .gz on the full image: exit=$?"; sz "$T/t.txt.gz"
  rm -f "$T"/* 2>/dev/null; cp "$S/t.txt" "$T/t.txt"; fillup
  (cd "$T" && lim 60 "$I" t.txt); echo "short form on the full image: exit=$?"; sz "$T/t.txt.gz"
  rm -f "$T"/* 2>/dev/null; head -c 3000000 /dev/zero | gzip > "$T/z.gz"; printf 'keep this\n' > "$T/z"
  (cd "$T" && lim 60 "$I" -d -f z.gz); echo "-d -f of 3 MB on a 2 MB image, over an existing file: exit=$?"; sz "$T/z"
  rm -f "$T/z"; (cd "$T" && lim 60 "$I" decompress z.gz out); echo "decompress of 3 MB: exit=$?"; sz "$T/out"
  rm -f "$T/out"; (cd "$T" && lim 60 "$I" -d z.gz); echo "-d of 3 MB: exit=$?"; sz "$T/z"
  rm -f "$T/z"; (cd "$T" && gzip -dk z.gz); echo "gzip -dk of 3 MB: exit=$?"; sz "$T/z"
done
hdiutil detach "$T"; echo "detach exit=$?"; rm -f "$W/small.dmg"

for r in 1 2; do
  echo; echo "######## round $r"
  LZ="$I" TEXTFILE="$TXT" lim 330 "$PY" -I "$JOBDIR/checks.py" $r "$W/r$r" main; echo "checks exit=$?"
  rm -rf "$W/r$r"
done
for r in 1 2; do
  echo "=== M20 large file, round $r"
  LZ="$I" TEXTFILE="$TXT" lim 600 "$PY" -I "$JOBDIR/checks.py" $r "$W/big$r" big; echo "checks exit=$?"
  rm -rf "$W/big$r"
done

echo "=== M99 remove"
hdiutil detach "$W/dm"; echo "detach exit=$?"
ls -la ~/Library/Application\ Support 2>/dev/null | grep -i -E 'lean|zip' ; ls -la ~/Library/Preferences 2>/dev/null | grep -i -E 'lean|zip'; echo "(no entries above means none)"
rm -rf "$W/home/leanzip"; [ -e "$W/home/leanzip" ] && echo "copied folder still there" || echo "copied folder removed"
rm -rf "$W"; [ -e "$W" ] && echo "folder still there" || echo "test folder removed"
echo "=== END"
