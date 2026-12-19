#!/bin/bash
# LeanWrite on macOS (Apple silicon): build the app twice with the repository's own build script
# (SRC/TOOLS/build.sh, as `make app`): from commit b7d7004 ("base") and from b7d7004 with
# 1-mac-cancel.patch ("patched"). Then, on both builds: a .leanwrite document changed by another
# program, Cmd+S, "Choose New Filename…", and the save panel closed with Escape (twice), with its
# Cancel button, and with Save under a new name; then the same with a plain-text file made by another
# program. Then the controller tests of `make test` and the app's --smoke-test on both builds.
# Helper files beside this script: the source archive, the patch, timeout.pl and AppleScripts.
# Needs $OUT (results). $DL (published files) is used only if the build cannot be done.
# Every step has a time limit; a watchdog ends the script after 38 minutes.
set -u
: "${OUT:?OUT not set}"
JOBDIR="${JOBDIR:-$(cd "$(dirname "$0")" && pwd)}"
DL="${DL:-}"
mkdir -p "$OUT"
W="$(mktemp -d "$HOME/lwbuild.XXXXXX")"
START=$(date +%s)
REC="$HOME/Library/Application Support/LeanWrite/Recovery"
BASE_COMMIT=b7d70043aaea071e0ab1fae0e65fd5e7829a7999
SRC_SHA=936768a3a871756252a64c7020fca54ce765605640cc41dbf3ed905c0ae13e7f
PATCH_SHA=88122577fbfec5645d52f58bf4eba7e9779cffeb285f352578815f841b14065e
TC_NAME="leanprover/lean4:v4.35.0-rc3"
TC="$HOME/.elan/toolchains/leanprover--lean4---v4.35.0-rc3"

el()     { echo "$(( $(date +%s) - START ))"; }
tmo()    { local s=$1; shift; perl -e 'alarm shift; exec @ARGV or die "exec: $!\n"' "$s" "$@"; }   # exit 142 = stopped at the time limit
tmg()    { perl "$JOBDIR/timeout.pl" "$@"; }   # the same, for a whole process group (builds)
shot()   { tmo 20 screencapture -x "$OUT/$1.png"; echo "screenshot $1.png exit=$?"; }
ui()     { tmo 30 osascript "$JOBDIR/uilist.applescript" "$1" 2>&1; echo "ui list exit=$?"; }
click()  { tmo 20 osascript "$JOBDIR/clickbutton.applescript" "$1" "$2" 2>&1; echo "click exit=$?"; }
raisewin(){ tmo 20 osascript "$JOBDIR/raise.applescript" "$1" "$2" 2>&1; echo "raise exit=$?"; sleep 1; }
typekey(){ tmo 20 osascript -e "tell application \"System Events\" to keystroke \"$1\"" 2>&1; echo "keystroke $1 exit=$?"; }
cmdkey() { tmo 20 osascript -e "tell application \"System Events\" to keystroke \"$1\" using command down" 2>&1; echo "keystroke cmd-$1 exit=$?"; }
cmdshift(){ tmo 20 osascript -e "tell application \"System Events\" to keystroke \"$1\" using {command down, shift down}" 2>&1; echo "keystroke cmd-shift-$1 exit=$?"; }
keycode(){ tmo 20 osascript -e "tell application \"System Events\" to key code $1" 2>&1; echo "key code $1 exit=$?"; }   # 36 Return, 53 Escape
sha()    { tmo 60 shasum -a 256 "$@" 2>&1; }
digest() { sha "$1" | awk '{print $1}'; }
lwpid()  { pgrep -x LeanWrite | head -1; }
stoplw() { pkill -x LeanWrite 2>/dev/null; sleep 2; pkill -9 -x LeanWrite 2>/dev/null; pkill -9 -x leanwriteCore 2>/dev/null; sleep 1; rm -rf "$REC"; }
startlw(){ stoplw; (tmo 30 open -n -a "$1" "$2" &); sleep 10; PID="$(lwpid)"; echo "pid=$PID"; [ -n "$PID" ] && echo "running program: $(ps -o comm= -p "$PID")"; }
# Lists the windows into $W/ui.txt and prints them; succeeds only when the listing worked.
uisnap(){ ui "$1" > "$W/ui.txt"; cat "$W/ui.txt"; grep -q '^process: LeanWrite' "$W/ui.txt" && grep -q '^ui list exit=0' "$W/ui.txt"; }
# One try: Cmd+S in the window whose name contains $2, Choose New Filename… in the question, then the
# save panel closed with Escape ($3=esc) or its Cancel button ($3=cancel). $4 = name for screenshots.
paneltry(){
  local P=$1 part=$2 how=$3 tag=$4 q po pc al
  raisewin "$P" "$part"; cmdkey s; sleep 4
  if uisnap "$P"; then grep -q 'button: Choose New Filename' "$W/ui.txt" && q=yes || q=no; else q="not observed"; fi
  echo "RESULT question with Choose New Filename… shown: $q"
  click "$P" "Choose New Filename…"; sleep 3
  if uisnap "$P"; then grep -q '^window: Save' "$W/ui.txt" && po=yes || po=no; else po="not observed"; fi
  echo "RESULT save panel open: $po"; shot "$tag-1-save-panel"
  if [ "$how" = cancel ]; then click "$P" "Cancel"; else keycode 53; fi
  sleep 3
  echo "--- windows after the save panel was closed"
  if uisnap "$P"; then
    grep -q '^window: Save' "$W/ui.txt" && pc=no || pc=yes
    grep -q 'could not complete' "$W/ui.txt" && al=yes || al=no
  else pc="not observed"; al="not observed"; fi
  shot "$tag-2-after-panel"
  echo "RESULT save panel closed: $pc"
  echo "RESULT window with the text 'could not complete': $al"
  if [ "$q" = yes ] && [ "$po" = yes ] && [ "$pc" = yes ]; then echo "RESULT try complete (question, panel opened, panel closed): yes"; else echo "RESULT try complete (question, panel opened, panel closed): no"; fi
}

MAIN=$$
# Watchdog (a separate bash, so that it knows its own process id under bash 3.2): after 38 minutes it
# stops the apps and builds, then this script. Arguments: work folder, script pid, output folder.
WDOG='sleep 2280
echo "=== watchdog: 38 minutes reached; the script is stopped here"
pkill -x LeanWrite; pkill -x leanwriteCore; pkill -x lake; pkill -x lean; pkill -x clang; pkill -f "$1/"
perl -e "alarm 20; exec @ARGV" screencapture -x "$3/watchdog.png" 2>/dev/null
for k in $(pgrep -P "$2"); do [ "$k" != "$$" ] && kill "$k" 2>/dev/null; done
kill "$2" 2>/dev/null
rm -rf "$1"'
bash -c "$WDOG" watchdog "$W" "$MAIN" "$OUT" &
WD=$!

echo "=== setup system ($(el) s)"
sw_vers; uname -m; date -u; echo "bash $BASH_VERSION"
xcode-select -p 2>&1; xcrun clang --version 2>&1 | head -2; git --version; /usr/bin/python3 --version 2>&1
sysctl -n hw.ncpu hw.memsize; df -h "$HOME" | tail -1

echo "=== setup source: b7d7004 archive and the patch ($(el) s)"
cd "$JOBDIR" && sha leanwrite-b7d7004.tar.gz 1-mac-cancel.patch; cd - >/dev/null
[ "$(digest "$JOBDIR/leanwrite-b7d7004.tar.gz")" = "$SRC_SHA" ] && echo "source archive: checksum OK" || echo "source archive: checksum DIFFERENT"
[ "$(digest "$JOBDIR/1-mac-cancel.patch")" = "$PATCH_SHA" ] && echo "patch: checksum OK" || echo "patch: checksum DIFFERENT"
tmo 120 tar -xzf "$JOBDIR/leanwrite-b7d7004.tar.gz" -C "$W"; echo "tar exit=$?"
S="$W/leanwrite"
cd "$S" || { echo "no source folder"; exit 1; }
git init -q && git add -A && git -c user.name=build -c user.email=build@localhost commit -q -m "b7d7004 (archive)"; echo "git commit exit=$?"
cat lean-toolchain; grep -n '^version' lakefile.toml; cat SRC/DATA/version.txt 2>/dev/null | head -2

echo "=== setup Lean toolchain $TC_NAME with elan ($(el) s)"
for b in /opt/homebrew/bin/brew /usr/local/bin/brew; do [ -x "$b" ] && { eval "$("$b" shellenv)"; break; }; done
export PATH="$HOME/.elan/bin:$PATH"
command -v elan >/dev/null 2>&1 || { tmg 240 brew install elan-init > "$OUT/brew-elan.log" 2>&1; echo "brew install elan-init exit=$?"; tail -3 "$OUT/brew-elan.log"; }
if ! command -v elan >/dev/null 2>&1; then
  tmo 60 curl -sSfL https://raw.githubusercontent.com/leanprover/elan/master/elan-init.sh -o "$W/elan-init.sh"; echo "download elan-init.sh exit=$?"
  tmg 180 sh "$W/elan-init.sh" -y --default-toolchain none > "$OUT/elan-init.log" 2>&1; echo "elan-init.sh exit=$?"; tail -3 "$OUT/elan-init.log"
fi
command -v elan; elan --version 2>&1
tmg 360 elan toolchain install "$TC_NAME" > "$OUT/elan-toolchain.log" 2>&1; echo "elan toolchain install exit=$?"; tail -3 "$OUT/elan-toolchain.log"
"$TC/bin/lean" --version 2>&1; TC_OK=0; [ -x "$TC/bin/lean" ] && TC_OK=1; echo "toolchain present: $TC_OK"

# ---------------------------------------------------------------------------
BASE_OK=0; FIX_OK=0
if [ $TC_OK = 1 ]; then
  echo "=== BUILD base: LEANWRITE_DIST=<folder> bash SRC/TOOLS/build.sh (limit 600 s) ($(el) s)"
  t0=$(date +%s)
  LEANWRITE_DIST="$W/dist-base" tmg 600 bash SRC/TOOLS/build.sh > "$OUT/build-base.log" 2>&1; rc=$?
  echo "build base exit=$rc ($(( $(date +%s) - t0 )) s)"; tail -5 "$OUT/build-base.log"
  [ $rc = 0 ] && [ -x "$W/dist-base/LeanWrite.app/Contents/MacOS/LeanWrite" ] && BASE_OK=1
fi
echo "=== PATCH git apply --index ($(el) s)"
git apply --index --check "$JOBDIR/1-mac-cancel.patch"; echo "git apply --check exit=$?"
git apply --index "$JOBDIR/1-mac-cancel.patch"; echo "git apply exit=$?"
git diff --cached --stat
if [ $TC_OK = 1 ]; then
  echo "=== BUILD patched: LEANWRITE_DIST=<folder> bash SRC/TOOLS/build.sh (limit 240 s) ($(el) s)"
  t0=$(date +%s)
  LEANWRITE_DIST="$W/dist-patched" tmg 240 bash SRC/TOOLS/build.sh > "$OUT/build-patched.log" 2>&1; rc=$?
  echo "build patched exit=$rc ($(( $(date +%s) - t0 )) s)"; tail -5 "$OUT/build-patched.log"
  [ $rc = 0 ] && [ -x "$W/dist-patched/LeanWrite.app/Contents/MacOS/LeanWrite" ] && FIX_OK=1
fi
for b in base patched; do
  A="$W/dist-$b/LeanWrite.app"; [ -d "$A" ] || continue
  echo "--- $b app: $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$A/Contents/Info.plist" 2>&1)"
  tmo 60 codesign --verify --deep --strict "$A" 2>&1; echo "codesign verify exit=$?"
  sha "$A/Contents/MacOS/LeanWrite" "$A/Contents/MacOS/leanwriteCore"
done

echo "=== COMPILE App.m alone, -fsyntax-only with the flags of build.sh: base and patched ($(el) s)"
git show HEAD:SRC/NATIVE/App.m > SRC/NATIVE/App-base-check.m
for f in App-base-check.m App.m; do
  tmo 120 xcrun clang -fsyntax-only -fobjc-arc -Wall -Wextra -Wno-unused-parameter "SRC/NATIVE/$f" > "$W/syntax-$f.txt" 2>&1; echo "$f: clang -fsyntax-only exit=$?"
  grep -E 'warning:|error:' "$W/syntax-$f.txt" | sed -e "s|$S/||g" -e 's|^SRC/NATIVE/App-base-check.m|SRC/NATIVE/App.m|'
done
rm -f SRC/NATIVE/App-base-check.m

# Which apps the steps below use: the two builds; if a build did not finish, the published 0.7.1 app
# is the base, and the window program compiled from the patched sources replaces the one in a copy of it.
APP_BASE=""; APP_FIX=""; CORE=""
[ -x "$S/.lake/build/bin/leanwriteCore" ] && CORE="$S/.lake/build/bin/leanwriteCore"
[ $BASE_OK = 1 ] && APP_BASE="$W/dist-base/LeanWrite.app"
[ $FIX_OK = 1 ] && APP_FIX="$W/dist-patched/LeanWrite.app"
if [ -z "$APP_BASE" ] || [ -z "$APP_FIX" ]; then
  echo "=== FALLBACK: a build did not finish ($(el) s)"
  PUB=""
  if [ -n "$DL" ] && [ -f "$DL/LeanWrite-macos-arm64.zip" ]; then
    sha "$DL/LeanWrite-macos-arm64.zip"
    tmo 120 ditto -x -k "$DL/LeanWrite-macos-arm64.zip" "$W/pub"; echo "unpack exit=$?"
    [ -d "$W/pub/LeanWrite.app" ] && PUB="$W/pub/LeanWrite.app"
  else
    echo "no published .zip in \$DL"
  fi
  [ -z "$APP_BASE" ] && [ -n "$PUB" ] && { APP_BASE="$PUB"; echo "base app: the published 0.7.1 app"; }
  [ -z "$CORE" ] && [ -n "$PUB" ] && CORE="$PUB/Contents/MacOS/leanwriteCore"
  if [ -z "$APP_FIX" ] && [ -n "$APP_BASE" ]; then
    echo "--- the window program compiled from the patched sources (clang line of build.sh), in a copy of the base app"
    mkdir -p "$W/hybrid"; tmo 120 ditto "$APP_BASE" "$W/hybrid/LeanWrite.app"; echo "copy exit=$?"
    MACOSX_DEPLOYMENT_TARGET=14.0 tmg 240 xcrun clang -fobjc-arc -O2 -Wall -Wextra -Wno-unused-parameter \
      -framework Cocoa -framework UniformTypeIdentifiers -framework PDFKit -lz \
      SRC/NATIVE/App.m SRC/NATIVE/Bridge.m SRC/NATIVE/Layout.m SRC/NATIVE/Features.m SRC/NATIVE/Interface.m SRC/NATIVE/Interchange.m SRC/NATIVE/Office.m SRC/NATIVE/Smoke.m \
      -o "$W/hybrid/LeanWrite.app/Contents/MacOS/LeanWrite" > "$OUT/build-hybrid.log" 2>&1; rc=$?
    echo "clang exit=$rc"; tail -3 "$OUT/build-hybrid.log"
    tmo 120 codesign --force --deep --sign - "$W/hybrid/LeanWrite.app" 2>&1; echo "codesign exit=$?"
    [ $rc = 0 ] && APP_FIX="$W/hybrid/LeanWrite.app"
  fi
fi
echo "base app: ${APP_BASE:-none}"; echo "patched app: ${APP_FIX:-none}"

# ---------------------------------------------------------------------------
# The save-panel steps on one app. $1 = label, $2 = app.
panelsteps(){
  local L=$1 APP=$2 D="$W/docs-$1" po al
  mkdir -p "$D"
  local F="$D/lwr1.leanwrite"
  echo "=== $L NEWMAC-1 prepare: a copy of the bundled LetterTemplate.leanwrite ($(el) s)"
  cp "$APP/Contents/Resources/LetterTemplate.leanwrite" "$F"; echo "cp exit=$?"
  startlw "$APP" "$F"
  [ -z "$PID" ] && { echo "no LeanWrite process; steps skipped"; return; }
  ui "$PID"
  echo "=== $L NEWMAC-1 type a letter, Cmd+S"
  raisewin "$PID" lwr1; typekey a; sleep 1; cmdkey s; sleep 4
  if click "$PID" "Overwrite" | grep -q '^clicked'; then echo "(a prompt was answered with Overwrite)"; sleep 3; fi
  ls -la "$D"
  echo "=== $L NEWMAC-1 change the file with another program, then type a letter in LeanWrite"
  sleep 2; perl -0pi -e 's/Dear/EXTERNAL EDIT Dear/' "$F"; echo "perl exit=$?"
  grep -q 'EXTERNAL EDIT' "$F" || { printf ' ' >> "$F"; echo "(text not found; one space appended instead)"; }
  local EXT; EXT="$(digest "$F")"; echo "outside version: $EXT"
  raisewin "$PID" lwr1; typekey b; sleep 1
  for n in 1 2 3; do
    if [ $n = 3 ]; then how="the Cancel button of the save panel"; else how="Escape"; fi
    echo "=== $L NEWMAC-1 try $n: Cmd+S, Choose New Filename…, then $how ($(el) s)"
    if [ $n = 3 ]; then paneltry "$PID" lwr1 cancel "$L-try$n"; else paneltry "$PID" lwr1 esc "$L-try$n"; fi
    echo "RESULT document file is still the outside version: $([ "$(digest "$F")" = "$EXT" ] && echo yes || echo no)"
    ls "$D"
    echo "--- if a window with an OK button is shown: OK"
    click "$PID" "OK"; sleep 2
  done
  echo "=== $L NEWMAC-1 try 4: Cmd+S, Choose New Filename…, name lwr1-new, Save ($(el) s)"
  raisewin "$PID" lwr1; cmdkey s; sleep 4
  click "$PID" "Choose New Filename…"; sleep 3
  if uisnap "$PID"; then grep -q '^window: Save' "$W/ui.txt" && po=yes || po=no; else po="not observed"; fi
  echo "RESULT save panel open: $po"
  typekey "lwr1-new"; sleep 1
  cmdshift g; sleep 2; typekey "$D"; sleep 1; keycode 36; sleep 2
  shot "$L-try4-1-save-panel"
  keycode 36; sleep 4
  if uisnap "$PID"; then grep -q 'could not complete' "$W/ui.txt" && al=yes || al=no; else al="not observed"; fi
  shot "$L-try4-2-after-save"
  echo "RESULT window with the text 'could not complete': $al"
  ls -la "$D"
  echo "RESULT new file lwr1-new.leanwrite: $([ -f "$D/lwr1-new.leanwrite" ] && echo present || echo absent)"
  echo "RESULT document file is still the outside version: $([ "$(digest "$F")" = "$EXT" ] && echo yes || echo no)"
  click "$PID" "OK"; sleep 1
  stoplw

  echo "=== $L NEWMAC-1 plain-text file made by another program: Cmd+S, Choose New Filename…, Escape ($(el) s)"
  local T="$D/other.txt"
  printf 'Plain text written by another program.\nSecond line.\n' > "$T"
  local TXT; TXT="$(digest "$T")"
  startlw "$APP" "$T"
  [ -z "$PID" ] && { echo "no LeanWrite process; steps skipped"; return; }
  ui "$PID"; click "$PID" "OK" | grep '^clicked'; sleep 1
  raisewin "$PID" other; typekey c; sleep 1
  paneltry "$PID" other esc "$L-txt"
  echo "RESULT plain-text file unchanged: $([ "$(digest "$T")" = "$TXT" ] && echo yes || echo no)"
  click "$PID" "OK"; sleep 1
  stoplw
}

for pair in "patched:${APP_FIX:-}" "base:${APP_BASE:-}"; do
  L=${pair%%:*}; A=${pair#*:}
  if [ -n "$A" ] && [ -d "$A" ]; then panelsteps "$L" "$A"; else echo "=== $L NEWMAC-1: no app; skipped"; fi
done

# ---------------------------------------------------------------------------
# The controller tests of `make test` (the Makefile's clang lines), with the patched test file,
# once with the base App.m and once with the patched App.m.
if [ "$(el)" -gt 2000 ]; then
  echo "=== CONTROLLER tests: skipped (time)"
elif [ -n "$CORE" ] && [ -x "$CORE" ]; then
  mkdir -p tmp/phase-work/native tmp/native-tests-output tmp/beta
  git show HEAD:SRC/NATIVE/App.m > SRC/NATIVE/App-base-check.m
  for v in base patched; do
    src=SRC/NATIVE/App.m; [ $v = base ] && src=SRC/NATIVE/App-base-check.m
    echo "=== CONTROLLER tests: patched ControllerTests.m with the $v App.m ($(el) s)"
    tmg 240 xcrun clang -fobjc-arc -O2 -Wall -Wextra -Wno-unused-parameter -Dmain=LWDesktopMain -c "$src" -o tmp/beta/App-under-test.o > "$OUT/controller-$v-build.log" 2>&1; echo "compile App exit=$?"
    tmg 240 xcrun clang -fobjc-arc -O2 -Wall -Wextra -Wno-unused-parameter -framework Cocoa -framework UniformTypeIdentifiers -framework PDFKit -lz SRC/NATIVE/ControllerTests.m tmp/beta/App-under-test.o SRC/NATIVE/Bridge.m SRC/NATIVE/Layout.m SRC/NATIVE/Features.m SRC/NATIVE/Interface.m SRC/NATIVE/Interchange.m SRC/NATIVE/Office.m SRC/NATIVE/Smoke.m -o tmp/beta/controller-tests-$v >> "$OUT/controller-$v-build.log" 2>&1; echo "link exit=$?"
    grep -E 'warning:|error:' "$OUT/controller-$v-build.log" | sed "s|$S/||g"
    tmg 240 tmp/beta/controller-tests-$v "$CORE" > "$OUT/controller-$v.txt" 2>&1; echo "controller tests ($v) exit=$?"
    echo "PASS lines: $(grep -c '^PASS' "$OUT/controller-$v.txt"); FAIL lines: $(grep -c '^FAIL' "$OUT/controller-$v.txt")"
    grep -E '^FAIL|Choose New Filename|choose-new-filename' "$OUT/controller-$v.txt"
    tail -2 "$OUT/controller-$v.txt"
  done
  rm -f SRC/NATIVE/App-base-check.m
  grep '^FAIL' "$OUT/controller-base.txt" > "$W/fail-base.txt" 2>/dev/null; grep '^FAIL' "$OUT/controller-patched.txt" > "$W/fail-patched.txt" 2>/dev/null
  echo "--- FAIL lines only with the base App.m (<) or only with the patched App.m (>)"
  diff "$W/fail-base.txt" "$W/fail-patched.txt"; echo "diff exit=$?"
else
  echo "=== CONTROLLER tests: no leanwriteCore; skipped"
fi

# ---------------------------------------------------------------------------
for pair in "patched:${APP_FIX:-}" "base:${APP_BASE:-}"; do
  L=${pair%%:*}; A=${pair#*:}
  [ -n "$A" ] && [ -d "$A" ] || continue
  if [ "$(el)" -gt 1950 ]; then echo "=== SMOKE $L: skipped (time)"; continue; fi
  echo "=== SMOKE $L: LeanWrite --smoke-test <empty folder> (limit 240 s) ($(el) s)"
  stoplw; mkdir -p "$W/smoke-$L"
  tmg 240 "$A/Contents/MacOS/LeanWrite" --smoke-test "$W/smoke-$L" > "$OUT/smoke-$L.txt" 2>&1; echo "smoke-test $L exit=$?"
  echo "PASS lines: $(grep -c '^PASS' "$OUT/smoke-$L.txt"); FAIL lines: $(grep -c '^FAIL' "$OUT/smoke-$L.txt")"
  grep '^FAIL' "$OUT/smoke-$L.txt"; tail -1 "$OUT/smoke-$L.txt"
  stoplw
done
if [ -f "$OUT/smoke-base.txt" ] && [ -f "$OUT/smoke-patched.txt" ]; then
  echo "--- smoke FAIL lines only with the base build (<) or only with the patched build (>)"
  grep '^FAIL' "$OUT/smoke-base.txt" > "$W/sfail-base.txt"; grep '^FAIL' "$OUT/smoke-patched.txt" > "$W/sfail-patched.txt"
  diff "$W/sfail-base.txt" "$W/sfail-patched.txt"; echo "diff exit=$?"
fi

echo "=== cleanup ($(el) s)"
stoplw
rm -rf "$HOME/Library/Application Support/LeanWrite" "$HOME/Library/Saved Application State/org.baif.leanwrite.savedState"
tmo 20 defaults delete org.baif.leanwrite >/dev/null 2>&1
cd "$HOME"; rm -rf "$W"; echo "removed $W"
pkill -P $WD 2>/dev/null; kill $WD 2>/dev/null
echo "=== end ($(el) s)"
