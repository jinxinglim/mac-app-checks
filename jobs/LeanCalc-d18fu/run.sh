#!/bin/bash
# Follow-up checks for LeanCalc 0.7 on macOS: commands chosen from the menus with the mouse. Keeps going after a failure.
W=$(mktemp -d /tmp/lc.XXXXXX); W=$(cd "$W" && pwd -P)
UI="$JOBDIR/ui"; F="$JOBDIR/files"; D="$W/docs"
mkdir -p "$OUT/docs" "$D" "$W/zip"; cp "$F"/* "$D"/
lim() { perl -e 'alarm shift @ARGV; exec @ARGV or exit 127' "$@"; }
osa() { local f=$1; shift; lim 10 osascript "$UI/$f.applescript" "$@" 2>&1; local c=$?; [ $c -eq 0 ] || echo "  [$f $* exit=$c]"; }
key() { echo "key: $*"; osa key "$@"; sleep 0.6; }
typ() { echo "type: $1"; osa type "$1"; sleep 0.4; }
cell() { typ "$1"; osa key '#36'; sleep 0.4; }
wins() { osa windows LeanCalc; }
shot() { sleep 0.4; screencapture -x "$OUT/$1.png"; echo "picture $1.png exit=$?"; }
stop() { pkill -x LeanCalc 2>/dev/null; for i in 1 2 3 4 5 6; do pgrep -x LeanCalc >/dev/null || return 0; sleep 0.4; done; pkill -9 -x LeanCalc; sleep 1; }
started() { for i in $(seq 1 30); do pgrep -x LeanCalc >/dev/null && break; sleep 0.4; done; }
launch() { stop; echo "\$ open -a LeanCalc.app $(for a in "$@"; do basename "$a"; done)"; open -a "$APP" "$@"; echo "exit=$?"; started; sleep 4; osa front LeanCalc; sleep 1; }
goto_() { echo "go to: $1"; osa key g ctrl; sleep 1; osa type "$1"; osa key '#36'; sleep 0.7; }
menus_ready() { osa key g ctrl; sleep 1; osa key '#53'; sleep 0.8; }
click() { echo "click: $1,$2"; if command -v cliclick >/dev/null; then lim 10 cliclick "c:$1,$2"; elif [ -x "$W/click" ]; then lim 10 "$W/click" "$1" "$2"; else echo "no click tool"; fi; sleep 0.7; }
# bar <x of the menu title> <entry number> <picture of the open menu>
bar() { click "$1" 12; sleep 0.6; shot "$3"; for i in $(seq 1 "$2"); do osa key '#125'; done; osa key '#36'; sleep 1.5; }
save_panel() {
  sleep 2; osa key a cmd; osa type "$1"; osa key g cmd,shift; sleep 1.2; osa type "$2"; sleep 0.6; osa key '#36'; sleep 1.2
  shot "$3"; osa key '#36'; sleep 2; ls -l "$2/$1" 2>&1; }
open_panel() { sleep 2; osa key g cmd,shift; sleep 1.2; osa type "$1"; sleep 1; osa key '#36'; sleep 1.2; shot "$2"; osa key '#36'; sleep 2; }
look() { echo "\$ LeanCalc --inspect-file $(basename "$1")"; lim 30 "$BIN" --inspect-file "$1" > "$W/look" 2>&1; echo "exit=$?"; python3 - "$W/look" <<'P'
import sys,json
t=open(sys.argv[1],encoding="utf-8",errors="replace").read()
try:
    for s in json.loads(t):
        print("sheet",s["name"])
        for c in s["cells"]:
            a=c[0]; v,d=(c[1][0],c[1][1]) if isinstance(c[1],list) else (c[1],c[2])
            print("   ",a,"|",v[:60],"|",d[:60])
except Exception: print(t[:500])
P
}
objects() { python3 -c '
import json,sys
for s in json.load(open(sys.argv[1]))["sheets"]: print("sheet",s["name"],"objects:",[(o.get("kind"),o.get("title")) for o in s.get("objects",[])])' "$1" 2>&1; }

echo "=== FU-0 setup"
sw_vers -productVersion
( HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1 lim 150 brew install cliclick >"$W/brew" 2>&1; echo $? >"$W/brew.exit" ) &
ditto -x -k "$DL/LeanCalc-macos-arm64.zip" "$W/zip"; echo "exit=$?"
APP=/Applications/LeanCalc.app; rm -rf "$APP"; ditto "$W/zip/LeanCalc.app" "$APP"; echo "exit=$?"; BIN="$APP/Contents/MacOS/LeanCalc"
"$BIN" --version | head -1
for i in $(seq 1 60); do [ -f "$W/brew.exit" ] && break; sleep 1; done; echo "brew exit=$(cat "$W/brew.exit" 2>/dev/null)"
command -v cliclick || { lim 90 swiftc -o "$W/click" "$UI/click.swift" 2>&1 | tail -3; ls -l "$W/click"; }

echo "=== FU-1 Sheet > Add sheet, chosen with the mouse"
launch "$D/table.lcalc"; menus_ready; click 340 300
bar 404 2 11-sheet-menu; shot 12-sheet-name; typ Extra; osa key '#36'; sleep 1; cell "=Sheet1!B2*2"; shot 13-second-sheet; wins
key s cmd; sleep 1.5; look "$D/table.lcalc"

echo "=== FU-2 Insert > Chart, chosen with the mouse"
launch "$D/table.lcalc"; menus_ready; click 340 300; goto_ B2:B5
bar 300 2 21-insert-menu; typ Amounts; osa key '#36'; sleep 1; osa key '#36'; sleep 1.5; shot 22-chart; wins

echo "=== FU-3 Insert > Pivot table, chosen with the mouse"
launch "$D/table.lcalc"; menus_ready; click 340 300; goto_ A1:B5
bar 300 4 31-insert-menu; osa key '#36'; sleep 1; osa key '#36'; sleep 1.5; shot 32-pivot; wins
key s cmd; sleep 1.5; objects "$D/table.lcalc"; look "$D/table.lcalc"

echo "=== FU-4 save as XLSX, export PDF, reopen"
launch "$D/table.lcalc"; goto_ D1; cell "=SUM(B2:B5)"
key s cmd,shift; save_panel book.xlsx "$D" 41-save-xlsx; wins; look "$D/book.xlsx"
key p cmd; save_panel sheet.pdf "$D" 42-save-pdf; wins; file "$D/sheet.pdf"; sips -s format png "$D/sheet.pdf" --out "$OUT/43-sheet-pdf.png" >/dev/null 2>&1; echo "sips exit=$?"
stop; launch; key o cmd; open_panel "$D/book.xlsx" 44-open-panel; wins; shot 45-reopened
stop; cp "$D"/book.xlsx "$D"/sheet.pdf "$D"/table.lcalc "$OUT/docs/" 2>/dev/null
rm -rf "$APP"
echo "=== END after $SECONDS s"
exit 0
