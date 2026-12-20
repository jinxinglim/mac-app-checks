#!/bin/bash
# Checks of the published leangrep 0.1.0-poc.2.3 macOS files. Keeps going after a failure.
WORK=$(mktemp -d /tmp/leangrep-check.XXXXXX)
MNT="$WORK/mnt"
mkdir -p "$OUT" "$MNT" "$WORK/dmg" "$WORK/zip" "$WORK/rg" "$WORK/q" "$WORK/data/src" "$WORK/gpg"
chmod 700 "$WORK/gpg"
B=https://verilib.org/v2/repo/5500/releases/c986fe1bddca3198be147c1a74584a4c28d43deb/files/macos-arm64
KEY=https://verilib.org/v2/releases/keys/D53A2B2E95089C5D4633AE7BB409C3B5D0144D7D.asc
RG_VERSION=15.2.0
RG_NAME="ripgrep-$RG_VERSION-aarch64-apple-darwin"
RG_URL="https://github.com/BurntSushi/ripgrep/releases/download/$RG_VERSION/$RG_NAME.tar.gz"
RG_SHA=3750b2e93f37e0c692657da574d7019a101c0084da05a790c83fd335bad973e4

run() { echo "\$ $*"; "$@" </dev/null 2>&1; echo "exit=$?"; }
tmo() { perl -e 'alarm shift; exec @ARGV' "$@"; }
pty() { echo "\$ (pseudo-terminal) $*"; tmo 60 python3 "$JOBDIR/pty_check.py" "$@" </dev/null 2>&1; echo "helper exit=$?"; }

{
echo "=== SETUP system"
sw_vers; uname -m
ls -l "$DL"
command -v python3; python3 --version 2>&1

echo "=== FT-01 checksums"
(cd "$DL" && shasum -a 256 leangrep-macos-arm64.dmg leangrep-macos-arm64.zip leangrep-macos-arm64-unsigned.zip 2>&1)
echo "expected dmg 428aa87d20270b40a3a0eeeeab3760a9d8840acf5aa3b8623bb58c627de479f9"
echo "expected zip 659dae4f679636a6e40114408bf51bfab162ec2bb94f19a74fd812e191f097aa"
if [ ! -f "$DL/SHA256SUMS" ]; then curl -fsSL --max-time 120 -o "$WORK/SHA256SUMS" "$B/SHA256SUMS"; echo "fetch SHA256SUMS exit=$?"; S="$WORK"; else S="$DL"; fi
if [ ! -f "$DL/SHA256SUMS.asc" ]; then curl -fsSL --max-time 120 -o "$WORK/SHA256SUMS.asc" "$B/SHA256SUMS.asc"; echo "fetch SHA256SUMS.asc exit=$?"; SA="$WORK"; else SA="$DL"; fi
cat "$S/SHA256SUMS"
(cd "$DL" && shasum -a 256 -c --ignore-missing "$S/SHA256SUMS"); echo "exit=$?"

echo "=== FT-02 signature of SHA256SUMS with the key the page names"
curl -fsSL --max-time 120 -o "$WORK/key.asc" "$KEY"; echo "fetch key exit=$?"
if command -v gpg >/dev/null 2>&1; then
  GNUPGHOME="$WORK/gpg" gpg --batch --import "$WORK/key.asc" 2>&1; echo "exit=$?"
  GNUPGHOME="$WORK/gpg" gpg --batch --verify "$SA/SHA256SUMS.asc" "$S/SHA256SUMS" 2>&1; echo "exit=$?"
else
  echo "gpg not available on this runner"
fi

echo "=== FT-03 disk image"
hdiutil verify "$DL/leangrep-macos-arm64.dmg" >/dev/null 2>&1; echo "hdiutil verify exit=$?"
hdiutil attach -nobrowse -readonly -mountpoint "$MNT" "$DL/leangrep-macos-arm64.dmg" >/dev/null 2>&1; echo "attach exit=$?"
ls -laR "$MNT" 2>&1 | head -30
D=$(find "$MNT" -type f -name leangrep 2>/dev/null | head -1)
echo "found: ${D#$MNT/}"
if [ -n "$D" ]; then cp -R "$(dirname "$(dirname "$D")")" "$WORK/dmg/"; echo "copy exit=$?"; fi
hdiutil detach "$MNT" >/dev/null 2>&1; echo "detach exit=$?"
DB="$WORK/dmg/leangrep/bin/leangrep"
spctl -a -vv -t open --context context:primary-signature "$DL/leangrep-macos-arm64.dmg" 2>&1; echo "spctl open dmg exit=$?"
spctl -a -vv -t install "$DL/leangrep-macos-arm64.dmg" 2>&1; echo "spctl install dmg exit=$?"
codesign -dv --verbose=2 "$DL/leangrep-macos-arm64.dmg" 2>&1 | grep -E 'Authority|TeamIdentifier|Identifier' ; echo "codesign dmg done"

echo "=== FT-04 zip"
ditto -x -k "$DL/leangrep-macos-arm64.zip" "$WORK/zip"; echo "unpack exit=$?"
ls -laR "$WORK/zip" | head -20
Z="$WORK/zip/leangrep/bin/leangrep"
shasum -a 256 "$DB" "$Z"
echo "README speed lines:"; grep -n -i -A2 'slower than rg' "$WORK/zip/leangrep/README.md"

echo "=== FT-05 signature of the program"
codesign --verify --strict --verbose=2 "$Z" 2>&1; echo "exit=$?"
codesign -dv --verbose=2 "$Z" 2>&1 | grep -E 'Authority|TeamIdentifier|Identifier|Timestamp'
spctl -a -vv -t install "$Z" 2>&1; echo "spctl install exit=$?"
vtool -show-build "$Z" 2>/dev/null | grep -E 'minos|platform' | head -3
cp "$Z" "$WORK/q/leangrep"; xattr -w com.apple.quarantine "0081;00000000;Safari;" "$WORK/q/leangrep"
xattr -l "$WORK/q/leangrep"
run "$WORK/q/leangrep" --version

echo "=== SETUP ripgrep $RG_VERSION"
curl -fsSL --retry 3 --max-time 180 -o "$WORK/rg.tar.gz" "$RG_URL"; echo "exit=$?"
GOT=$(shasum -a 256 "$WORK/rg.tar.gz" 2>/dev/null | cut -d' ' -f1)
echo "sha256 $GOT"
RG=""
if [ "$GOT" = "$RG_SHA" ]; then
  tar xzf "$WORK/rg.tar.gz" -C "$WORK/rg"; echo "exit=$?"
  RG="$WORK/rg/$RG_NAME/rg"
  "$RG" --version | head -1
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
run "$DB" --version
run "$DB" -V
echo "=== MAC-1 version (zip)"
run "$Z" --version
run "$Z" -V

echo "=== MAC-2 sort created: leangrep (disk image)"
run "$DB" --sort created TODO src
run "$DB" --sortr created TODO src
echo "=== MAC-2 sort created: leangrep (zip)"
run "$Z" --sort created TODO src
run "$Z" --sortr created TODO src
echo "=== MAC-2 other refused flag, for comparison: leangrep"
run "$Z" -P TODO src
echo "=== MAC-2 sort created: ripgrep"
if [ -n "$RG" ]; then run "$RG" --sort created TODO src; run "$RG" --sortr created TODO src; else echo skipped; fi

echo "=== MAC-3 pattern file is a folder: leangrep (disk image)"
run "$DB" -f src TODO
echo "=== MAC-3 pattern file is a folder: leangrep (zip)"
run "$Z" -f src TODO
run "$Z" --ignore-file src TODO src
echo "=== MAC-3 pattern file is a folder: ripgrep"
if [ -n "$RG" ]; then run "$RG" -f src TODO; run "$RG" --ignore-file src TODO src; else echo skipped; fi

echo "=== FT-06 command lines compared with ripgrep (program from the zip)"
if [ -n "$RG" ]; then bash "$JOBDIR/cmp.sh" "$Z" "$RG" "$WORK/cmp" 2>&1; else echo skipped; fi
if ! cmp -s "$DB" "$Z"; then
  echo "=== FT-06b the same with the program from the disk image"
  if [ -n "$RG" ]; then bash "$JOBDIR/cmp.sh" "$DB" "$RG" "$WORK/cmp2" 2>&1 | grep -E '^(--- case|stdout|===)'; fi
fi

echo "=== FT-07 output on a pseudo-terminal (program from the zip, then ripgrep)"
for p in "$Z" "$RG"; do
  [ -n "$p" ] || continue
  pty "$p" --version
  pty "$p" -n TODO "$WORK/data/src/a.txt"
  pty "$p" -n TODO "$WORK/data/src/missing.txt"
  pty /bin/bash -c "cd '$WORK/data' && '$p' -n TODO --sort path; echo rc=\$?"
done
echo "=== FT-07b the same with script(1)"
tmo 60 script -q /dev/null "$Z" -n TODO "$WORK/data/src/a.txt" </dev/null 2>&1 | cat -v; echo "exit=${PIPESTATUS[0]}"

echo "=== FT-08 closed standard descriptors (program from the zip, then ripgrep)"
for p in "$Z" "$RG"; do
  [ -n "$p" ] || continue
  echo "--- $p stdout closed"; "$p" -n TODO src/a.txt >&- ; echo "exit=$?"
  echo "--- $p stderr closed, missing file"; "$p" -n TODO src/nosuch.txt 2>&- ; echo "exit=$?"
  echo "--- $p stdin closed, path given"; "$p" -n TODO src/a.txt <&- ; echo "exit=$?"
  echo "--- $p stdin closed, no path"; "$p" -n TODO --sort path <&- ; echo "exit=$?"
  echo "--- $p stdin from a pipe"; printf 'x TODO pipe\n' | "$p" -n TODO ; echo "exit=$?"
done

echo "=== FT-09 a larger input (100,000 lines) and a pathological pattern"
python3 -c "
import random
random.seed(7)
w=['alpha','beta','gamma','delta','TODO','fn','unsafe','Error','x'*40]
with open('$WORK/big.txt','w') as f:
    for i in range(100000): f.write(' '.join(random.choice(w) for _ in range(8))+'\n')
print('lines written')
"
for p in "$Z" "$RG"; do
  [ -n "$p" ] || continue
  /usr/bin/time -p "$p" -c 'unsafe\s+fn' "$WORK/big.txt" </dev/null; echo "exit=$?"
done
python3 -c "print('a'*200000)" > "$WORK/patho.txt"
/usr/bin/time -p perl -e 'alarm shift; exec @ARGV' 60 "$Z" -c '(a|aa)*b' "$WORK/patho.txt" </dev/null; echo "exit=$?"

echo "=== FT-10 Homebrew install as on the store page"
if command -v brew >/dev/null 2>&1; then
  export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1 HOMEBREW_NO_ANALYTICS=1 HOMEBREW_NO_ENV_HINTS=1 HOMEBREW_NO_INSTALLED_DEPENDENTS_CHECK=1
  brew --version | head -1
  tmo 120 brew tap beneficial-ai-foundation/veriapps </dev/null 2>&1 | tail -5; echo "tap exit=${PIPESTATUS[0]}"
  TAPDIR="$(brew --repository)/Library/Taps/beneficial-ai-foundation/homebrew-veriapps"
  ls "$TAPDIR" 2>&1 | head; (cd "$TAPDIR" 2>/dev/null && git log -1 --format='%h %ci' 2>/dev/null)
  F=$(find "$TAPDIR" -name 'leangrep*.rb' 2>/dev/null | head -1)
  echo "formula: ${F#$TAPDIR/}"
  [ -n "$F" ] && grep -n -E 'version|url|sha256|depends|bin\.install|test do' "$F"
  echo "zip of this check: 659dae4f679636a6e40114408bf51bfab162ec2bb94f19a74fd812e191f097aa"
  tmo 300 brew install beneficial-ai-foundation/veriapps/leangrep </dev/null 2>&1 | tail -15; echo "install exit=${PIPESTATUS[0]}"
  BL="$(brew --prefix)/bin/leangrep"
  ls -l "$BL" 2>&1
  if [ -x "$BL" ]; then
    run "$BL" --version
    shasum -a 256 "$(readlink -f "$BL")" "$Z"
    (cd "$WORK/data" && run "$BL" -n TODO src)
    pty "$BL" -n TODO "$WORK/data/src/a.txt"
    codesign -dv --verbose=2 "$(readlink -f "$BL")" 2>&1 | grep -E 'Authority|TeamIdentifier'
  fi
  tmo 60 brew uninstall leangrep </dev/null 2>&1 | tail -3; echo "uninstall exit=${PIPESTATUS[0]}"
  ls -l "$BL" 2>&1
  tmo 60 brew untap beneficial-ai-foundation/veriapps </dev/null 2>&1 | tail -2; echo "untap exit=${PIPESTATUS[0]}"
else
  echo "brew not available on this runner"
fi

echo "=== FT-11 remove the copied files"
cd /; rm -rf "$WORK"; echo "exit=$?"; ls -d "$WORK" 2>&1
echo "=== END"
} 2>&1 | tee "$OUT/mac.txt"
