#!/bin/bash
# lean-webp 0.1.0-poc.4 (macOS arm64): command-line checks of the published download.
# Inputs: $DL (published files), $OUT (collected), $JOBDIR (this folder, with the test .webp files).
# Every step runs and prints its exit code; nothing here stops on a failure.
DL="${DL:-$HOME/dl}"
OUT="${OUT:-$HOME/out}"
JOBDIR="${JOBDIR:-$(cd "$(dirname "$0")" && pwd)}"
mkdir -p "$OUT"

main() {
W=$(mktemp -d "${TMPDIR:-/tmp}/leanwebp-check.XXXXXX")
echo "work folder: $W"
cleanup() { hdiutil detach -quiet "$W/dmg" >/dev/null 2>&1; rm -rf "$W"; }
trap cleanup EXIT

echo "=== setup system"
sw_vers; uname -m
ls -l "$DL"

ZIP="$DL/lean-webp-macos-arm64.zip"
DMG="$DL/lean-webp-macos-arm64.dmg"
echo "=== setup checksums"
check() { # file expected
  local h; h=$(shasum -a 256 "$1" 2>/dev/null | cut -d' ' -f1)
  echo "$(basename "$1") $h $([ "$h" = "$2" ] && echo match || echo DIFFERENT)"
}
check "$ZIP" f1d523e9920e811c0ed5bc95a6a145c5501ab72e7b4668d689299e13d6b37bfe
check "$DMG" 75b815dd43a4a83e48fe715036c19c9c79fd15c0f87b07903d819a26bfa2f57f

echo "=== setup test files"
mkdir -p "$W/w"
cp "$JOBDIR"/*.webp "$W/w/"
(cd "$W/w" && shasum -a 256 -c "$JOBDIR/files.sha256"); echo "shasum exit=$?"

echo "=== setup unpack zip"
mkdir -p "$W/zip"
ditto -x -k "$ZIP" "$W/zip"; echo "ditto exit=$?"
(cd "$W/zip" && find . | sort)
B=$(find "$W/zip" -path '*/bin/webp-verify' -type f | head -1)
echo "binary: $B"
[ -n "$B" ] || { echo "binary not found"; B=/usr/bin/false; }
L=$(find "$W/zip" -name LIMITS.md | head -1)

echo "=== MAC-4 version"
"$B" version; echo "exit=$?"
"$B" --version; echo "exit=$?"

echo "=== MAC-5 files in the zip"
zipinfo -1 "$ZIP"; echo "zipinfo exit=$?"
echo "license-like names in zip: $(zipinfo -1 "$ZIP" | grep -i -c -E 'licen|copying')"
echo "=== MAC-5 files in the dmg"
mkdir -p "$W/dmg"
hdiutil attach -nobrowse -readonly -noautoopen -mountpoint "$W/dmg" "$DMG" </dev/null; echo "attach exit=$?"
(cd "$W/dmg" && find . | sort)
echo "license-like names in dmg: $(find "$W/dmg" | grep -i -c -E 'licen|copying')"
DB=$(find "$W/dmg" -path '*/bin/webp-verify' -type f | head -1)
[ -n "$DB" ] && echo "dmg binary sha256 $(shasum -a 256 "$DB" | cut -d' ' -f1), zip binary sha256 $(shasum -a 256 "$B" | cut -d' ' -f1)"
hdiutil detach -quiet "$W/dmg"; echo "detach exit=$?"

cd "$W/w"
echo "=== MAC-1 decode with -o to the input path"
cp a.webp self.webp
echo "before: first bytes $(head -c 4 self.webp), size $(stat -f %z self.webp)"
"$B" decode self.webp -o self.webp; echo "exit=$?"
echo "after: first bytes $(head -c 2 self.webp), size $(stat -f %z self.webp)"
"$B" info self.webp; echo "info exit=$?"
echo "=== MAC-1 -o to an existing file"
printf 'keep me\n' > exists.pam
"$B" decode a.webp -o exists.pam; echo "exit=$?"
echo "exists.pam now: first bytes $(head -c 2 exists.pam), size $(stat -f %z exists.pam)"
echo "=== MAC-1 refused decode with an existing output file"
head -c 200 /dev/urandom > rnd.bin
printf 'keep me\n' > exists2.pam
"$B" decode rnd.bin -o exists2.pam; echo "exit=$?"
echo "exists2.pam now: $(cat exists2.pam)"
echo "=== MAC-1 -o -"
"$B" decode a.webp -o - > so.txt; echo "exit=$?"
echo "stdout bytes: $(wc -c < so.txt)"; ls -l -- - 2>&1

echo "=== MAC-2 directory as input"
"$B" decode .; echo "exit=$?"
echo "=== MAC-2 -o into a missing folder"
"$B" decode a.webp -o /nonexistent/dir/x.pam; echo "exit=$?"
echo "=== MAC-2 -o into a read-only folder"
mkdir -p ro; chmod 555 ro
"$B" decode a.webp -o ro/x.pam; echo "exit=$?"
chmod 755 ro
echo "=== MAC-2 missing input file"
"$B" decode missing.webp; echo "exit=$?"

echo "=== MAC-3 crafted container files"
for f in a riff_0 riff_4 riff_ffffffff riff_plus1 chunk_4 chunk_5 cut1; do
  o=$("$B" decode "$f.webp" 2>&1); e=$?
  echo "$f.webp: exit=$e [$o]"
done
echo "=== MAC-3 LIMITS.md section"
grep -n -A7 "deliberately differs" "$L"

echo "=== MAC-6 one-colour 38-byte file declaring 8192x8192"
ls -l solid_8192x8192.webp
/usr/bin/time -l "$B" decode solid_8192x8192.webp > o1.txt 2> t1.txt; echo "exit=$?"
cat o1.txt; grep -E "real|maximum resident set size|peak memory footprint" t1.txt
echo "=== MAC-6 same file with -o"
/usr/bin/time -l "$B" decode solid_8192x8192.webp -o "$W/big.pam" > o2.txt 2> t2.txt; echo "exit=$?"
cat o2.txt; grep -E "real|maximum resident set size|peak memory footprint" t2.txt
ls -l "$W/big.pam"; rm -f "$W/big.pam"
echo "=== MAC-6 memory figure in LIMITS.md"
grep -n -i -E "memory|bytes per pixel|megapixel" "$L"; echo "grep exit=$?"

echo "=== MAC-7 usage errors"
for args in "foo x" "decode" "decode a.webp -o" "decode a.webp extra" "decode a.webp -o a -o b"; do
  "$B" $args > u.txt 2>&1; e=$?
  echo "args [$args] exit=$e lines=$(wc -l < u.txt | tr -d ' ') first line: $(head -1 u.txt)"
done

echo "=== done"
}

main 2>&1 | tee "$OUT/run.txt"
