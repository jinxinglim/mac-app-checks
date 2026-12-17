#!/bin/bash
# LeanTLS 0.1.0, macOS arm64 downloads: first test.
# Inputs: $DL (published .zip, .dmg, SHA256SUMS, SHA256SUMS.asc), $OUT (collected), $JOBDIR (this folder).
# Network use: https://example.com and https://www.wikipedia.org only; everything else is 127.0.0.1.
DL=${DL:?DL is not set}; OUT=${OUT:?OUT is not set}; JOBDIR=${JOBDIR:-$(cd "$(dirname "$0")" && pwd)}
export LC_ALL=C
mkdir -p "$OUT"
W=$(mktemp -d /tmp/leantls-check.XXXXXX); cd "$W" || exit 1
touch "$W/marker"
now(){ perl -MTime::HiRes=time -e 'printf "%.2f", time'; }
wd(){ perl -e '$t=shift; alarm $t; exec @ARGV or die "exec failed: $!\n"' "$@"; }   # wd SECONDS command...
run(){ # run NAME SECONDS command...   (stdin from /dev/null)
  local name=$1 t=$2; shift 2
  echo; echo "=== $name"; echo "\$ $*"
  local s=$(now); wd "$t" "$@" > "$OUT/$name.out" 2> "$OUT/$name.err" < /dev/null; local rc=$?; local e=$(now)
  echo "exit=$rc time=$(perl -e "printf '%.2f', $e - $s")s"
  echo "--- stderr:"; head -c 1500 "$OUT/$name.err"; echo
  echo "--- stdout ($(wc -c < "$OUT/$name.out" | tr -d ' ') bytes, first 25 lines):"; head -n 25 "$OUT/$name.out" | cut -c1-220
}
runin(){ # runin NAME SECONDS INPUTFILE command...
  local name=$1 t=$2 inp=$3; shift 3
  echo; echo "=== $name"; echo "\$ $*   input: $(tr '\n' '|' < "$inp")"
  wd "$t" "$@" > "$OUT/$name.out" 2> "$OUT/$name.err" < "$inp"; local rc=$?
  echo "exit=$rc"
  echo "--- stderr:"; head -c 1500 "$OUT/$name.err"; echo
  echo "--- stdout ($(wc -c < "$OUT/$name.out" | tr -d ' ') bytes, first 100 lines):"; head -n 100 "$OUT/$name.out" | cut -c1-220
}
shot(){ screencapture -x "$OUT/$1.png" 2>/dev/null; echo "screenshot $1.png (exit $?)"; }
qcheck(){ # qcheck FILE...: print the quarantine attribute; add it where absent
  for f in "$@"; do
    if xattr -p com.apple.quarantine "$f" >/dev/null 2>&1; then echo "quarantine carried over: $f = $(xattr -p com.apple.quarantine "$f")"
    else xattr -w com.apple.quarantine "0081;00000000;Safari;" "$f"; echo "quarantine added by this script: $f = $(xattr -p com.apple.quarantine "$f" 2>&1)"; fi
  done
}
ZIP_SHA=c57a57ae22dcf59e19086c3c80685182833731c900c561eca400e684c07b241a
DMG_SHA=f64579adb29b0f4bad533306b4f58e3a3b153b8bd6292b905f5a78563ea56a8b
ZIP=$(ls "$DL"/LeanTLS-macos-arm64.zip 2>/dev/null | head -1); DMG=$(ls "$DL"/LeanTLS-macos-arm64.dmg 2>/dev/null | head -1)

echo "=== FT-00 environment"
sw_vers; uname -m; date -u; id -un; ls -l "$DL"; echo "HOME=$HOME"; ls -ld "$HOME/.local/bin" 2>&1

echo; echo "=== FT-01 checksums"
for f in "$ZIP" "$DMG"; do [ -n "$f" ] && shasum -a 256 "$f"; done
echo "listed: $ZIP_SHA zip"; echo "listed: $DMG_SHA dmg"
if [ -f "$DL/SHA256SUMS" ]; then cat "$DL/SHA256SUMS"; ( cd "$DL" && grep -E ' LeanTLS-macos-arm64\.(zip|dmg)$' SHA256SUMS | shasum -a 256 -c - ); echo "exit=$?"; else echo "SHA256SUMS not in DL"; fi

echo; echo "=== FT-02 signature file"
ls -l "$DL"/SHA256SUMS.asc 2>&1
if command -v gpg >/dev/null 2>&1 && [ -f "$DL/SHA256SUMS.asc" ]; then
  export GNUPGHOME="$W/gnupg"; mkdir -m 700 "$GNUPGHOME"
  wd 60 gpg --list-packets "$DL/SHA256SUMS.asc" 2>&1 | head -8
  wd 60 gpg --verify "$DL/SHA256SUMS.asc" "$DL/SHA256SUMS" 2>&1; echo "exit=$?"; unset GNUPGHOME
else echo "gpg: $(command -v gpg || echo 'not installed')"; fi

echo; echo "=== FT-03 zip: unpack with quarantine attribute, inspect signatures"
cp "$ZIP" "$W/app.zip" && xattr -w com.apple.quarantine "0081;00000000;Safari;" "$W/app.zip"; xattr -l "$W/app.zip"
mkdir -p "$W/zip" && ditto -x -k "$W/app.zip" "$W/zip"; echo "ditto exit=$?"
ls -lR "$W/zip"
ZB="$W/zip/LeanTLS/bin"; TG="$ZB/tlsget"; LB="$ZB/lbrowse"
qcheck "$TG" "$LB"
for b in "$TG" "$LB"; do
  echo "--- $b"; file "$b"; lipo -archs "$b" 2>&1; otool -L "$b" 2>&1
  otool -l "$b" | grep -A4 LC_BUILD_VERSION | head -5
  codesign -dvvv "$b" 2>&1 | grep -v -E '^(CandidateCDHash|Hash type|Page size|CDHash)' | head -20
  codesign --verify --strict --verbose=2 "$b" 2>&1; echo "codesign verify exit=$?"
  wd 120 spctl -a -vvv -t execute "$b" 2>&1; echo "spctl execute exit=$?"
  wd 120 spctl -a -vvv -t install "$b" 2>&1; echo "spctl install exit=$?"
done
command -v syspolicy_check >/dev/null && { wd 180 syspolicy_check distribution "$TG" 2>&1 | head -20; echo "syspolicy_check exit=$?"; }

echo; echo "=== FT-04 first start of the quarantined programs (zip)"
run FT-04-zip-tlsget-noargs 120 "$TG"
shot FT-04-after-tlsget
run FT-04-zip-lbrowse-example 120 "$LB" --dump https://example.com/
shot FT-04-after-lbrowse
xattr -l "$TG" "$LB"

echo; echo "=== FT-05 dmg: inspect, mount, copy, first start"
cp "$DMG" "$W/app.dmg" && xattr -w com.apple.quarantine "0081;00000000;Safari;" "$W/app.dmg"
wd 120 hdiutil verify "$W/app.dmg" 2>&1 | tail -3
codesign -dvvv "$W/app.dmg" 2>&1 | grep -v -E '^(CandidateCDHash|Hash type|CDHash)' | head -12
wd 120 spctl -a -vvv -t open --context context:primary-signature "$W/app.dmg" 2>&1; echo "spctl open exit=$?"
wd 120 xcrun stapler validate "$W/app.dmg" 2>&1; echo "stapler exit=$?"
mkdir -p "$W/mnt"; wd 120 hdiutil attach -nobrowse -readonly -mountpoint "$W/mnt" "$W/app.dmg" 2>&1; echo "attach exit=$?"
ls -laR "$W/mnt" 2>&1 | head -60
shot FT-05-dmg-mounted
mkdir -p "$W/dmgcopy"; ditto "$W/mnt" "$W/dmgcopy" 2>&1; echo "copy exit=$?"
wd 60 hdiutil detach "$W/mnt" 2>&1; echo "detach exit=$?"
DTG=$(find "$W/dmgcopy" -type f -name tlsget | head -1); DLB=$(find "$W/dmgcopy" -type f -name lbrowse | head -1)
echo "dmg tlsget: $DTG"; echo "dmg lbrowse: $DLB"
find "$W/dmgcopy" \( -name '*.pkg' -o -name '*.app' -o -name '*.command' -o -name '*.sh' \) 2>/dev/null
shasum -a 256 "$TG" "$LB" "$DTG" "$DLB" 2>&1
if [ -n "$DTG" ] && [ -n "$DLB" ]; then
  qcheck "$DTG" "$DLB"
  codesign --verify --strict --verbose=2 "$DTG" 2>&1; echo "codesign verify exit=$?"
  run FT-05-dmg-tlsget-noargs 120 "$DTG"
  shot FT-05-after-dmg-tlsget
else
  echo "no tlsget/lbrowse found in the dmg; the dmg checks below use the zip programs"; DTG=$TG; DLB=$LB
fi

echo; echo "=== FT-06 install as the README describes (copy to ~/.local/bin)"
HAD_LOCAL_BIN=no; [ -d "$HOME/.local/bin" ] && HAD_LOCAL_BIN=yes
mkdir -p "$HOME/.local/bin" && cp "$TG" "$LB" "$HOME/.local/bin/"; echo "exit=$?"; ls -l "$HOME/.local/bin/tlsget" "$HOME/.local/bin/lbrowse"
export PATH="$HOME/.local/bin:$PATH"; command -v tlsget lbrowse

echo; echo "=== FT-07 usage and version"
for B in zip dmg; do
  if [ $B = zip ]; then T=tlsget; L=lbrowse; else T=$DTG; L=$DLB; fi
  run FT-07-$B-tlsget-noargs 30 "$T"
  run FT-07-$B-tlsget-version 30 "$T" --version
  run FT-07-$B-tlsget-help 30 "$T" --help
  run FT-07-$B-lbrowse-version 30 "$L" --version
  run FT-07-$B-lbrowse-help 30 "$L" --help
done

echo; echo "=== FT-08 tlsget, public hosts"
run FT-08-zip-tlsget-example 60 tlsget example.com
run FT-08-dmg-tlsget-example 60 "$DTG" example.com
run FT-08-zip-tlsget-wikipedia 60 tlsget www.wikipedia.org
run FT-08-dmg-tlsget-example-path 60 "$DTG" example.com /index.html 443

echo; echo "=== FT-09 tlsget with a URL argument"
run FT-09-zip-url-slash 30 tlsget https://example.com/
run FT-09-zip-url 30 tlsget https://example.com
run FT-09-dmg-url 30 "$DTG" https://example.com/

echo; echo "=== FT-10 lbrowse --dump, public hosts"
run FT-10-zip-dump-example 60 env COLUMNS=80 lbrowse --dump https://example.com/
run FT-10-dmg-dump-wikipedia 90 env COLUMNS=100 "$DLB" --dump www.wikipedia.org
run FT-10-zip-dump-wikipedia 90 env COLUMNS=100 lbrowse --dump https://www.wikipedia.org/

echo; echo "=== FT-11 lbrowse interactive, public hosts (keys from a file)"
printf 'l\nh\nt\nr\n99\ng https://www.wikipedia.org/\n\nb\nq\n' > "$W/keys1.txt"
runin FT-11-zip-interactive 180 "$W/keys1.txt" env COLUMNS=80 lbrowse https://example.com/
printf '?\nl\nq\n' > "$W/keys2.txt"
echo; echo "=== FT-11-pty lbrowse in a pseudo-terminal"
wd 90 script -q "$OUT/FT-11-pty.log" env COLUMNS=80 TERM=xterm-256color lbrowse https://example.com/ < "$W/keys2.txt" > /dev/null 2>&1; echo "exit=$?"
perl -pe 's/\e\[[0-9;]*m//g' "$OUT/FT-11-pty.log" | head -60

echo; echo "=== FT-12 local TLS server (needs an OpenSSL 3 command-line tool)"
OSSL=""
for c in /opt/homebrew/opt/openssl@3/bin/openssl /usr/local/opt/openssl@3/bin/openssl /opt/homebrew/bin/openssl $(command -v openssl); do
  [ -x "$c" ] && "$c" version 2>/dev/null | grep -q '^OpenSSL 3' && { OSSL=$c; break; }
done
echo "openssl: ${OSSL:-none found}"; [ -n "$OSSL" ] && "$OSSL" version
if [ -n "$OSSL" ]; then
  C="$W/certs"; mkdir -p "$C" "$W/site"; cd "$C"
  printf 'basicConstraints=CA:FALSE\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=serverAuth\nsubjectAltName=DNS:localhost,IP:127.0.0.1\n' > leaf.ext
  "$OSSL" req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -keyout ca.key -out ca.pem -days 30 -subj "/CN=Local Test CA" \
    -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign,cRLSign" 2>/dev/null
  "$OSSL" req -new -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -keyout leaf.key -out leaf.csr -subj "/CN=localhost" 2>/dev/null
  "$OSSL" x509 -req -in leaf.csr -CA ca.pem -CAkey ca.key -CAcreateserial -days 30 -sha256 -extfile leaf.ext -out leaf.pem 2>/dev/null
  "$OSSL" req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -keyout self.key -out self.pem -days 30 -subj "/CN=localhost" \
    -addext "subjectAltName=DNS:localhost,IP:127.0.0.1" 2>/dev/null
  ls -l "$C"
  printf '<html><head><title>Local first page</title></head><body><h1>First page</h1><p>Text on the first page.</p><p><a href="second.html">Go to the second page</a></p></body></html>\n' > "$W/site/index.html"
  printf '<html><head><title>Local second page</title></head><body><h1>Second page</h1><p>Text on the second page.</p><p><a href="index.html">Back to the first page</a></p></body></html>\n' > "$W/site/second.html"
  cd "$W"
  "$OSSL" s_server -quiet -accept 127.0.0.1:9443 -cert "$C/leaf.pem" -key "$C/leaf.key" -tls1_3 -www > "$OUT/s9443.log" 2>&1 & P1=$!
  "$OSSL" s_server -quiet -accept 127.0.0.1:9444 -cert "$C/leaf.pem" -key "$C/leaf.key" -tls1_3 -ciphersuites TLS_AES_128_GCM_SHA256 -www > "$OUT/s9444.log" 2>&1 & P2=$!
  "$OSSL" s_server -quiet -accept 127.0.0.1:9445 -cert "$C/self.pem" -key "$C/self.key" -tls1_3 -www > "$OUT/s9445.log" 2>&1 & P3=$!
  ( cd "$W/site" && exec "$OSSL" s_server -quiet -accept 127.0.0.1:9446 -cert "$C/leaf.pem" -key "$C/leaf.key" -tls1_3 -WWW ) > "$OUT/s9446.log" 2>&1 & P4=$!
  sleep 3
  printf '1\nb\nl\n1\nq\n' > "$W/keys3.txt"
  for B in zip dmg; do
    if [ $B = zip ]; then T=tlsget; L=lbrowse; else T=$DTG; L=$DLB; fi
    run FT-12-$B-default-roots 30 "$T" localhost / 9443
    run FT-12-$B-local-ca 30 env SSL_CERT_FILE="$C/ca.pem" "$T" localhost / 9443
    run FT-12-$B-aes128-only 30 env SSL_CERT_FILE="$C/ca.pem" "$T" localhost / 9444
    grep -a -E 'Cipher is' "$OUT/FT-12-$B-aes128-only.out"
    run FT-12-$B-self-signed 30 env SSL_CERT_FILE="$C/ca.pem" "$T" localhost / 9445
    run FT-12-$B-self-signed-insecure 30 "$T" --insecure localhost / 9445
    run FT-12-$B-lbrowse-local-ca 30 env SSL_CERT_FILE="$C/ca.pem" "$L" --dump https://localhost:9443/
    run FT-12-$B-lbrowse-host-port-only 30 env SSL_CERT_FILE="$C/ca.pem" "$L" --dump localhost:9443
    runin FT-12-$B-lbrowse-follow-link 60 "$W/keys3.txt" env SSL_CERT_FILE="$C/ca.pem" COLUMNS=80 "$L" https://localhost:9446/index.html
  done
  kill $P1 $P2 $P3 $P4 2>/dev/null; sleep 1; kill -9 $P1 $P2 $P3 $P4 2>/dev/null
else
  echo "skipped: no OpenSSL 3 command-line tool on this machine"
fi

echo; echo "=== FT-13 other input"
LONGHOST=$(perl -e 'print "a" x 300, ".example"')
for B in zip dmg; do
  if [ $B = zip ]; then T=tlsget; L=lbrowse; else T=$DTG; L=$DLB; fi
  run FT-13-$B-empty-host 20 "$T" ""
  run FT-13-$B-port-0 20 "$T" localhost / 0
  run FT-13-$B-port-70000 20 "$T" localhost / 70000
  run FT-13-$B-port-text 20 "$T" 127.0.0.1 / abc
  run FT-13-$B-closed-port 20 "$T" 127.0.0.1 / 9
  run FT-13-$B-nonascii-host 20 "$T" café.example
  run FT-13-$B-long-host 20 "$T" "$LONGHOST"
  run FT-13-$B-lbrowse-ftp 20 "$L" --dump ftp://localhost/
  run FT-13-$B-lbrowse-space 20 "$L" --dump "https://exa mple.com/"
  run FT-13-$B-lbrowse-port-99999 20 "$L" --dump https://localhost:99999/
  run FT-13-$B-lbrowse-closed-port 20 "$L" --dump https://127.0.0.1:9/
done


echo; echo "=== FT-15 files written by the programs"
find "$HOME" -maxdepth 4 -newer "$W/marker" -type f 2>/dev/null | grep -v -E '/Library/(Caches|Logs|Metadata|Biome|Daemon Containers)|/\.local/bin/(tlsget|lbrowse)$' | head -30
ls -la "$HOME/Library/Application Support" 2>/dev/null | grep -i -E 'leantls|lbrowse|tlsget'; ls -la "$HOME/Library/Preferences" 2>/dev/null | grep -i -E 'leantls|lbrowse|tlsget'
echo "(end of list)"

echo; echo "=== FT-16 uninstall"
rm -f "$HOME/.local/bin/tlsget" "$HOME/.local/bin/lbrowse"; echo "exit=$?"
[ "$HAD_LOCAL_BIN" = no ] && rmdir "$HOME/.local/bin" 2>/dev/null
hash -r; command -v tlsget lbrowse; echo "command -v exit=$? (1 = not found)"
cd /; rm -rf "$W"; ls -d "$W" 2>&1
echo; echo "=== done"
