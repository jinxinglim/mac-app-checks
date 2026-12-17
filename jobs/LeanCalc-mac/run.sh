#!/bin/bash
# Checks for the published macOS files of LeanCalc. Keeps going after a failure.
W=$(mktemp -d /tmp/lc.XXXXXX); W=$(cd "$W" && pwd -P)
UI="$JOBDIR/ui"; F="$JOBDIR/files"; D="$W/docs"
mkdir -p "$OUT/docs" "$D" "$W/zip" "$W/dmg" "$W/mnt" "$W/launch" "$W/self"
cp "$F"/* "$D"/
LIMIT=1080

lim() { perl -e 'alarm shift @ARGV; exec @ARGV or exit 127' "$@"; }
run() { echo "\$ $*"; "$@" </dev/null 2>&1; echo "exit=$?"; }
osa() { local f=$1; shift; lim 30 osascript "$UI/$f.applescript" "$@" 2>&1; local c=$?; [ $c -eq 0 ] || echo "  [$f $* exit=$c]"; }
key() { echo "key: $*"; osa key "$@"; sleep 0.7; }
typ() { echo "type: $1"; osa type "$1"; sleep 0.5; }
cell() { typ "$1"; osa key '#36'; sleep 0.5; }
wins() { osa windows LeanCalc; }
shot() { sleep 0.5; screencapture -x "$OUT/$1.png"; echo "picture $1.png exit=$?"; }
menu() { echo "menu: $1 > $2"; ( lim 20 osascript "$UI/menu.applescript" "$1" "$2" >/dev/null 2>&1; echo "  [menu $1 > $2 exit=$?]" ) & sleep 3; }
stop() { pkill -x LeanCalc 2>/dev/null; for i in 1 2 3 4 5 6; do pgrep -x LeanCalc >/dev/null || return 0; sleep 0.5; done; pkill -9 -x LeanCalc; sleep 1; }
launch() {
  local app=$1; shift; stop
  echo "\$ open -n -a $app $*"; open -n -a "$app" "$@"; echo "exit=$?"
  for i in $(seq 1 30); do pgrep -x LeanCalc >/dev/null && break; sleep 0.5; done
  sleep 5; osa front LeanCalc; sleep 1
}
goto_() { echo "go to: $1"; osa key g ctrl; sleep 1.2; osa type "$1"; osa key '#36'; sleep 0.8; }
copy_() { printf 'nothing copied' | pbcopy; goto_ "$1"; osa key c cmd; sleep 0.8; echo "clipboard of $1:"; pbpaste | head -c 900; echo; echo "--"; }
save_panel() {
  sleep 2.5; osa key a cmd; osa type "$1"; osa key g cmd,shift; sleep 1.5; osa type "$2"; sleep 0.7; osa key '#36'; sleep 1.5
  shot "$3"; osa key '#36'; sleep 2.5; ls -l "$2/$1" 2>&1
}
open_panel() { sleep 2.5; osa key g cmd,shift; sleep 1.5; osa type "$1"; sleep 1; osa key '#36'; sleep 1.5; shot "$2"; osa key '#36'; sleep 2.5; }
look() { echo "\$ --inspect-file $(basename "$1")"; lim 60 "$BIN" --inspect-file "$1" 2>&1 | python3 -c '
import sys,json
t=sys.stdin.read()
try:
    for s in json.loads(t):
        print("sheet",s["name"])
        for c in s["cells"]: print("   ",c[0],"|",str(c[1])[:80],"|",str(c[2])[:80])
        if s.get("styles"): print("    styles:",json.dumps(s["styles"])[:500])
except Exception: print(t[:600])'; echo "exit=${PIPESTATUS[0]}"; }
late() { if [ $SECONDS -gt $LIMIT ]; then echo "skipped: time"; return 0; fi; echo "(at $SECONDS s)"; return 1; }

echo "=== SETUP system"
sw_vers; uname -m; ls -l "$DL"

echo "=== NEW-1 checksums"
(cd "$DL" && grep -E '  LeanCalc-macos-arm64\.(zip|dmg)$' SHA256SUMS | shasum -a 256 -c -); echo "exit=$?"

echo "=== NEW-2 signature of the checksum file"
export GNUPGHOME="$W/gpg"; mkdir -p -m 700 "$GNUPGHOME"
if command -v gpg >/dev/null; then
  lim 60 gpg --batch --keyserver hkps://keys.openpgp.org --recv-keys D53A2B2E95089C5D4633AE7BB409C3B5D0144D7D 2>&1; echo "exit=$?"
  lim 30 gpg --batch --verify "$DL/SHA256SUMS.asc" "$DL/SHA256SUMS" 2>&1; echo "exit=$?"
else echo "gpg not present"; fi

echo "=== NEW-3 unpack the zip and the disk image"
run ditto -x -k "$DL/LeanCalc-macos-arm64.zip" "$W/zip"
run hdiutil attach -nobrowse -readonly -mountpoint "$W/mnt" "$DL/LeanCalc-macos-arm64.dmg"
ls -la "$W/mnt" "$W/zip"
run ditto "$W/mnt/LeanCalc.app" "$W/dmg/LeanCalc.app"
run hdiutil detach "$W/mnt"
diff -r "$W/zip/LeanCalc.app" "$W/dmg/LeanCalc.app" | head -20; echo "diff done"
APP="$W/zip/LeanCalc.app"; BIN="$APP/Contents/MacOS/LeanCalc"
ls -la "$APP/Contents" "$APP/Contents/Resources"

echo "=== NEW-4 code signature"
for a in "$W/zip/LeanCalc.app" "$W/dmg/LeanCalc.app"; do
  run codesign --verify --deep --strict --verbose=1 "$a"
  run spctl -a -vv -t exec "$a"
  run xcrun stapler validate "$a"
done
run codesign -dvv "$APP"
run codesign -d --entitlements - "$APP"
run spctl -a -vv -t open --context context:primary-signature "$DL/LeanCalc-macos-arm64.dmg"
run xcrun stapler validate "$DL/LeanCalc-macos-arm64.dmg"

echo "=== MAC-1 start from an otherwise empty folder"
run ditto -x -k "$DL/LeanCalc-macos-arm64.zip" "$W/launch"
MARK="$W/mark"; touch "$MARK"; sleep 1
echo "before:"; ls -la "$W/launch"
cd "$W/launch"; stop
echo '$ open -n ./LeanCalc.app'; open -n ./LeanCalc.app; echo "exit=$?"; sleep 10
osa front LeanCalc; wins; shot 01-first-window
echo "while running:"; ls -la "$W/launch"
key q cmd; sleep 3; pgrep -x LeanCalc; echo "pgrep exit=$?"
echo "after quitting:"; ls -la "$W/launch"; find "$W/launch" -newer "$MARK" | head
cd "$W"
echo "=== MAC-1 start from the Applications folder"
run ditto "$W/dmg/LeanCalc.app" /Applications/LeanCalc.app
ls -1 /Applications > "$W/apps-before"; touch "$MARK"; sleep 1
launch /Applications/LeanCalc.app; wins
ls -1 /Applications > "$W/apps-after"; diff "$W/apps-before" "$W/apps-after"; echo "diff exit=$?"
key q cmd; sleep 2; stop
echo "new files that carry the name of the app or a startup log:"
find "$HOME" /Applications "${TMPDIR:-/tmp}" /private/tmp -newer "$MARK" \( -iname '*leancalc*' -o -iname '*startup*.log' \) -not -path "$W/*" 2>/dev/null | head -20
find "$HOME/Library/Application Support/LeanCalc" -type f -exec ls -l {} \; -exec cat {} \; 2>&1 | head
echo "=== MAC-1 start with LEANCALC_DIAGNOSTICS set"
( LEANCALC_DIAGNOSTICS=1 lim 8 "$BIN" </dev/null >"$W/diag.out" 2>"$W/diag.err" ); wc -l "$W/diag.err"; head -3 "$W/diag.err"; ls "$W/zip"

echo "=== STORE-5 version"
plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist"; plutil -extract CFBundleVersion raw "$APP/Contents/Info.plist"
run "$BIN" --version
mdls -name kMDItemVersion "$APP"
launch "$APP"; wins; echo "menus:"; osa menus
APPMENU="LeanCalc"
for name in "About LeanCalc" "About Tcl & Tk" "About Tcl/Tk"; do
  lim 20 osascript "$UI/menu.applescript" "$APPMENU" "$name" >/dev/null 2>&1; c=$?; echo "menu $name exit=$c"; [ $c -eq 0 ] && break
done
sleep 2; wins; shot 02-about; stop

echo "=== MAC-6 UPPER and LOWER"
look "$D/upper.lcalc"
launch "$APP" "$D/upper.lcalc"; wins; shot 03-upper; stop

echo "=== MAC-8 long cell in a file"
for f in len4096 len4097 rows2000; do echo "\$ --inspect-file $f.lcalc"; lim 60 "$BIN" --inspect-file "$D/$f.lcalc" > "$W/o" 2>&1; c=$?; head -c 300 "$W/o"; echo; echo "exit=$c"; done
launch "$APP" "$D/len4097.lcalc"; wins; shot 04-len4097; key '#36'; sleep 1; wins
launch "$APP" "$D/rows2000.lcalc"; wins; shot 05-rows2000; stop
launch "$APP" "$D/len4096.lcalc"; wins; stop

echo "=== MAC-3 README in the app"
shasum -a 256 "$APP/Contents/Resources/README.md"; cat "$APP/Contents/Resources/README.md" | head -60
grep -n -i 'homebrew\|build.py\|restricted session\|not yet reproduced\|before/after' "$APP/Contents/Resources/README.md"

echo "=== MAC-7 Help"
find "$W/zip/LeanCalc.app" "$W/dmg/LeanCalc.app" -iname '*.pdf' -o -iname '*guide*'; echo "find done"
launch "$APP"; key / cmd; sleep 3; wins; shot 06-help; key '#36'; sleep 1; wins
menu Help "User guide and shortcuts"; wins; shot 07-help-menu; stop

echo "=== MAC-2 save after the file changed on disk"
C="$D/conflict.lcalc"
launch "$APP" "$C"; wins
cp "$F/conflict-other.lcalc" "$C"; shasum -a 256 "$C"
cell "mine"; wins
key s cmd; sleep 2; wins; shot 08-changed-file
echo "Escape:"; key '#53'; sleep 1; wins; shasum -a 256 "$C"
key s cmd; sleep 2; echo "Return:"; osa key '#36'; sleep 1; wins
save_panel kept.lcalc "$D" 09-changed-save-as
wins; look "$D/kept.lcalc"; look "$C"; shasum -a 256 "$C"
echo "second change on disk:"; cp "$F/conflict-other.lcalc" "$D/kept.lcalc"; shasum -a 256 "$D/kept.lcalc"
cell "again"; key s cmd; sleep 2; key '#48'; shot 10-changed-tab; key '#49'; sleep 2; wins; shot 11-changed-reload
echo "Tab, Space:"; key '#48'; key '#49'; sleep 2; wins; shot 12-changed-reloaded
copy_ A1:A2; shasum -a 256 "$D/kept.lcalc"; stop

echo "=== NEW-5 new workbook: type, calculate, undo, paste, format, second sheet, save"
if ! late; then
launch "$APP"
cell "=1/3"; cell "=0.1+0.2"; cell "=SUM(A1:A2)"; cell "=SQRT(2)^2"; cell "=1/0"; cell "=A6"; cell "=SUM("; wins; key '#53'; cell "=FOO(1)"; shot 13-typed
copy_ A1:A8
echo "undo:"; key z cmd; copy_ A1:A8; echo "redo:"; key z cmd,shift; copy_ A1:A8
printf 'p\nq\nr' | pbcopy; goto_ C1; key v cmd; copy_ C1:C3
printf 's\nt\nu' | pbcopy; goto_ D1; key u ctrl; key v cmd; sleep 1; wins; copy_ D1:D3
goto_ A1; key b cmd; goto_ A2; key i cmd; shot 14-format
goto_ E1:E3; typ "7"; key '#36' cmd; copy_ E1:E3
menu Sheet "Add sheet..."; wins; shot 15-add-sheet; key '#36'; cell "=Sheet1!A1*3"; shot 16-second-sheet
key s cmd,shift; save_panel first.lcalc "$D" 17-save-panel; wins; look "$D/first.lcalc"
key q cmd; sleep 2; pgrep -x LeanCalc; echo "pgrep exit=$?"
echo "open it again with the Open window:"
launch "$APP"; key o cmd; open_panel "$D/first.lcalc" 18-open-panel; wins; shot 19-reopened
fi

echo "=== NEW-6 save as XLSX and ODS, export PDF and HTML"
if ! late; then
key s cmd,shift; save_panel book.xlsx "$D" 20-save-xlsx; wins; look "$D/book.xlsx"
key s cmd,shift; save_panel book.ods "$D" 21-save-ods; wins; look "$D/book.ods"
key p cmd; save_panel sheet.pdf "$D" 22-save-pdf; wins; file "$D/sheet.pdf"; sips -s format png "$D/sheet.pdf" --out "$OUT/23-sheet-pdf.png" >/dev/null 2>&1; echo "sips exit=$?"
menu File "Export HTML..."; save_panel sheet.html "$D" 24-save-html; wins; head -c 400 "$D/sheet.html"; echo
shot 25-after-exports; stop
fi

echo "=== NEW-7 sort, filter, find, named range, function, rules, pivot table"
if ! late; then
launch "$APP" "$D/table.lcalc"; wins
goto_ A2:B5; menu Data "Sort by active column: ascending"; wins; copy_ A1:B5; shot 26-sorted
goto_ A2; menu Data "Filter active column..."; osa type Apple; osa key '#36'; sleep 1; wins; shot 27-filter; menu Data "Clear filter"
key f cmd; sleep 1; osa type Fig; osa key '#36'; sleep 1; printf 'nothing copied' | pbcopy; key c cmd; echo "found: $(pbpaste)"
goto_ B2:B5; menu Insert "Named range..."; wins; osa type amounts; osa key '#36'; sleep 1; wins
goto_ D1; cell "=SUM(amounts)"
menu Insert "Custom function..."; osa type "DOUBLE(X)=X*2"; osa key '#36'; sleep 1; wins; goto_ D2; cell "=DOUBLE(D1)"
goto_ B2:B5; menu Data "Conditional format..."; osa type High; osa key '#36'; sleep 1; osa key '#36'; sleep 1; wins; shot 28-condition
goto_ B2:B5; menu Data "Validation..."; osa type Limit; osa key '#36'; sleep 1; osa key '#36'; sleep 1; wins
goto_ B2; cell "500"; sleep 1; wins; shot 29-validation; key '#36'; key '#53'; copy_ B2
goto_ A1:B5; menu Insert "Pivot table..."; osa key '#36'; sleep 1; osa key '#36'; sleep 1.5; wins; shot 30-pivot
key s cmd; sleep 2; wins; look "$D/table.lcalc"; python3 -c '
import json,sys
for s in json.load(open(sys.argv[1]))["sheets"]: print(s["name"],[(o["kind"],o["title"],o["options"]) for o in s.get("objects",[])])' "$D/table.lcalc"
stop
fi

echo "=== NEW-8 chart and picture"
if ! late; then
launch "$APP" "$D/table.lcalc"
menu Sheet "Expand to 1,000 rows"; wins
goto_ G1; cell "4"; cell "9"; cell "6"; goto_ G1:G3; menu Insert "Chart..."; osa type "Sales"; osa key '#36'; sleep 1; osa key '#36'; sleep 2; wins; shot 31-chart
osa front LeanCalc; menu Insert "PNG image..."; open_panel "$D/picture.png" 32-picture-panel; wins; shot 33-picture
launch "$APP" "$D/Features-gallery.lcalc"; menu Insert "Sheet objects..."; wins; shot 34-gallery; stop
fi

echo "=== NEW-9 files from other programs"
if ! late; then
launch "$APP" "$D/saved-by-libreoffice.xlsx"; wins; shot 35-xlsx
goto_ H1; cell "added"; key s cmd; sleep 2; wins; shot 36-xlsx-question; osa button Yes; sleep 3; wins; look "$D/saved-by-libreoffice.xlsx"
launch "$APP" "$D/Interoperability.ods"; wins; shot 37-ods; stop
launch "$APP" "$D/list.csv"; wins; shot 38-csv; goto_ A4; cell "plum"; key s cmd; sleep 2; wins; cat "$D/list.csv"; stop
fi

echo "=== NEW-10 files that cannot be read"
if ! late; then
for f in badjson.lcalc badutf8.lcalc picture.png; do
  look "$D/$f"; launch "$APP" "$D/$f"; wins; shot "39-$f"; key '#36'; sleep 1; wins; stop
done
fi

echo "=== NEW-11 quit and close with unsaved changes"
if ! late; then
launch "$APP"; cell "unsaved"; key q cmd; sleep 1.5; wins; shot 40-quit-question; key '#53'; sleep 1; wins; copy_ A1
key w cmd; sleep 1.5; wins; shot 41-close-question; key '#48'; key '#49'; sleep 1.5; wins; key n cmd; sleep 1.5; wins; copy_ A1; key q cmd; sleep 2; pgrep -x LeanCalc; echo "pgrep exit=$?"; stop
fi

echo "=== NEW-12 built-in window test"
if ! late; then
cd "$W/self"; lim 120 "$BIN" --gui-self-test > "$OUT/gui-self-test.txt" 2>&1; echo "exit=$?"; tail -5 "$OUT/gui-self-test.txt"; grep -v -i '^pass\|^ok' "$OUT/gui-self-test.txt" | head -40; cat tmp/gui-self-test.log 2>/dev/null | tail -60; cd "$W"
fi

echo "=== NEW-13 reports, removal, files that stay"
stop; ls -l "$HOME/Library/Logs/DiagnosticReports" 2>/dev/null | grep -i leancalc; cp "$HOME/Library/Logs/DiagnosticReports"/LeanCalc* "$OUT/" 2>/dev/null
run rm -rf /Applications/LeanCalc.app
find "$HOME/Library" \( -iname '*leancalc*' \) 2>/dev/null | head -20
cp "$D"/first.lcalc "$D"/kept.lcalc "$D"/book.* "$D"/sheet.* "$D"/table.lcalc "$D"/saved-by-libreoffice.xlsx "$D"/list.csv "$OUT/docs/" 2>/dev/null; ls -l "$OUT/docs"

echo "=== NEW-14 first start of a downloaded copy"
mkdir -p "$W/q"; cp "$DL/LeanCalc-macos-arm64.zip" "$W/q/"; xattr -w com.apple.quarantine "0081;00000000;Safari;" "$W/q/LeanCalc-macos-arm64.zip"
echo '$ open the zip with Archive Utility'; open "$W/q/LeanCalc-macos-arm64.zip"; sleep 12; ls -la "$W/q"; xattr -p com.apple.quarantine "$W/q/LeanCalc.app" 2>&1
[ -d "$W/q/LeanCalc.app" ] || { ditto -x -k "$DL/LeanCalc-macos-arm64.zip" "$W/q"; xattr -w com.apple.quarantine "0081;00000000;Safari;" "$W/q/LeanCalc.app"; }
( lim 30 open "$W/q/LeanCalc.app"; echo "open exit=$?" ) & sleep 14; osa windows CoreServicesUIAgent; wins; shot 42-first-start
pkill -x CoreServicesUIAgent; stop
echo "=== END after $SECONDS s"
exit 0
