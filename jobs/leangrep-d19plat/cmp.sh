#!/bin/bash
# Usage: cmp.sh LEANGREP RG WORKDIR
# Builds a small test folder in WORKDIR/c and runs the same command lines with leangrep and with rg -j1.
# For each line: standard output compared byte for byte, exit codes, and standard error with the program name removed.
LG=$1; RG=$2; D=$3
mkdir -p "$D/t" "$D/c"; T=$D/t; C=$D/c
cd "$C" || { echo "no test folder"; exit 1; }
mkdir -p src docs build sub/deep .git
printf 'fn main() {\n    // TODO: parse args\n    let x = 1;\n}\nunsafe fn danger() {}\n' > src/main.rs
printf 'pub fn add(a: i32, b: i32) -> i32 { a + b } // TODO test\npub struct ParseError;\n' > src/lib.rs
printf 'TODO first\ntodo second\nTodo third\nnothing here\na.b literal\naxb not literal\nTODOTODO twice\n' > src/notes.txt
printf '# Readme\nSee the TODO list.\n' > docs/readme.md
printf 'ignored.txt\nbuild/\n*.log\n!keep.log\n' > .gitignore
printf 'TODO ignored\n' > ignored.txt
printf 'TODO in build\n' > build/out.txt
printf 'TODO log\n' > a.log
printf 'TODO keep\n' > keep.log
printf 'skip.txt\n' > sub/.gitignore
printf 'TODO skip\n' > sub/deep/skip.txt
printf 'TODO deep\n' > sub/deep/found.txt
printf '\377\376T\000O\000D\000O\000 \000u\000t\000f\0001\0006\000\n\000' > utf16.txt
printf 'TODO crlf\r\nline two\r\n' > crlf.txt
printf 'abc\000def TODO bin\n' > bin.dat
printf 'start\nmiddle\nend\n' > multi.txt
printf 'caf\303\251 TODO\nna\303\257ve\n' > unicode.txt
printf 'TODO hidden\n' > .hidden.txt
printf 'x TODO from a pipe\ny\n' > "$T/in.txt"

N=0; S=0
norm() { sed -e 's/^rg: /PROG: /' -e 's/^leangrep: /PROG: /' "$1"; }
run_both() {
  "$LG" "$@" </dev/null >"$T/lg.out" 2>"$T/lg.err"; LE=$?
  "$RG" -j1 "$@" </dev/null >"$T/rg.out" 2>"$T/rg.err"; RE=$?
}
report() {
  N=$((N+1))
  if cmp -s "$T/lg.out" "$T/rg.out"; then so=same; else so=different; fi
  norm "$T/lg.err" > "$T/lg.e2"; norm "$T/rg.err" > "$T/rg.e2"
  if cmp -s "$T/lg.e2" "$T/rg.e2"; then se=same; else se=different; fi
  if [ "$so" = same ] && [ "$LE" = "$RE" ]; then S=$((S+1)); fi
  echo "--- case $N: $*"
  echo "stdout $so ($(wc -c <"$T/lg.out" | tr -d ' ') / $(wc -c <"$T/rg.out" | tr -d ' ') bytes); exit leangrep=$LE rg=$RE; stderr $se"
  head -6 "$T/lg.out" | cat -v | sed 's/^/  | /'
  if [ "$so" = different ]; then echo "  diff rg leangrep:"; diff "$T/rg.out" "$T/lg.out" | head -20 | cat -v; fi
  if [ "$se" = different ] || [ -s "$T/lg.err" ]; then
    echo "  leangrep stderr:"; head -4 "$T/lg.err" | cat -v
    echo "  rg stderr:"; head -4 "$T/rg.err" | cat -v
  fi
}
c() { run_both "$@"; report "$@"; }
cj() { run_both "$@"; grep '"type":"match"' "$T/lg.out" > "$T/x"; mv "$T/x" "$T/lg.out"
       grep '"type":"match"' "$T/rg.out" > "$T/x"; mv "$T/x" "$T/rg.out"; report "(match lines only)" "$@"; }
cp_() { cat "$T/in.txt" | "$LG" "$@" >"$T/lg.out" 2>"$T/lg.err"; LE=${PIPESTATUS[1]}
        cat "$T/in.txt" | "$RG" -j1 "$@" >"$T/rg.out" 2>"$T/rg.err"; RE=${PIPESTATUS[1]}; report "(from a pipe)" "$@"; }

c -n TODO src
c -n TODO ./src
c -i todo
c -w fn src
c -C1 middle multi.txt
c -c TODO
c -l TODO
c --files
c --files ./sub
c -g '*.rs' TODO
c -t rust fn
c -r DONE TODO src/notes.txt
c -U 'start\nmiddle' multi.txt
cj --json TODO src/notes.txt
c TODO utf16.txt
c -o 'T[A-Z]+' src/notes.txt
c --column -n TODO crlf.txt
c --crlf 'crlf$' crlf.txt
c TODO bin.dat
c --no-ignore TODO
c -uu --sort path TODO
c --sort path -n TODO
c -F 'a.b' src/notes.txt
c -v TODO src/notes.txt
c -m1 TODO src
c 'caf.' unicode.txt
c --path-separator / -n TODO sub
cp_ TODO
c '(' src
c 'a{2,1}' src
c TODO nosuchfile
c --no-such-flag TODO
c --sort created TODO src
c -f src TODO
c -P TODO src
echo "=== cases: $N, same stdout and exit code: $S"
