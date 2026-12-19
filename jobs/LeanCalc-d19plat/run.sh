#!/bin/bash
# Checks for the published macOS files of LeanCalc 0.7.2. Keeps going after a failure.
W=$(mktemp -d /tmp/lc.XXXXXX); W=$(cd "$W" && pwd -P)
UI="$JOBDIR/ui"; F="$JOBDIR/files"; D="$W/docs"
mkdir -p "$OUT/docs" "$D" "$W/zip" "$W/dmg" "$W/mnt" "$W/launch" "$W/q"
cp "$F"/* "$D"/
LIMIT=1050

lim() { perl -e 'alarm shift @ARGV; exec @ARGV or exit 127' "$@"; }
run() { echo "\$ $*"; "$@" </dev/null 2>&1; echo "exit=$?"; }
osa() { local f=$1; shift; lim 15 osascript "$UI/$f.applescript" "$@" 2>&1; local c=$?; [ $c -eq 0 ] || echo "  [$f $* exit=$c]"; }
key() { echo "key: $*"; osa key "$@"; sleep 0.7; }
typ() { echo "type: $1"; osa type "$1"; sleep 0.5; }
cell() { typ "$1"; osa key '#36'; sleep 0.5; }
wins() { osa windows LeanCalc; }
bar_() { echo "menu bar ($1): $(osa menubar)"; }
shot() { sleep 0.5; screencapture -x "$OUT/$1.png"; echo "picture $1.png exit=$?"; }
stop() { pkill -x LeanCalc 2>/dev/null; for i in 1 2 3 4 5 6; do pgrep -x LeanCalc >/dev/null || return 0; sleep 0.5; done; pkill -9 -x LeanCalc; sleep 1; }
started() { for i in $(seq 1 30); do pgrep -x LeanCalc >/dev/null && break; sleep 0.5; done; }
STARTS=0
# as Finder and the Dock start it
launch() { stop; STARTS=$((STARTS+1)); echo "\$ open -a LeanCalc.app $(for a in "$@"; do basename "$a"; done)"; open -a "$APP" "$@"; echo "exit=$?"; started; sleep 5; osa front LeanCalc; sleep 1; bar_ "start $STARTS, before any dialog"; }
# as a terminal starts it
direct() { stop; STARTS=$((STARTS+1)); echo "\$ LeanCalc $(for a in "$@"; do basename "$a"; done)"; "$BIN" "$@" </dev/null >"$W/o" 2>"$W/e" & disown; started; sleep 5; osa front LeanCalc; sleep 1; bar_ "start $STARTS, before any dialog"; }
said() { echo "standard output:"; head -c 400 "$W/o"; echo "standard error:"; tail -c 600 "$W/e"; echo "--"; }
goto_() { echo "go to: $1"; osa key g ctrl; sleep 1.2; osa type "$1"; osa key '#36'; sleep 0.8; }
menus_ready() { osa key g ctrl; sleep 1; osa key '#53'; sleep 0.8; }
copy_() { printf 'nothing copied' | pbcopy; goto_ "$1"; osa key c cmd; sleep 0.8; echo "clipboard of $1:"; pbpaste | head -c 900; echo; echo "--"; }
click() { echo "click: $1,$2"; if command -v cliclick >/dev/null; then lim 10 cliclick "c:$1,$2"; elif [ -x "$W/click" ]; then lim 10 "$W/click" "$1" "$2"; else echo "no click tool"; fi; sleep 0.7; }
# bar <x of the menu title> <entry number> <picture of the open menu>
bar() { click "$1" 12; sleep 0.6; shot "$3"; for i in $(seq 1 "$2"); do osa key '#125'; done; osa key '#36'; sleep 1.5; }
# save window, as in the earlier runs: type the name, go to the folder, save
save_panel() {
  sleep 2.5; osa key a cmd; osa type "$1"; osa key g cmd,shift; sleep 1.5; osa type "$2"; sleep 0.7; osa key '#36'; sleep 1.5
  shot "$3"; osa key '#36'; sleep 2.5; ls -l "$2/$1" 2>&1 || ls -l "$2"
}
# save window: set the whole name through the accessibility interface, go to the folder, save; answer a following question
save_panel2() {
  sleep 2.5; local r; r=$(osa setname "$1"); echo "  $r"
  case "$r" in "name set"*) ;; *) osa key a cmd; osa type "$1";; esac
  osa key g cmd,shift; sleep 1.5; osa type "$2"; sleep 0.7; osa key '#36'; sleep 1.5
  shot "$3"; osa key '#36'; sleep 2.5; wins
  for b in Yes Save OK; do echo "  $(osa button "$b")"; done; sleep 1.5
  ls -l "$2/$1" 2>&1 || ls -l "$2"
}
open_panel() { sleep 2.5; osa key g cmd,shift; sleep 1.5; osa type "$1"; sleep 1; osa key '#36'; sleep 1.5; shot "$2"; osa key '#36'; sleep 2.5; }
look() { local f=$1; shift; echo "\$ LeanCalc --inspect-file $(basename "$f")"; local s=$SECONDS; lim ${LOOKT:-150} "$BIN" --inspect-file "$f" > "$W/look" 2>"$W/look.err"; local c=$?; echo "exit=$c after $((SECONDS-s)) s"; head -c 400 "$W/look.err"; python3 - "$W/look" "$@" <<'P'
import sys,json
t=open(sys.argv[1],encoding="utf-8",errors="replace").read()
want=sys.argv[2:]
try:
    for s in json.loads(t):
        print("sheet",s["name"])
        for c in s["cells"]:
            a=c[0]; v,d=(c[1][0],c[1][1]) if isinstance(c[1],list) else (c[1],c[2])
            if not want or a in want:
                codes=" ".join("%04X"%ord(ch) for ch in d[:14]) if any(ord(ch)>127 for ch in d) else ""
                print("   ",a,"|",v[:70],"|",d[:60],"|",codes)
except Exception: print(t[:500])
P
}
late() { if [ $SECONDS -gt $LIMIT ]; then echo "skipped: time"; return 0; fi; echo "(at $SECONDS s)"; return 1; }

echo "=== SETUP system"
sw_vers; uname -m; ls -l "$DL"; command -v gpg cliclick
( HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1 lim 150 brew install cliclick >"$W/brew" 2>&1; echo $? >"$W/brew.exit" ) &

echo "=== NEW-1 checksums"
(cd "$DL" && grep -E '  LeanCalc-macos-arm64(-unsigned)?\.(zip|dmg)$' SHA256SUMS | while read h n; do [ -f "$n" ] && echo "$h  $n"; done | shasum -a 256 -c -); echo "exit=$?"
shasum -a 256 "$DL"/LeanCalc-macos-arm64.zip "$DL"/LeanCalc-macos-arm64.dmg

echo "=== NEW-2 signature of the checksum files, with the key from the page"
export GNUPGHOME="$W/gpg"; mkdir -p -m 700 "$GNUPGHOME"
lim 60 curl -fsSL -o "$W/key.asc" https://verilib.org/v2/releases/keys/D53A2B2E95089C5D4633AE7BB409C3B5D0144D7D.asc; echo "curl exit=$?"
if command -v gpg >/dev/null; then
  lim 30 gpg --batch --import "$W/key.asc" 2>&1; echo "exit=$?"
  echo "-- macos-arm64"; lim 30 gpg --batch --verify "$DL/SHA256SUMS.asc" "$DL/SHA256SUMS" 2>&1; echo "exit=$?"
  for p in linux-x86_64 windows-x86_64; do echo "-- $p (copies of the published files)"; shasum -a 256 "$JOBDIR/sums/$p.SHA256SUMS"; lim 30 gpg --batch --verify "$JOBDIR/sums/$p.SHA256SUMS.asc" "$JOBDIR/sums/$p.SHA256SUMS" 2>&1; echo "exit=$?"; done
else echo "gpg not present"; fi

echo "=== NEW-3 unpack the zip and the disk image"
run ditto -x -k "$DL/LeanCalc-macos-arm64.zip" "$W/zip"
run hdiutil attach -nobrowse -readonly -mountpoint "$W/mnt" "$DL/LeanCalc-macos-arm64.dmg"
ls -la "$W/mnt"
run ditto "$W/mnt/LeanCalc.app" "$W/dmg/LeanCalc.app"
run hdiutil detach "$W/mnt"
diff -r "$W/zip/LeanCalc.app" "$W/dmg/LeanCalc.app" | head -20; echo "diff done"
ls -la "$W/zip/LeanCalc.app/Contents" "$W/zip/LeanCalc.app/Contents/Resources"

echo "=== NEW-4 code signature and notarization"
for a in "$W/zip/LeanCalc.app" "$W/dmg/LeanCalc.app"; do
  run codesign --verify --deep --strict --verbose=1 "$a"
  run spctl -a -vv -t exec "$a"
  run xcrun stapler validate "$a"
done
run spctl -a -vv -t open --context context:primary-signature "$DL/LeanCalc-macos-arm64.dmg"
run xcrun stapler validate "$DL/LeanCalc-macos-arm64.dmg"

echo "=== NEW-5 install from the disk image into Applications"
rm -rf /Applications/LeanCalc.app; run ditto "$W/dmg/LeanCalc.app" /Applications/LeanCalc.app
APP=/Applications/LeanCalc.app; BIN="$APP/Contents/MacOS/LeanCalc"

echo "=== NF-22 icon entries of the app"
for k in CFBundleIconFile CFBundleIconName CFBundleShortVersionString CFBundleVersion; do echo "$k: $(plutil -extract $k raw "$APP/Contents/Info.plist" 2>&1)"; done
find "$APP" \( -name '*.icns' -o -name 'Assets.car' \) | head; echo "icon file search done"

echo "=== STORE-5 version shown by the app"
run "$BIN" --version
launch; wins; shot 01-first-window
menus_ready; bar_ "after Go To"
for name in "About LeanCalc" "About Tcl & Tk"; do lim 20 osascript "$UI/menu.applescript" LeanCalc "$name" >/dev/null 2>&1; c=$?; echo "menu $name exit=$c"; [ $c -eq 0 ] && break; done
sleep 2; wins; shot 02-about; osa key '#36'; stop

for i in $(seq 1 60); do [ -f "$W/brew.exit" ] && break; sleep 1; done; echo "brew exit=$(cat "$W/brew.exit" 2>/dev/null)"
command -v cliclick || { lim 90 swiftc -o "$W/click" "$UI/click.swift" 2>&1 | tail -3; ls -l "$W/click"; }

echo "=== NF-9 menu bar: five starts, at 4 s and 12 s, then after a click into the grid"
for n in 1 2 3 4 5; do
  stop; STARTS=$((STARTS+1)); echo "\$ open -a LeanCalc.app (start $STARTS)"; open -a "$APP"; started; sleep 4; bar_ "start $STARTS at 4 s"; shot 03-menubar-$n-4s
  sleep 8; bar_ "start $STARTS at 12 s"; shot 04-menubar-$n-12s
  click 340 300; sleep 1; bar_ "start $STARTS after a click"; shot 05-menubar-$n-click
done
stop

echo "=== MAC-1 start from an otherwise empty folder"
run ditto -x -k "$DL/LeanCalc-macos-arm64.zip" "$W/launch"
MARK="$W/mark"; touch "$MARK"; sleep 1
cd "$W/launch"; stop; echo '$ open -n ./LeanCalc.app'; open -n ./LeanCalc.app; echo "exit=$?"; sleep 8; wins
echo "while running:"; ls -la "$W/launch"; osa front LeanCalc; osa key q cmd; sleep 3; stop
echo "after quitting:"; ls -la "$W/launch"; find "$W/launch" -newer "$MARK" -maxdepth 1 | head; cd "$W"

echo "=== MAC-6 UPPER and LOWER"
look "$D/upper.lcalc"
printf '{"format":"LeanCalc-3","active":0,"sheets":[{"name":"S","rows":100,"entries":[[0,"=UPPER(\\"éàü ß straße łódź αβγ ёж\\")"],[26,"=LOWER(\\"ÉÀÜ ŁÓDŹ ΑΒΓ ЁЖ\\")"],[52,"=UPPER(\\"abc\\")"]],"styles":[],"columns":[]}]}' > "$D/up2.lcalc"; look "$D/up2.lcalc"

echo "=== MAC-8 a file with a 4,097-character cell, and a 2,000-row sheet"
for f in len4096 len4097 rows2000; do echo "\$ LeanCalc --inspect-file $f.lcalc"; lim 60 "$BIN" --inspect-file "$D/$f.lcalc" > "$W/o" 2>&1; c=$?; head -c 300 "$W/o"; echo; echo "exit=$c"; done
launch "$D/len4097.lcalc"; wins; shot 06-len4097; osa key '#36'; sleep 1; stop

echo "=== MAC-3 README in the app"
shasum -a 256 "$APP/Contents/Resources/README.md"
echo "lines with developer notes:"; grep -n -i 'homebrew\|build\.py\|restricted session\|not yet reproduced' "$APP/Contents/Resources/README.md"; echo "grep exit=$?"

echo "=== MAC-7 Help"
find "$W/zip/LeanCalc.app" \( -iname '*.pdf' -o -iname '*guide*' \) | head; echo "find done"
launch; menus_ready; key '#122'; sleep 2.5; wins; shot 07-help-f1; osa key '#36'; sleep 1; stop

echo "=== BADSTART start with a file that cannot be opened, as a terminal does"
N=0
for f in latin1.csv rows1500.csv damaged.lcalc damaged.xlsx len4097.lcalc missing.lcalc; do
  N=$((N+1)); direct "$D/$f"; wins; shot "1$N-argument-$f"; osa key '#36'; sleep 1.5; echo "after Return:"; wins
  cell 7; sleep 1; echo "after typing 7:"; wins; copy_ A1; key o cmd; sleep 2.5; echo "after Cmd-O:"; wins; shot "1$N-argument-$f-after"; osa key '#53'; sleep 1; said
done; stop
echo "--- a mistyped option"; lim 15 "$BIN" --nosuchoption </dev/null; echo "exit=$?"; sleep 1; pgrep -x LeanCalc; echo "pgrep exit=$?"; stop

echo "=== BADSTART start with a file that cannot be opened, as Finder does (NF-32 message texts in the pictures)"
N=0
for f in latin1.csv damaged.lcalc badjson.lcalc damaged.xlsx; do
  N=$((N+1)); launch "$D/$f"; wins; shot "2$N-open-$f"; osa key '#36'; sleep 1.5; cell 7; sleep 1; echo "after typing 7:"; wins; copy_ A1
done; stop

echo "=== PASTE text with quotation marks, copied in another program (NF-16: mode of the new file)"
launch
printf '12" pipe' | pbcopy; goto_ A1; key v cmd; sleep 1.2; wins; shot 31-paste-cell; osa key '#53'
printf '=IF(1>0,"yes","no")' | pbcopy; goto_ A3; key v cmd; sleep 1.2; wins; osa key '#53'
printf 'a\t12" wide\nb\tc' | pbcopy; goto_ C1; key v cmd; sleep 1.2; wins; shot 32-paste-table; osa key '#53'
printf 'a\t12 wide\nb\tc' | pbcopy; goto_ F1; key v cmd; sleep 1.2; wins; osa key '#53'
copy_ A1:A3; copy_ C1:D2; copy_ F1:G2
echo "umask $(umask)"; touch "$D/reference-file"; ls -l "$D/reference-file"
key s cmd; save_panel paste.lcalc "$D" 33-paste-save; look "$D/paste.lcalc"; stop

echo "=== CALC formulas that use a cell twice, IFERROR running balance, long sums (prepared files)"
look "$D/loan24.lcalc" E2 E11 E12 E13 E25; look "$D/sav24.lcalc" B13 B25 D2 D3
LOOKT=45 look "$D/bal30_na.lcalc" C2 C3 C31; LOOKT=45 look "$D/hdr30.lcalc" C2 C31; look "$D/stale.lcalc" C1 C2 C3 C4

echo "=== CALC the 40-row file in the window: change A1, then A2"
launch "$D/stale.lcalc"; goto_ A1; cell 100; goto_ A2; cell 7; copy_ C1:C4; shot 41-stale; key s cmd; sleep 2; look "$D/stale.lcalc" C1 C2 C3 C4; stop

echo "=== NF-6 long numbers in a narrow column"
launch; goto_ A4; cell 12345678901234; cell 123456789012345678; cell "=SQRT(2)^2"; cell "=1/3"; cell 0.000012345678901; goto_ C1; shot 45-long-numbers
copy_ A4:A8; stop

echo "=== NF-8 close the window, then Cmd-N"
launch; menus_ready; cell 5; key w cmd; sleep 1.5; wins; shot 46-close-question
r=$(osa button "Don't Save"); echo "  $r"; case "$r" in pressed*) ;; *) echo "  Tab, Space"; osa key '#48'; osa key '#49';; esac; sleep 1.5; echo "after Don't Save:"; wins; bar_ "no window"
key n cmd; sleep 2; echo "after Cmd-N:"; wins; shot 47-after-cmd-n
cell 8; copy_ A1
echo "second try: Cmd-N again after 3 s"; sleep 3; key n cmd; sleep 2; wins; shot 48-after-cmd-n-2
pgrep -x LeanCalc; echo "pgrep exit=$?"; stop

echo "=== NEW-6 new workbook: type, calculate, undo, format, second sheet, save, reopen"
if ! late; then
launch; menus_ready; click 340 300
goto_ A1; cell "=1/3"; cell "=0.1+0.2"; cell "=SUM(A1:A2)"; cell "=SQRT(2)^2"; cell "=1/0"; cell "=SUM("; wins; osa key '#53'; sleep .5; osa key '#53'; cell "=FOO(1)"; shot 51-typed
copy_ A1:A7
echo "undo:"; key z cmd; copy_ A7; echo "redo:"; key z cmd,shift; copy_ A7
goto_ A1; key b cmd
bar 404 2 52-sheet-menu; shot 53-sheet-name; typ Extra; osa key '#36'; sleep 1; cell "=Sheet1!A3*3"; shot 54-second-sheet; wins
key s cmd; save_panel2 first.lcalc "$D" 55-save-panel; look "$D/first.lcalc"
key q cmd; sleep 2; pgrep -x LeanCalc; echo "pgrep exit=$?"; stop
echo "open it again, as Finder does:"; launch "$D/first.lcalc"; wins; shot 56-reopened; stop
echo "open it again with the Open window:"; launch; key o cmd; open_panel "$D/first.lcalc" 57-open-panel; wins; shot 58-reopened-panel; stop
fi

echo "=== NEW-7 save as XLSX, export PDF"
if ! late; then
launch "$D/table.lcalc"; menus_ready; goto_ D1; cell "=SUM(B2:B5)"
key s cmd,shift; save_panel2 book.xlsx "$D" 61-save-xlsx; look "$D/book.xlsx"
key p cmd; save_panel2 sheet.pdf "$D" 62-save-pdf; file "$D/sheet.pdf"; sips -s format png "$D/sheet.pdf" --out "$OUT/63-sheet-pdf.png" >/dev/null 2>&1; echo "sips exit=$?"
stop
fi

echo "=== NEW-8 chart and pivot table, chosen with the mouse"
if ! late; then
launch "$D/table.lcalc"; menus_ready; click 340 300; goto_ B2:B5
bar 300 2 71-insert-menu; typ Amounts; osa key '#36'; sleep 1; osa key '#36'; sleep 1.5; shot 72-chart; wins
launch "$D/table.lcalc"; menus_ready; click 340 300; goto_ A1:B5
bar 300 4 73-insert-menu; osa key '#36'; sleep 1; osa key '#36'; sleep 1.5; shot 74-pivot; wins
key s cmd; sleep 2; python3 -c '
import json,sys
for s in json.load(open(sys.argv[1]))["sheets"]: print("sheet",s["name"],"objects:",[(o.get("kind"),o.get("title")) for o in s.get("objects",[])])' "$D/table.lcalc" 2>&1
stop
fi

echo "=== NEW-9 first start of a downloaded copy (quarantine mark)"
if ! late; then
ditto "$W/dmg/LeanCalc.app" "$W/q/LeanCalc.app"; xattr -w com.apple.quarantine "0081;00000000;Safari;" "$W/q/LeanCalc.app"; xattr -p com.apple.quarantine "$W/q/LeanCalc.app"
( lim 30 open "$W/q/LeanCalc.app"; echo "open exit=$?" ) & sleep 14; osa windows CoreServicesUIAgent; wins; shot 81-first-start
pkill -x CoreServicesUIAgent; stop
fi

echo "=== NEW-10 reports, removal, files that stay"
stop; ls -l "$HOME/Library/Logs/DiagnosticReports" 2>/dev/null | grep -i leancalc; cp "$HOME/Library/Logs/DiagnosticReports"/LeanCalc* "$OUT/" 2>/dev/null
run rm -rf /Applications/LeanCalc.app
ls -d /Applications/LeanCalc.app 2>&1
find "$HOME/Library" -iname '*leancalc*' 2>/dev/null | head -20
cp "$D"/paste.lcalc "$D"/first.lcalc "$D"/book.xlsx "$D"/sheet.pdf "$D"/table.lcalc "$D"/stale.lcalc "$OUT/docs/" 2>/dev/null; ls -l "$D" "$OUT/docs"
echo "starts: $STARTS"
echo "=== END after $SECONDS s"
exit 0
