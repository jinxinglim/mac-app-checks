#!/bin/bash
# LeanEdit 1.4.3 on macOS (Apple silicon): checksums, code signature, install from the disk image,
# start, version, menus, editing steps, typing after each kind of message, the bar shown when the file
# changes on disk, save and reopen, unusual input, removal.
set -u
OUT="${OUT:?OUT not set}"; DL="${DL:?DL not set}"; JOBDIR="${JOBDIR:-$(cd "$(dirname "$0")" && pwd)}"
mkdir -p "$OUT"; LOG="$OUT/log.txt"; : > "$LOG"
log(){ printf '%s\n' "$*" | tee -a "$LOG"; }
T(){ local s=$1; shift; perl -e 'alarm shift; exec @ARGV' "$s" "$@"; }
run(){ log "\$ $*"; T 120 "$@" >>"$LOG" 2>&1; local rc=$?; log "  exit=$rc"; return 0; }
shot(){ screencapture -x "$OUT/$1.png" 2>>"$LOG"; log "  screenshot $1.png"; }
pause(){ sleep "${1:-1}"; }
W=$(mktemp -d /tmp/le-check.XXXXXX); APP=""; PID=""; GUI_OK=0
DMG="$DL/LeanEdit-macos-arm64.dmg"; ZIP="$DL/LeanEdit-macos-arm64.zip"; UZIP="$DL/LeanEdit-macos-arm64-unsigned.zip"
alive(){ [ -n "$PID" ] && kill -0 "$PID" 2>/dev/null; }
ui(){ alive && T 30 osascript "$JOBDIR/ui_dump.applescript" "$PID" 2>&1 | tee -a "$LOG"; }
menus(){ alive && T 60 osascript "$JOBDIR/menus.applescript" "$PID" 2>&1 | tee -a "$LOG"; }
item(){ alive && T 30 osascript "$JOBDIR/click_item.applescript" "$PID" "$1" 2>&1 | tee -a "$LOG"; pause 2; }
resize(){ alive && T 30 osascript "$JOBDIR/resize.applescript" "$PID" "$1" "$2" "$3" 2>&1 | tee -a "$LOG"; pause 2; }
btn(){ alive && T 30 osascript "$JOBDIR/click_button.applescript" "$PID" "$1" 2>&1 | tee -a "$LOG"; pause 1; }
front(){ alive && T 20 osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $PID) to true" >>"$LOG" 2>&1; pause 1; }
frontpid(){ T 20 osascript -e 'tell application "System Events" to get unix id of first process whose frontmost is true' 2>/dev/null; }
ours(){ alive || { log "  (skipped: app not running)"; return 1; }; [ "$(frontpid)" = "$PID" ] && return 0; front; [ "$(frontpid)" = "$PID" ] && return 0; log "  (skipped: app not frontmost)"; return 1; }
mods(){ if [ -n "${1:-}" ]; then printf ' using {%s}' "$1"; fi; }
keys(){ ours || return 0; T 20 osascript -e "tell application \"System Events\" to keystroke \"$1\"$(mods "${2:-}")" >>"$LOG" 2>&1; pause 1; }
keycode(){ ours || return 0; T 20 osascript -e "tell application \"System Events\" to key code $1$(mods "${2:-}")" >>"$LOG" 2>&1; pause 1; }
menuclick(){ alive || return 0; T 20 osascript -e "tell application \"System Events\" to tell (first process whose unix id is $PID) to click menu item \"$2\" of menu 1 of menu bar item \"$1\" of menu bar 1" >>"$LOG" 2>&1; local rc=$?; log "  menu $1 > $2 exit=$rc"; pause 2; }
waitwin(){ local want="$1" n=0; while [ $n -lt "${2:-60}" ]; do alive || { log "  app not running"; return 1; }; if T 30 osascript "$JOBDIR/ui_dump.applescript" "$PID" 2>/dev/null | grep -q "$want"; then log "  window matching '$want' after ${n}s"; return 0; fi; sleep 1; n=$((n+1)); done; log "  no window matching '$want' within ${2:-60}s"; return 1; }
startapp(){ open -a "$APP" "$@" 2>>"$LOG"; local n=0; PID=""; while [ $n -lt 45 ] && [ -z "$PID" ]; do PID=$(pgrep -n -f "$APP/Contents/MacOS/" || true); sleep 1; n=$((n+1)); done; log "  app pid=${PID:-none}"; }
stopapp(){ if [ -n "$PID" ]; then kill "$PID" 2>/dev/null; pause 2; kill -9 "$PID" 2>/dev/null; log "  app stopped"; fi; PID=""; }

log "=== MAC-FIRST system"
run sw_vers; run uname -m; ls -la "$DL" | tee -a "$LOG"
system_profiler SPDisplaysDataType 2>/dev/null | grep -i resolution | tee -a "$LOG"

log "=== MAC-FIRST checksums"
for pair in "LeanEdit-macos-arm64.dmg 6f2bc695a595e06f09ef3b8560b7d5e33da613e3063edbcb12e2ff80cd137c10" \
            "LeanEdit-macos-arm64.zip 865af404a8e85a10df3b6a5ce45848390c98c5b57e7d3bb66c77b99c70afa447" \
            "LeanEdit-macos-arm64-unsigned.zip acbdd972fd63dce0f50373fab90351fe86d35e5eebf34b722df7cddea977e22c"; do
  set -- $pair
  if [ -f "$DL/$1" ]; then h=$(shasum -a 256 "$DL/$1" | cut -d' ' -f1); log "  $1 $h match=$([ "$h" = "$2" ] && echo yes || echo no)"; else log "  $1 not present"; fi
done
[ -f "$DL/SHA256SUMS" ] && (cd "$DL" && shasum -a 256 -c --ignore-missing SHA256SUMS 2>&1 | tee -a "$LOG")
log "  gpg available: $(command -v gpg || echo no)"
if command -v gpg >/dev/null && [ -f "$DL/SHA256SUMS.asc" ]; then G=$(mktemp -d /tmp/le-gpg.XXXXXX); chmod 700 "$G"; GNUPGHOME="$G" T 30 gpg --verify "$DL/SHA256SUMS.asc" "$DL/SHA256SUMS" 2>&1 | tee -a "$LOG"; rm -rf "$G"; fi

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
  run defaults read "$APP/Contents/Info.plist" CFBundleVersion
  run defaults read "$APP/Contents/Info.plist" CFBundleIdentifier
  run defaults read "$APP/Contents/Info.plist" LSMinimumSystemVersion
  find "$APP" -maxdepth 3 -iname 'README*' -o -maxdepth 3 -iname '*LICENSE*' | tee -a "$LOG"
fi
mkdir -p "$W/zip"; run ditto -x -k "$ZIP" "$W/zip"; ls "$W/zip" | tee -a "$LOG"
ZAPP=$(find "$W/zip" -maxdepth 2 -name "*.app" | head -1)
if [ -n "$ZAPP" ]; then run codesign --verify --deep --strict --verbose=2 "$ZAPP"; run spctl -a -vv -t exec "$ZAPP"; fi
if [ -f "$UZIP" ]; then mkdir -p "$W/uzip"; run ditto -x -k "$UZIP" "$W/uzip"; ls "$W/uzip" | tee -a "$LOG"; UAPP=$(find "$W/uzip" -maxdepth 2 -name "*.app" | head -1); [ -n "$UAPP" ] && run codesign -dv "$UAPP"; fi

log "=== MAC-FIRST settings file before the test"
for f in "$HOME"/Library/Preferences/*LeanEdit*.preferences "$HOME"/Library/Preferences/*leanedit*.preferences; do [ -f "$f" ] && { log "  $f: $(tr '\n' '|' < "$f"); removed"; rm -f "$f"; }; done
log "=== MAC-FIRST version and self-test"
if [ -n "$APP" ]; then
  EXE=$(find "$APP/Contents/MacOS" -maxdepth 1 -type f -perm -u+x | head -1); log "  executable: $EXE"
  run "$EXE" --version
  run "$EXE" --help
  T 300 "$EXE" --self-test > "$OUT/selftest.txt" 2>&1; log "  self-test exit=$? PASS=$(grep -c '^PASS' "$OUT/selftest.txt") last: $(tail -1 "$OUT/selftest.txt")"
fi

printf 'Hello, world!\r\nsecond line\r\n' > "$W/hello.txt"
printf '\xef\xbb\xbfHello, world!\r\ncaf\xc3\xa9 \xe2\x82\xac\r\n' > "$W/bom.txt"
printf 'abc\xff\xfe\r\n' > "$W/invalid.txt"
printf 'abc\x00def\r\n' > "$W/nul.txt"
dd if=/dev/zero bs=1048576 count=17 2>/dev/null | tr '\0' 'a' > "$W/big.txt"

log "=== MAC-FIRST start with a file"
if [ -n "$APP" ]; then SECONDS=0; startapp "$W/hello.txt"; waitwin "hello.txt" 90 && GUI_OK=1; log "  start took ${SECONDS}s"; pause 2; front; shot mac_01_start; ui; fi
if [ "$GUI_OK" = 1 ]; then
log "=== MAC-FIRST menus and their state (Local mode on)"
menus

log "=== MAC-FIRST Help > About LeanEdit"
front; menuclick "Help" "About LeanEdit"; shot mac_02_about; ui; btn "OK"

log "=== MAC-FIRST Print (Cmd+P) in Local mode"
front; keys "p" "command down"; pause 2; shot mac_03_print; ui; btn "OK"

log "=== MAC-KEYS typing after the Print message closed with OK, then Cmd+S"
front; keys "mq"; pause 1; ui | grep -m1 "^window '" | tee -a "$LOG"
keys "s" "command down"; pause 2; log "  hello.txt contains mq: $(grep -c mq "$W/hello.txt")"
log "=== MAC-KEYS Go to Line (Cmd+L) closed with Escape, then typing and Cmd+S"
front; keys "l" "command down"; pause 2; shot mac_03b_go_to_line; ui; keycode 53; pause 1
keys "aq"; pause 1; ui | grep -m1 "^window '" | tee -a "$LOG"
keys "s" "command down"; pause 2; log "  hello.txt contains aq: $(grep -c aq "$W/hello.txt")"
log "=== MAC-FIRST Local mode clipboard"
printf 'before' | pbcopy; front; keys "a" "command down"; keys "c" "command down"; pause 1
log "  clipboard after Copy in Local mode: '$(pbpaste)'"

log "=== MAC-FIRST Help > Keyboard Shortcuts"
front; menuclick "Help" "Keyboard Shortcuts"; pause 2; shot mac_04_shortcuts; ui

log "=== MAC-FIRST Preferences > Local mode off (confirmation)"
item "Local mode"; pause 1; shot mac_05_local_off_confirm; ui; btn "Yes"; pause 1

log "=== MAC-FIRST copy the Keyboard Shortcuts list (Local mode off)"
front; keys "a" "command down"; keys "c" "command down"; pause 1
pbpaste > "$OUT/mac_shortcuts.txt"; log "  copied lines: $(wc -l < "$OUT/mac_shortcuts.txt")"
head -8 "$OUT/mac_shortcuts.txt" | tee -a "$LOG"
grep -n -E 'Ctrl\+(Z|S|X|C|V|P|9|0)( |$)|F1' "$OUT/mac_shortcuts.txt" | head -14 | tee -a "$LOG"
log "  menus with Local mode off:"; menus
front; keys "w" "command down"; pause 1; ui

log "=== MAC-FIRST Preferences > Wrap Lines"
item "Wrap Lines"; pause 1; shot mac_06_wrap
ls -la "$HOME/Library/Preferences" 2>/dev/null | grep -i leanedit | tee -a "$LOG"
for f in "$HOME"/Library/Preferences/*LeanEdit*.preferences "$HOME"/Library/Preferences/*leanedit*.preferences; do [ -f "$f" ] && log "  $f: $(tr '\n' '|' < "$f")"; done

log "=== MAC-FIRST Quit with unsaved changes"
front; keys "abc"; pause 1; keys "q" "command down"; pause 2; shot mac_07_quit_prompt; ui; btn "Cancel"; pause 1; ui
fi
stopapp

if [ "$GUI_OK" = 1 ]; then
log "=== MAC-FIRST save and reopen (BOM, CRLF, non-ASCII) with Replace All; status bar"
startapp "$W/bom.txt"; waitwin "bom.txt" 90; pause 2; front; shot mac_08_bom_open
keys "f" "command down"; pause 2; ui
keys "world"; keycode 48; keys "there"; keycode 48; keycode 48; keycode 48; keycode 49; pause 1; shot mac_09_replace; ui
keycode 53; pause 1; front; keycode 125 "command down"; keys "zz"; keys "s" "command down"; pause 2; ui
log "  file bytes:"; xxd "$W/bom.txt" | tee -a "$LOG"
log "  marker zz saved: $(grep -c zz "$W/bom.txt"); 'there' present: $(grep -c there "$W/bom.txt")"
log "=== MAC-FIRST status bar in smaller windows"
resize "bom.txt" 640 420; shot mac_10_window_640x420
resize "bom.txt" 500 300; shot mac_11_window_500x300
stopapp
startapp "$W/bom.txt"; waitwin "bom.txt" 90; pause 2; front; shot mac_12_reopen; ui; stopapp

log "=== MAC-FIRST unusual input: invalid UTF-8, a 17 MiB file, a NUL byte"
startapp "$W/invalid.txt"; pause 8; front; shot mac_13_invalid; ui; btn "OK"; pause 1
log "  invalid file bytes: $(xxd -p "$W/invalid.txt")"
stopapp
startapp "$W/big.txt"; pause 10; front; shot mac_14_big; ui; btn "OK"; pause 1
log "  big file size: $(stat -f %z "$W/big.txt")"
stopapp
startapp "$W/nul.txt"; pause 8; front; shot mac_14b_nul; ui; btn "OK"; pause 1
log "  NUL file bytes: $(xxd -p "$W/nul.txt")"
stopapp

log "=== MAC-FIRST two windows, Quit from the second"
printf 'first file\n' > "$W/hello1.txt"; printf 'second file\n' > "$W/second.txt"
startapp "$W/hello1.txt"; waitwin "hello1.txt" 90; pause 2; front; keys "edit"
open -a "$APP" "$W/second.txt"; waitwin "second.txt" 30; pause 2; front; shot mac_15_two_windows; ui
keys "q" "command down"; pause 3; shot mac_16_quit_two_windows; ui; btn "Cancel"; pause 1
stopapp

log "=== MAC-FIRST typing while another program changes the file, then Save"
printf 'Hello, world!\r\nsecond line\r\n' > "$W/hello2.txt"
startapp "$W/hello2.txt"; waitwin "hello2.txt" 90; pause 2; front; keycode 125 "command down"; keys "abc"
printf 'external line\r\n' >> "$W/hello2.txt"
keys "d"; keys "e"; keys "f"; keys "g"; pause 3
shot mac_17_after_outside_change; ui
resize "hello2.txt" 640 420; shot mac_17b_notice_640x420
keys "s" "command down"; pause 3; shot mac_18_save_dialog
keycode 53; pause 2; shot mac_19_after_escape
log "  file bytes:"; xxd "$W/hello2.txt" | tee -a "$LOG"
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
