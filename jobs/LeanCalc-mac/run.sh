#!/bin/bash
# Second set of checks for the published macOS files of LeanCalc. Keeps going after a failure.
W=$(mktemp -d /tmp/lc.XXXXXX); W=$(cd "$W" && pwd -P)
UI="$JOBDIR/ui"; F="$JOBDIR/files"; D="$W/docs"
mkdir -p "$OUT/docs" "$D" "$W/zip" "$W/self"; cp "$F"/* "$D"/
LIMIT=530

lim() { perl -e 'alarm shift @ARGV; exec @ARGV or exit 127' "$@"; }
osa() { local f=$1; shift; lim 10 osascript "$UI/$f.applescript" "$@" 2>&1; local c=$?; [ $c -eq 0 ] || echo "  [$f $* exit=$c]"; }
key() { echo "key: $*"; osa key "$@"; sleep 0.6; }
typ() { echo "type: $1"; osa type "$1"; sleep 0.4; }
cell() { typ "$1"; osa key '#36'; sleep 0.4; }
wins() { osa windows LeanCalc; }
shot() { sleep 0.4; screencapture -x "$OUT/$1.png"; echo "picture $1.png exit=$?"; }
stop() { pkill -x LeanCalc 2>/dev/null; for i in 1 2 3 4 5 6; do pgrep -x LeanCalc >/dev/null || return 0; sleep 0.4; done; pkill -9 -x LeanCalc; sleep 1; }
started() { for i in $(seq 1 30); do pgrep -x LeanCalc >/dev/null && break; sleep 0.4; done; }
launch() { stop; echo "\$ open -a LeanCalc.app $(basename "$1")"; open -a "$APP" "$@"; echo "exit=$?"; started; sleep 4; osa front LeanCalc; sleep 1; }
direct() { stop; echo "\$ LeanCalc $(basename "$1")"; "$BIN" "$@" </dev/null >"$W/o" 2>"$W/e" & disown; started; sleep 4; osa front LeanCalc; sleep 1; }
said() { echo "standard output:"; head -c 400 "$W/o"; echo "standard error:"; tail -c 800 "$W/e"; echo "--"; }
goto_() { echo "go to: $1"; osa key g ctrl; sleep 1; osa type "$1"; osa key '#36'; sleep 0.7; }
copy_() { printf 'nothing copied' | pbcopy; goto_ "$1"; osa key c cmd; sleep 0.7; echo "clipboard of $1:"; pbpaste | head -c 600; echo; echo "--"; }
click() { echo "click: $1,$2"; if command -v cliclick >/dev/null; then lim 10 cliclick "c:$1,$2"; elif [ -x "$W/click" ]; then lim 10 "$W/click" "$1" "$2"; else echo "no click tool"; fi; sleep 0.7; }
bar() { # bar <x of the menu> <entry number> <picture of the open menu>
  click "$1" 12; sleep 0.6; shot "$3"; for i in $(seq 1 "$2"); do osa key '#125'; done; osa key '#36'; sleep 1.5; }
save_panel() {
  sleep 2; osa key a cmd; osa type "$1"; osa key g cmd,shift; sleep 1.2; osa type "$2"; sleep 0.6; osa key '#36'; sleep 1.2
  shot "$3"; osa key '#36'; sleep 2; ls -l "$2/$1" 2>&1; }
look() { echo "\$ --inspect-file $(basename "$1")"; lim 30 "$BIN" --inspect-file "$1" > "$W/look" 2>&1; echo "exit=$?"; python3 - "$W/look" <<'P'
import sys,json
t=open(sys.argv[1],encoding="utf-8",errors="replace").read()
try:
    for s in json.loads(t):
        print("sheet",s["name"])
        for a,(v,d) in s["cells"]: print("   ",a,"|",v[:60],"|",d[:60])
except Exception: print(t[:500])
P
}
late() { if [ $SECONDS -gt $LIMIT ]; then echo "skipped: time"; return 0; fi; echo "(at $SECONDS s)"; return 1; }

echo "=== FU-0 setup"
sw_vers -productVersion
( HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1 lim 150 brew install cliclick >"$W/brew" 2>&1; echo $? >"$W/brew.exit" ) &
ditto -x -k "$DL/LeanCalc-macos-arm64.zip" "$W/zip"; echo "exit=$?"
APP=/Applications/LeanCalc.app; ditto "$W/zip/LeanCalc.app" "$APP"; echo "exit=$?"; BIN="$APP/Contents/MacOS/LeanCalc"

echo "=== FU-1 start with a file, file as argument"
N=0
for f in table.lcalc latin1.csv rows1500.csv damaged.lcalc damaged.xlsx; do
  N=$((N+1)); direct "$D/$f"; wins; shot "1$N-argument-$f"; key '#36'; cell 7; wins; shot "1$N-argument-$f-after"; said
done; stop

echo "=== FU-2 start with a file, opened as Finder does"
N=0
for f in latin1.csv rows1500.csv damaged.lcalc damaged.xlsx; do
  N=$((N+1)); launch "$D/$f"; wins; shot "2$N-open-$f"; key '#36'; cell 7; wins; shot "2$N-open-$f-after"
done; stop

echo "=== FU-3 paste text with a quotation mark"
if ! late; then
launch; printf '12" pipe' | pbcopy; key v cmd; sleep 1; wins; shot 31-paste-cell; key '#53'; copy_ A1
goto_ C1; printf 'a\t12" wide\nb\tc' | pbcopy; key v cmd; sleep 1; wins; shot 32-paste-table; key '#53'; copy_ C1:D2
goto_ F1; printf 'a\t12 wide\nb\tc' | pbcopy; key v cmd; sleep 1; wins; copy_ F1:G2
goto_ A4; cell 123456789012345678; shot 33-wide-number; stop
fi

echo "=== FU-4 quit and close with unsaved changes"
if ! late; then
launch; cell "unsaved"; key q cmd; sleep 1.2; wins; shot 41-quit-question; echo "Escape:"; key '#53'; sleep 0.6; wins; copy_ A1
key w cmd; sleep 1.2; wins; shot 42-close-question; echo "Tab, Space:"; key '#48'; key '#49'; sleep 1.2; wins; pgrep -x LeanCalc >/dev/null; echo "running: exit=$?"
key n cmd; sleep 1.2; wins; copy_ A1; key q cmd; sleep 2; pgrep -x LeanCalc >/dev/null; echo "running: exit=$?"; stop
fi

echo "=== FU-5 built-in window test"
if ! late; then
cd "$W/self"; lim 75 "$BIN" --gui-self-test > "$OUT/gui-self-test.txt" 2>&1; echo "exit=$?"; tail -60 "$OUT/gui-self-test.txt"; ls -l tmp 2>/dev/null; cp tmp/gui-self-test.log "$OUT/" 2>/dev/null; cd "$W"; stop
fi

echo "=== FU-6 menu bar after the start"
for i in $(seq 1 40); do [ -f "$W/brew.exit" ] && break; sleep 1; done; echo "brew exit=$(cat "$W/brew.exit" 2>/dev/null)"
command -v cliclick || { lim 60 swiftc -o "$W/click" "$UI/click.swift" 2>&1 | tail -3; ls -l "$W/click"; }
if ! late; then
for i in 1 2; do
  stop; echo '$ open LeanCalc.app'; open "$APP"; started; sleep 4; lsappinfo info -only name "$(lsappinfo front)"; shot "6$i-start-4s"; sleep 8; shot "6$i-start-12s"
done
click 340 300; shot 63-after-click
stop; echo '$ open -a LeanCalc.app table.lcalc'; open -a "$APP" "$D/table.lcalc"; started; sleep 12; shot 64-file-12s; click 340 300; shot 65-file-after-click; stop
fi

echo "=== FU-7 Help"
if ! late; then
direct; click 340 300; key / cmd; sleep 2; wins; shot 71-help-keys; key '#53'
key '#122'; sleep 2; wins; shot 72-help-f1; key '#53'
bar 457 2 73-help-menu-open; sleep 1.5; wins; shot 74-help-menu-chosen; key '#53'; said; stop
fi

echo "=== FU-8 commands chosen from the menus with the mouse"
if ! late; then
launch "$D/table.lcalc"; click 340 300
bar 404 2 81-sheet-menu; shot 82-sheet-name; typ Extra; osa key '#36'; sleep 1; cell "=Sheet1!B2*2"; shot 83-second-sheet; wins
key s cmd; sleep 1; look "$D/table.lcalc"
fi
if ! late; then
launch "$D/table.lcalc"; click 340 300; goto_ B2:B5; bar 300 2 84-insert-menu; typ Amounts; osa key '#36'; sleep 1; osa key '#36'; sleep 1.5; shot 85-chart; wins
fi
if ! late; then
launch "$D/table.lcalc"; click 340 300; goto_ A1:B5; bar 300 4 86-insert-menu; osa key '#36'; sleep 1; osa key '#36'; sleep 1.5; shot 87-pivot; wins
fi

echo "=== FU-9 save in other formats"
if ! late; then
launch "$D/table.lcalc"; goto_ D1; cell "=SUM(B2:B5)"
key s cmd,shift; save_panel book.xlsx "$D" 91-save-xlsx; wins; look "$D/book.xlsx"
key p cmd; save_panel sheet.pdf "$D" 92-save-pdf; wins; file "$D/sheet.pdf"; sips -s format png "$D/sheet.pdf" --out "$OUT/93-sheet-pdf.png" >/dev/null 2>&1; echo "sips exit=$?"
fi
stop; cp "$D"/book.* "$D"/sheet.* "$D"/table.lcalc "$OUT/docs/" 2>/dev/null
ls "$HOME/Library/Logs/DiagnosticReports" 2>/dev/null | grep -i leancalc; cp "$HOME/Library/Logs/DiagnosticReports"/LeanCalc* "$OUT/" 2>/dev/null
echo "=== END after $SECONDS s"
exit 0
