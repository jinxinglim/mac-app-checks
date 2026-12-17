#!/bin/bash
# LeanTLS 0.1.0, macOS arm64 downloads: follow-up run (public hosts and root certificates).
# Inputs: $DL (published .zip and .dmg), $OUT (collected), $JOBDIR (this folder).
# Network use: https://example.com, https://www.wikipedia.org, https://www.apple.com only.
DL=${DL:?DL is not set}; OUT=${OUT:?OUT is not set}; JOBDIR=${JOBDIR:-$(cd "$(dirname "$0")" && pwd)}
export LC_ALL=C
mkdir -p "$OUT"
W=$(mktemp -d /tmp/leantls-followup.XXXXXX); cd "$W" || exit 1
HOSTS="example.com www.wikipedia.org www.apple.com"
KC=/System/Library/Keychains/SystemRootCertificates.keychain
BUNDLE=/etc/ssl/cert.pem
now(){ perl -MTime::HiRes=time -e 'printf "%.2f", time'; }
wd(){ perl -e '$t=shift; alarm $t; exec @ARGV or die "exec failed: $!\n"' "$@"; }   # wd SECONDS command...
run(){ # run NAME SECONDS command...   (stdin from /dev/null)
  local name=$1 t=$2; shift 2
  echo; echo "=== $name"; echo "\$ $*"
  local s=$(now); wd "$t" "$@" > "$OUT/$name.out" 2> "$OUT/$name.err" < /dev/null; local rc=$?; local e=$(now)
  echo "exit=$rc time=$(perl -e "printf '%.2f', $e - $s")s"
  echo "--- stderr:"; head -c 1000 "$OUT/$name.err"; echo
  echo "--- stdout ($(wc -c < "$OUT/$name.out" | tr -d ' ') bytes, first 6 lines):"; head -n 6 "$OUT/$name.out" | cut -c1-200
}
runin(){ # runin NAME SECONDS INPUTFILE command...
  local name=$1 t=$2 inp=$3; shift 3
  echo; echo "=== $name"; echo "\$ $*   input: $(tr '\n' '|' < "$inp")"
  wd "$t" "$@" > "$OUT/$name.out" 2> "$OUT/$name.err" < "$inp"; local rc=$?
  echo "exit=$rc"
  echo "--- stderr:"; head -c 1000 "$OUT/$name.err"; echo
  echo "--- stdout ($(wc -c < "$OUT/$name.out" | tr -d ' ') bytes, first 6 lines):"; head -n 6 "$OUT/$name.out" | cut -c1-200
}

echo "=== FU-00 environment"
sw_vers; uname -m; date -u; ls -l "$DL"
ls -l "$BUNDLE"; shasum -a 256 "$BUNDLE"; echo "certificates in $BUNDLE: $(grep -c 'BEGIN CERTIFICATE' "$BUNDLE")"
/usr/bin/openssl version
OSSL3=""
for c in /opt/homebrew/opt/openssl@3/bin/openssl /usr/local/opt/openssl@3/bin/openssl; do
  [ -x "$c" ] && "$c" version 2>/dev/null | grep -q '^OpenSSL 3' && { OSSL3=$c; break; }
done
echo "openssl 3: ${OSSL3:-none}"; [ -n "$OSSL3" ] && "$OSSL3" version

echo; echo "=== FU-01 unpack the zip and the dmg"
mkdir -p "$W/zip" && ditto -x -k "$DL/LeanTLS-macos-arm64.zip" "$W/zip"; echo "ditto exit=$?"
mkdir -p "$W/mnt" "$W/dmgcopy"
wd 120 hdiutil attach -nobrowse -readonly -mountpoint "$W/mnt" "$DL/LeanTLS-macos-arm64.dmg" > /dev/null 2>&1; echo "attach exit=$?"
ditto "$W/mnt" "$W/dmgcopy"; echo "copy exit=$?"; wd 60 hdiutil detach "$W/mnt" > /dev/null 2>&1; echo "detach exit=$?"
ZT="$W/zip/LeanTLS/bin/tlsget"; ZL="$W/zip/LeanTLS/bin/lbrowse"
DT="$W/dmgcopy/LeanTLS/bin/tlsget"; DLB="$W/dmgcopy/LeanTLS/bin/lbrowse"
shasum -a 256 "$ZT" "$ZL" "$DT" "$DLB" 2>&1

echo; echo "=== FU-02 tlsget and lbrowse --dump, two runs each, both builds"
for H in $HOSTS; do
  for B in zip dmg; do
    if [ $B = zip ]; then T=$ZT; L=$ZL; else T=$DT; L=$DLB; fi
    for i in 1 2; do
      run "FU-02-$H-$B-tlsget-$i" 60 "$T" "$H"
      run "FU-02-$H-$B-lbrowse-dump-$i" 60 env COLUMNS=100 "$L" --dump "https://$H/"
    done
  done
done

echo; echo "=== FU-03 lbrowse started interactively (key q), both builds"
printf 'q\n' > "$W/q.txt"
for B in zip dmg; do
  if [ $B = zip ]; then L=$ZL; else L=$DLB; fi
  runin "FU-03-$B-lbrowse-no-url" 60 "$W/q.txt" env COLUMNS=100 "$L"
  for H in $HOSTS; do runin "FU-03-$B-lbrowse-$H" 60 "$W/q.txt" env COLUMNS=100 "$L" "https://$H/"; done
done

echo; echo "=== FU-04 openssl s_client with -CAfile $BUNDLE"
for H in $HOSTS; do
  for O in /usr/bin/openssl $OSSL3; do
    tag=system; [ "$O" = /usr/bin/openssl ] || tag=openssl3
    echo; echo "=== FU-04-$H-$tag"; echo "\$ $O s_client -connect $H:443 -servername $H -CAfile $BUNDLE -showcerts"
    echo | wd 30 "$O" s_client -connect "$H:443" -servername "$H" -CAfile "$BUNDLE" -showcerts > "$OUT/FU-04-$H-$tag.txt" 2>&1; echo "exit=$?"
    grep -E '^ *[0-9]+ s:|^ +i:|^ +a:|Verify return code|verify error|Protocol *:|Cipher *:|Server Temp Key|Peer signature type' "$OUT/FU-04-$H-$tag.txt" | head -24
  done
  # certificates the server sent, as text
  perl -ne 'if(/BEGIN CERTIFICATE/){$n++; open(F,">","'"$W"'/chain-'"$H"'-$n.pem")} print F $_ if $n; close F if /END CERTIFICATE/' "$OUT/FU-04-$H-system.txt"
  for f in "$W"/chain-"$H"-*.pem; do
    [ -f "$f" ] || continue
    echo "--- $(basename "$f")"
    /usr/bin/openssl x509 -in "$f" -noout -subject -issuer -dates -fingerprint -sha256 2>&1
    /usr/bin/openssl x509 -in "$f" -noout -text 2>/dev/null | grep -E 'Signature Algorithm|Public Key Algorithm|Public-Key|ASN1 OID|NIST CURVE' | sort -u
  done
done

echo; echo "=== FU-05 index of $BUNDLE"
mkdir -p "$W/bundle"
perl -ne 'if(/BEGIN CERTIFICATE/){$n++; open(F,">",sprintf("'"$W"'/bundle/%04d.pem",$n))} print F $_ if $n; close F if /END CERTIFICATE/' "$BUNDLE"
for f in "$W"/bundle/*.pem; do
  echo "$(basename "$f")|$(/usr/bin/openssl x509 -in "$f" -noout -subject 2>&1 | tr '\n' ' ')|$(/usr/bin/openssl x509 -in "$f" -noout -fingerprint -sha256 2>&1 | tr '\n' ' ')"
done > "$W/bundle-index.txt"
echo "entries: $(wc -l < "$W/bundle-index.txt" | tr -d ' ')"; cp "$W/bundle-index.txt" "$OUT/FU-05-bundle-index.txt"

echo; echo "=== FU-06 issuers of each chain: system root keychain and $BUNDLE"
for H in $HOSTS; do
  grep -E '^ +i:' "$OUT/FU-04-$H-system.txt" | perl -ne 'print "$1\n" if /CN ?= ?([^\/,\n]+)/' | sort -u > "$W/issuers-$H.txt"
  while IFS= read -r CN; do
    [ -n "$CN" ] || continue
    echo; echo "=== FU-06-$H issuer CN: $CN"
    echo "--- security find-certificate -a -c \"$CN\" -Z $KC"
    wd 30 security find-certificate -a -c "$CN" -Z "$KC" 2>&1 | grep -E 'SHA-256 hash|SHA-1 hash|"labl"|keychain:' | head -12
    echo "--- security find-certificate -a -c \"$CN\" -Z (default search list)"
    wd 30 security find-certificate -a -c "$CN" -Z 2>&1 | grep -E 'SHA-256 hash|"labl"|keychain:' | head -12
    echo "--- entries in $BUNDLE with this name:"
    grep -F "$CN" "$W/bundle-index.txt" || echo "(none)"
  done < "$W/issuers-$H.txt"
done

echo; echo "=== FU-07 example.com with one root as the trust file"
ROOTCN=$(grep -E '^ +i:' "$OUT/FU-04-example.com-system.txt" | tail -1 | perl -ne 'print "$1" if /CN ?= ?([^\/,\n]+)/')
echo "last issuer in the example.com chain: ${ROOTCN:-unknown}"
if [ -n "$ROOTCN" ]; then
  wd 30 security find-certificate -a -c "$ROOTCN" -p "$KC" > "$W/keychain-root.pem" 2>/dev/null
  echo "certificates exported from the system root keychain: $(grep -c 'BEGIN CERTIFICATE' "$W/keychain-root.pem")"
  if grep -q 'BEGIN CERTIFICATE' "$W/keychain-root.pem"; then
    /usr/bin/openssl x509 -in "$W/keychain-root.pem" -noout -subject -fingerprint -sha256 -dates 2>&1
    run FU-07-zip-keychain-root 60 env SSL_CERT_FILE="$W/keychain-root.pem" "$ZT" example.com
    run FU-07-dmg-keychain-root 60 env SSL_CERT_FILE="$W/keychain-root.pem" "$DT" example.com
  fi
  : > "$W/bundle-root.pem"
  grep -F "$ROOTCN" "$W/bundle-index.txt" | cut -d'|' -f1 | while read -r n; do cat "$W/bundle/$n" >> "$W/bundle-root.pem"; done
  echo "certificates with this name in $BUNDLE: $(grep -c 'BEGIN CERTIFICATE' "$W/bundle-root.pem")"
  if grep -q 'BEGIN CERTIFICATE' "$W/bundle-root.pem"; then
    run FU-07-zip-bundle-root 60 env SSL_CERT_FILE="$W/bundle-root.pem" "$ZT" example.com
    run FU-07-dmg-bundle-root 60 env SSL_CERT_FILE="$W/bundle-root.pem" "$DT" example.com
  fi
fi

echo; echo "=== FU-08 clean up"
cd /; rm -rf "$W"; ls -d "$W" 2>&1
echo; echo "=== done"
