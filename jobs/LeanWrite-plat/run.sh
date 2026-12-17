#!/bin/bash
# LeanWrite 0.4.1-poc.5 (macOS arm64): checks MAC-8, MAC-1 and MAC-2 on the published .zip.
# Needs: $DL (published files), $OUT (results), $JOBDIR (this folder). Runs about 3 minutes.
set -u
: "${DL:?DL not set}"; : "${OUT:?OUT not set}"
JOBDIR="${JOBDIR:-$(cd "$(dirname "$0")" && pwd)}"
mkdir -p "$OUT"
W="$(mktemp -d "$HOME/lwcheck.XXXXXX")"

tmo()    { local s=$1; shift; perl -e 'alarm shift; exec @ARGV or die "exec: $!\n"' "$s" "$@"; }   # exit 142 = stopped after the time limit
shot()   { screencapture -x "$OUT/$1.png"; echo "screenshot $1.png exit=$?"; }
ui()     { tmo 60 osascript "$JOBDIR/uilist.applescript" "$1" 2>&1; echo "ui list exit=$?"; }
click()  { tmo 60 osascript "$JOBDIR/clickbutton.applescript" "$1" "$2" 2>&1; echo "click exit=$?"; }
front()  { echo "frontmost app: $(tmo 30 osascript -e 'tell application "System Events" to get name of first process whose frontmost is true' 2>&1)"; }
act()    { tmo 30 osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $1) to true" 2>&1; echo "activate exit=$?"; sleep 1; }
raisewin(){ tmo 30 osascript "$JOBDIR/raise.applescript" "$1" "$2" 2>&1; echo "raise exit=$?"; sleep 1; }
typekey(){ tmo 30 osascript -e "tell application \"System Events\" to keystroke \"$1\"" 2>&1; echo "keystroke $1 exit=$?"; }
cmdkey() { tmo 30 osascript -e "tell application \"System Events\" to keystroke \"$1\" using command down" 2>&1; echo "keystroke cmd-$1 exit=$?"; }
marker() { local n; n=$(grep -c 'EXTERNAL EDIT' "$1" 2>/dev/null); echo "${n:-0}"; }

echo "=== setup system"
sw_vers; uname -m; date -u
echo "=== setup published files"
ls -la "$DL"
shasum -a 256 "$DL"/* 2>&1
echo "=== setup unpack the .zip"
ditto -x -k "$DL/LeanWrite-macos-arm64.zip" "$W/app"; echo "ditto exit=$?"
APP="$W/app/LeanWrite.app"
BIN="$APP/Contents/MacOS/LeanWrite"
for k in CFBundleIdentifier CFBundleShortVersionString CFBundleVersion; do
  echo "$k: $(/usr/libexec/PlistBuddy -c "Print :$k" "$APP/Contents/Info.plist" 2>&1)"
done
codesign --verify --deep --strict "$APP" 2>&1; echo "codesign exit=$?"
spctl -a -t exec -vv "$APP" 2>&1; echo "spctl exit=$?"
pkill -f "$BIN" 2>/dev/null

# ---------------------------------------------------------------------------
echo "=== MAC-8 smoke test: LeanWrite --smoke-test <empty folder> (limit 300 s)"
mkdir -p "$W/smoke1"
tmo 300 "$BIN" --smoke-test "$W/smoke1" > "$OUT/mac8-smoke-1.txt" 2>&1
echo "smoke-test exit=$?"
cat "$OUT/mac8-smoke-1.txt"
echo "--- files left in the folder"
ls -la "$W/smoke1"
pkill -f "$BIN" 2>/dev/null; sleep 2

# ---------------------------------------------------------------------------
echo "=== MAC-1 prepare a .leanwrite document (copy of the bundled LetterTemplate.leanwrite)"
mkdir -p "$W/docs"
F="$W/docs/lwr1.leanwrite"
cp "$APP/Contents/Resources/LetterTemplate.leanwrite" "$F"; echo "cp exit=$?"
shasum -a 256 "$F"; ls -la "$W/docs"

echo "=== MAC-1 open the document in LeanWrite"
open -n -a "$APP" "$F"; echo "open exit=$?"
sleep 10
PID="$(pgrep -f "$BIN" | head -1)"; echo "pid=$PID"
if [ -z "$PID" ]; then echo "no LeanWrite process; MAC-1 steps skipped"; fi
if [ -n "$PID" ]; then
  ui "$PID"; front; shot mac1-1-opened

  echo "=== MAC-1 step 1: type a letter, Cmd+S (LeanWrite saves the file)"
  raisewin "$PID" lwr1; typekey a; sleep 1; cmdkey s; sleep 4
  ui "$PID"; shot mac1-2-first-save
  if click "$PID" "Overwrite" | grep -q '^clicked'; then echo "(a prompt was answered with Overwrite)"; sleep 3; ui "$PID"; fi
  shasum -a 256 "$F"; ls -la "$W/docs"

  echo "=== MAC-1 step 2: change the file with another program"
  sleep 2
  perl -0pi -e 's/Dear/EXTERNAL EDIT Dear/' "$F"; echo "perl exit=$?"
  if [ "$(marker "$F")" = "0" ]; then printf ' ' >> "$F"; echo "(text not found; one space appended instead)"; fi
  echo "lines with EXTERNAL EDIT in the document: $(marker "$F")"
  shasum -a 256 "$F"; ls -la "$W/docs"

  echo "=== MAC-1 step 3: type a letter in LeanWrite, Cmd+S"
  raisewin "$PID" lwr1; typekey b; sleep 1; cmdkey s; sleep 5
  echo "--- windows, sheets and buttons after Cmd+S"
  ui "$PID"; front; shot mac1-3-after-second-save

  echo "=== MAC-1 result: the document and its backup"
  echo "lines with EXTERNAL EDIT in the document: $(marker "$F")"
  ls -la "$W/docs"
  for b in "$W/docs"/*; do
    [ -f "$b" ] && [ "$b" != "$F" ] && echo "$(basename "$b"): lines with EXTERNAL EDIT: $(marker "$b")"
  done
  shasum -a 256 "$W/docs"/* 2>&1

  echo "--- close any open prompt (Cancel, then OK)"
  click "$PID" "Cancel"; sleep 2; click "$PID" "OK"; sleep 2
  ui "$PID"; shot mac1-4-after-close-prompt
  echo "lines with EXTERNAL EDIT in the document now: $(marker "$F")"
fi

# ---------------------------------------------------------------------------
echo "=== MAC-2 the bundled guide file"
G="$APP/Contents/Resources/LeanWrite.pdf"
ls -la "$G"; shasum -a 256 "$G"
tmo 60 osascript -l JavaScript "$JOBDIR/pdfinfo.js" "$G" 2>&1; echo "pdfinfo exit=$?"

echo "=== MAC-2 Help > LeanWrite User Guide"
if [ -z "${PID:-}" ] || ! kill -0 "$PID" 2>/dev/null; then
  open -n -a "$APP"; echo "open exit=$?"; sleep 10; PID="$(pgrep -f "$BIN" | head -1)"; echo "pid=$PID"
fi
if [ -n "$PID" ]; then
  act "$PID"
  tmo 60 osascript -e "tell application \"System Events\" to tell (first process whose unix id is $PID) to click menu item \"LeanWrite User Guide\" of menu 1 of menu bar item \"Help\" of menu bar 1" 2>&1
  echo "menu click exit=$?"
  sleep 8
  front; shot mac2-1-guide
  echo "--- windows of Preview (if running)"
  tmo 30 osascript -e 'tell application "System Events" to if exists process "Preview" then get name of every window of process "Preview"' 2>&1
  echo "--- processes with LeanWrite.pdf open"
  lsof 2>/dev/null | grep -F "$G" | awk '{print $1, $2}' | sort -u
fi

# ---------------------------------------------------------------------------
echo "=== cleanup"
tmo 30 osascript -e 'tell application "Preview" to quit' 2>&1
pkill -f "$BIN" 2>/dev/null; sleep 2; pkill -9 -f "$BIN" 2>/dev/null
rm -rf "$W"; echo "removed $W"
echo "=== end"
