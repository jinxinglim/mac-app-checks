#!/bin/bash
# Checks of the published baif-verify-lean 1.0.0 macOS files. Keeps going after a failure.
WORK=$(mktemp -d /tmp/idf-check.XXXXXX)
mkdir -p "$OUT" "$WORK/gpg" "$WORK/zip" "$WORK/au" "$WORK/s" "$WORK/big"
chmod 700 "$WORK/gpg"
APP=baif-verify-lean
ZIP=$APP-macos-arm64.zip
DMG=$APP-macos-arm64.dmg
KEY=https://verilib.org/v2/releases/keys/D53A2B2E95089C5D4633AE7BB409C3B5D0144D7D.asc
PORT=18545
NODE=http://127.0.0.1:$PORT
README_NODE=https://sepolia.drpc.org
cp "$JOBDIR/sample/"* "$WORK/s/"
touch "$WORK/stamp"

tmo() { perl -e 'alarm shift; exec @ARGV or exit 127' "$@"; }
# run <seconds> <command...>: prints the command, its output and its exit code
run() { local t=$1; shift; echo "\$ $*"; tmo "$t" "$@" </dev/null 2>&1; echo "exit=$?"; }
shot() { tmo 20 screencapture -x "$OUT/$1.png" >/dev/null 2>&1; echo "picture $1.png exit=$?"; }
mark() { xattr -w com.apple.quarantine "0081;$(printf '%x' "$(date +%s)");Safari;$(uuidgen)" "$1"; echo "mark set exit=$?"; xattr -l "$1"; }

core() { # core <program>: the checks named in the README, from the folder with the sample files
  local p=$1
  cd "$WORK/s" || return
  run 60 "$p" --version
  run 60 "$p" -V
  run 60 "$p" --help
  run 60 "$p"
  echo "--- the sample record with its PDF (expected 0, pdf_confirmed)"
  run 60 "$p" evidence.json --pdf document.pdf --rpc $NODE/normal
  echo "--- the record alone (expected 0, confirmed_no_file)"
  run 60 "$p" evidence.json --rpc $NODE/normal
  echo "--- the fingerprint from shasum (expected 0, digest_confirmed)"
  run 60 "$p" evidence.json --sha256 "$(shasum -a 256 document.pdf | cut -c1-64)" --rpc $NODE/normal
  echo "--- with a signer history (expected 0, pdf_confirmed)"
  run 60 "$p" evidence.json --pdf document.pdf --signers signers.json --rpc $NODE/normal
  echo "--- another PDF (expected 1, mismatch)"
  run 60 "$p" evidence.json --pdf other.pdf --rpc $NODE/normal
  echo "--- evidence with one edited digit (expected 1, invalid)"
  run 60 "$p" evidence-edited.json --pdf document.pdf --rpc $NODE/normal
  echo "--- early evidence, block not final yet (expected 2, match_pending)"
  run 60 "$p" early.json --pdf document.pdf --rpc $NODE/pending
  echo "--- record backup (expected 2, processing)"
  run 60 "$p" backup.json --pdf document.pdf --rpc $NODE/normal
  echo "--- evidence file that does not exist (expected 1)"
  run 60 "$p" missing.json --pdf document.pdf --rpc $NODE/normal
  echo "--- PDF that does not exist (expected 1)"
  run 60 "$p" evidence.json --pdf missing.pdf --rpc $NODE/normal
  echo "--- evidence that is not JSON (expected 1)"
  run 60 "$p" text.json --rpc $NODE/normal
  echo "--- short fingerprint (expected 2)"
  run 60 "$p" evidence.json --sha256 ab --rpc $NODE/normal
  echo "--- node name that does not exist (expected 2, unavailable)"
  run 90 "$p" evidence.json --pdf document.pdf --rpc https://no-node.invalid
  echo "--- the node of the README example, asked about the sample record of another network (expected 2)"
  run 90 "$p" evidence.json --pdf document.pdf --rpc $README_NODE
  cd / || return
}

{
echo "=== SETUP system"
sw_vers; uname -m
ls -l "$DL"
echo "assessment status:"; spctl --status 2>&1
command -v curl; curl --version | head -1; /usr/bin/curl --version | head -1
command -v python3; python3 --version 2>&1

echo "=== FT-01 checksums, as the README says"
(cd "$DL" && shasum -a 256 $DMG $ZIP 2>&1)
echo "expected dmg e8e1fe78ba53335e5cff731d0119f79d584edf80e57ce642d8950cf423d161ac"
echo "expected zip ab0d21eeb02c9ec2390afa76fb3c3df50e9ac0acd36833aa308d4c53f8fa5f88"
cat "$DL/SHA256SUMS"
(cd "$DL" && shasum -a 256 -c --ignore-missing SHA256SUMS); echo "exit=$?"

echo "=== FT-02 signature of SHA256SUMS (macOS, then the Linux and Windows lists)"
curl -fsSL --max-time 120 -o "$WORK/key.asc" "$KEY"; echo "fetch key exit=$?"
if command -v gpg >/dev/null 2>&1; then
  GNUPGHOME="$WORK/gpg" gpg --batch --import "$WORK/key.asc" 2>&1; echo "exit=$?"
  for d in "$DL" "$JOBDIR/sums/linux" "$JOBDIR/sums/windows"; do
    echo "--- $(basename "$d")"
    GNUPGHOME="$WORK/gpg" gpg --batch --verify "$d/SHA256SUMS.asc" "$d/SHA256SUMS" 2>&1; echo "exit=$?"
  done
else
  echo "gpg not available on this runner"
fi

echo "=== FT-03 disk image, as on the store page"
mkdir -p "$HOME/Downloads"
cp "$DL/$DMG" "$HOME/Downloads/$DMG"; mark "$HOME/Downloads/$DMG"
run 120 hdiutil verify -quiet "$HOME/Downloads/$DMG"
run 60 spctl -a -vv -t open --context context:primary-signature "$HOME/Downloads/$DMG"
run 60 xcrun stapler validate "$HOME/Downloads/$DMG"
ls /Volumes > "$WORK/vol.before"
newvol() { # the volume that holds the folder, or else the first volume that was not there before
  local v
  for v in /Volumes/*; do [ -e "$v/$APP" ] && { echo "$v"; return; }; done
  ls /Volumes | grep -v -x -F -f "$WORK/vol.before" | head -1 | sed 's|^|/Volumes/|'
}
run 60 open "$HOME/Downloads/$DMG"
VOL=""
for i in $(seq 1 30); do
  VOL=$(newvol)
  [ -n "$VOL" ] && break
  sleep 2
done
if [ -z "$VOL" ]; then
  echo "not mounted by open after 60 s; using hdiutil"
  tmo 120 hdiutil attach -nobrowse "$HOME/Downloads/$DMG" 2>&1 | tail -2
  VOL=$(newvol)
fi
echo "volume: $VOL"
sleep 3; shot 01-disk-image
SRC="$VOL/$APP"
if [ -n "$VOL" ] && [ ! -x "$SRC/$APP" ]; then
  F=$(find "$VOL" -type f -name "$APP" 2>/dev/null | head -1); [ -n "$F" ] && SRC=$(dirname "$F")
fi
echo "folder with the program: $SRC"
[ -n "$VOL" ] && ls -laR "$VOL" 2>&1 | head -60
echo "--- READ ME FIRST.txt"
sed -E 's/[A-Za-z0-9._-]+@[A-Za-z0-9.-]+/(address)/g' "$VOL/READ ME FIRST.txt" 2>&1
echo "--- end of READ ME FIRST.txt"
echo "marks on the volume's program:"; xattr -l "$SRC/$APP" 2>&1

echo "=== FT-04 the folder copied to the home folder"
[ -e "$HOME/$APP" ] && echo "already there: $HOME/$APP"
echo "--- with Finder, as when dragging"
run 90 osascript -e "tell application \"Finder\" to duplicate (POSIX file \"$SRC\" as alias) to (path to home folder)"
shot 02-after-copy
if [ ! -x "$HOME/$APP/$APP" ]; then echo "--- Finder copy not there; with ditto"; run 60 ditto "$SRC" "$HOME/$APP"; fi
H="$HOME/$APP/$APP"
ls -la "$HOME/$APP"
echo "marks on the copied program:"; xattr -l "$H" 2>&1
echo "--- first start, the command of the store page (no arguments: usage and exit 2)"
( time run 90 "$H" ) 2>&1
shot 03-after-first-start
run 60 "$H" --version

echo "=== FT-05 start by name"
run 60 /bin/zsh -c "export PATH=\"\$HOME/$APP:\$PATH\"; $APP --version"
run 60 /bin/zsh -c "cd \"\$HOME/$APP\" && ./$APP --version"

echo "=== FT-06 the zip, as in the README: unzip in Terminal"
cp "$DL/$ZIP" "$WORK/zip/$ZIP"; mark "$WORK/zip/$ZIP"
cd "$WORK/zip" || echo "no folder"
run 60 unzip $ZIP
ls -la $APP
Z="$WORK/zip/$APP/$APP"
echo "marks on the program:"; xattr -l "$Z" 2>&1
run 90 /bin/bash -c "cd $APP && ./$APP --version"
cd /

echo "=== FT-07 the zip opened with Archive Utility"
cp "$DL/$ZIP" "$WORK/au/$ZIP"; mark "$WORK/au/$ZIP"
run 60 open "$WORK/au/$ZIP"
for i in $(seq 1 20); do [ -x "$WORK/au/$APP/$APP" ] && break; sleep 2; done
sleep 2; ls -la "$WORK/au" "$WORK/au/$APP" 2>&1
echo "marks on the program:"; xattr -l "$WORK/au/$APP/$APP" 2>&1
run 90 "$WORK/au/$APP/$APP" --version
shot 04-archive-utility

echo "=== FT-08 the program"
shasum -a 256 "$H" "$Z"
file "$Z"
codesign --verify --strict --verbose=2 "$Z" 2>&1; echo "exit=$?"
codesign -dv --verbose=2 "$Z" 2>&1 | grep -E 'Authority|TeamIdentifier|Identifier|Timestamp|flags'
spctl -a -vv -t install "$Z" 2>&1; echo "spctl install exit=$?"
vtool -show-build "$Z" 2>/dev/null | grep -E 'minos|platform|sdk'
otool -L "$Z"
echo "requirement lines of the README:"; grep -n -E 'macOS 14|system.s own .curl' "$WORK/zip/$APP/README.md"
ls "$WORK/zip/$APP/notices"

echo "=== SETUP made-up network of the repository's tests on 127.0.0.1"
python3 "$JOBDIR/sample_node.py" $PORT "$OUT/node.jsonl" > "$WORK/node.out" 2>&1 &
NODEPID=$!
for i in $(seq 1 30); do
  curl -s --max-time 5 -o /dev/null -H 'Content-Type: application/json' -d '{"jsonrpc":"2.0","id":1,"method":"eth_chainId","params":[]}' $NODE/normal && break
  sleep 1
done
cat "$WORK/node.out"
curl -s --max-time 5 -H 'Content-Type: application/json' -d '{"jsonrpc":"2.0","id":1,"method":"eth_chainId","params":[]}' $NODE/normal; echo
ls -l "$WORK/s"

echo "=== FT-09 checks with the program from the disk image"
core "$H"
echo "=== FT-10 the same with the program from the zip"
core "$Z"

echo "=== FT-11 PDF names"
cd "$WORK/s" || echo "no folder"
mkdir -p "folder é ü"
cp document.pdf "Résumé été.pdf"; cp document.pdf "مستند.pdf"; cp document.pdf "doc 📄.pdf"; cp document.pdf "with space.pdf"; cp document.pdf "folder é ü/document.pdf"
for f in "Résumé été.pdf" "مستند.pdf" "doc 📄.pdf" "with space.pdf" "folder é ü/document.pdf" "$WORK/s/document.pdf" "./document.pdf"; do
  echo "--- $f"
  tmo 60 "$Z" evidence.json --pdf "$f" --rpc $NODE/normal </dev/null 2>&1 | grep -E '"outcome"|baif-verify'; echo "exit=${PIPESTATUS[0]}"
done
echo "--- a PDF without read permission"
cp document.pdf noread.pdf; chmod 000 noread.pdf
run 60 "$Z" evidence.json --pdf noread.pdf --rpc $NODE/normal
echo "--- a folder in place of the PDF"
run 60 "$Z" evidence.json --pdf . --rpc $NODE/normal
cd /

echo "=== FT-12 in a terminal"
cd "$WORK/s" || echo "no folder"
tmo 60 script -q /dev/null "$Z" evidence.json --pdf document.pdf --rpc $NODE/normal </dev/null 2>&1 | cat -v | tail -12; echo "exit=${PIPESTATUS[0]}"
cd /

echo "=== FT-13 the repository's own command-line tests"
echo "--- program from the zip"
tmo 300 python3 "$JOBDIR/repo/SRC/TEST/test_cli.py" --binary "$Z" </dev/null 2>&1; echo "exit=$?"
echo "--- program from the disk image"
tmo 300 python3 "$JOBDIR/repo/SRC/TEST/test_cli.py" --binary "$H" </dev/null 2>&1; echo "exit=$?"

echo "=== FT-14 a 256 MB file"
head -c 268435456 /dev/zero > "$WORK/big/big.pdf"; ls -l "$WORK/big/big.pdf"
( time tmo 300 "$Z" "$WORK/s/evidence.json" --pdf "$WORK/big/big.pdf" --rpc $NODE/normal </dev/null 2>&1 | grep '"outcome"' ) 2>&1
( time shasum -a 256 "$WORK/big/big.pdf" ) 2>&1
rm -f "$WORK/big/big.pdf"

echo "=== FT-15 uninstall, as in the README: remove the folder"
kill "$NODEPID" 2>/dev/null; echo "node stopped exit=$?"
echo "files newer than the start whose name has the program's name:"
tmo 120 find "$HOME" -newer "$WORK/stamp" -iname '*baif*' -not -path "$HOME/work/*" 2>/dev/null | head -20
rm -rf "${HOME:?}/$APP"; echo "exit=$?"; ls -d "$HOME/$APP" 2>&1
[ -n "$VOL" ] && tmo 60 hdiutil detach "$VOL" 2>&1 | tail -1
rm -f "$HOME/Downloads/$DMG"
chmod 644 "$WORK/s/noread.pdf" 2>/dev/null
rm -rf "$WORK"; echo "exit=$?"; ls -d "$WORK" 2>&1
echo "=== END"
} 2>&1 | tee "$OUT/mac.txt"
