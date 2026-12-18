#!/bin/bash
# LeanTLS 0.3.0, macOS arm64 downloads: daily check (short first test, public hosts, local server).
# Inputs: $DL (published .zip, .dmg, SHA256SUMS, SHA256SUMS.asc), $OUT (collected), $JOBDIR (this folder).
# Network use: example.com, www.wikipedia.org, www.apple.com, en.wikipedia.org, lean-lang.org,
# github.com, news.ycombinator.com, iana.org; everything else is 127.0.0.1.
DL=${DL:?DL is not set}; OUT=${OUT:?OUT is not set}; JOBDIR=${JOBDIR:-$(cd "$(dirname "$0")" && pwd)}
export LC_ALL=C
mkdir -p "$OUT"
W=$(mktemp -d /tmp/leantls-d18.XXXXXX); cd "$W" || exit 1
touch "$W/marker"
KC=/System/Library/Keychains/SystemRootCertificates.keychain
BUNDLE=/etc/ssl/cert.pem
now(){ perl -MTime::HiRes=time -e 'printf "%.2f", time'; }
START=$(now); BUDGET=1020   # seconds; later checks are skipped once this is used up
wd(){ perl -e '$t=shift; alarm $t; exec @ARGV or die "exec failed: $!\n"' "$@"; }   # wd SECONDS command...
late(){ perl -e "exit(($(now) - $START) > $BUDGET ? 0 : 1)"; }
run(){ # run NAME SECONDS command...   (stdin from /dev/null)
  local name=$1 t=$2; shift 2
  echo; echo "=== $name"; echo "\$ $*"
  if late; then echo "skipped (time budget used)"; return; fi
  local s=$(now); wd "$t" "$@" > "$OUT/$name.out" 2> "$OUT/$name.err" < /dev/null; local rc=$?; local e=$(now)
  echo "exit=$rc time=$(perl -e "printf '%.2f', $e - $s")s"
  echo "--- stderr:"; head -c 1200 "$OUT/$name.err"; echo
  echo "--- stdout ($(wc -c < "$OUT/$name.out" | tr -d ' ') bytes, first 14 lines):"; head -n 14 "$OUT/$name.out" | cut -c1-200
}
runin(){ # runin NAME SECONDS INPUTFILE command...
  local name=$1 t=$2 inp=$3; shift 3
  echo; echo "=== $name"; echo "\$ $*   input: $(tr '\n' '|' < "$inp")"
  if late; then echo "skipped (time budget used)"; return; fi
  local s=$(now); wd "$t" "$@" > "$OUT/$name.out" 2> "$OUT/$name.err" < "$inp"; local rc=$?; local e=$(now)
  echo "exit=$rc time=$(perl -e "printf '%.2f', $e - $s")s"
  echo "--- stderr:"; head -c 1200 "$OUT/$name.err"; echo
  echo "--- stdout ($(wc -c < "$OUT/$name.out" | tr -d ' ') bytes, first 60 lines):"; head -n 60 "$OUT/$name.out" | cut -c1-200
}
shot(){ screencapture -x "$OUT/$1.png" 2>/dev/null; echo "screenshot $1.png (exit $?)"; }
qcheck(){ # qcheck FILE...: print the quarantine attribute; add it where absent
  for f in "$@"; do
    if xattr -p com.apple.quarantine "$f" >/dev/null 2>&1; then echo "quarantine carried over: $f = $(xattr -p com.apple.quarantine "$f")"
    else xattr -w com.apple.quarantine "0081;00000000;Safari;" "$f"; echo "quarantine added by this script: $f = $(xattr -p com.apple.quarantine "$f" 2>&1)"; fi
  done
}
ZIP_SHA=b7c3f9b4444a5a091ae8b9ca490124be2c4ed158c1d230a263edc413ec55dffd
DMG_SHA=814994042cdcfe8dc926599751ee157522cedc49def57891a170a8e1812285a5
UNS_SHA=e0ab5be501b376b2f56506b67d1eaed263125d86832da84ddff979f61e1c0cae
ZIP="$DL/LeanTLS-macos-arm64.zip"; DMG="$DL/LeanTLS-macos-arm64.dmg"; UNS="$DL/LeanTLS-macos-arm64-unsigned.zip"

echo "=== FT-00 environment"
sw_vers; uname -m; date -u; id -un; ls -l "$DL"; echo "HOME=$HOME"; ls -ld "$HOME/.local/bin" 2>&1
ls -l "$BUNDLE"; shasum -a 256 "$BUNDLE"; echo "certificates in $BUNDLE: $(grep -c 'BEGIN CERTIFICATE' "$BUNDLE")"
/usr/bin/openssl version
OSSL3=""
for c in /opt/homebrew/opt/openssl@3/bin/openssl /usr/local/opt/openssl@3/bin/openssl /opt/homebrew/bin/openssl; do
  [ -x "$c" ] && "$c" version 2>/dev/null | grep -q '^OpenSSL 3' && { OSSL3=$c; break; }
done
echo "openssl 3: ${OSSL3:-none}"; [ -n "$OSSL3" ] && "$OSSL3" version
echo "python3: $(command -v python3 2>&1)"

echo; echo "=== FT-01 checksums"
for f in "$ZIP" "$DMG" "$UNS"; do [ -f "$f" ] && shasum -a 256 "$f"; done
echo "listed: $ZIP_SHA zip"; echo "listed: $DMG_SHA dmg"; echo "listed: $UNS_SHA unsigned zip"
if [ -f "$DL/SHA256SUMS" ]; then cat "$DL/SHA256SUMS"; ( cd "$DL" && grep -E ' LeanTLS-macos-arm64(-unsigned)?\.(zip|dmg)$' SHA256SUMS | while read -r h n; do [ -f "$n" ] && echo "$h  $n"; done | shasum -a 256 -c - ); echo "exit=$?"; else echo "SHA256SUMS not in DL"; fi

echo; echo "=== FT-02 signature file"
ls -l "$DL"/SHA256SUMS.asc 2>&1
if command -v gpg >/dev/null 2>&1 && [ -f "$DL/SHA256SUMS.asc" ]; then
  export GNUPGHOME="$W/gnupg"; mkdir -m 700 "$GNUPGHOME"
  wd 60 gpg --verify "$DL/SHA256SUMS.asc" "$DL/SHA256SUMS" 2>&1; echo "exit=$?"; unset GNUPGHOME
else echo "gpg: $(command -v gpg || echo 'not installed')"; fi

echo; echo "=== FT-03 zip: unpack with quarantine attribute, inspect signatures, first start"
cp "$ZIP" "$W/app.zip" && xattr -w com.apple.quarantine "0081;00000000;Safari;" "$W/app.zip"; xattr -l "$W/app.zip"
mkdir -p "$W/zip" && ditto -x -k "$W/app.zip" "$W/zip"; echo "ditto exit=$?"
ls -lR "$W/zip"
ZB="$W/zip/LeanTLS/bin"; TG="$ZB/tlsget"; LB="$ZB/lbrowse"
qcheck "$TG" "$LB"
for b in "$TG" "$LB"; do
  echo "--- $b"; file "$b"; lipo -archs "$b" 2>&1; otool -L "$b" 2>&1
  otool -l "$b" | grep -A4 LC_BUILD_VERSION | head -5
  codesign -dvv "$b" 2>&1 | grep -E '^(Identifier|Format|Authority|TeamIdentifier|Timestamp|Runtime Version|Notarization)' | head -10
  codesign --verify --strict --verbose=2 "$b" 2>&1; echo "codesign verify exit=$?"
  wd 120 spctl -a -vvv -t execute "$b" 2>&1; echo "spctl execute exit=$?"
done
run FT-03-zip-tlsget-noargs 60 "$TG"
shot FT-03-after-tlsget
run FT-03-zip-lbrowse-version 60 "$LB" --version
shot FT-03-after-lbrowse
if [ -f "$UNS" ]; then
  mkdir -p "$W/uns" && ditto -x -k "$UNS" "$W/uns"; echo "unsigned zip: ditto exit=$?"; find "$W/uns" -type f | head
  for b in $(find "$W/uns" -type f -perm +111 | head -4); do echo "--- $b"; codesign -dv "$b" 2>&1 | grep -E '^(Identifier|Signature|flags|Authority)' | head -4; done
fi

echo; echo "=== FT-04 dmg: inspect, mount, copy, first start"
cp "$DMG" "$W/app.dmg" && xattr -w com.apple.quarantine "0081;00000000;Safari;" "$W/app.dmg"
wd 120 hdiutil verify "$W/app.dmg" 2>&1 | tail -2
codesign -dvv "$W/app.dmg" 2>&1 | grep -E '^(Identifier|Format|Authority|TeamIdentifier)' | head -6
wd 120 spctl -a -vvv -t open --context context:primary-signature "$W/app.dmg" 2>&1; echo "spctl open exit=$?"
mkdir -p "$W/mnt"; wd 120 hdiutil attach -nobrowse -readonly -mountpoint "$W/mnt" "$W/app.dmg" 2>&1; echo "attach exit=$?"
ls -laR "$W/mnt" 2>&1 | head -40
shot FT-04-dmg-mounted
mkdir -p "$W/dmgcopy"; ditto "$W/mnt" "$W/dmgcopy" 2>&1; echo "copy exit=$?"
wd 60 hdiutil detach "$W/mnt" 2>&1; echo "detach exit=$?"
DTG=$(find "$W/dmgcopy" -type f -name tlsget | head -1); DLB=$(find "$W/dmgcopy" -type f -name lbrowse | head -1)
echo "dmg tlsget: $DTG"; echo "dmg lbrowse: $DLB"
shasum -a 256 "$TG" "$LB" "$DTG" "$DLB" 2>&1
if [ -n "$DTG" ] && [ -n "$DLB" ]; then
  qcheck "$DTG" "$DLB"
  codesign --verify --strict --verbose=2 "$DTG" 2>&1; echo "codesign verify exit=$?"
  run FT-04-dmg-tlsget-noargs 60 "$DTG"
  shot FT-04-after-dmg-tlsget
else
  echo "no tlsget/lbrowse found in the dmg; the dmg checks below use the zip programs"; DTG=$TG; DLB=$LB
fi

echo; echo "=== FT-05 install as the README describes (copy to ~/.local/bin)"
HAD_LOCAL_BIN=no; [ -d "$HOME/.local/bin" ] && HAD_LOCAL_BIN=yes
mkdir -p "$HOME/.local/bin" && cp "$TG" "$LB" "$HOME/.local/bin/"; echo "exit=$?"; ls -l "$HOME/.local/bin/tlsget" "$HOME/.local/bin/lbrowse"
export PATH="$HOME/.local/bin:$PATH"; command -v tlsget lbrowse

echo; echo "=== FT-06 system roots and trust settings as the security tool reports them"
s=$(now); /usr/bin/security find-certificate -a -Z -p "$KC" > "$W/kc.txt" 2> "$W/kc.err"; rc=$?
echo "find-certificate exit=$rc time=$(perl -e "printf '%.2f', $(now) - $s")s; SHA-1 lines: $(grep -c 'SHA-1 hash' "$W/kc.txt"); certificates: $(grep -c 'BEGIN CERTIFICATE' "$W/kc.txt")"; head -c 300 "$W/kc.err"
for d in system admin user; do
  case $d in system) flag=-s;; admin) flag=-d;; user) flag="";; esac
  rm -f "$W/ts-$d.plist"
  s=$(now); /usr/bin/security trust-settings-export $flag "$W/ts-$d.plist" > "$W/ts-$d.out" 2>&1; rc=$?
  echo "--- trust-settings-export ${flag:-(user)}: exit=$rc time=$(perl -e "printf '%.2f', $(now) - $s")s"
  head -c 400 "$W/ts-$d.out"; echo
  if [ -f "$W/ts-$d.plist" ]; then
    echo "file: $(wc -c < "$W/ts-$d.plist" | tr -d ' ') bytes; trustList: $(grep -c '<key>trustList</key>' "$W/ts-$d.plist"); fingerprint keys: $(grep -c -E '<key>[0-9A-F]{40}</key>' "$W/ts-$d.plist"); kSecTrustSettingsResult keys: $(grep -c 'kSecTrustSettingsResult' "$W/ts-$d.plist")"
  else echo "no file written"; fi
done

echo; echo "=== FT-07 usage and version"
for B in zip dmg; do
  if [ $B = zip ]; then T=tlsget; L=lbrowse; else T=$DTG; L=$DLB; fi
  run FT-07-$B-tlsget-noargs 20 "$T"
  run FT-07-$B-tlsget-version 20 "$T" --version
  run FT-07-$B-tlsget-help 20 "$T" --help
  run FT-07-$B-tlsget-h 20 "$T" -h
  run FT-07-$B-tlsget-unknown-option 20 "$T" --verbose example.com
  run FT-07-$B-lbrowse-version 20 "$L" --version
  run FT-07-$B-lbrowse-help 20 "$L" --help
  run FT-07-$B-lbrowse-unknown-option 20 "$L" --verbose
done

echo; echo "=== FT-08 public hosts with the default roots"
printf 'q\n' > "$W/q.txt"
for B in zip dmg; do
  if [ $B = zip ]; then T=tlsget; L=lbrowse; else T=$DTG; L=$DLB; fi
  for i in 1 2; do
    run FT-08-$B-tlsget-example.com-$i 45 "$T" example.com
    run FT-08-$B-lbrowse-dump-example.com-$i 45 env COLUMNS=100 "$L" --dump https://example.com/
    runin FT-08-$B-lbrowse-no-url-$i 45 "$W/q.txt" env COLUMNS=100 "$L"
  done
done
run FT-08-zip-tlsget-www.wikipedia.org 45 tlsget www.wikipedia.org
run FT-08-dmg-lbrowse-dump-www.wikipedia.org 45 env COLUMNS=100 "$DLB" --dump https://www.wikipedia.org/
run FT-08-zip-tlsget-www.apple.com 45 tlsget www.apple.com
run FT-08-dmg-lbrowse-dump-www.apple.com 45 env COLUMNS=100 "$DLB" --dump https://www.apple.com/
run FT-08-zip-tlsget-github.com-about 45 tlsget github.com /about
run FT-08-zip-lbrowse-dump-lean-lang.org 45 env COLUMNS=100 lbrowse --dump https://lean-lang.org
run FT-08-zip-lbrowse-dump-news.ycombinator.com 45 env COLUMNS=100 lbrowse --dump news.ycombinator.com
run FT-08-zip-lbrowse-dump-en.wikipedia.org 60 env COLUMNS=100 lbrowse --dump "https://en.wikipedia.org/wiki/Lean_(proof_assistant)"

echo; echo "=== FT-09 example.com chain and the file $BUNDLE"
for O in /usr/bin/openssl $OSSL3; do
  tag=system; [ "$O" = /usr/bin/openssl ] || tag=openssl3
  echo "--- $tag: $O s_client -connect example.com:443 -servername example.com -CAfile $BUNDLE"
  echo | wd 30 "$O" s_client -connect example.com:443 -servername example.com -CAfile "$BUNDLE" -showcerts > "$OUT/FT-09-example.com-$tag.txt" 2>&1; echo "exit=$?"
  grep -E '^ *[0-9]+ s:|^ +i:|Verify return code|verify error' "$OUT/FT-09-example.com-$tag.txt" | head -16
done
ROOTCN=$(grep -E '^ +i:' "$OUT/FT-09-example.com-system.txt" | tail -1 | perl -ne 'print "$1" if /CN ?= ?([^\/,\n]+)/')
echo "last issuer in the example.com chain: ${ROOTCN:-unknown}"
mkdir -p "$W/bundle"
perl -ne 'if(/BEGIN CERTIFICATE/){$n++; open(F,">",sprintf("'"$W"'/bundle/%04d.pem",$n))} print F $_ if $n; close F if /END CERTIFICATE/' "$BUNDLE"
for f in "$W"/bundle/*.pem; do /usr/bin/openssl x509 -in "$f" -noout -subject 2>&1 | tr '\n' ' '; echo; done > "$W/bundle-subjects.txt"
if [ -n "$ROOTCN" ]; then
  echo "entries in $BUNDLE with this name: $(grep -c -F "$ROOTCN" "$W/bundle-subjects.txt")"
  echo "--- security find-certificate -a -c \"$ROOTCN\" -Z $KC"
  wd 30 /usr/bin/security find-certificate -a -c "$ROOTCN" -Z "$KC" 2>&1 | grep -E 'SHA-256 hash|"labl"' | head -6
fi

echo; echo "=== FT-10 lbrowse interactive, public hosts (keys from a file)"
printf 'l\n1\nb\nh\nt\nr\ng https://www.wikipedia.org/\nb\nq\n' > "$W/keys1.txt"
runin FT-10-zip-interactive 120 "$W/keys1.txt" env COLUMNS=80 lbrowse https://example.com/
printf '?\nl\nq\n' > "$W/keys2.txt"
echo; echo "=== FT-10-pty lbrowse in a pseudo-terminal"
if ! late; then
  wd 60 script -q "$OUT/FT-10-pty.log" env COLUMNS=80 TERM=xterm-256color lbrowse < "$W/keys2.txt" > /dev/null 2>&1; echo "exit=$?"
  perl -pe 's/\e\[[0-9;]*m//g' "$OUT/FT-10-pty.log" | head -40
fi

echo; echo "=== FT-11 local TLS server (needs an OpenSSL 3 command-line tool)"
if [ -n "$OSSL3" ]; then
  C="$W/certs"; mkdir -p "$C" "$W/site"; cd "$C"
  printf 'basicConstraints=CA:FALSE\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=serverAuth\nsubjectAltName=DNS:localhost,IP:127.0.0.1\n' > leaf.ext
  "$OSSL3" req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -keyout ca.key -out ca.pem -days 30 -subj "/CN=Local Test CA" \
    -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign,cRLSign" 2>/dev/null
  "$OSSL3" req -new -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -keyout leaf.key -out leaf.csr -subj "/CN=localhost" 2>/dev/null
  "$OSSL3" x509 -req -in leaf.csr -CA ca.pem -CAkey ca.key -CAcreateserial -days 30 -sha256 -extfile leaf.ext -out leaf.pem 2>/dev/null
  ls -l "$C"
  printf '<html><head><title>Local first page</title></head><body><h1>First page</h1><p>Text on the first page.</p><p><a href="second.html">Go to the second page</a></p></body></html>\n' > "$W/site/index.html"
  printf '<html><head><title>Local second page</title></head><body><h1>Second page</h1><p>Text on the second page.</p><p><a href="index.html">Back to the first page</a></p></body></html>\n' > "$W/site/second.html"
  cd "$W"
  "$OSSL3" s_server -quiet -accept 127.0.0.1:9443 -cert "$C/leaf.pem" -key "$C/leaf.key" -tls1_3 -www > "$OUT/s9443.log" 2>&1 & P1=$!
  "$OSSL3" s_server -quiet -accept 127.0.0.1:9444 -cert "$C/leaf.pem" -key "$C/leaf.key" -tls1_3 -ciphersuites TLS_AES_128_GCM_SHA256 -www > "$OUT/s9444.log" 2>&1 & P2=$!
  ( cd "$W/site" && exec "$OSSL3" s_server -quiet -accept 127.0.0.1:9446 -cert "$C/leaf.pem" -key "$C/leaf.key" -tls1_3 -WWW ) > "$OUT/s9446.log" 2>&1 & P4=$!
  P5=""
  if command -v python3 >/dev/null 2>&1; then ( cd "$W/site" && exec python3 -m http.server --bind 127.0.0.1 9454 ) > "$OUT/http9454.log" 2>&1 & P5=$!; fi
  sleep 3
  printf '1\nb\nl\n1\nq\n' > "$W/keys3.txt"
  for B in zip dmg; do
    if [ $B = zip ]; then T=tlsget; L=lbrowse; else T=$DTG; L=$DLB; fi
    run FT-11-$B-tlsget-local-ca-default-roots 30 "$T" localhost / 9443
    run FT-11-$B-lbrowse-local-ca-default-roots 30 "$L" --dump https://localhost:9443/
    run FT-11-$B-tlsget-insecure 30 "$T" --insecure localhost / 9443
    run FT-11-$B-tlsget-insecure-aes128-only 30 "$T" --insecure localhost / 9444
    grep -a -E 'Cipher is' "$OUT/FT-11-$B-tlsget-insecure-aes128-only.out"
    run FT-11-$B-lbrowse-host-port 30 "$L" --insecure --dump localhost:9443
    run FT-11-$B-lbrowse-host-port-path 30 "$L" --insecure --dump localhost:9446/second.html
    run FT-11-$B-lbrowse-url 30 "$L" --insecure --dump https://localhost:9446/index.html
    runin FT-11-$B-lbrowse-follow-link 60 "$W/keys3.txt" env COLUMNS=80 "$L" --insecure localhost:9446/index.html
    if [ -n "$P5" ]; then
      run FT-11-$B-tlsget-plain-http-port 30 "$T" --insecure localhost / 9454
      run FT-11-$B-lbrowse-plain-http-port 30 "$L" --insecure --dump https://127.0.0.1:9454/
    fi
  done
  kill $P1 $P2 $P4 $P5 2>/dev/null; sleep 1; kill -9 $P1 $P2 $P4 $P5 2>/dev/null
else
  echo "skipped: no OpenSSL 3 command-line tool on this machine"
fi

echo; echo "=== FT-12 other input and connection errors"
LONGHOST=$(perl -e 'print "a" x 300, ".example"'); LONGLABEL=$(perl -e 'print "b" x 70, ".example"')
for B in zip dmg; do
  if [ $B = zip ]; then T=tlsget; L=lbrowse; else T=$DTG; L=$DLB; fi
  run FT-12-$B-port-text 20 "$T" 127.0.0.1 / abc
  run FT-12-$B-port-mixed 20 "$T" 127.0.0.1 / 9443x
  run FT-12-$B-port-0 20 "$T" localhost / 0
  run FT-12-$B-port-70000 20 "$T" localhost / 70000
  run FT-12-$B-closed-port 20 "$T" 127.0.0.1 / 9
  run FT-12-$B-closed-port-insecure 20 "$T" --insecure 127.0.0.1 / 9
  run FT-12-$B-long-host 20 "$T" "$LONGHOST"
  run FT-12-$B-long-label 20 "$T" "$LONGLABEL"
  run FT-12-$B-unknown-host 30 "$T" no-such-host.invalid
  run FT-12-$B-url-slash 20 "$T" https://example.com/
  run FT-12-$B-url 20 "$T" https://example.com
  run FT-12-$B-empty-host 20 "$T" ""
  run FT-12-$B-lbrowse-closed-port 20 "$L" --dump https://127.0.0.1:9/
  run FT-12-$B-lbrowse-closed-host-port 20 "$L" --insecure --dump 127.0.0.1:9
  run FT-12-$B-lbrowse-unknown-host 30 "$L" --dump no-such-host.invalid
  run FT-12-$B-lbrowse-ftp 20 "$L" --dump ftp://localhost/
  run FT-12-$B-lbrowse-port-99999 20 "$L" --dump https://localhost:99999/
done

echo; echo "=== FT-15 files written by the programs"
find "$HOME" -maxdepth 4 -newer "$W/marker" -type f 2>/dev/null | grep -v -E '/Library/(Caches|Logs|Metadata|Biome|Daemon Containers)|/\.local/bin/(tlsget|lbrowse)$' | head -30
echo "(end of list)"

echo; echo "=== FT-16 uninstall"
rm -f "$HOME/.local/bin/tlsget" "$HOME/.local/bin/lbrowse"; echo "exit=$?"
[ "$HAD_LOCAL_BIN" = no ] && rmdir "$HOME/.local/bin" 2>/dev/null
hash -r; command -v tlsget lbrowse; echo "command -v exit=$? (1 = not found)"
echo "elapsed: $(perl -e "printf '%.0f', $(now) - $START")s"
cd /; rm -rf "$W"; ls -d "$W" 2>&1
echo; echo "=== done"
