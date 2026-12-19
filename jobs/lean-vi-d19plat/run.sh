#!/bin/bash
# lean-vi 1.0.5 checks on macOS (Apple silicon).
# Inputs: $DL (published files), $OUT (collected), $JOBDIR (this folder: drive.exp, drive_pty.py).
set +e
export TERM=xterm
OUT="${OUT:-$PWD/out}"; mkdir -p "$OUT"
JOBDIR="${JOBDIR:-$(cd "$(dirname "$0")" && pwd)}"
echo "DL=$DL JOBDIR=$JOBDIR OUT=$OUT"
W="${TMPDIR:-/tmp}/lean-vi-check.$$"; mkdir -p "$W/t" "$W/logs"
touch "$W/stamp"
say() { echo; echo "=== $*"; }
# tmo SECONDS CMD...: run CMD with a time limit (SIGALRM, exit status 142 when it fires)
tmo() { local s=$1; shift; perl -e 'alarm shift @ARGV; exec @ARGV or die "exec failed: $!\n"' "$s" "$@"; }
CREATED_OPT=0; CREATED_PRES=0; CREATED_OPTDIR=0; MNT=
# remove what this script installed (runs at the uninstall step and again on exit)
cleanup_install() {
  if [ $CREATED_OPT = 1 ]; then sudo -n rm -rf /opt/lean-vi; echo "removed /opt/lean-vi exit=$?"; CREATED_OPT=0; fi
  if [ $CREATED_OPTDIR = 1 ]; then sudo -n rmdir /opt 2>/dev/null; CREATED_OPTDIR=0; fi
  if [ $CREATED_PRES = 1 ]; then sudo -n rm -rf /var/preserve; echo "removed /var/preserve exit=$?"; CREATED_PRES=0
  elif [ -d /var/preserve ]; then find /var/preserve -maxdepth 1 -newer "$W/stamp" -user "$(id -u)" -exec rm -f {} \; 2>/dev/null; fi
  [ -n "$MNT" ] && hdiutil detach "$MNT" >/dev/null 2>&1; MNT=
  find /var/tmp -maxdepth 1 -name 'Ex*' -user "$(id -u)" -newer "$W/stamp" -exec rm -f {} \; 2>/dev/null
}
on_exit() { cleanup_install; rm -rf "$W"; }
trap on_exit EXIT

say "SETUP system"
sw_vers; uname -m; echo "user: $(id -un) uid=$(id -u)"; echo "work folder: $W"
say "FIRST downloads and checksums"
ls -l "$DL"
ZIP=$(find "$DL" -name 'lean-vi-macos-arm64.zip' | head -1)
DMG=$(find "$DL" -name 'lean-vi-macos-arm64.dmg' | head -1)
SUMS=$(find "$DL" -name 'SHA256SUMS' | head -1)
echo "ZIP=$ZIP"; echo "DMG=$DMG"; echo "SUMS=$SUMS"
shasum -a 256 "$DL"/* 2>/dev/null
echo "a074ec0242c4314f68cb31cc64adaf493d686d082774061d1837aa37993afe5d  $ZIP" | shasum -a 256 -c; echo "exit=$?"
echo "934c2b877ae3b41e3ab956f2fe45d616e9b984d3c625ae1cee906a4e3824ae43  $DMG" | shasum -a 256 -c; echo "exit=$?"
if [ -n "$SUMS" ]; then
  echo "--- SHA256SUMS"; cat "$SUMS"
  while read -r h f; do [ -f "$DL/$f" ] && { echo "$h  $DL/$f" | shasum -a 256 -c; }; done < "$SUMS"
fi
command -v gpg >/dev/null && echo "gpg present" || echo "gpg not installed; signature file not checked"

say "SETUP unpack the .zip into a scratch folder (README command)"
mkdir -p "$W/pkg"; tar -xf "$ZIP" --strip-components=1 -C "$W/pkg"; echo "exit=$?"
ls -l "$W/pkg" "$W/pkg/bin" "$W/pkg/libexec"
(cd "$W/pkg" && shasum -a 256 -c MANIFEST.sha256 2>&1 | tail -4)
EX="$W/pkg/bin/ex"
file "$EX"; codesign -dv "$EX" 2>&1 | grep -E 'Identifier|TeamIdentifier|Authority=Developer'
for f in "$EX" "$W/pkg/libexec/exrecover" "$W/pkg/libexec/expreserve"; do
  codesign --verify --strict -v "$f" 2>&1; echo "codesign --verify exit=$?"
  spctl -a -t install -vv "$f" 2>&1; echo "spctl -t install exit=$?"
  spctl -a -t exec -vv "$f" 2>&1; echo "spctl -t exec exit=$?"
done

say "FIRST quarantined .zip unpacked with tar (as a browser download would be), then start"
mkdir -p "$W/q"; cp "$ZIP" "$W/q/dl.zip"
xattr -w com.apple.quarantine "0081;00000000;Safari;" "$W/q/dl.zip"; xattr -l "$W/q/dl.zip"
mkdir -p "$W/q/pkg"; tar -xf "$W/q/dl.zip" --strip-components=1 -C "$W/q/pkg"; echo "tar exit=$?"
echo "quarantine on bin/ex: $(xattr -p com.apple.quarantine "$W/q/pkg/bin/ex" 2>&1)"
tmo 60 "$W/q/pkg/bin/ex" --version </dev/null; echo "exit=$?"
echo version | tmo 60 "$W/q/pkg/bin/ex" -s; echo "exit=${PIPESTATUS[1]}"

# Interactive driver: expect if present, else python3 (standard library), else none.
DRIVER=none
if [ -x /usr/bin/expect ]; then DRIVER=expect
elif xcode-select -p >/dev/null 2>&1 && tmo 60 python3 -c 'import pty, termios' >/dev/null 2>&1; then DRIVER=python; fi
echo "terminal driver: $DRIVER"
drive() { # drive SCENARIO PROGRAM LOGNAME
  local log="$W/logs/$3.log"
  case $DRIVER in
    expect) tmo 120 /usr/bin/expect -f "$JOBDIR/drive.exp" "$1" "$2" "$W/t" "$log"; echo "driver exit=$?";;
    python) tmo 120 python3 "$JOBDIR/drive_pty.py" "$1" "$2" "$W/t" "$log"; echo "driver exit=$?";;
    *) echo "no terminal driver available; skipped"; return;;
  esac
  echo "--- terminal output (cat -v, first 60 lines)"; cat -v "$log" 2>/dev/null | head -60; echo
  echo "--- count of ESC[?1049h: $(LC_ALL=C grep -ao $'\e\\[?1049h' "$log" 2>/dev/null | wc -l | tr -d ' ')  count of ESC[?1049l: $(LC_ALL=C grep -ao $'\e\\[?1049l' "$log" 2>/dev/null | wc -l | tr -d ' ')"
  cp "$log" "$OUT/" 2>/dev/null
}

cd "$W/t"

say "MAC-5 signature of the .dmg"
codesign -dv --verbose=2 "$DMG" 2>&1; echo "exit=$?"
spctl -a -t open --context context:primary-signature -vv "$DMG" 2>&1; echo "exit=$?"
xcrun stapler validate "$DMG" 2>&1; echo "stapler validate exit=$?"

say "MAC-2 echo version | ex -s"
echo version | "$EX" -s; echo "exit=${PIPESTATUS[1]}"
say "MAC-2 ex --version"
"$EX" --version </dev/null; echo "exit=$?"
say "MAC-2 vi --version"
"$W/pkg/bin/vi" --version </dev/null; echo "exit=$?"
say "MAC-2 printf 'version\\nq\\n' | ex"
printf 'version\nq\n' | "$EX"; echo "exit=${PIPESTATUS[1]}"
say "MAC-2 text in bin/ex"
echo "count of 'lean-vi 1.0': $(LC_ALL=C grep -ac 'lean-vi 1\.0' "$EX")  count of '1.0.5': $(LC_ALL=C grep -ac '1\.0\.5' "$EX")"
LC_ALL=C grep -aoE 'Version 4\.1\.3 \(gritter\) [0-9/]+' "$EX" | sort | uniq -c
echo "--- shipped README, version mentions"; grep -n -m5 '1\.0\.[0-9]' "$W/pkg/README"

say "MAC-3 recovery commands from the scratch folder (package not in /opt/lean-vi)"
ls -ld /opt/lean-vi /var/preserve 2>&1
"$EX" -r </dev/null; echo "ex -r exit=$?"
"$EX" -L </dev/null; echo "ex -L exit=$?"
printf 'one\ntwo\n' > s.txt
printf 'q\n' | "$EX" s.txt; echo "plain start exit=${PIPESTATUS[1]}"
echo "helper paths in bin/ex:"; LC_ALL=C grep -aoE '/opt/lean-vi/libexec/[a-z]+|/var/preserve' "$EX" | sort | uniq -c
say "MAC-3 terminal start from the scratch folder: ex s0.txt, then q"
drive plain-start "$EX" zip-plain-start
say "MAC-3 terminal start from the scratch folder: vi s0.txt, then :q"
drive plain-start-vi "$EX" zip-plain-start-vi
say "MAC-3 :preserve from the scratch folder, then q!"
drive preserve "$EX" zip-preserve
say "MAC-3 shipped README: recovery and installation folder"
grep -n -A3 'Recovery requires' "$W/pkg/README" || echo "no such paragraph"

say "MAC-4 ex -s -t gamma with tags file 'gamma<TAB>base.txt<TAB>/^gamma\$/'"
mkdir -p "$W/tag" && cd "$W/tag"
printf 'alpha\nbeta\ngamma\ndelta\n' > base.txt
printf 'gamma\tbase.txt\t/^gamma$/\n' > tags
printf '.=\nf\n.p\nq!\n' | "$EX" -s -t gamma > out.txt 2>&1; echo "exit=${PIPESTATUS[1]}"; cat -v out.txt
say "MAC-4 shipped README: -t, tags, deliberate differences"
grep -n -E -- '(^|[^A-Za-z])-t |(^|[^A-Za-z])[Tt]ags?([^A-Za-z]|$)' "$W/pkg/README" || echo "no -t or tag line in the shipped README"
grep -n -i -E 'deliberate|differ|places' "$W/pkg/README"
cd "$W/t"

say "MAC-1 piped: printf '0,\$m\$\\nq!\\n' | ex a.txt (a.txt has 2 lines)"
printf 'one\ntwo\n' > a.txt
printf '0,$m$\nq!\n' | "$EX" a.txt; echo "exit=${PIPESTATUS[1]}"
say "MAC-1 piped, silent mode: printf '0,\$m\$\\nq!\\n' | ex -s a.txt"
printf 'one\ntwo\n' > a.txt
printf '0,$m$\nq!\n' | "$EX" -s a.txt; echo "exit=${PIPESTATUS[1]}"
say "MAC-1 piped: printf '1,\$d\\nm0\\nq!\\n' | ex e.txt (2 lines)"
printf 'a\nb\n' > e.txt
printf '1,$d\nm0\nq!\n' | "$EX" e.txt; echo "exit=${PIPESTATUS[1]}"
for c in '0,$m0' '1,$d|m$' '1,$d|.m0'; do
  say "MAC-1 piped: $c on a 3-line file"
  printf 'one\ntwo\nthree\n' > f.txt
  printf '%s\nq!\n' "$c" | tr '|' '\n' | "$EX" f.txt; echo "exit=${PIPESTATUS[2]}"
done
for n in 2 3; do
  say "MAC-1 piped: 0,2m1 on a $n-line file"
  if [ $n = 2 ]; then printf 'one\ntwo\n' > g.txt; else printf 'one\ntwo\nthree\n' > g.txt; fi
  printf '0,2m1\nq!\n' | "$EX" g.txt; echo "exit=${PIPESTATUS[1]}"
done
say "MAC-1 piped with edits not yet written: 1d, \$a, unsaved line, ., 0,\$m0, then w b2.out"
printf 'one\ntwo\nthree\n' > b2.txt; rm -f b2.out
printf '1d\n$a\nunsaved line\n.\n0,$m0\nw b2.out\nq!\n' | "$EX" b2.txt; echo "exit=${PIPESTATUS[1]}"
echo "--- b2.out"; cat b2.out 2>&1
say "MAC-1 repeat the first piped case 5 times"
for i in 1 2 3 4 5; do printf 'one\ntwo\n' > a.txt; printf '0,$m$\nq!\n' | "$EX" a.txt >/dev/null 2>&1; echo "run $i exit=${PIPESTATUS[1]}"; done

say "MAC-1 terminal: ex b.txt, then 1d, \$a, unsaved line, ., 0,\$m0, then 1,\$p, w b.out, q!"
drive report-steps "$EX" zip-report-steps
echo "--- b.out"; cat b.out 2>&1; echo "--- b.txt on disk"; cat b.txt
say "MAC-1 terminal: ex b3.txt, same edits, 0,\$m\$, then w and q"
drive report-steps-m-dollar "$EX" zip-report-steps-m-dollar
echo "--- b3.txt on disk"; cat b3.txt
say "MAC-1 terminal: ex e2.txt, then 1,\$d, m0, q!"
drive empty-buffer "$EX" zip-empty-buffer
say "MAC-1 terminal: vi c.txt, then :0,\$m\$ and :q!"
drive vi-control "$EX" zip-vi-control

say "FIRST ex: write a new file, reopen, substitute, global, save"
rm -f s2.txt
printf 'a\nfirst line\nsecond line\n.\nw s2.txt\nq\n' | "$EX"; echo "write exit=${PIPESTATUS[1]}"; cat s2.txt
printf '%%s/line/LINE/\ng/second/s/^/2: /\n$a\nthird line\n.\nwq\n' | "$EX" s2.txt; echo "edit exit=${PIPESTATUS[1]}"
echo "--- reopen with ex -s, print all"; printf '1,$p\nq\n' | "$EX" -s s2.txt; echo "exit=${PIPESTATUS[1]}"
say "FIRST vi: new file, insert text, :wq"
drive vi-new "$EX" zip-vi-new
echo "--- n.txt"; cat n.txt 2>&1
say "FIRST vi: reopen n.txt, A, o, :s, :wq"
drive vi-reopen "$EX" zip-vi-reopen
echo "--- n.txt"; cat n.txt 2>&1
say "FIRST view: x then :w"
drive view-ro "$EX" zip-view-ro
echo "--- v.txt"; cat v.txt

say "FIRST bad input"
echo "--- write into a folder that does not exist"
printf 'a\nx\n.\nw /nonexistent/dir/f.txt\nq!\n' | "$EX" -s; echo "exit=${PIPESTATUS[1]}"
echo "--- open a folder"
printf 'q\n' | "$EX" /tmp; echo "exit=${PIPESTATUS[1]}"
echo "--- 4,000 random bytes, written back with w!"
head -c 4000 /dev/urandom > bin.dat; cp bin.dat bin.orig
printf 'w! bin.out\nq!\n' | "$EX" bin.dat 2>&1 | head -c 300; rc=${PIPESTATUS[1]}; echo; echo "exit=$rc"
cmp -s bin.orig bin.out && echo "bin.out identical to the input" || echo "bin.out differs from the input (sizes $(stat -f %z bin.orig) $(stat -f %z bin.out 2>/dev/null))"
echo "--- unknown command"
printf 'one\n' > u.txt; printf 'frobnicate\nq!\n' | "$EX" -s u.txt; echo "exit=${PIPESTATUS[1]}"
echo "--- unknown option"
"$EX" -Z </dev/null; echo "exit=$?"
echo "--- read-only file, w"
printf 'ro\n' > ro.txt; chmod 444 ro.txt; printf 's/ro/rw/\nw\nq!\n' | "$EX" ro.txt; echo "exit=${PIPESTATUS[1]}"; cat ro.txt

say "FIRST install into /opt/lean-vi from the .dmg with the README's commands, only if sudo needs no password"
if [ -e /opt/lean-vi ]; then echo "/opt/lean-vi exists already; left as it is; installed checks skipped"
elif sudo -n true 2>/dev/null; then
  mkdir -p "$W/mnt"
  hdiutil attach -nobrowse -readonly -mountpoint "$W/mnt" "$DMG" | tail -2; echo "attach exit=${PIPESTATUS[0]}"
  MNT="$W/mnt"
  echo "volume name of the image: $(diskutil info "$W/mnt" 2>/dev/null | sed -n 's/^ *Volume Name: *//p')"
  ls -l "$W/mnt" "$W/mnt/lean-vi"
  if [ -d "$W/mnt/lean-vi" ]; then
    [ -d /opt ] || CREATED_OPTDIR=1
    sudo -n mkdir -p /opt/lean-vi; echo "mkdir exit=$?"; CREATED_OPT=1
    sudo -n cp -R "$W/mnt/lean-vi/." /opt/lean-vi/; echo "cp -R exit=$?"
    if [ ! -d /var/preserve ]; then sudo -n install -d -m 1777 /var/preserve; echo "install -d exit=$?"; CREATED_PRES=1; fi
    ls -la /opt/lean-vi /opt/lean-vi/bin /opt/lean-vi/libexec; ls -ld /var/preserve
  else echo "no lean-vi folder in the mounted image; installed checks skipped"; fi
  hdiutil detach "$W/mnt" >/dev/null; echo "detach exit=$?"; MNT=
else echo "sudo needs a password; installed checks skipped"; fi

if [ $CREATED_OPT = 1 ]; then
  IEX=/opt/lean-vi/bin/ex
  cmp "$EX" "$IEX" && echo "/opt/lean-vi/bin/ex is identical to the .zip's bin/ex"
  say "MAC-3 installed at /opt/lean-vi: ex -r and ex -L"
  "$IEX" -r </dev/null; echo "ex -r exit=$?"
  "$IEX" -L </dev/null; echo "ex -L exit=$?"
  say "MAC-3 installed: terminal start, ex s0.txt, then q"
  drive plain-start "$IEX" opt-plain-start
  say "FIRST installed: --version"
  "$IEX" --version </dev/null; echo "exit=$?"
  say "MAC-1 installed: terminal ex b.txt, 1d, \$a, unsaved line, ., 0,\$m0, then 1,\$p, w b.out, q!"
  rm -f b.out
  drive report-steps "$IEX" opt-report-steps
  echo "--- b.out"; cat b.out 2>&1
  say "FIRST installed recovery: same edits, then a hangup signal; then ex -r"
  drive hangup-control "$IEX" opt-hangup-control
  echo "--- /var/preserve"; ls -la /var/preserve
  echo "--- ex -r (list)"; "$IEX" -r </dev/null; echo "exit=$?"
  echo "--- ex -r h.txt, print all"; printf '1,$p\nq!\n' | "$IEX" -r h.txt; echo "exit=${PIPESTATUS[1]}"
  say "FIRST installed recovery: :preserve in ex, quit without writing, ex -r p.txt"
  drive preserve "$IEX" opt-preserve
  echo "--- ex -r (list)"; "$IEX" -r </dev/null; echo "exit=$?"
  echo "--- ex -r p.txt, write to p.recovered"; printf 'w p.recovered\nq!\n' | "$IEX" -r p.txt; echo "exit=${PIPESTATUS[1]}"; cat p.recovered 2>&1
  echo "--- scratch files in /var/tmp from this run"; find /var/tmp -maxdepth 1 -name 'Ex*' -newer "$W/stamp" -exec ls -l {} \; 2>/dev/null
fi

say "FIRST uninstall (remove /opt/lean-vi and, if this script made it, /var/preserve)"
cleanup_install
ls -ld /opt/lean-vi 2>&1
echo "=== end"
