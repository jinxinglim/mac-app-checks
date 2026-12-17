#!/bin/bash
# LeanEdit 1.3.0-poc.6 on macOS (Apple silicon): checksums, code signature, install from the disk image,
# start, version, editing steps, save and reopen, unusual input, removal.
set -u
OUT="${OUT:?OUT not set}"; DL="${DL:?DL not set}"; JOBDIR="${JOBDIR:-$(cd "$(dirname "$0")" && pwd)}"
mkdir -p "$OUT"; LOG="$OUT/log.txt"; : > "$LOG"
log(){ printf '%s\n' "$*" | tee -a "$LOG"; }
T(){ local s=$1; shift; perl -e 'alarm shift; exec @ARGV' "$s" "$@"; }
run(){ log "\$ $*"; T 120 "$@" >>"$LOG" 2>&1; local rc=$?; log "  exit=$rc"; return 0; }
shot(){ screencapture -x "$OUT/$1.png" 2>>"$LOG"; log "  screenshot $1.png"; }
pause(){ sleep "${1:-1}"; }
W=$(mktemp -d /tmp/le-check.XXXXXX); APP=""; PID=""; GUI_OK=0
DMG="$DL/LeanEdit-macos-arm64.dmg"; ZIP="$DL/LeanEdit-macos-arm64.zip"
alive(){ [ -n "$PID" ] && kill -0 "$PID" 2>/dev/null; }
ui(){ alive && T 30 osascript "$JOBDIR/ui_dump.applescript" "$PID" 2>&1 | tee -a "$LOG"; }
btn(){ alive && T 30 osascript "$JOBDIR/click_button.applescript" "$PID" "$1" 2>&1 | tee -a "$LOG"; pause 1; }
front(){ alive && T 20 osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $PID) to true" >>"$LOG" 2>&1; pause 1; }
frontpid(){ T 20 osascript -e 'tell application "System Events" to get unix id of first process whose frontmost is true' 2>/dev/null; }
ours(){ alive || { log "  (skipped: app not running)"; return 1; }; [ "$(frontpid)" = "$PID" ] && return 0; front; [ "$(frontpid)" = "$PID" ] && return 0; log "  (skipped: app not frontmost)"; return 1; }
mods(){ if [ -n "${1:-}" ]; then printf ' using {%s}' "$1"; fi; }
keys(){ ours || return 0; T 20 osascript -e "tell application \"System Events\" to keystroke \"$1\"$(mods "${2:-}")" >>"$LOG" 2>&1; pause 1; }
keycode(){ ours || return 0; T 20 osascript -e "tell application \"System Events\" to key code $1$(mods "${2:-}")" >>"$LOG" 2>&1; pause 1; }
menuclick(){ alive || return 0; T 20 osascript -e "tell application \"System Events\" to tell (first process whose unix id is $PID) to click menu item \"$2\" of menu 1 of menu bar item \"$1\" of menu bar 1" >>"$LOG" 2>&1; local rc=$?
  if [ $rc -ne 0 ] && [ -n "${3:-}" ]; then T 20 osascript -e "tell application \"System Events\" to tell (first process whose unix id is $PID) to click menu item $3 of menu 1 of menu bar item \"$1\" of menu bar 1" >>"$LOG" 2>&1; rc=$?; log "  menu $1 > item $3 (by index) exit=$rc"; else log "  menu $1 > $2 exit=$rc"; fi; pause 2; }
waitwin(){ local want="$1" n=0; while [ $n -lt "${2:-60}" ]; do alive || { log "  app not running"; return 1; }; if T 30 osascript "$JOBDIR/ui_dump.applescript" "$PID" 2>/dev/null | grep -q "$want"; then log "  window matching '$want' after ${n}s"; return 0; fi; sleep 1; n=$((n+1)); done; log "  no window matching '$want' within ${2:-60}s"; return 1; }
startapp(){ open -a "$APP" "$@" 2>>"$LOG"; local n=0; PID=""; while [ $n -lt 45 ] && [ -z "$PID" ]; do PID=$(pgrep -n -f "$APP/Contents/MacOS/" || true); sleep 1; n=$((n+1)); done; log "  app pid=${PID:-none}"; }
stopapp(){ if [ -n "$PID" ]; then kill "$PID" 2>/dev/null; pause 2; kill -9 "$PID" 2>/dev/null; log "  app stopped"; fi; PID=""; }

log "=== MAC-FIRST system"
run sw_vers; run uname -m; ls -la "$DL" | tee -a "$LOG"

log "=== MAC-FIRST checksums"
for pair in "LeanEdit-macos-arm64.dmg 07000302f94de65cd8ac6296a4a3214ec76a757c762f090cd7fe08152d3b40fe" \
            "LeanEdit-macos-arm64.zip 62ebfb05212eec4397a4c9c79241e0f5fc1756a2dd382c4c22267a780aa765d2" \
            "LeanEdit-macos-arm64-unsigned.zip 44240920e8bfdafc703ee793fb98902ea5ae859bc7eaf2f4c0a00d217f38da08"; do
  set -- $pair
  if [ -f "$DL/$1" ]; then h=$(shasum -a 256 "$DL/$1" | cut -d' ' -f1); log "  $1 $h match=$([ "$h" = "$2" ] && echo yes || echo no)"; else log "  $1 not present"; fi
done
[ -f "$DL/SHA256SUMS" ] && (cd "$DL" && shasum -a 256 -c --ignore-missing SHA256SUMS 2>&1 | tee -a "$LOG")
log "  gpg available: $(command -v gpg || echo no)"

log "=== MAC-FIRST disk image, install, code signature"
run hdiutil verify "$DMG"
run codesign -dv --verbose=2 "$DMG"
run spctl -a -t open --context context:primary-signature -vv "$DMG"
run xcrun stapler validate "$DMG"
mkdir -p "$W/mnt"; run hdiutil attach -nobrowse -readonly -mountpoint "$W/mnt" "$DMG"
ls -la "$W/mnt" | tee -a "$LOG"
SRCAPP=$(find "$W/mnt" -maxdepth 1 -name "*.app" | head -1); log "  app in image: ${SRCAPP:-none}"
if [ -n "$SRCAPP" ]; then
  NAME=$(basename "$SRCAPP")
  rm -rf "/Applications/$NAME" 2>/dev/null
  if ditto "$SRCAPP" "/Applications/$NAME" 2>>"$LOG"; then APP="/Applications/$NAME"; else mkdir -p "$HOME/Applications"; ditto "$SRCAPP" "$HOME/Applications/$NAME" && APP="$HOME/Applications/$NAME"; fi
fi
run hdiutil detach "$W/mnt"
log "  installed at: ${APP:-none}"
if [ -n "$APP" ]; then
  run codesign --verify --deep --strict --verbose=2 "$APP"
  codesign -dv --verbose=4 "$APP" 2>&1 | grep -E "^(Identifier|Format|Authority|TeamIdentifier|Timestamp|Runtime|Notarization)" | tee -a "$LOG"
  run spctl -a -vv -t exec "$APP"
  run xcrun stapler validate "$APP"
  mkdir -p "$W/q"; ditto "$APP" "$W/q/$(basename "$APP")"; xattr -w com.apple.quarantine "0081;00000000;Safari;" "$W/q/$(basename "$APP")"
  run spctl -a -vv -t exec "$W/q/$(basename "$APP")"
  command -v syspolicy_check >/dev/null && run syspolicy_check distribution "$APP"
  run defaults read "$APP/Contents/Info.plist" CFBundleShortVersionString
  run defaults read "$APP/Contents/Info.plist" CFBundleIdentifier
  run defaults read "$APP/Contents/Info.plist" LSMinimumSystemVersion
fi
mkdir -p "$W/zip"; run ditto -x -k "$ZIP" "$W/zip"; ls "$W/zip" | tee -a "$LOG"
ZAPP=$(find "$W/zip" -maxdepth 2 -name "*.app" | head -1)
if [ -n "$ZAPP" ]; then run codesign --verify --deep --strict --verbose=2 "$ZAPP"; run spctl -a -vv -t exec "$ZAPP"; fi

log "=== MAC-FIRST version and self-test"
if [ -n "$APP" ]; then
  EXE=$(find "$APP/Contents/MacOS" -maxdepth 1 -type f -perm -u+x | head -1); log "  executable: $EXE"
  run "$EXE" --version
  T 300 "$EXE" --self-test > "$OUT/selftest.txt" 2>&1; log "  self-test exit=$? PASS=$(grep -c '^PASS' "$OUT/selftest.txt") last: $(tail -1 "$OUT/selftest.txt")"
fi

printf 'Hello, world!\r\nsecond line\r\n' > "$W/hello.txt"
printf '\xef\xbb\xbfHello, world!\r\ncaf\xc3\xa9 \xe2\x82\xac\r\n' > "$W/bom.txt"
printf 'abc\xff\xfe\r\n' > "$W/invalid.txt"
dd if=/dev/zero bs=1048576 count=17 2>/dev/null | tr '\0' 'a' > "$W/big.txt"

log "=== MAC-FIRST start with a file"
if [ -n "$APP" ]; then SECONDS=0; startapp "$W/hello.txt"; waitwin "hello.txt" 90 && GUI_OK=1; log "  start took ${SECONDS}s"; pause 2; front; shot mac_01_start; ui; fi
if [ "$GUI_OK" = 1 ]; then
log "=== MAC-FIRST Help > About LeanEdit"
front; menuclick "Help" "About LeanEdit" 2; shot mac_02_about; ui; btn "OK"

log "=== MAC-FIRST Help > Keyboard Shortcuts"
front; menuclick "Help" "Keyboard Shortcuts" 1; pause 2; shot mac_03_shortcuts; ui; keys "w" "command down"; pause 1; ui

log "=== MAC-FIRST typing, change by another program, Save"
front; keys "abc"; pause 1
printf 'external line\r\n' >> "$W/hello.txt"; pause 4
shot mac_04_after_external_change; ui; btn "No"
front; keys "s" "command down"; pause 2; shot mac_05_after_save; ui; btn "No"; pause 2; ui; btn "No"
log "  file bytes:"; xxd "$W/hello.txt" | tee -a "$LOG"

log "=== MAC-FIRST Shell > Execute Command in Local mode"
front; menuclick "Shell" "Execute Command…" 1; shot mac_06_shell_prompt; ui
keys "echo hello"; keycode 36; pause 2; shot mac_07_shell_result; ui; btn "OK"

log "=== MAC-FIRST Print in Local mode"
front; keys "p" "command down"; pause 2; shot mac_08_print; ui; btn "OK"

log "=== MAC-FIRST Local mode clipboard"
printf 'before' | pbcopy; front; keys "a" "command down"; keys "c" "command down"; pause 1
log "  clipboard after Copy in Local mode: '$(pbpaste)'"

log "=== MAC-FIRST Preferences > Wrap Lines"
front; menuclick "Preferences" "Wrap Lines" 4; pause 1; shot mac_09_wrap
ls -la "$HOME/Library/Preferences" 2>/dev/null | grep -i leanedit | tee -a "$LOG"
for f in "$HOME"/Library/Preferences/*LeanEdit*.preferences "$HOME"/Library/Preferences/*leanedit*.preferences; do [ -f "$f" ] && log "  $f: $(tr '\n' '|' < "$f")"; done

log "=== MAC-FIRST Quit with unsaved changes"
front; keys "q" "command down"; pause 2; shot mac_10_quit_prompt; ui; btn "Cancel"; pause 1; ui
fi
stopapp

if [ "$GUI_OK" = 1 ]; then
log "=== MAC-FIRST save and reopen (BOM, CRLF, non-ASCII) with Replace All"
startapp "$W/bom.txt"; waitwin "bom.txt" 90; pause 2; front
keys "f" "command down"; pause 2; ui
keys "world"; keycode 48; keys "there"; keycode 48; keycode 48; keycode 48; keycode 49; pause 1; shot mac_11_replace; ui
keycode 53; pause 1; front; keycode 125 "command down"; keys "zz"; keys "s" "command down"; pause 2; ui
log "  file bytes:"; xxd "$W/bom.txt" | tee -a "$LOG"
log "  marker zz saved: $(grep -c zz "$W/bom.txt"); 'there' present: $(grep -c there "$W/bom.txt")"
stopapp
startapp "$W/bom.txt"; waitwin "bom.txt" 90; pause 2; front; shot mac_12_reopen; ui; stopapp

log "=== MAC-FIRST unusual input: invalid UTF-8 and a 17 MiB file"
startapp "$W/invalid.txt"; pause 8; front; shot mac_13_invalid; ui; btn "OK"; pause 1
log "  invalid file bytes: $(xxd -p "$W/invalid.txt")"
stopapp
startapp "$W/big.txt"; pause 10; front; shot mac_14_big; ui; btn "OK"; pause 1
log "  big file size: $(stat -f %z "$W/big.txt")"
stopapp

log "=== MAC-FIRST two windows, Quit from the second"
printf 'first file\n' > "$W/hello1.txt"; printf 'second file\n' > "$W/second.txt"
startapp "$W/hello1.txt"; waitwin "hello1.txt" 90; pause 2; front; keys "edit"
open -a "$APP" "$W/second.txt"; waitwin "second.txt" 30; pause 2; front; shot mac_15_two_windows; ui
keys "q" "command down"; pause 3; shot mac_16_quit_two_windows; ui; btn "Cancel"; pause 1
stopapp
fi

log "=== MAC-FIRST removal"
pkill -f "LeanEdit.app/Contents/MacOS/" 2>/dev/null; pause 1
[ -n "$APP" ] && rm -rf "$APP"; log "  app removed: $([ -n "$APP" ] && [ -e "$APP" ] && echo no || echo yes)"
ls -la "$HOME/Library/Preferences" 2>/dev/null | grep -i leanedit | tee -a "$LOG"
pgrep -fl "LeanEdit.app" | tee -a "$LOG" || log "  no LeanEdit process left"
rm -rf "$W"
log "=== done"
exit 0
