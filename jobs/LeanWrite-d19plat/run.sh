#!/bin/bash
# LeanWrite 0.7.1 (macOS arm64): MAC-8 (twice), the changed-on-disk question with Choose New Filename… and
# Overwrite, Help > User Guide, a short use of the main features, a damaged file, then the .dmg with a
# browser's quarantine mark and its first start (last). Every step has a time limit, and a watchdog ends
# the script after 17 minutes.
# Needs: $DL (published files), $OUT (results), $JOBDIR (this folder). Runs about 8 minutes.
set -u
: "${DL:?DL not set}"; : "${OUT:?OUT not set}"
JOBDIR="${JOBDIR:-$(cd "$(dirname "$0")" && pwd)}"
mkdir -p "$OUT"
W="$(mktemp -d "$HOME/lwcheck.XXXXXX")"
REC="$HOME/Library/Application Support/LeanWrite/Recovery"

tmo()    { local s=$1; shift; perl -e 'alarm shift; exec @ARGV or die "exec: $!\n"' "$s" "$@"; }   # exit 142 = stopped at the time limit
shot()   { tmo 20 screencapture -x "$OUT/$1.png"; echo "screenshot $1.png exit=$?"; }
ui()     { tmo 30 osascript "$JOBDIR/uilist.applescript" "$1" 2>&1; echo "ui list exit=$?"; }
click()  { tmo 20 osascript "$JOBDIR/clickbutton.applescript" "$1" "$2" 2>&1; echo "click exit=$?"; }
menu()   { tmo 20 osascript "$JOBDIR/menuclick.applescript" "$1" "$2" "$3" 2>&1; echo "menu exit=$?"; }
front()  { echo "frontmost app: $(tmo 20 osascript -e 'tell application "System Events" to get name of first process whose frontmost is true' 2>&1)"; }
raisewin(){ tmo 20 osascript "$JOBDIR/raise.applescript" "$1" "$2" 2>&1; echo "raise exit=$?"; sleep 1; }
typekey(){ tmo 20 osascript -e "tell application \"System Events\" to keystroke \"$1\"" 2>&1; echo "keystroke $1 exit=$?"; }
cmdkey() { tmo 20 osascript -e "tell application \"System Events\" to keystroke \"$1\" using command down" 2>&1; echo "keystroke cmd-$1 exit=$?"; }
cmdshift(){ tmo 20 osascript -e "tell application \"System Events\" to keystroke \"$1\" using {command down, shift down}" 2>&1; echo "keystroke cmd-shift-$1 exit=$?"; }
keycode(){ tmo 20 osascript -e "tell application \"System Events\" to key code $1" 2>&1; echo "key code $1 exit=$?"; }   # 36 Return, 48 Tab, 53 Escape
marker() { local n; n=$(grep -c "$1" "$2" 2>/dev/null); echo "${n:-0}"; }
sha()    { tmo 60 shasum -a 256 "$@" 2>&1; }
lwpid()  { pgrep -x LeanWrite | head -1; }
lwps()   { ps -axo pid,comm | grep -E 'LeanWrite|leanwriteCore' | grep -v grep; }
stoplw() { pkill -x LeanWrite 2>/dev/null; sleep 2; pkill -9 -x LeanWrite 2>/dev/null; pkill -9 -x leanwriteCore 2>/dev/null; sleep 1; rm -rf "$REC"; }
# Starts the app from the .zip copy, in the background so that a prompt cannot block the script.
startlw(){ stoplw; if [ $# -gt 0 ]; then (tmo 30 open -n -a "$APP" "$1" &); else (tmo 30 open -n -a "$APP" &); fi; sleep 10; PID="$(lwpid)"; echo "pid=$PID"; }

MAIN=$$
(
  sleep 1020
  echo "=== watchdog: 17 minutes reached; the script is stopped here"
  kids=$(pgrep -P $MAIN | grep -v "^${BASHPID}\$")
  kill $MAIN 2>/dev/null; kill $kids 2>/dev/null
  pkill -x LeanWrite; pkill -x leanwriteCore
  tmo 20 screencapture -x "$OUT/watchdog.png" 2>/dev/null
  tmo 60 hdiutil detach -force "$W/mnt" >/dev/null 2>&1; rm -rf "$W"
) &
WD=$!

echo "=== setup system"
sw_vers; uname -m; date -u
echo "=== FIRST published files and checksums"
ls -la "$DL"
( cd "$DL" && sha * )
echo "--- compare with SHA256SUMS"
while read -r sum name; do
  if [ -f "$DL/$name" ]; then
    got=$(sha "$DL/$name" | awk '{print $1}')
    if [ "$got" = "$sum" ]; then echo "$name: OK"; else echo "$name: MISMATCH (listed $sum, got $got)"; fi
  else echo "$name: not in the download folder"; fi
done < "$DL/SHA256SUMS"

echo "=== setup unpack the .zip (no quarantine mark)"
tmo 120 ditto -x -k "$DL/LeanWrite-macos-arm64.zip" "$W/app"; echo "ditto exit=$?"
APP="$W/app/LeanWrite.app"
BIN="$APP/Contents/MacOS/LeanWrite"
for k in CFBundleIdentifier CFBundleShortVersionString CFBundleVersion LSMinimumSystemVersion; do
  echo "$k: $(/usr/libexec/PlistBuddy -c "Print :$k" "$APP/Contents/Info.plist" 2>&1)"
done
tmo 120 codesign --verify --deep --strict "$APP" 2>&1; echo "codesign exit=$?"
tmo 60 spctl -a -t exec -vv "$APP" 2>&1; echo "spctl exit=$?"
mkdir -p "$W/docs"
stoplw

# ---------------------------------------------------------------------------
for run in 1 2; do
  echo "=== MAC-8 smoke test, run $run: LeanWrite --smoke-test <empty folder> (limit 240 s)"
  mkdir -p "$W/smoke$run"
  tmo 240 "$BIN" --smoke-test "$W/smoke$run" > "$OUT/mac8-smoke-$run.txt" 2> "$OUT/mac8-smoke-$run-stderr.txt"
  echo "smoke-test run $run exit=$?"
  cat "$OUT/mac8-smoke-$run.txt"
  echo "--- run $run: lines starting PASS: $(grep -c '^PASS' "$OUT/mac8-smoke-$run.txt"); occurrences of 'FAIL:' anywhere: $(grep -o 'FAIL:' "$OUT/mac8-smoke-$run.txt" | wc -l | tr -d ' ')"
  grep -o 'FAIL:.*' "$OUT/mac8-smoke-$run.txt"
  echo "--- run $run stderr (first 20 lines)"; head -20 "$OUT/mac8-smoke-$run-stderr.txt"
  ls -la "$W/smoke$run"
  stoplw
done

# ---------------------------------------------------------------------------
echo "=== MAC-1 prepare a .leanwrite document (copy of the bundled LetterTemplate.leanwrite)"
F="$W/docs/lwr1.leanwrite"
cp "$APP/Contents/Resources/LetterTemplate.leanwrite" "$F"; echo "cp exit=$?"
sha "$F"
echo "=== MAC-1 open the document in LeanWrite"
startlw "$F"
if [ -z "$PID" ]; then echo "no LeanWrite process; MAC-1 steps skipped"; fi
if [ -n "$PID" ]; then
  ui "$PID"; shot mac1-1-opened
  echo "=== MAC-1 step 1: type a letter, Cmd+S (LeanWrite saves the file)"
  raisewin "$PID" lwr1; typekey a; sleep 1; cmdkey s; sleep 4
  ui "$PID"; shot mac1-2-first-save
  if click "$PID" "Overwrite" | grep -q '^clicked'; then echo "(a prompt was answered with Overwrite)"; sleep 3; ui "$PID"; fi
  sha "$F"; ls -la "$W/docs"

  echo "=== MAC-1 step 2: change the file with another program"
  sleep 2
  perl -0pi -e 's/Dear/EXTERNAL EDIT Dear/' "$F"; echo "perl exit=$?"
  if [ "$(marker 'EXTERNAL EDIT' "$F")" = "0" ]; then printf ' ' >> "$F"; echo "(text not found; one space appended instead)"; fi
  echo "lines with EXTERNAL EDIT in the document: $(marker 'EXTERNAL EDIT' "$F")"
  EXT="$(sha "$F" | awk '{print $1}')"; echo "outside version: $EXT"

  echo "=== MAC-1 step 3: type a letter in LeanWrite, Cmd+S"
  raisewin "$PID" lwr1; typekey b; sleep 1; cmdkey s; sleep 4
  echo "--- windows, sheets and buttons after Cmd+S"
  ui "$PID"; front; shot mac1-3-after-second-save
  echo "lines with EXTERNAL EDIT in the document while the prompt is up: $(marker 'EXTERNAL EDIT' "$F")"

  echo "=== MAC-1 step 4: Cancel"
  click "$PID" "Cancel"; sleep 3
  ui "$PID"; shot mac1-4-after-cancel
  echo "document is still the outside version: $([ "$(sha "$F" | awk '{print $1}')" = "$EXT" ] && echo yes || echo no)"

  for n in 1 2; do
    echo "=== NEWMAC-1 try $n: Cmd+S, Choose New Filename…, then Escape in the save panel"
    raisewin "$PID" lwr1; cmdkey s; sleep 4; ui "$PID"
    click "$PID" "Choose New Filename…"; sleep 3
    ui "$PID"; shot "newmac1-$n-save-panel"
    keycode 53; sleep 3
    echo "--- windows, sheets and buttons after Escape in the save panel (try $n)"
    ui "$PID"; shot "newmac1-$n-after-escape"
    echo "document is still the outside version: $([ "$(sha "$F" | awk '{print $1}')" = "$EXT" ] && echo yes || echo no)"
    echo "--- if a window with an OK button is shown: OK"
    click "$PID" "OK"; sleep 2
    ui "$PID"
  done

  echo "=== MAC-1 step 6: Cmd+S, Overwrite"
  raisewin "$PID" lwr1; cmdkey s; sleep 4; ui "$PID"
  click "$PID" "Overwrite"; sleep 4
  ui "$PID"; shot mac1-6-after-overwrite
  echo "=== MAC-1 result: the document and its backup"
  echo "lines with EXTERNAL EDIT in the document: $(marker 'EXTERNAL EDIT' "$F")"
  ls -la "$W/docs"
  for b in "$W/docs"/lwr1*; do
    [ -f "$b" ] && [ "$b" != "$F" ] && echo "$(basename "$b"): lines with EXTERNAL EDIT: $(marker 'EXTERNAL EDIT' "$b")"
  done
  sha "$W/docs"/lwr1*
fi
stoplw

# ---------------------------------------------------------------------------
echo "=== MAC-2 the bundled guide file"
G="$APP/Contents/Resources/LeanWrite User Guide.pdf"
ls -la "$APP/Contents/Resources/" | grep -i -E 'pdf|guide'
sha "$G"
tmo 60 osascript -l JavaScript "$JOBDIR/pdfinfo.js" "$G" "Version 0.7.1" "Windows and Linux" "planned" "Qt" "notarized" "ad-hoc" "Choose New Filename" 2>&1; echo "pdfinfo exit=$?"
echo "=== MAC-2 Help > LeanWrite User Guide"
startlw
if [ -n "$PID" ]; then
  menu "$PID" Help "LeanWrite User Guide"
  sleep 8
  front; shot mac2-1-guide
  echo "--- windows of Preview (if running)"
  tmo 20 osascript -e 'tell application "System Events" to if exists process "Preview" then get name of every window of process "Preview"' 2>&1
fi
tmo 20 osascript -e 'tell application "Preview" to quit' 2>&1
pkill -x Preview 2>/dev/null
stoplw

# ---------------------------------------------------------------------------
echo "=== FIRST version: LeanWrite > About LeanWrite (new document)"
startlw
if [ -n "$PID" ]; then
  menu "$PID" LeanWrite "About LeanWrite"; sleep 3; ui "$PID"; shot first-1-about
  echo "=== FIRST typing, bold, undo"
  raisewin "$PID" Untitled
  typekey "Hello from the first test. "; cmdkey b; typekey "Bold words"; cmdkey b; typekey " and a wrold here. UNDOME"; sleep 1
  shot first-2-typed
  cmdkey z; sleep 1.5; shot first-3-after-undo
  ui "$PID"
  echo "=== FIRST Find and Replace: Hello -> Howdy, Replace All"
  cmdkey f; sleep 2
  typekey "Hello"; keycode 48; typekey "Howdy"; sleep 1
  click "$PID" "Replace All"; sleep 2
  ui "$PID"; shot first-4-replace-all
  keycode 53; sleep 1
  echo "=== FIRST Table > Insert Table… (defaults, Return)"
  raisewin "$PID" Untitled
  menu "$PID" Table "Insert Table…"; sleep 2; ui "$PID"; shot first-5-table-dialog
  keycode 36; sleep 2; shot first-6-table
  echo "=== FIRST Save As a new document: name, Go to folder, Return"
  raisewin "$PID" Untitled; cmdshift s; sleep 3
  ui "$PID"; shot first-7-save-panel
  typekey "lwfirst"; sleep 1
  cmdshift g; sleep 2; typekey "$W/docs"; sleep 1; keycode 36; sleep 2
  shot first-8-save-panel-folder
  keycode 36; sleep 4
  ui "$PID"; shot first-9-saved
  ls -la "$W/docs"
  N="$W/docs/lwfirst.leanwrite"
  echo "saved file has Howdy: $(marker Howdy "$N"), Hello: $(marker Hello "$N"), 'Bold words': $(marker 'Bold words' "$N"), Cell: $(marker Cell "$N")"
fi
stoplw
if [ -f "$W/docs/lwfirst.leanwrite" ]; then
  echo "=== FIRST reopen the saved file"
  startlw "$W/docs/lwfirst.leanwrite"
  [ -n "$PID" ] && { ui "$PID"; shot first-10-reopened; }
  stoplw
fi
echo "=== FIRST bad input: open a damaged .leanwrite file"
printf '{"format":"leanwrite","version":1,"document":{"text":"broken' > "$W/docs/bad.leanwrite"
startlw "$W/docs/bad.leanwrite"
if [ -n "$PID" ]; then ui "$PID"; shot first-11-bad-file; click "$PID" "OK"; sleep 2; echo "running after OK: $(lwpid)"; ui "$PID"
else echo "no LeanWrite process 10 s after opening the damaged file"; shot first-11-bad-file; fi
stoplw

# ---------------------------------------------------------------------------
echo "=== FIRST the .dmg with a quarantine mark (as a browser saves it), then the first start"
cp "$DL/LeanWrite-macos-arm64.dmg" "$W/"; xattr -w com.apple.quarantine "0081;00000000;Safari;" "$W/LeanWrite-macos-arm64.dmg"; echo "quarantine mark exit=$?"
mkdir -p "$W/mnt" "$W/Applications"
tmo 120 hdiutil attach -nobrowse -readonly -mountpoint "$W/mnt" "$W/LeanWrite-macos-arm64.dmg" 2>&1 | tail -2; echo "hdiutil attach exit=$?"
ls -la "$W/mnt" 2>&1
tmo 120 ditto "$W/mnt/LeanWrite.app" "$W/Applications/LeanWrite.app"; echo "copy exit=$?"
tmo 60 diff -rq "$APP" "$W/Applications/LeanWrite.app" 2>&1 | head -5; echo "same app as the .zip: diff exit=${PIPESTATUS[0]}"
tmo 60 hdiutil detach "$W/mnt" 2>&1 | tail -1; echo "hdiutil detach exit=$?"
QAPP="$W/Applications/LeanWrite.app"
echo "quarantine on the copied app: $(xattr -p com.apple.quarantine "$QAPP" 2>&1)"
tmo 60 spctl -a -t exec -vv "$QAPP" 2>&1; echo "spctl exit=$?"
tmo 60 xcrun stapler validate "$QAPP" 2>&1 | tail -1; echo "stapler exit=$?"
stoplw
echo "--- open -a in the background; the script does not wait for it"
(tmo 40 open -n -a "$QAPP" > "$W/open.txt" 2>&1; echo "open exit=$?" >> "$W/open.txt") &
sleep 10
front; shot q1-first-open
echo "--- prompt windows of the system"
tmo 20 osascript "$JOBDIR/procwins.applescript" CoreServicesUIAgent 2>&1
echo "--- LeanWrite processes"; lwps
r=$(tmo 20 osascript "$JOBDIR/clickproc.applescript" CoreServicesUIAgent "Open" 2>&1); echo "$r"
sleep 8
shot q2-after-open
echo "--- LeanWrite processes"; lwps
PID="$(lwpid)"; echo "pid=$PID"
[ -n "$PID" ] && { ui "$PID"; menu "$PID" LeanWrite "About LeanWrite"; sleep 2; ui "$PID"; shot q3-about; }
echo "--- if a prompt is still shown: Cancel"
tmo 20 osascript "$JOBDIR/clickproc.applescript" CoreServicesUIAgent "Cancel" 2>&1
sleep 2; cat "$W/open.txt" 2>/dev/null
stoplw

# ---------------------------------------------------------------------------
echo "=== FIRST uninstall (remove the app; list what it left in the user folder)"
rm -rf "$QAPP" "$APP"; echo "apps removed: $([ -e "$QAPP" ] || [ -e "$APP" ] && echo no || echo yes)"
for d in "$HOME/Library/Application Support/LeanWrite" "$HOME/Library/Preferences/org.baif.leanwrite.plist" "$HOME/Library/Saved Application State/org.baif.leanwrite.savedState" "$HOME/Library/Containers/org.baif.leanwrite"; do
  [ -e "$d" ] && { echo "left by the app: $d"; ls -la "$d" 2>&1 | head -5; }
done
echo "=== cleanup"
rm -rf "$HOME/Library/Application Support/LeanWrite" "$HOME/Library/Saved Application State/org.baif.leanwrite.savedState"
tmo 20 defaults delete org.baif.leanwrite >/dev/null 2>&1
tmo 60 hdiutil detach -force "$W/mnt" >/dev/null 2>&1
rm -rf "$W"; echo "removed $W"
pkill -P $WD 2>/dev/null; kill $WD 2>/dev/null
echo "=== end"
