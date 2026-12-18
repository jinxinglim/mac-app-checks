#!/bin/bash
# lean-webp 0.1.0-poc.5 (macOS arm64): command-line checks of the published download.
# Inputs: $DL (published files), $OUT (collected), $JOBDIR (this folder, with the test .webp files).
# Every step runs and prints its exit code; nothing here stops on a failure.
DL="${DL:-$HOME/dl}"
OUT="${OUT:-$HOME/out}"
JOBDIR="${JOBDIR:-$(cd "$(dirname "$0")" && pwd)}"
mkdir -p "$OUT"

# Run with a time limit (seconds) and print the exit code.
limited() {
  local t="$1"; shift
  "$@" & local p=$! i=0
  while kill -0 "$p" 2>/dev/null && [ "$i" -lt "$t" ]; do sleep 1; i=$((i + 1)); done
  if kill -0 "$p" 2>/dev/null; then kill "$p" 2>/dev/null; echo "(stopped after $t s)"; fi
  wait "$p"; echo "exit=$?"
}

main() {
W=$(mktemp -d "${TMPDIR:-/tmp}/leanwebp-check.XXXXXX")
echo "work folder: $W"
cleanup() { hdiutil detach -quiet "$W/dmg" >/dev/null 2>&1; chmod -R u+rwx "$W" 2>/dev/null; rm -rf "$W"; }
trap cleanup EXIT

echo "=== setup system"
sw_vers; uname -m
ls -l "$DL"

ZIP="$DL/lean-webp-macos-arm64.zip"
DMG="$DL/lean-webp-macos-arm64.dmg"
UZIP="$DL/lean-webp-macos-arm64-unsigned.zip"
echo "=== FIRST checksums (store page values)"
check() { # file expected
  local h; h=$(shasum -a 256 "$1" 2>/dev/null | cut -d' ' -f1)
  echo "$(basename "$1") $h $([ "$h" = "$2" ] && echo match || echo DIFFERENT)"
}
check "$ZIP" 032bad040659746fa60b95058e91c0f1aff453ba77e133202206cebbb5760e4c
check "$DMG" dee45722edcc22dacc7bfef37598c182ea8321eb928ce90882617d6b30ac0aef
[ -f "$UZIP" ] && check "$UZIP" 0a21c2dc24d5cb0fe5588e17acd4a552847aaa48f6497e607987b6812e5069b5
echo "=== FIRST checksums (SHA256SUMS)"
if [ -f "$DL/SHA256SUMS" ]; then
  while read -r h f; do
    if [ -f "$DL/$f" ]; then a=$(shasum -a 256 "$DL/$f" | cut -d' ' -f1); echo "$f $([ "$a" = "$h" ] && echo OK || echo DIFFERENT)"; else echo "$f (not downloaded)"; fi
  done < "$DL/SHA256SUMS"
else echo "SHA256SUMS not present"; fi

echo "=== setup test files"
mkdir -p "$W/w"
cp "$JOBDIR"/*.webp "$W/w/"
(cd "$W/w" && shasum -a 256 -c "$JOBDIR/files.sha256" | grep -v ': OK$'); echo "test files: $( (cd "$W/w" && shasum -a 256 -c "$JOBDIR/files.sha256" >/dev/null 2>&1) && echo all OK || echo DIFFERENT)"

echo "=== setup unpack zip"
mkdir -p "$W/zip"
ditto -x -k "$ZIP" "$W/zip"; echo "ditto exit=$?"
(cd "$W/zip" && find . | sort)
B=$(find "$W/zip" -path '*/bin/webp-verify' -type f | head -1)
echo "binary: $B"
[ -n "$B" ] || { echo "binary not found"; B=/usr/bin/false; }
L=$(find "$W/zip" -name LIMITS.md | head -1)
R=$(find "$W/zip" -name README.md | head -1)

echo "=== FIRST signature of the program (codesign, Gatekeeper)"
codesign -dv --verbose=2 "$B" 2>&1 | grep -E "^Identifier|^Authority|^TeamIdentifier|^Timestamp|^Runtime|flags"
codesign --verify --strict --verbose=2 "$B"; echo "codesign verify exit=$?"
spctl -a -t exec -vv "$B"; echo "spctl exit=$?"
echo "=== FIRST signature of the dmg"
codesign -dv --verbose=2 "$DMG" 2>&1 | grep -E "^Identifier|^Authority|^TeamIdentifier|^Timestamp|not signed"
spctl -a -t open --context context:primary-signature -vv "$DMG"; echo "spctl dmg exit=$?"
echo "=== FIRST program with a quarantine mark"
mkdir -p "$W/q"; cp "$B" "$W/q/webp-verify"
xattr -w com.apple.quarantine "0081;00000000;Safari;" "$W/q/webp-verify"; xattr -l "$W/q/webp-verify"
limited 60 "$W/q/webp-verify" version
sleep 2; screencapture -x "$OUT/quarantine.png"; echo "screenshot exit=$?"

echo "=== FIRST install from the dmg"
mkdir -p "$W/dmg" "$W/inst"
hdiutil attach -nobrowse -readonly -noautoopen -mountpoint "$W/dmg" "$DMG" </dev/null | tail -2; echo "attach exit=${PIPESTATUS[0]}"
(cd "$W/dmg" && find . | sort)
echo "=== MAC-5 license file in the dmg"
echo "license-like names in dmg: $(find "$W/dmg" | grep -i -c -E 'licen|copying')"
find "$W/dmg" -iname 'LICENSE*' -exec head -3 {} \;
cp -R "$W/dmg/"* "$W/inst/"; echo "copy exit=$?"
IB=$(find "$W/inst" -path '*/bin/webp-verify' -type f | head -1)
echo "installed binary: $IB"
[ -n "$IB" ] && echo "dmg binary sha256 $(shasum -a 256 "$IB" | cut -d' ' -f1), zip binary sha256 $(shasum -a 256 "$B" | cut -d' ' -f1)"
hdiutil detach -quiet "$W/dmg"; echo "detach exit=$?"
[ -n "$IB" ] || IB="$B"

echo "=== MAC-4 version"
"$B" version; echo "exit=$?"
"$B" --version; echo "exit=$?"
"$IB" version; echo "installed copy exit=$?"

echo "=== MAC-5 files in the zip"
zipinfo -1 "$ZIP"; echo "zipinfo exit=$?"
echo "license-like names in zip: $(zipinfo -1 "$ZIP" | grep -i -c -E 'licen|copying')"
[ -f "$UZIP" ] && echo "license-like names in unsigned zip: $(zipinfo -1 "$UZIP" | grep -i -c -E 'licen|copying')"
find "$W/zip" -iname 'LICENSE*' -exec head -3 {} \;

cd "$W/w"
run() { # label, then the arguments for the installed program
  local label="$1"; shift
  "$IB" "$@" > o.txt 2> e.txt; local e=$?
  echo "[$label] exit=$e stdout=[$(head -3 o.txt | tr '\n' '|')] ($(wc -l < o.txt | tr -d ' ') lines) stderr=[$(head -3 e.txt | tr '\n' '|')]"
}
refhash() { grep " $1" "$JOBDIR/ref_pam.sha256" | cut -d' ' -f1; }

echo "=== FIRST main features"
run "info photo.webp" info photo.webp
run "decode photo.webp" decode photo.webp
run "decode photo.webp -o photo.pam" decode photo.webp -o photo.pam
run "decode photo.webp -o photo.png" decode photo.webp -o photo.png
run "decode a.webp -o a.pam" decode a.webp -o a.pam
run "decode one.webp -o one.pam" decode one.webp -o one.pam
for f in photo a one; do h=$(shasum -a 256 $f.pam 2>/dev/null | cut -d' ' -f1); echo "$f.pam $h $([ "$h" = "$(refhash $f.ref.pam)" ] && echo same-as-reference || echo DIFFERENT)"; done
echo "=== FIRST reopen the PNG"
sips -g format -g pixelWidth -g pixelHeight -g hasAlpha photo.png; echo "sips exit=$?"
sips -s format bmp photo.png --out photo.bmp >/dev/null 2>&1; echo "sips convert exit=$? bmp size $(stat -f %z photo.bmp 2>/dev/null)"
echo "=== FIRST bad input"
run "decode lossy_rgb.webp" decode lossy_rgb.webp
run "info lossy_rgb.webp" info lossy_rgb.webp
run "decode lossy.webp (lossy with alpha)" decode lossy.webp
run "decode notwebp.webp (a PNG)" decode notwebp.webp
: > empty.webp; run "decode empty.webp" decode empty.webp
head -c 300 /dev/urandom > rnd.bin; run "decode rnd.bin" decode rnd.bin
run "decode cut1.webp" decode cut1.webp

echo "=== MAC-1 decode with -o to the input path (a fresh copy of a.webp for each case)"
h0=$(shasum -a 256 a.webp | cut -d' ' -f1)
fresh() { rm -f self.webp lnk.webp; cp a.webp self.webp; }
same() { [ "$(shasum -a 256 self.webp | cut -d' ' -f1)" = "$h0" ] && echo yes || echo NO; }
selfcase() { # label, output name
  fresh; run "$1" decode self.webp -o "$2"
  echo "self.webp unchanged: $(same); files named self*: $(ls -1 | grep -i '^self' | tr '\n' ' ')"
}
selfcase "decode self.webp -o self.webp" self.webp
selfcase "decode self.webp -o ./self.webp" ./self.webp
selfcase "decode self.webp -o full path" "$W/w/self.webp"
selfcase "decode self.webp -o SELF.WEBP (other letter case)" SELF.WEBP
selfcase "decode self.webp -o Self.webp (other letter case)" Self.webp
fresh; ln -sf self.webp lnk.webp
run "decode self.webp -o lnk.webp (symbolic link)" decode self.webp -o lnk.webp
echo "self.webp unchanged: $(same)"
"$IB" info self.webp; echo "info exit=$?"
cp a.webp h.webp; ln -f h.webp h2.webp
run "decode h.webp -o h2.webp (hard link)" decode h.webp -o h2.webp
echo "h.webp now starts: $(head -c 2 h.webp)"
echo "=== MAC-1 -o to an existing file"
printf 'keep me\n' > exists.pam
run "decode a.webp -o exists.pam" decode a.webp -o exists.pam
echo "exists.pam now: first bytes $(head -c 2 exists.pam), size $(stat -f %z exists.pam)"
echo "=== MAC-1 refused decode with an existing output file"
printf 'keep me\n' > exists2.pam
run "decode rnd.bin -o exists2.pam" decode rnd.bin -o exists2.pam
echo "exists2.pam now: $(cat exists2.pam)"
echo "=== MAC-1 -o -"
run "decode a.webp -o -" decode a.webp -o -
ls -l -- - 2>&1
echo "=== MAC-1 README text on -o"
grep -n -i "replaces a file\|hard link" "$R"; echo "grep exit=$?"

echo "=== MAC-2 read and write errors"
mkdir -p d ro; chmod 555 ro
cp a.webp noread.webp; chmod 000 noread.webp
run "decode . (folder as input)" decode .
run "info d (folder as input)" info d
run "decode noread.webp (mode 000)" decode noread.webp
run "decode a.webp -o /nonexistent/dir/x.pam" decode a.webp -o /nonexistent/dir/x.pam
run "decode a.webp -o ro/x.pam (read-only folder)" decode a.webp -o ro/x.pam
run "decode a.webp -o d (a folder)" decode a.webp -o d
run "decode missing.webp" decode missing.webp
chmod 644 noread.webp; chmod 755 ro

echo "=== MAC-3 crafted container files"
for f in a riff_0 riff_4 riff_ffffffff riff_plus1 chunk_4 chunk_5 cut1; do
  o=$("$IB" decode "$f.webp" 2>&1); e=$?
  echo "$f.webp: exit=$e [$o]"
done
echo "=== MAC-3 LIMITS.md section"
grep -n -A26 "^## Where it" "$L"; echo "grep exit=$?"

echo "=== MAC-6 one-colour 38-byte file declaring 8192x8192"
ls -l solid_8192x8192.webp
/usr/bin/time -l "$IB" decode solid_8192x8192.webp > o1.txt 2> t1.txt; echo "exit=$?"
cat o1.txt; grep -E "real|maximum resident set size|peak memory footprint" t1.txt
echo "=== MAC-6 same file with -o out.pam"
/usr/bin/time -l "$IB" decode solid_8192x8192.webp -o "$W/big.pam" > o2.txt 2> t2.txt; echo "exit=$?"
cat o2.txt; grep -E "real|maximum resident set size|peak memory footprint" t2.txt
ls -l "$W/big.pam"; rm -f "$W/big.pam"
echo "=== MAC-6 same file with -o out.png"
/usr/bin/time -l "$IB" decode solid_8192x8192.webp -o "$W/big.png" > o3.txt 2> t3.txt; echo "exit=$?"
cat o3.txt; grep -E "real|maximum resident set size|peak memory footprint" t3.txt
ls -l "$W/big.png"; rm -f "$W/big.png"
echo "=== MAC-6 memory paragraph in LIMITS.md"
grep -n -i -A9 "^Memory use" "$L"; echo "grep exit=$?"

echo "=== MAC-7 usage errors"
for args in "foo x" "decode" "decode a.webp -o" "decode a.webp extra" "decode a.webp -o a -o b" "decode -o x a.webp" "version x" ""; do
  "$IB" $args > uo.txt 2> ue.txt; e=$?
  echo "args [$args] exit=$e stderr=[$(head -2 ue.txt | tr '\n' '|')] stdout lines=$(wc -l < uo.txt | tr -d ' ')"
done

echo "=== FIRST uninstall (remove the copied folder)"
cd "$W"; rm -rf "$W/inst"; echo "rm exit=$?"; ls "$W/inst" 2>&1
echo "=== done"
}

main 2>&1 | tee "$OUT/run.txt"
