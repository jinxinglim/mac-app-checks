#!/bin/bash
# lean-vi 1.0.2 checks on macOS (Apple silicon).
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
CREATED_OPT=0; CREATED_PRES=0; CREATED_OPTDIR=0
# remove what this script installed (runs before EXTRA and again on exit)
cleanup_install() {
  if [ $CREATED_OPT = 1 ]; then sudo -n rm -rf /opt/lean-vi; echo "removed /opt/lean-vi exit=$?"; CREATED_OPT=0; fi
  if [ $CREATED_OPTDIR = 1 ]; then sudo -n rmdir /opt 2>/dev/null; CREATED_OPTDIR=0; fi
  if [ $CREATED_PRES = 1 ]; then sudo -n rm -rf /var/preserve; echo "removed /var/preserve exit=$?"; CREATED_PRES=0
  elif [ -d /var/preserve ]; then find /var/preserve -maxdepth 1 -newer "$W/stamp" -user "$(id -u)" -exec rm -f {} \; 2>/dev/null; fi
  [ -d "$W/mnt" ] && hdiutil detach "$W/mnt" >/dev/null 2>&1
  find /var/tmp -maxdepth 1 -name 'Ex*' -user "$(id -u)" -newer "$W/stamp" -exec rm -f {} \; 2>/dev/null
}
on_exit() { cleanup_install; rm -rf "$W"; }
trap on_exit EXIT

say "SETUP system"
sw_vers; uname -m; echo "user: $(id -un) uid=$(id -u)"; echo "work folder: $W"
say "SETUP downloads"
ls -l "$DL"
ZIP=$(find "$DL" -name 'lean-vi-macos-arm64.zip' | head -1)
DMG=$(find "$DL" -name 'lean-vi-macos-arm64.dmg' | head -1)
echo "ZIP=$ZIP"; echo "DMG=$DMG"
shasum -a 256 "$DL"/* 2>/dev/null
echo "4fbc0e0a662d6d0125684bbaca4bc63bf30179a8bb7aee93ae1cc06fef1ff4f3  $ZIP" | shasum -a 256 -c; echo "exit=$?"
echo "2229e3c8229efaf658da9691e60f945b4dfac23b413d1c2fd058c095e10fdcbc  $DMG" | shasum -a 256 -c; echo "exit=$?"

say "SETUP unpack the .zip into a scratch folder (README command)"
mkdir -p "$W/pkg"; tar -xf "$ZIP" --strip-components=1 -C "$W/pkg"; echo "exit=$?"
ls -l "$W/pkg" "$W/pkg/bin" "$W/pkg/libexec"
(cd "$W/pkg" && shasum -a 256 -c MANIFEST.sha256 2>&1 | tail -4)
EX="$W/pkg/bin/ex"
file "$EX"; codesign -dv "$EX" 2>&1 | grep -E 'Identifier|TeamIdentifier|Authority=Developer'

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

say "MAC-2 echo version | ex -s"
echo version | "$EX" -s; echo "exit=${PIPESTATUS[1]}"
say "MAC-2 ex --version"
"$EX" --version </dev/null; echo "exit=$?"
say "MAC-2 printf 'version\\nq\\n' | ex"
printf 'version\nq\n' | "$EX"; echo "exit=${PIPESTATUS[1]}"
say "MAC-2 text in bin/ex"
echo "count of 'lean-vi 1.0': $(LC_ALL=C grep -ac 'lean-vi 1\.0' "$EX")  count of '1.0.2': $(LC_ALL=C grep -ac '1\.0\.2' "$EX")"
LC_ALL=C grep -aoE 'Version 4\.1\.3 \(gritter\) [0-9/]+' "$EX" | sort | uniq -c

say "MAC-3 recovery commands from the scratch folder (package not in /opt/lean-vi)"
ls -ld /opt/lean-vi /var/preserve 2>&1
"$EX" -r </dev/null; echo "ex -r exit=$?"
"$EX" -L </dev/null; echo "ex -L exit=$?"
printf 'one\ntwo\n' > s.txt
printf 'q\n' | "$EX" s.txt; echo "plain start exit=${PIPESTATUS[1]}"
echo "helper paths in bin/ex:"; LC_ALL=C grep -aoE '/opt/lean-vi/libexec/[a-z]+|/var/preserve' "$EX" | sort | uniq -c

say "MAC-4 ex -s -t gamma with tags file 'gamma<TAB>base.txt<TAB>/^gamma\$/'"
mkdir -p "$W/tag" && cd "$W/tag"
printf 'alpha\nbeta\ngamma\ndelta\n' > base.txt
printf 'gamma\tbase.txt\t/^gamma$/\n' > tags
printf '.=\nf\n.p\nq!\n' | "$EX" -s -t gamma > out.txt 2>&1; echo "exit=${PIPESTATUS[1]}"; cat -v out.txt
say "MAC-4 shipped README: -t, tags, deliberate differences"
grep -n -i -E -- '-t |tags?\b' "$W/pkg/README" || echo "no -t or tag line in the shipped README"
grep -n -i -E 'deliberate|differ' "$W/pkg/README"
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
say "MAC-1 piped with edits not yet written: 1d, \$a, unsaved line, ., 0,\$m0"
printf 'one\ntwo\nthree\n' > b2.txt
printf '1d\n$a\nunsaved line\n.\n0,$m0\nq!\n' | "$EX" b2.txt; echo "exit=${PIPESTATUS[1]}"
say "MAC-1 repeat the first piped case 5 times"
for i in 1 2 3 4 5; do printf 'one\ntwo\n' > a.txt; printf '0,$m$\nq!\n' | "$EX" a.txt >/dev/null 2>&1; echo "run $i exit=${PIPESTATUS[1]}"; done

say "MAC-1 terminal: ex b.txt, then 1d, \$a, unsaved line, ., 0,\$m0"
drive report-steps "$EX" zip-report-steps
echo "--- b.txt on disk"; cat b.txt
say "MAC-1 terminal: ex e2.txt, then 1,\$d and m0"
drive empty-buffer "$EX" zip-empty-buffer
say "MAC-1 terminal: vi c.txt, then :0,\$m\$ and :q!"
drive vi-control "$EX" zip-vi-control

say "SETUP install into /opt/lean-vi from the .dmg (store page steps), only if sudo needs no password"
if [ -e /opt/lean-vi ]; then echo "/opt/lean-vi exists already; left as it is; installed checks skipped"
elif sudo -n true 2>/dev/null; then
  mkdir -p "$W/mnt"
  hdiutil attach -nobrowse -readonly -mountpoint "$W/mnt" "$DMG"; echo "attach exit=$?"
  ls -l "$W/mnt" "$W/mnt/lean-vi"
  [ -d /opt ] || { sudo -n mkdir -p /opt && CREATED_OPTDIR=1; }
  sudo -n ditto "$W/mnt/lean-vi" /opt/lean-vi; echo "ditto exit=$?"; CREATED_OPT=1
  hdiutil detach "$W/mnt" >/dev/null; echo "detach exit=$?"
  if [ ! -d /var/preserve ]; then sudo -n install -d -m 1777 /var/preserve; echo "install -d exit=$?"; CREATED_PRES=1; fi
  ls -la /opt/lean-vi /opt/lean-vi/bin /opt/lean-vi/libexec; ls -ld /var/preserve
else echo "sudo needs a password; installed checks skipped"; fi

if [ $CREATED_OPT = 1 ]; then
  IEX=/opt/lean-vi/bin/ex
  cmp "$EX" "$IEX" && echo "/opt/lean-vi/bin/ex is identical to the .zip's bin/ex"
  say "MAC-3 installed at /opt/lean-vi: ex -r and ex -L"
  "$IEX" -r </dev/null; echo "ex -r exit=$?"
  "$IEX" -L </dev/null; echo "ex -L exit=$?"
  say "MAC-1 installed: terminal ex b.txt, 1d, \$a, unsaved line, ., 0,\$m0; then recovery"
  drive report-steps "$IEX" opt-report-steps
  echo "--- /var/preserve"; ls -la /var/preserve
  echo "--- ex -r (list)"; "$IEX" -r </dev/null; echo "exit=$?"
  echo "--- ex -r b.txt, print all"; printf '1,$p\nq!\n' | "$IEX" -r b.txt; echo "exit=${PIPESTATUS[1]}"
  echo "--- scratch files in /var/tmp from this run"; find /var/tmp -maxdepth 1 -name 'Ex*' -newer "$W/stamp" -exec ls -l {} \; 2>/dev/null
  say "MAC-1 installed, comparison: same edits, then a hangup signal; then recovery"
  drive hangup-control "$IEX" opt-hangup-control
  echo "--- /var/preserve"; ls -la /var/preserve
  echo "--- ex -r (list)"; "$IEX" -r </dev/null; echo "exit=$?"
  echo "--- ex -r h.txt, print all"; printf '1,$p\nq!\n' | "$IEX" -r h.txt; echo "exit=${PIPESTATUS[1]}"
fi

say "CLEANUP installed files"
cleanup_install

say "EXTRA one line of 34,000,000 bytes (and a 32,000,000-byte control)"
mkdir -p "$W/big" && cd "$W/big"
head -c 34000000 /dev/zero | tr '\0' A > big34.txt; printf '\nMARK\n' >> big34.txt
head -c 32000000 /dev/zero | tr '\0' A > big32.txt; printf '\nMARK\n' >> big32.txt
ls -l; df -h . | tail -1
summ() { # summ INPUT OUTPUT
  if [ ! -f "$2" ]; then echo "$2: missing"; return; fi
  echo "input $(stat -f %z "$1") bytes $(shasum -a 256 "$1" | cut -c1-16); output $(stat -f %z "$2") bytes $(shasum -a 256 "$2" | cut -c1-16)"
  cmp -s "$1" "$2" && echo "output identical to input" || echo "output differs from input"
  echo "bytes other than A in output: $(LC_ALL=C tr -d 'A' < "$2" | wc -c | tr -d ' '); last bytes:"; tail -c 12 "$2" | od -c | head -2
}
for f in big32 big34; do
  say "EXTRA printf 'w! $f.out\\nq!\\n' | ex $f.txt (TERM=dumb)"
  s=$(date +%s)
  printf 'w! %s.out\nq!\n' $f | TERM=dumb tmo 180 "$EX" $f.txt; rc=${PIPESTATUS[1]}
  echo "exit=$rc (142 = the 180 s time limit of this script) seconds=$(( $(date +%s) - s ))"
  summ $f.txt $f.out; rm -f $f.out
done
say "EXTRA save in place: printf 'wq\\n' | ex edit34.txt (copy of big34.txt)"
cp big34.txt edit34.txt; s=$(date +%s)
printf 'wq\n' | TERM=dumb tmo 180 "$EX" edit34.txt; rc=${PIPESTATUS[1]}
echo "exit=$rc seconds=$(( $(date +%s) - s ))"; summ big34.txt edit34.txt
say "EXTRA printf '=\\n\$p\\nq!\\n' | ex -s big34.txt"
printf '=\n$p\nq!\n' | TERM=dumb tmo 180 "$EX" -s big34.txt; echo "exit=${PIPESTATUS[1]}"
cd "$W"; rm -rf "$W/big"

say "CLEANUP"
cleanup_install
echo "=== end"
