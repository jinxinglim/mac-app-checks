#!/bin/bash
# HALean 0.1.0-poc.7 (certificate 5559), macOS arm64 downloads: engine checks and a short first test.
# Inputs: $DL (published files), $OUT (collected), $JOBDIR (this folder: input files and reference outputs).
# Network use: verilib.org (the signing key named on the download page) and pypi.org (the bridge's packages).
DL=${DL:?DL is not set}; OUT=${OUT:?OUT is not set}; JOBDIR=${JOBDIR:-$(cd "$(dirname "$0")" && pwd)}
mkdir -p "$OUT"
W=$(mktemp -d /tmp/halean-check.XXXXXX); cd "$W" || exit 1
touch "$W/marker"
REF=
wd(){ perl -e '$t=shift; alarm $t; exec @ARGV or die "exec failed: $!\n"' "$@"; }   # wd SECONDS command...
now(){ perl -MTime::HiRes=time -e 'printf "%.2f", time'; }
nocr(){ tr -d '\r' < "$1" | shasum -a 256 | cut -c1-16; }
cnt(){ perl -ne 'BEGIN{$p=shift} $n++ while /\Q$p\E/g; END{print $n+0}' "$1" "$2"; }   # cnt TEXT FILE
run(){ # run NAME EXE INPUTFILE [ARGS...]   (reference output: expected_${REF:-NAME}.out)
  local name=$1 exe=$2 inp=$3; shift 3
  local s=$(now); wd 60 "$exe" "$@" < "$inp" > "$OUT/$name.out" 2> "$OUT/$name.err"; local rc=$?; local e=$(now)
  echo "exit=$rc time=$(perl -e "printf '%.2f', $e - $s")s"
  echo "lines in: $(wc -l < "$inp" | tr -d ' ')  reply lines out: $(wc -l < "$OUT/$name.out" | tr -d ' ')  stderr bytes: $(wc -c < "$OUT/$name.err" | tr -d ' ')"
  echo "--- output:"; cat "$OUT/$name.out"
  if [ -s "$OUT/$name.err" ]; then echo "--- stderr:"; head -c 2000 "$OUT/$name.err"; echo; fi
  local ref="$JOBDIR/expected_${REF:-$name}.out"
  if [ -f "$ref" ]; then local a=$(nocr "$OUT/$name.out") b=$(nocr "$ref")
    if [ "$a" = "$b" ]; then echo "--- same as the reference output: yes ($a)"; else echo "--- same as the reference output: no (this run $a, reference $b)"; fi
  fi
}

echo "=== M00 system"
sw_vers; uname -m; date -u; sysctl -n hw.memsize
ls -l "$DL"
for c in python3 python3.13 python3.14 /usr/bin/python3; do p=$(command -v "$c" 2>/dev/null) && echo "$c: $p $("$p" --version 2>&1)"; done
command -v gpg >/dev/null && gpg --version | head -1 || echo "gpg not installed"

echo; echo "=== FT-1 checksums and signature"
cd "$DL" || exit 1
for f in HALean-macos-arm64.zip HALean-macos-arm64.dmg HALean-macos-arm64-unsigned.zip; do
  [ -f "$f" ] || { echo "$f: not in DL"; continue; }
  h=$(shasum -a 256 "$f" | cut -d' ' -f1); l=$(grep " $f\$" SHA256SUMS 2>/dev/null | cut -d' ' -f1)
  echo "$f sha256 $h  SHA256SUMS: ${l:-absent}  equal: $([ "$h" = "$l" ] && echo yes || echo no)"
done
echo "listed for certificate 5559: zip ae235941bcf03cf2ac765559e02f4e9c15f4036f739da69c94f6eadfb8cab5b6, dmg 58b87d4de64a2adee46330ee6442f67ced6b066d35d41f62ccf98c8e4a2f8589, unsigned zip 5e31ef61c1226e870680886449cbab5c33ee42bc62dd062fde28b2f9ab81f40a"
if command -v gpg >/dev/null && [ -f SHA256SUMS.asc ]; then
  export GNUPGHOME="$W/gnupg"; mkdir -m 700 "$GNUPGHOME"
  wd 60 curl -fsSL -o "$W/key.asc" https://verilib.org/v2/releases/keys/D53A2B2E95089C5D4633AE7BB409C3B5D0144D7D.asc; echo "key download exit=$?"
  gpg --batch --import "$W/key.asc" 2>&1 | tail -2
  gpg --batch --verify SHA256SUMS.asc SHA256SUMS 2>&1; echo "gpg --verify exit=$?"
  unset GNUPGHOME
fi
cd "$W" || exit 1

echo; echo "=== FT-2 unpack: zip with a quarantine mark, zip without, and the dmg"
mkdir -p "$W/q" "$W/p" "$W/mnt" "$W/dmg"
cp "$DL/HALean-macos-arm64.zip" "$W/q/dl.zip"
xattr -w com.apple.quarantine "0081;$(printf %x $(date +%s));Safari;" "$W/q/dl.zip"; xattr -l "$W/q/dl.zip"
ditto -x -k "$W/q/dl.zip" "$W/q"; echo "ditto (marked zip) exit=$?"
for b in halean-automation halean-script; do
  if xattr -p com.apple.quarantine "$W/q/HALean/bin/$b" >/dev/null 2>&1; then echo "$b: quarantine mark carried over by ditto"
  else echo "$b: no mark after ditto; setting it on the program"; xattr -w com.apple.quarantine "0081;$(printf %x $(date +%s));Safari;" "$W/q/HALean/bin/$b"; fi
  xattr -l "$W/q/HALean/bin/$b"
done
ditto -x -k "$DL/HALean-macos-arm64.zip" "$W/p"; echo "ditto (plain) exit=$?"
(cd "$W/p" && find HALean -type f -exec shasum -a 256 {} \; | sort -k2)
wd 120 hdiutil attach -nobrowse -readonly -mountpoint "$W/mnt" "$DL/HALean-macos-arm64.dmg" > /dev/null 2>&1; echo "dmg attach exit=$?"
ls -la "$W/mnt"; ditto "$W/mnt" "$W/dmg"; echo "copy exit=$?"; wd 60 hdiutil detach "$W/mnt" > /dev/null 2>&1; echo "dmg detach exit=$?"
D=$(dirname "$(find "$W/dmg" -type f -name halean-automation | head -1)" 2>/dev/null)
if [ -n "$D" ]; then (cd "$D/.." && find . -type f -exec shasum -a 256 {} \; | sort -k2) > "$W/dmg.sums"; (cd "$W/p/HALean" && find . -type f -exec shasum -a 256 {} \; | sort -k2) > "$W/zip.sums"
  echo "dmg files equal to zip files: $(cmp -s "$W/dmg.sums" "$W/zip.sums" && echo yes || echo no)"; diff "$W/zip.sums" "$W/dmg.sums" | head -20; fi

echo; echo "=== FT-3 signatures, Gatekeeper and first start (marked copy)"
Q="$W/q/HALean"
for b in halean-automation halean-script; do
  echo "--- $b"; file "$Q/bin/$b"; lipo -archs "$Q/bin/$b"; otool -l "$Q/bin/$b" | grep -A3 LC_BUILD_VERSION | grep -E 'minos|sdk'
  codesign -dvvv "$Q/bin/$b" 2>&1 | grep -v -E '^(Hash|CandidateCDHash|CDHash)'; echo "codesign -d exit=$?"
  codesign --verify --strict --verbose=4 "$Q/bin/$b" 2>&1; echo "codesign --verify exit=$?"
  spctl -a -vvv -t install "$Q/bin/$b" 2>&1; echo "spctl install exit=$?"
  spctl -a -vvv -t execute "$Q/bin/$b" 2>&1; echo "spctl execute exit=$?"
done
echo "--- first start of the marked halean-automation: --version"
run first-start "$Q/bin/halean-automation" "$JOBDIR/zero.txt" --version
xattr -l "$Q/bin/halean-automation"
if grep -q '0.1.0' "$OUT/first-start.out"; then H="$Q"; echo "the checks below use the marked copy"; else H="$W/p/HALean"; echo "the checks below use the plain copy"; fi
B="$H/bin"

echo; echo "=== MAC-6 --version / --help / unknown option (stdin: an empty file)"
k=0
for e in halean-automation halean-script; do for a in --version --help -h -V --bogus; do
  k=$((k+1)); echo "--- $e $a"; run "args$k" "$B/$e" "$JOBDIR/zero.txt" "$a"
done; done
echo "--- --version with stdin left open for 3 s:"; s=$(now); o=$( (sleep 3) | wd 10 "$B/halean-automation" --version 2>&1 ); rc=$?; e=$(now)
echo "exit=$rc output '$o' time=$(perl -e "printf '%.2f', $e - $s")s"

echo; echo "=== MAC-1 upper/lower on non-ASCII text (init, event go, event go)"
run unicode "$B/halean-automation" "$JOBDIR/unicode.jsonl"
echo "--- notify data:"; grep -o '"data":{"m":"[^"]*"}' "$OUT/unicode.out"
echo "--- 'not supported' in the output: $(cnt 'not supported' "$OUT/unicode.out")"

echo; echo "=== MAC-2 whole-number floats from templates (a = 21.5 * 2, b = 6/2, c = 50/2; d = 1.5*3, e = 7//2)"
run templates "$B/halean-automation" "$JOBDIR/templates.jsonl"
echo "--- call_service data:"; grep -o '"data":{[^}]*}' "$OUT/templates.out"

echo; echo "=== MAC-3 a line that is not JSON (init, 'not json', Latin-1 bytes, tick)"
run bad "$B/halean-automation" "$JOBDIR/bad.jsonl"
echo "--- same for halean-script"; REF=bad; run bad_script "$B/halean-script" "$JOBDIR/bad.jsonl"; REF=

echo; echo "=== MAC-4 empty input line (init, empty line, tick, 'not json': 4 lines)"
run empty "$B/halean-automation" "$JOBDIR/empty.jsonl"
echo "--- same for halean-script"; REF=empty; run empty_script "$B/halean-script" "$JOBDIR/empty.jsonl"; REF=
PP=$(command -v python3)
for e in halean-automation halean-script; do
  echo "--- pipe kept open ($e): init, empty line, tick"; wd 120 "$PP" "$JOBDIR/empty_probe.py" "$B/$e"; echo "probe exit=$?"
done

echo; echo "=== FT-4 other input (unknown type, array, missing fields, a bare string, then a tick)"
run badtypes "$B/halean-automation" "$JOBDIR/badtypes.jsonl"

echo; echo "=== MAC-5 README.txt in the download"
cat -n "$H/README.txt"
echo "--- link lines:"; grep -n -i -E 'https?://|docs' "$H/README.txt"
echo "--- documentation files (md, html, pdf):"; find "$H" -type f \( -iname '*.md' -o -iname '*.html' -o -iname '*.pdf' \) -print

echo; echo "=== MAC-7 sample files, and the README's sample command from the folder"
find "$H" -type f \( -iname '*.yaml' -o -iname '*.yml' -o -iname '*.jsonl' -o -iname '*.json' \) -print; echo "(end of list)"
echo "\$ cd HALean && bin/halean-automation < examples/door.jsonl"
(cd "$H" && wd 60 bin/halean-automation < examples/door.jsonl) > "$OUT/door.out" 2> "$OUT/door.err"; echo "exit=$?"
echo "lines in: $(wc -l < "$H/examples/door.jsonl" | tr -d ' ')  reply lines out: $(wc -l < "$OUT/door.out" | tr -d ' ')  stderr bytes: $(wc -c < "$OUT/door.err" | tr -d ' ')"
cat "$OUT/door.out"; echo "--- light.turn_on calls: $(cnt '"service":"turn_on"' "$OUT/door.out")"
a=$(nocr "$OUT/door.out"); b=$(nocr "$JOBDIR/expected_door.out"); echo "--- same as the reference output: $([ "$a" = "$b" ] && echo yes || echo no)"

echo; echo "=== FT-5 halean-script: one script call (script greet with field who, then the service result)"
run script "$B/halean-script" "$JOBDIR/script.jsonl"

echo; echo "=== FT-6 bridge against a local stand-in for the Home Assistant WebSocket API (127.0.0.1:18123)"
PY=""
for c in python3.13 python3.14 python3.15 python3 /opt/homebrew/bin/python3; do
  p=$(command -v "$c" 2>/dev/null) || continue
  "$p" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 13) else 1)' 2>/dev/null && { PY=$p; break; }
done
echo "python for the bridge: ${PY:-none found} $([ -n "$PY" ] && "$PY" --version 2>&1)"
if [ -n "$PY" ]; then
  "$PY" -m venv "$W/venv"; echo "venv exit=$?"
  wd 300 "$W/venv/bin/pip" install -q pyyaml "websockets>=13" tzdata > "$OUT/pip.log" 2>&1; echo "pip install exit=$?"; tail -3 "$OUT/pip.log"
  VP="$W/venv/bin/python"
  "$VP" -c 'import yaml, websockets, tzdata; print("yaml", yaml.__version__, "websockets", websockets.__version__)'; echo "import exit=$?"
  echo "--- step 2 of README.txt (no --dry-run), automations from bridge_automations.yaml"
  "$VP" "$JOBDIR/fake_ha.py" "$OUT/standin.log" 16 & SP=$!
  sleep 2
  ( cd "$H" && HA_URL=ws://127.0.0.1:18123/api/websocket HA_TOKEN=made-up-test-token exec "$VP" bridge/bridge.py "$JOBDIR/bridge_automations.yaml" ) > "$OUT/bridge.log" 2>&1 & BP=$!
  sleep 12; kill -INT $BP 2>/dev/null; wait $BP; echo "bridge exit=$?"; wait $SP; echo "stand-in exit=$?"
  echo "--- bridge log"; cat "$OUT/bridge.log"; echo "--- stand-in log"; cat "$OUT/standin.log"
  echo "--- step 1 of README.txt: --dry-run with examples/automations.yaml"
  "$VP" "$JOBDIR/fake_ha.py" "$OUT/standin_dry.log" 14 & SP=$!
  sleep 2
  ( cd "$H" && HA_URL=ws://127.0.0.1:18123/api/websocket HA_TOKEN=made-up-test-token exec "$VP" bridge/bridge.py examples/automations.yaml --dry-run ) > "$OUT/bridge_dry.log" 2>&1 & BP=$!
  sleep 10; kill -INT $BP 2>/dev/null; wait $BP; echo "bridge exit=$?"; wait $SP; echo "stand-in exit=$?"
  echo "--- bridge log"; cat "$OUT/bridge_dry.log"; echo "--- stand-in log"; cat "$OUT/standin_dry.log"
fi

echo; echo "=== FT-7 remove the folders; files named halean written under the home folder since the start"
rm -rf "$W/q" "$W/p" "$W/dmg"; echo "rm exit=$?"
find "$HOME/Library" "$HOME" -maxdepth 4 -iname '*halean*' -newer "$W/marker" 2>/dev/null | head -20; echo "(end of list)"
rm -rf "$W"
echo; echo "=== end"
